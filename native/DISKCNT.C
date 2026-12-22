/* V3R2 MATRMD disk counters. CL owns state across program activations.
 * CALL parameters: B/E (1), state (8192), report (100 x 80).
 * No counter reset, disk writes, or device configuration operations.
 */
#include <stdio.h>
#include <string.h>
#include <milib.h>
#include <mirsc.h>

#define STATE_BYTES 8192
#define SNAP_BYTES 65536
#define REPORT_BYTES 8000
#define MAX_UNITS 32
typedef union {
    _MATRMD_Template_T align;
    char bytes[SNAP_BYTES];
} Snapshot;
static Snapshot before, after;

static void line(char *out, int row, const char *text)
{
    size_t n = strlen(text);
    if (n > 80) n = 80;
    memcpy(out + row * 80, text, n);
}

static int layout(Snapshot *s)
{
    int off = s->align._MATRMD_Data.Aux_Storage.Info_Offset;
    int used = s->align.Bytes_Used;
    int count;
    if (off < 16 || off > used || used > STATE_BYTES ||
        (used - off) % sizeof(_MATRMD12_Unit_T)) return -1;
    count = (used - off) / sizeof(_MATRMD12_Unit_T);
    if (count < 1 || count > MAX_UNITS) return -1;
    return count;
}

int main(int argc, char **argv)
{
    char selector[8] = {0x12, 0, 0, 0, 0, 0, 0, 0};
    char text[160], *state, *out;
    int n, i, ao, bo;
    _MATRMD12_Unit_T x, y;
    unsigned long rr, wr, rb, wb;
    if (argc != 4) return 1;
    state = argv[2];
    out = argv[3];
    memset(out, ' ', REPORT_BYTES);
    line(out, 0, "Disk counters unavailable: snapshot incomplete or unsupported.");
    if (*argv[1] == 'B') memset(state, 0, STATE_BYTES);
    else if (*argv[1] != 'E') return 1;
    memset(&after, 0, sizeof(after));
    after.align.Template_Size = SNAP_BYTES;
    _MATRMD(&after.align, selector);
    n = layout(&after);
    if (n < 0 || sizeof(unsigned) != 4) return 1;
    if (*argv[1] == 'B') {
        memcpy(state, after.bytes, after.align.Bytes_Used);
        return 0;
    }
    memset(&before, 0, sizeof(before));
    memcpy(before.bytes, state, STATE_BYTES);
    memset(state, 0, STATE_BYTES);
    if (layout(&before) != n) return 1;
    ao = before.align._MATRMD_Data.Aux_Storage.Info_Offset;
    bo = after.align._MATRMD_Data.Aux_Storage.Info_Offset;
    /* Reject the entire interval on identity changes or counter decreases.
     * A decrease could be a reset or wrap; don't invent a huge delta.
     * memcpy avoids assuming the returned unit array is naturally aligned.
     */
    for (i = 0; i < n; ++i) {
        memcpy(&x, before.bytes + ao + i * sizeof(x), sizeof(x));
        memcpy(&y, after.bytes + bo + i * sizeof(y), sizeof(y));
        if (memcmp(&x, &y, 14) ||
            (unsigned)y.Blocks_To_Req < (unsigned)x.Blocks_To_Req ||
            (unsigned)y.Blocks_From_Req < (unsigned)x.Blocks_From_Req ||
            (unsigned)y.Blocks_To < (unsigned)x.Blocks_To ||
            (unsigned)y.Blocks_From < (unsigned)x.Blocks_From) {
            memset(out, ' ', REPORT_BYTES);
            line(out, 0, "Disk counters unavailable: device changed or counter decreased.");
            return 1;
        }
    }
    memset(out, ' ', REPORT_BYTES);
    line(out, 0, "Measured counter changes: all jobs, including collection overhead.");
    line(out, 1, "Requests and blocks are counter deltas, not rounded-rate estimates.");
    line(out, 2, "Not benchmark-only. No idle subtraction. Buffered writes may arrive later.");
    for (i = 0; i < n; ++i) {
        memcpy(&x, before.bytes + ao + i * sizeof(x), sizeof(x));
        memcpy(&y, after.bytes + bo + i * sizeof(y), sizeof(y));
        rr = (unsigned)y.Blocks_To_Req - (unsigned)x.Blocks_To_Req;
        wr = (unsigned)y.Blocks_From_Req - (unsigned)x.Blocks_From_Req;
        rb = (unsigned)y.Blocks_To - (unsigned)x.Blocks_To;
        wb = (unsigned)y.Blocks_From - (unsigned)x.Blocks_From;
        sprintf(text, "Unit %d type %.4s bus/IOP %u/%u controller/actuator %u/%u",
                x.Unit_Num, x.Disk_Type, (unsigned char)x.Bus_Num2,
                (unsigned char)x.Bus_Unit2, (unsigned char)x.Controller2,
                (unsigned char)x.Actuator2);
        line(out, 3 + i * 2, text);
        sprintf(text, "  Requests R %lu W %lu; blocks R %lu W %lu", rr, wr, rb, wb);
        line(out, 4 + i * 2, text);
    }
    return 0;
}
