#include <assert.h>
#define main diskcnt_main
#include "../../native/DISKCNT.C"
#undef main

static Snapshot supplied;
void _MATRMD(void *target, char *selector)
{
    assert(selector[0] == 0x12);
    memcpy(target, &supplied, sizeof(supplied));
}
static void fixture(unsigned reads, unsigned writes, int controller)
{
    _MATRMD12_Unit_T u;
    memset(&supplied, 0, sizeof(supplied));
    memset(&u, 0, sizeof(u));
    supplied.align._MATRMD_Data.Aux_Storage.Info_Offset = 32;
    supplied.align.Bytes_Used = 32 + sizeof(u);
    u.Unit_Num = 3;
    memcpy(u.Disk_Type, "6607", 4);
    u.Controller2 = controller;
    u.Blocks_To_Req = reads;
    u.Blocks_From_Req = writes;
    u.Blocks_To = reads * 8;
    u.Blocks_From = writes * 8;
    memcpy(supplied.bytes + 32, &u, sizeof(u));
}
int main(void)
{
    char state[8192], out[8001], op;
    char *args[4];
    args[0] = "DISKCNT"; args[1] = &op; args[2] = state; args[3] = out;
    out[8000] = '\0';
    fixture(10, 20, 4); op = 'B'; assert(diskcnt_main(4, args) == 0);
    fixture(267, 30, 4); op = 'E'; assert(diskcnt_main(4, args) == 0);
    assert(strstr(out, "Requests R 257 W 10; blocks R 2056 W 80"));
    assert(strstr(out, "controller/actuator 4/0"));
    assert(diskcnt_main(4, args) == 1); /* End cannot reuse an old interval. */
    assert(strstr(out, "unavailable"));
    fixture(10, 20, 4); op = 'B'; assert(diskcnt_main(4, args) == 0);
    fixture(11, 21, 5); op = 'E'; assert(diskcnt_main(4, args) == 1);
    assert(strstr(out, "device changed"));
    fixture(10, 20, 4); op = 'B'; assert(diskcnt_main(4, args) == 0);
    fixture(9, 21, 4); op = 'E'; assert(diskcnt_main(4, args) == 1);
    assert(strstr(out, "counter decreased"));
    fixture(10, 20, 4); op = 'B'; assert(diskcnt_main(4, args) == 0);
    op = 'E'; assert(diskcnt_main(4, args) == 0);
    assert(strstr(out, "Requests R 0 W 0; blocks R 0 W 0"));
    fixture(10, 20, 4);
    supplied.align.Bytes_Used = 65536;
    op = 'B'; assert(diskcnt_main(4, args) == 1);
    fixture(10, 20, 4); op = 'E'; assert(diskcnt_main(4, args) == 1);
    fixture(10, 20, 4);
    supplied.align._MATRMD_Data.Aux_Storage.Info_Offset = -1;
    op = 'B'; assert(diskcnt_main(4, args) == 1);
    puts("Disk counter tests passed (deltas, identity, reset, bounds, missing start).");
    return 0;
}
