# Dhrystone 2.1

Native OS/400 V3R2M0 result on an IBM AS/400 9404-200 (2030-00B processor card,
16 MiB main storage): **0.741 DMIPS** standalone, and **0.773 DMIPS** (25,000
iterations, 18.404 CPU seconds, 1,358.4 Dhrystones/second, validation PASS)
when run after disk workloads in the dedicated 1,024 KiB `DBPOOL` private pool.

The source is Reinhold P. Weicker's C Dhrystone 2.1 (May 25, 1988). `upstream/`
preserves the three original source files byte-for-byte, extracted without
executing the [Netlib shell archive](https://netlib.org/benchmark/dhry-c)
(SHA-256 `038a7e9169787125c3451a6c941f3aca5db2d2f3863871afcdce154ef17f4e3e`;
individual hashes in `upstream/SHA256SUMS`).

## Port and Scoring

`port/` retains the original timed loop and all benchmark procedures unchanged.
Changes outside the workload add standard headers, use `clock()` and
`CLOCKS_PER_SEC`, check input/allocation/timer errors, print pointers with `%p`,
and validate expected final values before reporting a score.

Pass the iteration count as one decimal argument from `1` through
`1,000,000,000`. On OS/400, quote the argument in `CALL` to pass a character
string. Local builds also accept the count from standard input when called
without arguments. At least 10 CPU seconds are required for a score. Exit codes:
`0` = validated and scored, `1` = invalid input or validation failure,
`2` = validated but under 10 CPU seconds.

`DMIPS = Dhrystones/second / 1757`. This is a standalone CPU/compiler/runtime
metric, separate from disk throughput.

## Build Rules

Compile `dhry_1.c` and `dhry_2.c` separately, then link them. Do not enable
procedure inlining or link-time optimization. Record compiler/runtime versions,
optimization settings, register option, machine, and OS with every result.

Local host checks use `-std=gnu89 -O2 -fno-inline` with
`-Wno-implicit-function-declaration -Wno-return-type` for the historical K&R
declarations.

### OS/400 V3R2 Build

Requires ILE C/400 (`5763-CX2`) and `QSYSINC` (`5763-SS1` Option 13). Upload
`port/dhry.h`, `port/dhry_1.c`, and `port/dhry_2.c` into `DSKBENCH/QSOURCE`
(`RCDLEN(112)`) as members `DHRYH`, `DHRY1`, and `DHRY2`. In the two uploaded C
members, change `#include "dhry.h"` to `#include "DHRYH"`.

```cl
ADDLIBLE LIB(QSYSINC)
CRTCMOD MODULE(DSKBENCH/DHRY1) SRCFILE(DSKBENCH/QSOURCE) SRCMBR(DHRY1) OUTPUT(*PRINT) OPTIMIZE(*FULL) INLINE(*OFF) REPLACE(*YES)
CRTCMOD MODULE(DSKBENCH/DHRY2) SRCFILE(DSKBENCH/QSOURCE) SRCMBR(DHRY2) OUTPUT(*PRINT) OPTIMIZE(*FULL) INLINE(*OFF) REPLACE(*YES)
CRTPGM PGM(DSKBENCH/DHRYSTONE) MODULE(DSKBENCH/DHRY1 DSKBENCH/DHRY2) ENTMOD(DSKBENCH/DHRY1) BNDDIR(QC2LE) ACTGRP(*NEW) REPLACE(*YES)
CALL PGM(DSKBENCH/DHRYSTONE) PARM('10000')
CALL PGM(DSKBENCH/DHRYSTONE) PARM('25000')
```

## Reference V3R2 Results

Compiled with ILE C/400 V3R1M0 (`OPTIMIZE(*FULL)`, `INLINE(*OFF)`, `REG`
undefined, bound with `QC2LE`, `ACTGRP(*NEW)`):

| Iterations | CPU seconds | us/iteration | Dhrystones/s | DMIPS | Notes |
| ---: | ---: | ---: | ---: | ---: | --- |
| 10,000 | 7.537 | | | | Passed validation; below 10s scoring threshold |
| 25,000 | 19.214 | 768.6 | 1,301.1 | 0.741 | Passed validation and scored |

## Guided Disk-Benchmark Integration

`DSKBENCH` calls `DHRYSTONE` after ending the disk measurement windows, in the
same worker and pool, using 25,000 iterations. An internal three-parameter
`CALL` passes a NUL-terminated count, an 800-byte fixed-width report buffer
(ten 80-byte lines), and a one-byte status (`S` = scored, `T` = validated under
10s, `F` = failure). `CPURPT` writes the result beside the disk report and
appends `dhrystone` rows to `DSKBENCH/BRESULT` under the same run ID.
