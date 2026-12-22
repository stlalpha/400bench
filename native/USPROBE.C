/* V3R2 object-storage probe. This is not raw DASD I/O. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stddef.h>
#include <milib.h>
#include <miptrnam.h>
#include <mirsc.h>
#include <quscrtus.h>
#include <qusptrus.h>
#include <qusdltus.h>
#include <leawi.h>

#define SPACE_BYTES 1048576
#define SNAP_BYTES 65536
static char name[21] = "USPROBE   QTEMP     ";
static int owned;
static union { _MATRMD_Template_T align; char bytes[SNAP_BYTES]; } snaps[3];

static void cleanup(void)
{
    int error[4] = {0, 0, 0, 0};
    if (owned) {
        QUSDLTUS(name, error);
        owned = 0;
    }
}

static double now(void)
{
    _INT4 day;
    _FLOAT8 seconds;
    _CHAR23 text;
    _FEEDBACK fc;
    CEELOCT(&day, &seconds, text, &fc);
    if (memcmp(&fc, "\0\0\0\0", 4)) {
        puts("Clock failed; no timing result.");
        exit(1);
    }
    return seconds;
}

static void snapshot(int n)
{
    char selector[8] = {0x12, 0, 0, 0, 0, 0, 0, 0};
    memset(&snaps[n], 0, sizeof(snaps[n]));
    snaps[n].align.Template_Size = SNAP_BYTES;
    _MATRMD(&snaps[n].align, selector);
}

static void counters(int before, int after, const char *label)
{
    _MATRMD_Template_T *a = &snaps[before].align;
    _MATRMD_Template_T *b = &snaps[after].align;
    int ao = a->_MATRMD_Data.Aux_Storage.Info_Offset;
    int bo = b->_MATRMD_Data.Aux_Storage.Info_Offset;
    int count, i;
    _MATRMD12_Unit_T *x, *y;
    printf("%s: system-wide disk counter deltas\n", label);
    printf("Snapshot bytes %d/%d, unit offset %d/%d, unit size %u\n",
           a->Bytes_Used, b->Bytes_Used, ao, bo,
           (unsigned)sizeof(*x));
    if (ao < 16 || bo != ao || a->Bytes_Used > SNAP_BYTES ||
        b->Bytes_Used != a->Bytes_Used || a->Bytes_Used < ao ||
        (a->Bytes_Used - ao) % sizeof(*x)) {
        puts("Counter layout not validated; no deltas reported.");
        return;
    }
    count = (a->Bytes_Used - ao) / sizeof(*x);
    for (i = 0; i < count; ++i) {
        x = (_MATRMD12_Unit_T *)(snaps[before].bytes + ao) + i;
        y = (_MATRMD12_Unit_T *)(snaps[after].bytes + bo) + i;
        if (memcmp(x, y, 14)) {
            puts("Disk identity changed; no delta for this entry.");
            continue;
        }
        printf("Unit %d type %.4s bus/IOP %u/%u ctl/act %u/%u\n",
               x->Unit_Num, x->Disk_Type, (unsigned char)x->Bus_Num2,
               (unsigned char)x->Bus_Unit2, (unsigned char)x->Controller2,
               (unsigned char)x->Actuator2);
        printf("  read req %lu write req %lu blocks in %lu out %lu\n",
               (unsigned long)((unsigned)y->Blocks_To_Req -
                               (unsigned)x->Blocks_To_Req),
               (unsigned long)((unsigned)y->Blocks_From_Req -
                               (unsigned)x->Blocks_From_Req),
               (unsigned long)((unsigned)y->Blocks_To - (unsigned)x->Blocks_To),
               (unsigned long)((unsigned)y->Blocks_From - (unsigned)x->Blocks_From));
    }
}

int main(void)
{
    unsigned char *data;
    volatile unsigned char *read_data;
    _SETACST_Template_T state;
    char description[50];
    double start, flush_time, read_time, warm_time;
    unsigned long i, bad = 0;
    int object_pages;
    int error[4] = {0, 0, 0, 0};

    /* Refuse an unexpected ABI before issuing an MI instruction. */
    if (sizeof(int) != 4 || sizeof(state) != 48 ||
        offsetof(_SETACST_Template_T, Access_State_Spec) != 16) {
        puts("Unexpected SETACST layout; probe not run.");
        return 1;
    }
    memset(description, ' ', sizeof(description));
    memcpy(description, "Temporary storage validation probe", 34);
    /* No replacement: a pre-existing object must never be overwritten. */
    QUSCRTUS(name, "BENCH     ", SPACE_BYTES, "\0", "*EXCLUDE  ",
             description, "*NO       ", error, "*USER     ");
    owned = 1;
    atexit(cleanup);
    QUSPTRUS(name, &data);
    memset(&state, 0, sizeof(state));
    state.Num_Objects = 1;
    state.Access_State_Spec[0].Object =
        rslvsp(_Usrspc, "USPROBE", "QTEMP", _AUTH_ALL);
    state.Access_State_Spec[0].State_Code = 0x10;
    for (i = 0; i < SPACE_BYTES; ++i)
        data[i] = (unsigned char)((i * 17UL + (i >> 12)) & 255UL);

    snapshot(0);
    start = now();
    _SETACST(&state);
    flush_time = now() - start;
    object_pages = state.Access_State_Spec[0].Object_Size;
    snapshot(1);
    read_data = data;
    start = now();
    for (i = 0; i < SPACE_BYTES; ++i)
        if (read_data[i] != (unsigned char)((i * 17UL + (i >> 12)) & 255UL))
            ++bad;
    read_time = now() - start;
    snapshot(2);
    start = now();
    for (i = 0; i < SPACE_BYTES; ++i)
        if (read_data[i] != (unsigned char)((i * 17UL + (i >> 12)) & 255UL))
            ++bad;
    warm_time = now() - start;
    cleanup();
    puts("USPROBE: 1 MiB user space; SETACST 0x10 flush and evict");
    printf("Flush/evict %.6f s; read/verify %.6f s; reread %.6f s\n",
           flush_time, read_time, warm_time);
    printf("Operational object pages: %d (not an I/O count)\n", object_pages);
    counters(0, 1, "Flush/evict interval");
    counters(1, 2, "Read/verify interval");
    puts("Counters include background work and measurement overhead.");
    puts("Read timings include byte verification. No cache-bypass claim.");
    printf("%s: %lu mismatched bytes; scratch object deleted.\n",
           bad ? "FAIL" : "PASS", bad);
    return bad ? 1 : 0;
}
