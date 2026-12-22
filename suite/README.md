# Portable AS/400 Benchmark Suite (`BENCH_VER=1.0`)

This directory holds the source-only, portable AS/400 benchmark suite PoC. It is
separate from the V3R2 RPG/CL disk benchmark in `native/` and targets a single
source tree spanning **OS/400 V2R3 CISC (IMPI)** through modern **POWER / IBM i**.

## PoC Design & Roadmap

- **Goal:** Measure real AS/400 system performance across CPU, private-pool
  paging, and multi-worker commercial keyed transactions—reporting honest raw
  metrics (no invented reference machine or CPW-equivalent score) within a hard
  **30-minute** wall-clock budget.
- **How it works:** Base OS/400 uncompiled REXX orchestrates C89 ILE workers
  inside a suite-owned private memory pool (default dataset = `2x` private pool),
  discovering hardware/OS capabilities at runtime instead of hardcoding ceilings.
- **Implemented so far (Phase 1 — Foundation, live-verified on V3R2M0):**
  - Source-only REXX build/launch (`BMBUILD.REX`, `BMRUN.REX`, `BMHELLO`)
  - Target capability discovery (`BMDISC`)
  - Deterministic C89 workload primitives (`BMPRIM`)
  - REXX run driver and safe `QTEMP` IPC exchange (`BMDRV.REX`, `BMREAD.REX`, `BMSTUB`)
  - Owned private-pool subsystem lifecycle and verification (`BMPOOL`, `BMPOOL.REX`)
  - Phase-scoped system/pool/disk collector (`BMCOL`, `BMCOL.REX`)
  - Statistical CI95 engine, checksummed result store, JSON export, and legacy `BRESULT` migration (`BMSTAT`, `BMRSLT`, `BMRSLT.REX`)
- **What's next (Phases 2–6):**
  1. **Phase 2:** Integer CPU workload, pool-relative keyed dataset generator, 1,800 s time-budget manager, and 80-column comparable reports.
  2. **Phase 3:** Sequential-read/paging workload, single-worker keyed transaction mix (read/CPU/update + 1-in-20 insert/delete + bound second-module call), and crash/interruption recovery.
  3. **Phase 4:** Multi-worker batch coordination with shared deadline and determinism tests.
  4. **Phase 5:** Hardware-derived concurrency sweep (`1, 0.5x, 1x, 2x, 4x` logical threads).
  5. **Phase 6:** Live failure/recovery drills, cross-release CISC/POWER qualification (`V2R3M0`–`V5R2M0`+), and comparison guide.

## Required facilities and headers

No program object or save file is distributed. The target needs:

- **Base OS/400 commands:** `CRTLIB`, `CRTSRCPF`, `ADDPFM`, `CHKOBJ`,
  `DLTPGM`, `DLTMOD`, and `CALL`.
- **Base OS/400 REXX:** `STRREXPRC` (part of base OS/400; checked on `P4` V2R3
  media and live AS400SYS V3R2M0 in V2R3 installation media and live OS/400 V3R2M0 checks).
- **Licensed ILE C compiler:** `CRTBNDC`, `CRTCMOD`, and target-supplied
  standard C89 headers (`<stdio.h>`, `<stdlib.h>`). RPG, QShell, SQL, and
  prebuilt suite objects are not used, and the suite does not include OS/400
  system API headers from `QSYSINC`.
  - Live hardware checks have probed
    `QSYS/CRTBNDC` and `QCLE/H` (`RECIO`, `XXFDBK` from `5763-CX2`) on live
    AS400SYS (`V3R2M0`) only.
  - Standard C header packaging (`<stdio.h>`, `<stdlib.h>`) on `V2R3M0`,
    `V3R1M0`, `V4R4M0`, and `V5R2M0` — including whether a given RISC/POWER
    release requires OS/400 Option 13 (`QSYSINC`) installed for `CRTBNDC`
    standard C includes — has not yet been live-verified and must be confirmed on each target system.
- **Source transfer (SEU or FTP):** On AS400SYS (`V3R2M0`), all three source
  members were loaded directly with SEU (`STRSEU`, entering all records into
  `RCDLEN(112)` members and completing columns 71–100 via SEU's right-hand
  view). Where OS/400 TCP/IP FTP is installed and running, operators may also
  transfer the files in ASCII mode as shown below; TCP/IP utilities are an
  optional/separately installed facility on older OS/400 releases rather than
  guaranteed in base OS/400.

### Live V3R2 target qualification

The checked-in text transcript
[diagnostics/suite/v3r2-live-transcript.txt](../diagnostics/suite/v3r2-live-transcript.txt)
captures live 5250 `read_screen` evidence on **IBM AS/400 AS400SYS (`V3R2M0`)**
after entering the verbatim shipped repository files
(`suite/c/BMHELLO.C`, `suite/rexx/BMBUILD.REX`, and `suite/rexx/BMRUN.REX` ) into `BMSUITE/QCSRC(BMHELLO)`,
`BMSUITE/QREXSRC(BMBUILD)`, and `BMSUITE/QREXSRC(BMRUN)` (`RCDLEN(112)`) with
SEU and running the exact documented `STRREXPRC` commands:

- **Compiler prompt & numeric-`OPTIMIZE` rejection:** AS400SYS's `CRTBNDC`
  prompt lists exactly `*NONE, *BASIC, *FULL` for `OPTIMIZE` and rejected `10`
  with `'10        ' not valid for parameter OPTIMIZE.`.
- **Positive build and run (no RPG or prebuilt suite object):**
  - `STRREXPRC SRCMBR(BMBUILD) SRCFILE(BMSUITE/QREXSRC) PARM('BMSUITE V3R2M0')`
    deleted/rebuilt `BMSUITE/BMHELLO`, passed post-build `CHKOBJ`, and emitted
    `BUILD OBJECT=BMSUITE/BMHELLO TYPE=*PGM`, `BUILD RELEASE=V3R2M0`, and
    `BUILD STATUS=SUCCESS`.
  - `STRREXPRC SRCMBR(BMRUN) SRCFILE(BMSUITE/QREXSRC) PARM('BMSUITE')`
    launched `BMSUITE/BMHELLO`, whose C `stdout` terminal session emitted
    `BENCH_VER=1.0`, `WORKER=BMHELLO`, `WORKER_STATUS=READY`, and `BMRUN` then
    emitted `RUN OBJECT=BMSUITE/BMHELLO` and `RUN STATUS=SUCCESS`.
- **Negative-path qualification:**
  - Unsupported release (`PARM('BMSUITE V9R9M0')`): emitted
    `BMSUITE BUILD ERROR: UNSUPPORTED RELEASE V9R9M0` and
    `BUILD STATUS=FAILED`, followed by `CPF7CFF` (Severity 30, Message type:
    `Diagnostic`: `REXX procedure BMBUILD ended; return code 8.`).
  - Missing library/program (`BMRUN` with `PARM('NOEXIST')`): matched
    `RUN STATUS=FAILED`, followed by
    `REXX procedure BMRUN ended; return code 8.`.
  - Missing C source member (`BMBUILD` with `PARM('BMFAIL V3R2M0')` against an
    empty `BMFAIL/QCSRC`): matched `MISSING BMFAIL/QCSRC(BMHELLO)`, followed
    by `REXX procedure BMBUILD ended; return code 8.`.
- **Live AS400SYS (`V3R2M0`, `9402-200`, `16384 KiB` RAM) Wave 1 verification:**
  - `BMBUILD.REX` compiled all 9 targets cleanly (`BMHELLO`, `BMDISC`,
    `BMPRIM` `*MODULE`/`*PGM`, `BMSTAT`, `BMRSLT`, `BMSTUB`, `BMCOL`, `BMPOOL`)
    with `BUILD STATUS=SUCCESS` on `5763-CX2`.
  - `BMPOOL` (`BMPOOL.C` + `BMPOOL.REX`) executed the full live private-pool
    lifecycle end-to-end: `PLAN` (`MAIN_STG_KB=16384`, `BASE_POOL_KB=5084`,
    `BASE_FLOOR_KB=1524`, `*AUTO` clamped to `3560 KiB`) -> `SETUP` -> `START`
    (`ALLOC_STATUS=GRANTED`, `POOL_SIZE_STATUS=MATCH`, `ACTLVL_STATUS=MATCH`,
    `VERIFY_STATUS=VERIFIED`) -> `RUN` (`BMHELLO` worker verified with
    `WORKER_1_SBS=BMPOOL`, `WORKER_1_SBSLIB=BMSUITE`, `WORKER_1_POOL_KB=3560`,
    `WORKER_1_ACTLVL=1`, `WORKER_1_VERIFY_STATUS=VERIFIED`,
    `WORKER_1_ROUTING=VERIFIED_PRIVATE_POOL`) -> `STOP` -> `CLEANUP`.
- **Remaining untested surfaces (tracked for later qualification):** Live builds
  and execution on `V2R3M0`, `V3R1M0`, `V4R4M0`, and `V5R2M0` (POWER), full
  multi-workload end-to-end runs across `BMDISC`, `BMPRIM`, `BMSTAT`, `BMRSLT`,
  `BMCOL`, and `BMDRV`, live FTP transfer of the full suite, and live OS/400
  `CALL` `abort()` propagation across all release targets.

## Choose a release profile

Pass the exact target release to `BMBUILD`. Releases `V2R3M0` through `V4R4M0`
use the symbolic option set `OUTPUT(*PRINT) OPTIMIZE(*BASIC)` (live-verified on
AS400SYS `V3R2M0`, and provisional on `V2R3M0`, `V3R1M0`, and `V4R4M0` pending
target qualification). `V5R2M0` uses `OUTPUT(*PRINT) OPTIMIZE(20)` because IBM
removed `*BASIC` from `CRTBNDC`/`CRTCMOD` in V5R1 (provisional pending live
V5R2 target qualification). `CRTBNDC` options have only been live-verified on OS/400 `V3R2M0` so far:

| Release | Architecture | Compile options | Evidence status |
|---|---|---|---|
| V2R3M0 | CISC IMPI | `OUTPUT(*PRINT) OPTIMIZE(*BASIC)` | Provisional: V2R3 media check verifies `P4` V2R3 `STRREXPRC` only; `CRTBNDC`, options, headers, and live build unverified |
| V3R1M0 | CISC IMPI | `OUTPUT(*PRINT) OPTIMIZE(*BASIC)` | Provisional: media header check covers `P5` V3R1 runtime PTFs only; `CRTBNDC`, options, headers, and live build unverified |
| V3R2M0 | CISC IMPI | `OUTPUT(*PRINT) OPTIMIZE(*BASIC)` | Live AS400SYS `V3R2M0` ([v3r2-live-transcript.txt](../diagnostics/suite/v3r2-live-transcript.txt)): verbatim `BMHELLO.C`/`BMBUILD.REX`/`BMRUN.REX` built and ran via `STRREXPRC` (plus `V9R9M0`, `CPF7CFF`, `NOEXIST`, and missing-member negative paths) |
| V4R4M0 | POWER | `OUTPUT(*PRINT) OPTIMIZE(*BASIC)` | Provisional: media header check covers `P11` V4R4 API headers only; `CRTBNDC`, options, headers, and live build unverified |
| V5R2M0 | POWER | `OUTPUT(*PRINT) OPTIMIZE(20)` | Provisional: media header check covers `P14` V5R2 `QSYSINC/H(QWCRSSTS)` only; V5R1+ removed `OPTIMIZE(*BASIC)`; live build unverified |

`config/compiler-options.txt` records the same release rows and evidence
status. Using an explicit release table ensures `BMBUILD` fails closed for
unlisted releases while keeping one source tree. Update a row's options or
evidence status only after live target compilation or period compiler
documentation confirms it; do not infer support from another release.

## Create the library and source files

Sign on with a profile allowed to create objects, then run these commands from
a command line. `CCSID(37)` tags both source files explicitly for consistent
ASCII-to-EBCDIC mapping of C preprocessor/syntax characters (`#`, `{`, `}`);
adjust `CCSID(...)` if your job or system uses another EBCDIC CCSID. Substitute
a different library name if needed; `BMBUILD` and `BMRUN` strip surrounding
blanks, reject unexpected extra arguments, and accept only a 1-to-10-character
EBCDIC-invariant portable library name starting with `A–Z` followed by `A–Z`,
`0–9`, or `_` (deliberately excluding CCSID-variant national characters `$`,
`#`, and `@` so the REXX source stays invariant across EBCDIC CCSIDs).

```text
CRTLIB LIB(BMSUITE) TYPE(*PROD) TEXT('Portable benchmark suite')
CRTSRCPF FILE(BMSUITE/QCSRC) RCDLEN(112) CCSID(37)
CRTSRCPF FILE(BMSUITE/H) RCDLEN(112) CCSID(37)
CRTSRCPF FILE(BMSUITE/QREXSRC) RCDLEN(112) CCSID(37)
ADDPFM FILE(BMSUITE/QCSRC) MBR(BMHELLO) SRCTYPE(C)
ADDPFM FILE(BMSUITE/QCSRC) MBR(BMDISC) SRCTYPE(C)
ADDPFM FILE(BMSUITE/QCSRC) MBR(BMPRIM) SRCTYPE(C)
ADDPFM FILE(BMSUITE/H) MBR(BMPRIM) SRCTYPE(C)
ADDPFM FILE(BMSUITE/QCSRC) MBR(BMSTAT) SRCTYPE(C)
ADDPFM FILE(BMSUITE/QCSRC) MBR(BMRSLT) SRCTYPE(C)
ADDPFM FILE(BMSUITE/H) MBR(BMRSLT) SRCTYPE(C)
ADDPFM FILE(BMSUITE/QCSRC) MBR(BMSTUB) SRCTYPE(C)
ADDPFM FILE(BMSUITE/QCSRC) MBR(BMCOL) SRCTYPE(C)
ADDPFM FILE(BMSUITE/QCSRC) MBR(BMPOOL) SRCTYPE(C)
ADDPFM FILE(BMSUITE/QREXSRC) MBR(BMBUILD) SRCTYPE(REXX)
ADDPFM FILE(BMSUITE/QREXSRC) MBR(BMRUN) SRCTYPE(REXX)
ADDPFM FILE(BMSUITE/QREXSRC) MBR(BMDISC) SRCTYPE(REXX)
ADDPFM FILE(BMSUITE/QREXSRC) MBR(BMRSLT) SRCTYPE(REXX)
ADDPFM FILE(BMSUITE/QREXSRC) MBR(BMDRV) SRCTYPE(REXX)
ADDPFM FILE(BMSUITE/QREXSRC) MBR(BMREAD) SRCTYPE(REXX)
ADDPFM FILE(BMSUITE/QREXSRC) MBR(BMCOL) SRCTYPE(REXX)
ADDPFM FILE(BMSUITE/QREXSRC) MBR(BMPOOL) SRCTYPE(REXX)
```

### Transfer source members

Two transfer paths are supported:

1. **Direct SEU entry (`STRSEU`, live-used on AS400SYS `V3R2M0`):** Enter all
   eighteen source files into their target members, preserving blank records
   and using SEU's right-hand view for columns 71–100:
   - `suite/c/BMHELLO.C` -> `BMSUITE/QCSRC(BMHELLO)`
   - `suite/c/BMDISC.C` -> `BMSUITE/QCSRC(BMDISC)`
   - `suite/c/BMPRIM.C` -> `BMSUITE/QCSRC(BMPRIM)`
   - `suite/c/BMPRIM.H` -> `BMSUITE/H(BMPRIM)`
   - `suite/c/BMSTAT.C` -> `BMSUITE/QCSRC(BMSTAT)`
   - `suite/c/BMRSLT.C` -> `BMSUITE/QCSRC(BMRSLT)`
   - `suite/c/BMRSLT.H` -> `BMSUITE/H(BMRSLT)`
   - `suite/c/BMSTUB.C` -> `BMSUITE/QCSRC(BMSTUB)`
   - `suite/c/BMCOL.C` -> `BMSUITE/QCSRC(BMCOL)`
   - `suite/c/BMPOOL.C` -> `BMSUITE/QCSRC(BMPOOL)`
   - `suite/rexx/BMBUILD.REX` -> `BMSUITE/QREXSRC(BMBUILD)`
   - `suite/rexx/BMRUN.REX` -> `BMSUITE/QREXSRC(BMRUN)`
   - `suite/rexx/BMDISC.REX` -> `BMSUITE/QREXSRC(BMDISC)`
   - `suite/rexx/BMRSLT.REX` -> `BMSUITE/QREXSRC(BMRSLT)`
   - `suite/rexx/BMDRV.REX` -> `BMSUITE/QREXSRC(BMDRV)`
   - `suite/rexx/BMREAD.REX` -> `BMSUITE/QREXSRC(BMREAD)`
   - `suite/rexx/BMCOL.REX` -> `BMSUITE/QREXSRC(BMCOL)`
   - `suite/rexx/BMPOOL.REX` -> `BMSUITE/QREXSRC(BMPOOL)`
2. **FTP ASCII transfer (when OS/400 TCP/IP FTP is installed and running):**
   Transfer all eighteen files in ASCII mode from the repository root so FTP
   converts text to the source file CCSID.

Traditional library naming (`NAMEFMT 0`, `LIB/FILE.MBR`, as used on AS400SYS
in [README.md](../README.md) and documented in
`docs/ocr/Dawson, Hohly - Understanding AS400 System Operations.md`):

```text
quote site namefmt 0
ascii
put suite/c/BMHELLO.C BMSUITE/QCSRC.BMHELLO
put suite/c/BMDISC.C BMSUITE/QCSRC.BMDISC
put suite/c/BMPRIM.C BMSUITE/QCSRC.BMPRIM
put suite/c/BMPRIM.H BMSUITE/H.BMPRIM
put suite/c/BMSTAT.C BMSUITE/QCSRC.BMSTAT
put suite/c/BMRSLT.C BMSUITE/QCSRC.BMRSLT
put suite/c/BMRSLT.H BMSUITE/H.BMRSLT
put suite/c/BMSTUB.C BMSUITE/QCSRC.BMSTUB
put suite/c/BMCOL.C BMSUITE/QCSRC.BMCOL
put suite/c/BMPOOL.C BMSUITE/QCSRC.BMPOOL
put suite/rexx/BMBUILD.REX BMSUITE/QREXSRC.BMBUILD
put suite/rexx/BMRUN.REX BMSUITE/QREXSRC.BMRUN
put suite/rexx/BMDISC.REX BMSUITE/QREXSRC.BMDISC
put suite/rexx/BMRSLT.REX BMSUITE/QREXSRC.BMRSLT
put suite/rexx/BMDRV.REX BMSUITE/QREXSRC.BMDRV
put suite/rexx/BMREAD.REX BMSUITE/QREXSRC.BMREAD
put suite/rexx/BMCOL.REX BMSUITE/QREXSRC.BMCOL
put suite/rexx/BMPOOL.REX BMSUITE/QREXSRC.BMPOOL
quit
```

If an older FTP server does not support `SITE NAMEFMT`, omit `quote site
namefmt 0` and transfer directly with `LIB/FILE.MBR` names.

Path naming (`NAMEFMT 1`, `/QSYS.LIB/...`, on releases whose FTP server
supports IFS/path naming; unverified on V2R3):

```text
quote site namefmt 1
ascii
put suite/c/BMHELLO.C /QSYS.LIB/BMSUITE.LIB/QCSRC.FILE/BMHELLO.MBR
put suite/c/BMDISC.C /QSYS.LIB/BMSUITE.LIB/QCSRC.FILE/BMDISC.MBR
put suite/c/BMPRIM.C /QSYS.LIB/BMSUITE.LIB/QCSRC.FILE/BMPRIM.MBR
put suite/c/BMPRIM.H /QSYS.LIB/BMSUITE.LIB/H.FILE/BMPRIM.MBR
put suite/c/BMSTAT.C /QSYS.LIB/BMSUITE.LIB/QCSRC.FILE/BMSTAT.MBR
put suite/c/BMRSLT.C /QSYS.LIB/BMSUITE.LIB/QCSRC.FILE/BMRSLT.MBR
put suite/c/BMRSLT.H /QSYS.LIB/BMSUITE.LIB/H.FILE/BMRSLT.MBR
put suite/c/BMSTUB.C /QSYS.LIB/BMSUITE.LIB/QCSRC.FILE/BMSTUB.MBR
put suite/c/BMCOL.C /QSYS.LIB/BMSUITE.LIB/QCSRC.FILE/BMCOL.MBR
put suite/c/BMPOOL.C /QSYS.LIB/BMSUITE.LIB/QCSRC.FILE/BMPOOL.MBR
put suite/rexx/BMBUILD.REX /QSYS.LIB/BMSUITE.LIB/QREXSRC.FILE/BMBUILD.MBR
put suite/rexx/BMRUN.REX /QSYS.LIB/BMSUITE.LIB/QREXSRC.FILE/BMRUN.MBR
put suite/rexx/BMDISC.REX /QSYS.LIB/BMSUITE.LIB/QREXSRC.FILE/BMDISC.MBR
put suite/rexx/BMRSLT.REX /QSYS.LIB/BMSUITE.LIB/QREXSRC.FILE/BMRSLT.MBR
put suite/rexx/BMDRV.REX /QSYS.LIB/BMSUITE.LIB/QREXSRC.FILE/BMDRV.MBR
put suite/rexx/BMREAD.REX /QSYS.LIB/BMSUITE.LIB/QREXSRC.FILE/BMREAD.MBR
put suite/rexx/BMCOL.REX /QSYS.LIB/BMSUITE.LIB/QREXSRC.FILE/BMCOL.MBR
put suite/rexx/BMPOOL.REX /QSYS.LIB/BMSUITE.LIB/QREXSRC.FILE/BMPOOL.MBR
quit
```

## Build and launch

For the V3R2 target (AS400SYS), run:

```text
STRREXPRC SRCMBR(BMBUILD) SRCFILE(BMSUITE/QREXSRC) PARM('BMSUITE V3R2M0')
STRREXPRC SRCMBR(BMRUN) SRCFILE(BMSUITE/QREXSRC) PARM('BMSUITE')
STRREXPRC SRCMBR(BMDISC) SRCFILE(BMSUITE/QREXSRC) PARM('BMSUITE V3R2M0')
STRREXPRC SRCMBR(BMCOL) SRCFILE(BMSUITE/QREXSRC) PARM('BMSUITE DESCRIBE')
```

To opt in to optional system-wide `MATRMD` device counters on targets that supply
`<milib.h>` and `<mirsc.h>`, pass `MATRMD` as the optional third argument to
`BMBUILD`:

```text
STRREXPRC SRCMBR(BMBUILD) SRCFILE(BMSUITE/QREXSRC) PARM('BMSUITE V3R2M0 MATRMD')
```

Without `MATRMD`, `BMBUILD` builds the default portable core-only `BMCOL` with
no `QSYSINC` headers and explicit `UNAVAILABLE` device fields.

To bracket a benchmark phase (`SETUP`, `TIMED_WORK`, `VERIFICATION`, or
`COLLECTION_OVERHEAD`) with `BMCOL`, call `BEGIN` before the phase and `END`
after it with a writable state-file path. `BEGIN` prints `BEGIN_PUBLISHED_MS`
after atomic state publication; pass that value in slot 8 (`begin_done`) of
`END` (using `*NONE` for omitted pool-filter slots) so `PHASE_NET_WORK_MS`
excludes BEGIN persistence overhead:

```text
STRREXPRC SRCMBR(BMCOL) SRCFILE(BMSUITE/QREXSRC) PARM('BMSUITE BEGIN TIMED_WORK QTEMP/BMCOLST')
/* ... run phase workload ... */
STRREXPRC SRCMBR(BMCOL) SRCFILE(BMSUITE/QREXSRC) PARM('BMSUITE END TIMED_WORK QTEMP/BMCOLST *NONE *NONE *NONE <begin_published_ms>')
```

For V2R3, change only the release parameter to `V2R3M0`; the source tree
remains identical. Ensure `BMSUITE` is in `*LIBL` (or `ADDLIBLE BMSUITE`) so
`CRTBNDC`/`CRTCMOD` resolve `#include "BMPRIM.H"` and `#include "BMRSLT.H"`
from `BMSUITE/H`. `BMBUILD` preflights all required source members
(`QCSRC(BMHELLO)`, `QCSRC(BMDISC)`, `H(BMPRIM)`, `QCSRC(BMPRIM)`,
`QCSRC(BMSTAT)`, `H(BMRSLT)`, `QCSRC(BMRSLT)`, `QCSRC(BMSTUB)`,
`QCSRC(BMCOL)`, `QCSRC(BMPOOL)`) before deleting or rebuilding any installed object. A
successful build creates `BMSUITE/BMHELLO *PGM`, `BMSUITE/BMDISC *PGM`,
reusable `BMSUITE/BMPRIM *MODULE` (compiled with
`CRTCMOD ... DEFINE(BMPRIM_NO_MAIN)` for downstream ILE workers), standalone
`BMSUITE/BMPRIM *PGM`, `BMSUITE/BMSTAT *PGM`, `BMSUITE/BMRSLT *PGM`,
`BMSUITE/BMSTUB *PGM`, `BMSUITE/BMCOL *PGM`, and `BMSUITE/BMPOOL *PGM`, and emits via REXX `SAY`:

```text
BUILD OBJECT=BMSUITE/BMHELLO TYPE=*PGM
BUILD OBJECT=BMSUITE/BMDISC TYPE=*PGM
BUILD OBJECT=BMSUITE/BMPRIM TYPE=*MODULE
BUILD OBJECT=BMSUITE/BMPRIM TYPE=*PGM
BUILD OBJECT=BMSUITE/BMSTAT TYPE=*PGM
BUILD OBJECT=BMSUITE/BMRSLT TYPE=*PGM
BUILD OBJECT=BMSUITE/BMSTUB TYPE=*PGM
BUILD OBJECT=BMSUITE/BMCOL TYPE=*PGM
BUILD BMCOL_MATRMD=DISABLED
BUILD OBJECT=BMSUITE/BMPOOL TYPE=*PGM
BUILD RELEASE=V3R2M0
BUILD STATUS=SUCCESS
```

### Deterministic workload primitives (`BMPRIM`)

`BMPRIM` (`suite/c/BMPRIM.H` and `suite/c/BMPRIM.C`) provides the portable
strict-C89 numeric, PRNG, bounded-key, and record-integrity primitives shared
by suite workloads, plus a standalone self-test CLI (`CALL PGM(BMSUITE/BMPRIM)`).
Live OS/400 target execution of `BMPRIM` is pending target qualification;
host-side tests (`tests/suite-primitives.sh`) verify C89 compilation, LCG test
vectors, checked 32/64-bit arithmetic, bounded-key selection, record
encode/verify corruption checks, and representation guards.

- **Explicit 64-bit LCG (no libc `rand()`):** Knuth MMIX constants
  (`A = 0x5851F42D4C957F2D`, `C = 0x14057B7EF767814F`, modulus `2^64`)
  implemented with two 32-bit `bm_u32` words (`bm_u64`), returning the upper
  32 bits (`state.hi`) with recorded initial seed and step counter.
- **Integer widths & checked arithmetic:** Compile-time and runtime
  representation validation (`CHAR_BIT == 8`, `UCHAR_MAX == 255`,
  `sizeof(unsigned long) >= 4`) rejects unsupported representations; checked
  `bm_u32`/`bm_u64` add, sub, mul, div/mod, and scale helpers detect overflow,
  underflow, and division by zero instead of silently wrapping.
- **Bounded-key selection & scratch keys:** Exact rejection sampling over
  `[0, count - 1]` and `[1, key_count]` plus checked worker-partitioned
  scratch-key allocation (`> base_records`).
- **Portable record format (version 1):** 32-byte big-endian header
  (`magic = 0x424D5231`, version, record ID, generation, seed, worker ID,
  payload length, IEEE 802.3 CRC-32) plus deterministic LCG payload bytes,
  independent of host endianness and ASCII/EBCDIC character encoding.

### Statistical and rate engine (`BMSTAT`)

`BMSTAT` (`suite/c/BMSTAT.C`) computes raw rates and Student-t measurement
uncertainty from explicit numerators, denominators, units, and time bases,
enforcing deadline stops and marking uncertainty `UNAVAILABLE` (`CI95_PCT=NA`)
whenever samples are insufficient, unequal-duration, correlated, or
zero-variance. Live OS/400 target compilation and execution of `BMSTAT` is
pending target qualification; host-side analytical and edge-case tests live in
`tests/suite-stats.sh`.

```text
CALL PGM(BMSUITE/BMSTAT) PARM('MODE=RATE' 'UNIT=TX' 'TIME_BASE=SEC' 'NUMERATOR=2500' 'DENOMINATOR=25')
CALL PGM(BMSUITE/BMSTAT) PARM('MODE=SAMPLES' 'UNIT=TX' 'TIME_BASE=SEC' 'SAMPLES_FILE=QTEMP/BMSAMP' 'DEADLINE_SEC=60')
```

- Both `UNIT=<name>` and `TIME_BASE=<SEC|MS|US>` are required explicitly.
- On OS/400, pass multi-bucket sequences via `SAMPLES_FILE=<file>` (read with
  standard ANSI C89 `fopen`), semicolon-packed `SAMPLES=w1:d1;w2:d2`, or
  individual `SAMPLE=w:d` arguments; `BMSTAT` stops reading immediately at the
  assigned `DEADLINE_SEC` cutoff.

### Structured result store (`BMRSLT`)

`BMRSLT` (`suite/c/BMRSLT.C` + `suite/c/BMRSLT.H`, invoked via
`suite/rexx/BMRSLT.REX`) persists, validates, checks compatibility across, and
exports versioned benchmark results (see
[docs/result-schema.md](docs/result-schema.md)). Because `BMBUILD` compiles
with default `SYSIFCOPT(*NOIFSIO)`, OS/400 `fopen()` expects native
`LIB/FILE(MBR)` names. Create wide physical files with explicit members
(`RCDLEN(512)` for persisted KV stores, `RCDLEN(1024)` for exports so full
25-column `PHASE_ROW` lines and maximum-width CSV rows never truncate), then
populate the store (e.g., via `APPEND` or `MIGRATE_LEGACY`) before validating
or exporting:

```text
CRTPF FILE(BMSUITE/BMRESULT) RCDLEN(512) MBR(RESULTS) SIZE(*NOMAX)
CRTPF FILE(BMSUITE/BMEXPORT) RCDLEN(1024) MBR(OUTJSON) SIZE(*NOMAX)
STRREXPRC SRCMBR(BMRSLT) SRCFILE(BMSUITE/QREXSRC) +
  PARM('BMSUITE MIGRATE_LEGACY BMSUITE/BMRESULT(RESULTS) DSKBENCH/BRESULT RUN_ID=20261130125046789')
STRREXPRC SRCMBR(BMRSLT) SRCFILE(BMSUITE/QREXSRC) +
  PARM('BMSUITE VALIDATE BMSUITE/BMRESULT(RESULTS) RUN_ID=20261130125046789')
STRREXPRC SRCMBR(BMRSLT) SRCFILE(BMSUITE/QREXSRC) +
  PARM('BMSUITE EXPORT_JSON BMSUITE/BMRESULT(RESULTS) INDEX=0 BMSUITE/BMEXPORT(OUTJSON)')
```
### Capability discovery (`BMDISC`)

`BMDISC` (`suite/c/BMDISC.C` invoked via `suite/rexx/BMDISC.REX`) inspects
target capabilities and effective pool configuration without altering any
global tuning. Live OS/400 target execution of `BMDISC` is pending target
qualification; host-side binary fixture tests (`tests/suite-discover.sh`)
verify the C89 decoder against V2R3/V3R2/V4R4/V5R2 layouts, extended pool
strides/offsets, truncated/malformed layouts, >32-bit storage accumulation,
and failure/fallback paths.

- **APIs used (no `QSYSINC` headers required):** `QWCRSSTS` (`SSTS0200` and
  `SSTS0300`, decoded by explicit big-endian byte offsets honoring returned
  lengths/offsets, including 8-byte `Main_Storage_Size_Long` at offset 140
  when `Bytes_Returned >= 148` and 8-byte `Pool_Size_Long` at entry offset 88
  when `Length_Pool_Info >= 96`) and `QWCRSVAL` (`QMODEL`, `QPFRADJ`,
  `QMAXACTLVL`, `QBASPOOL`, plus optional `QPRCFEAT` on POWER).
- **Optional pool/activity and override parameters:**
  `PARM('BMSUITE V3R2M0 <pool_req_kb> <actlvl_req> <pool_sbs> <pool_sbslib> <pool_paging> <pool_id> <threads_ovr>')`
  (use `*NONE` for omitted optional slots). `BMDISC` compares requested values
  against effective `SSTS0300` values and reports `MATCH`, `CLAMPED`,
  `MISMATCH`, `INDETERMINATE` (when a 4-byte pool size is saturated at
  `2147483647` KiB without 8-byte `Pool_Size_Long` and cannot decide
  match/clamping), or `AMBIGUOUS` (when multiple pools match without
  `POOL_ID`). `QBASPOOL_EXACT=NO` flags 4-byte saturation (`2147483647` KiB)
  on `QBASPOOL`.
- **Fault rate units:** `SSTS0300` database and non-database fault fields are
  reported explicitly as rates in faults/sec (`POOL_DB_FAULTS_SEC`,
  `SYS_DB_FAULTS_SEC`) alongside their raw tenths/sec integers
  (`*_FAULT_RATE_TENTHS`), not cumulative counts.
- **Provenance, availability, V4R4 processor-count transparency, and approved
  fallback:** Every fact is emitted as EBCDIC/CCSID-safe `KEY=VALUE` lines
  with `INPUT_MODE` (`LIVE_OS400` vs. `FIXTURE`), `*_SRC`, and `*_AVAIL`
  flags. `FAC_PROC_COUNT` is `AVAILABLE` when `SSTS0200` (`>= 100` bytes,
  V5R2+) supplies `Number_Of_Processors` and `UNAVAILABLE` otherwise
  (V2R3–V4R4). V4R4–V5R1 multi-way processor inventory (`DSPHDWRSC
  TYPE(*PRC)` or V4R4-only `MIH/MATMATR` `0x01DC`) is intentionally not
  inferred in this single V2R3-compatible C source tree (no `QSYSINC`/`MIH`
  dependency and no unverified outfile layout); on V4R4 `BMDISC` reports
  `PRCFEAT` (feature code only) and uses `THREADS_OVERRIDE` or the approved
  visibly labeled fallback `THREADS=1`, `THREADS_SRC=FALLBACK_1`,
  `THREADS_AVAIL=FALLBACK` rather than inventing a thread count. When
  `SSTS0300` fails or returns truncated or malformed data, `BMDISC` reports
  `DISCOVERY_STATUS=FAILED` and stops rather than fabricating storage or pool
  values.

### Private-pool lifecycle (`BMPOOL`)

`BMPOOL` (`suite/c/BMPOOL.C` invoked via `suite/rexx/BMPOOL.REX`) manages an
owned private-pool subsystem without altering `QPFRADJ` or stealing existing
workloads. Live `V3R2M0` compilation (`BMBUILD.REX` `BUILD STATUS=SUCCESS` for
all 9 targets) and live `BMPOOL` lifecycle execution (`PLAN` -> `SETUP` ->
`START` -> `RUN` with `BMHELLO` verified in private pool `3560 KiB` `ACTLVL=1`
-> `STOP` -> `CLEANUP`) are verified on physical AS400SYS (`9402-200`,
`16384 KiB` RAM); host-side binary fixture tests (`tests/suite-pool.sh`) cover
policy sizing, bounds, ownership guards, and readback paths, while cross-release
(`V2R3M0`, `V3R1M0`, `V4R4M0`, `V5R2M0` / POWER) and full multi-workload
qualification remain tracked in `SUITE` (Wave 6).

- **Suite v1 A3 policy sizing & bounds:** When `POOL_REQ_KB=*AUTO` is passed,
  `BMPOOL` applies the Suite v1 A3 default policy (derived from
  `docs/private-pool.md`):
  `min(MAIN_STG_KB / 4, avail_kb, 2147483647)` aligned down to 4 KiB
  (`POLICY_SOURCE=SUITE_V1_A3_POLICY`,
  `POLICY_FORMULA=QUARTER_MAIN_STG_BASE_RESERVE_1024K`), enforcing a uniform
  `QBASPOOL + 1024 KiB` `*BASE` reserve, a `256 KiB` minimum private pool,
  the 4-byte `CRTSBSD`/`SBSI0100` KiB upper bound (`2147483647 KiB`), and
  private-pool activity level `1..32767` (distinct from `QMAXACTLVL`'s
  `32767 = *NOMAX` sentinel). Worked examples: a 4 MiB CISC box (`*BASE=2048`,
  `QBASPOOL=500`) clamps `*AUTO` to `524 KiB`; a 16 MiB V3R2 box (`*BASE=12288`)
  selects `4096 KiB`; an 8 TiB POWER box clamps `*AUTO` to `2147483644 KiB`.
  Operators may always pass an explicit `POOL_REQ_KB`; when reusing an
  already-active owned pool, only incremental storage is charged against `*BASE`.
- **Ownership & rollback:** Created objects (`JOBQ`, `CLS`, `JOBD`, `SBSD`),
  start state, pending jobs, and prior `CHGSBSD` pool definitions are persisted
  via C record I/O in per-subsystem members `lib/BMOWN(<sbs>)`
  (`OWN_MAGIC=BMSUITE_POOL_OWN_V1`, `OWN_END=1`), isolating multiple subsystems
  and refusing foreign-file collisions. `BMPOOL.REX` never overrides `STDOUT`
  and uses `OVRDBF FILE(STDIN)` at most once per invocation (against a fresh,
  non-colliding `QTEMP` file). `STOP`, `CLEANUP`, and rollback verify qualified
  subsystem identity (`CHECK_STOP_ID` / `CHECK_INACTIVE`) independently of
  allocation health, poll `*INACTIVE` (tolerating V3R2 `CPF1606`), restore
  prior `CHGSBSD` settings, never run `CLRJOBQ`/`RLSJOBQ`, and delete only
  suite-created objects after inactivity and `DLTSBSD` succeed. `ALCOBJ *EXCL`
  is held across final `*SBSD` verification and `CHGSBSD`/`DLTSBSD`; because
  OS/400 `ALCOBJ` does not accept `*JOBD`, `*CLS`, or `*JOBQ`, those objects
  are protected via `BMLOCK` (`*DTAARA *EXCL`), `AUT(*EXCLUDE)` on creation,
  and immediate pre-delete `QUSROBJD` identity verification. Matching
  `docs/private-pool.md` (lines 40–60), `BMLOCK`, `AUT(*EXCLUDE)`, and
  creation-timestamp verification protect against concurrent suite controllers
  and foreign objects; concurrent administrative (`*SECADM`) replacement or
  external restart of suite-owned objects mid-run is out of scope. Also
  matching `docs/private-pool.md` (`DSKBENCH/DBLOCK`), `<lib>/BMLOCK` is
  intentionally scoped to the benchmark library (the suite never creates global
  objects in `QGPL` or `QUSRSYS`); running two separate suite installations
  concurrently in different libraries on the same LPAR is unsupported and
  relies on post-allocation `*BASE` reserve verification in
  `VERIFY_ALLOC`/`VERIFY_WORKER`.
- **Allocation vs. worker routing verification:** `VERIFY_ALLOC` checks
  qualified private-pool allocation, `QPFRADJ` read-only capture, and exact
  `*BASE` floor preservation from the controller; `RUN` dispatches workers via
  `WORKER_RUN`, which executes `VERIFY_WORKER` (`QUSRJOBI JOBI0150` +
  `SSTS0300`) inside each batch job before running the benchmark, writes
  per-worker verification output to `lib/BMWRKW` (`W<run><idx>`), and records
  explicit completion and failure markers in `lib/BMWRKD` (`D<run><idx>` /
  `F<run><idx>`), both created with `MBR(*NONE) MAXMBRS(*NOMAX)`.

### Output streams (C `stdout` vs. REXX `SAY`)

`BMRUN` invokes the compiled ILE C worker (`CALL PGM(BMSUITE/BMHELLO)`) and
then reports status with REXX `SAY`. On OS/400 these two output paths behave
differently depending on execution mode:

- **Interactive 5250:** ILE C `stdout` (`puts` in `BMHELLO`) opens the C
  runtime terminal output session, while REXX `SAY` writes to the REXX
  interactive output session (confirmed live in
  [v3r2-live-transcript.txt](../diagnostics/suite/v3r2-live-transcript.txt),
  where `BMHELLO` and `BMRUN` each opened their own terminal output display).
- **Batch (`SBMJOB`):** Without overrides, ILE C `stdout` and REXX `SAY` each
  write to spooled `QPRINT` printer files (potentially separate spools unless
  `STDOUT` is overridden to a common destination).

Worker C `stdout` lines:

```text
BENCH_VER=1.0
WORKER=BMHELLO
WORKER_STATUS=READY
```

REXX `SAY` lines emitted after `CALL` returns with `RC = 0`:

```text
RUN OBJECT=BMSUITE/BMHELLO
RUN STATUS=SUCCESS
```

## Error handling and exit codes

Both REXX procedures exit with numeric `0` on success and numeric `8` on
failure, avoiding REXX non-numeric return-code conversion errors when a CL
command sets `RC` to a 7-character message ID. On live AS400SYS (`V3R2M0`, see
[diagnostics/suite/v3r2-live-transcript.txt](../diagnostics/suite/v3r2-live-transcript.txt)):

- **`exit 0`:** `STRREXPRC` completes normally without error messages.
- **`exit 8`:** `STRREXPRC` logs message **`CPF7CFF`** (observed on V3R2M0 as
  `Severity: 30`, `Message type: Diagnostic`:
  `REXX procedure BMBUILD ended; return code 8.`). Because `CPF7CFF` was
  observed as a diagnostic message on V3R2M0 rather than a verified escape
  message across all releases, CL wrappers calling `STRREXPRC` should verify
  their target release's escape/diagnostic message behavior before relying on
  `MONMSG`.
- When a CL command or worker call sets nonzero `RC`, the diagnostic line logs
  the captured message ID (`MSGID=...`) before printing `STATUS=FAILED` and
  exiting with `8`.

Specific failure guards:

- **`BMBUILD`** strips and validates arguments (rejecting unexpected extra
  arguments, non-portable/invalid library names, and missing or unsupported
  releases), verifies `QCSRC(BMHELLO)` with `CHKOBJ ... MBR(BMHELLO)`, deletes
  any prior `BMHELLO *PGM` with `DLTPGM` before compiling (failing closed on
  any `CHKOBJ` error other than `CPF9801` or any `DLTPGM` error) so a failed
  rebuild cannot leave or report a stale program object as installed, runs
  `CRTBNDC`, and re-verifies `BMHELLO *PGM` with `CHKOBJ` before printing
  `BUILD STATUS=SUCCESS`.
- **`BMHELLO` / `BMRUN`** guard worker output errors fail-closed. Because
  OS/400 `CALL` treats a nonzero C `main()` return code as normal completion
  (updating only the job return code rather than raising a command escape
  message), `BMHELLO` calls `fflush(stdout)`, checks `ferror(stdout)`, and
  invokes ANSI C89 `abort()` (`SIGABRT`) on output failure so the worker
  terminates abnormally instead of returning normally. `BMRUN` checks
  `RC <> 0` after `CALL`, logs `MSGID=...`, prints `RUN STATUS=FAILED`, and
  exits `8`. The exact OS/400 escape message ID and cross-release `CALL`
  propagation behavior of `abort()` remain pending live OS/400 qualification.

Missing sources or members, unsupported releases, unexpected extra arguments,
invalid library names, `DLTPGM` or `CRTBNDC` failures, missing output objects,
and worker output/runtime failures all print `STATUS=FAILED` and exit `8`; they
never print `STATUS=SUCCESS`.

## Portable REXX run driver (`BMDRV`) and worker exchange (`BMSTUB`)

`suite/rexx/BMDRV.REX` is the uncompiled base OS/400 REXX run driver for
repeatable, unattended suite execution across supported releases (`V2R3M0`
through `V5R2M0`). Live OS/400 target execution of `BMDRV`, `BMREAD`, and
`BMSTUB` is pending target qualification; host-side C89 and REXX protocol
tests live in `tests/suite-driver.sh`.

### Repeatable unattended batch invocation (`SBMJOB`) with live launch timestamp

Running `STRREXPRC` directly on an interactive 5250 session opens the REXX
interactive output display (which waits for Enter). For repeatable unattended
runs that capture the live launch timestamp immediately before `STRREXPRC`
starts `BMDRV`, wrap `STRREXPRC` with base OS/400 `RTVSYSVAL` + `RTVJOBA`
(`QDATE` converted to `YYYYMMDD` via `CVTDAT`, 9-character `QTIME` sliced to
its first 6 digits `%SST(&QTM 1 6)`, and 6-digit `JOBNUM`) and submit that
launcher with `SBMJOB`:

```text
/* Repeatable batch launcher (midnight-safe QDATE/QTIME capture + job#): */
DCL VAR(&QDT1) TYPE(*CHAR) LEN(6)
DCL VAR(&QDT2) TYPE(*CHAR) LEN(6)
DCL VAR(&YMD) TYPE(*CHAR) LEN(8)
DCL VAR(&QTM) TYPE(*CHAR) LEN(9)
DCL VAR(&HMS) TYPE(*CHAR) LEN(6)
DCL VAR(&JOB) TYPE(*CHAR) LEN(6)
DCL VAR(&PARM) TYPE(*CHAR) LEN(200)
RETRY:
RTVSYSVAL SYSVAL(QDATE) RTNVAR(&QDT1)
RTVSYSVAL SYSVAL(QTIME) RTNVAR(&QTM)
RTVSYSVAL SYSVAL(QDATE) RTNVAR(&QDT2)
IF COND(&QDT1 *NE &QDT2) THEN(GOTO CMDLBL(RETRY))
CVTDAT DATE(&QDT1) TOVAR(&YMD) FROMFMT(*SYSVAL) TOFMT(*YYMD) TOSEP(*NONE)
CHGVAR VAR(&HMS) VALUE(%SST(&QTM 1 6))
RTVJOBA NBR(&JOB)
CHGVAR VAR(&PARM) VALUE('LIB=BMSUITE RELEASE=V3R2M0 WORKLOAD=STUB ' +
  *CAT 'BUILD=YES START_DATE=' *CAT &YMD *CAT ' START_TIME=' *CAT &HMS +
  *CAT ' JOBNUM=' *CAT &JOB *CAT ' MODE=NONINTERACTIVE')
STRREXPRC SRCMBR(BMDRV) SRCFILE(BMSUITE/QREXSRC) PARM(&PARM)
```

Submit that launcher via `SBMJOB` (e.g., `SBMJOB CMD(CALL PGM(BMSUITE/BMLAUNCH)) JOB(BMDRVRUN)`).
Alternatively, submitting `STRREXPRC` directly (measuring elapsed time from
driver entry rather than batch submission):

```text
/* Direct batch entry (measures elapsed time from BMDRV entry): */
SBMJOB CMD(STRREXPRC SRCMBR(BMDRV) SRCFILE(BMSUITE/QREXSRC)
         PARM('LIB=BMSUITE RELEASE=V3R2M0 WORKLOAD=STUB BUILD=YES MODE=NONINTERACTIVE'))
       JOB(BMDRVRUN)
```

Retrieve the unattended outcome from the batch job's spooled `QPRINT` file
(`WRKSPLF` / `DSPSPLF`) and, when a persistent `EXCHLIB` was specified, from
the newly allocated `BMEXCH` member printed in `CFG_EXCH_MBR=...`.

- **Approved `KEY=VALUE` options:** `LIB` (default `BMSUITE`), `RELEASE`
  (required: `V2R3M0`/`V3R1M0`/`V3R2M0`/`V4R4M0`/`V5R2M0`), `WORKLOAD`
  (`STUB`/`ALL`/`CPU`/`PAGING`/`TX`; default `BMSTUB` supports `STUB` only),
  `WORKER` (default `BMSTUB`), `SEED` (`1..2147483647`), `POOLKB` (`*AUTO` or
  `256..2147483647`), `ACTLVL` (`*AUTO` or `1..32767`), `DSMULT` (`1..16`),
  `BUDGET` (`120..1800` s), `MODE` (`NONINTERACTIVE`/`INTERACTIVE`), `DRYRUN`
  (`NO`/`YES`), `BUILD` (`NO`/`YES`), `DISCOVER` (`YES`/`NO`), `THREADS`
  (`*NONE` or `1..2147483647`, canonicalized before discovery), `EXCHLIB`
  (default `QTEMP`), `RUNSEQ` (`*AUTO` or `0..9999`), `JOBNUM` (`*NONE` or
  6 digits), `START_DATE`/`START_TIME` (`YYYYMMDD`/`HHMMSS`, validated with
  exact Gregorian day-difference math), and `PRE_ELAPSED` (`0..86400` s,
  mutually exclusive with `START_TIME`).
- **Unique run identity & positive ownership binding:** `BMDRV` captures
  `date('S')`, `time('L')`, and `time('R')` in a single REXX clause, checks
  the budget before the first object command, non-destructively inspects
  `BMEXCH` via `BMSTUB OP=CHECK_EXCH` (`QDBRTVFD` `FILD0100` on OS/400,
  checking PF type, `RCDLEN >= 100`, and member capacity without mutating the
  file), allocates a 1-to-1 monotonic sequence from `<LIB>/BMRUNSEQ(SEQ)`
  under `ALCOBJ *EXCL` via `BMSTUB OP=NEXT_SEQ` (on all paths including
  `JOBNUM`), allocates the local `BMEXCH` member independently, and stamps
  `EXCH_OWNER=<RUN_ID>` via `BMSTUB RESERVE_OWNER=1` before worker dispatch.
  `BMSTUB` refuses to truncate any member lacking an exact
  `EXCH_OWNER=<RUN_ID>` header.
- **REXX/400-compliant build & exchange channels:** `BMDRV` passes
  `PUBLISH=<TOKEN>` explicitly to `BMBUILD` (preserving any pre-existing job
  objects and avoiding `OVRDBF STDOUT` to a PF) and reads `BMDISC`/`BMSTUB`
  members via fresh per-member `STRREXPRC SRCMBR(BMREAD)` invocations.
  `BMREAD` uses `BMSTUB OP=DUMP_EXCH` (`C:`/`E:` chunk framing `<= 82` chars
  + `BMREAD_EOF <N>` sentinel) and base REXX/400 `PARSE LINEIN` (zero
  `LINES()` calls), preserving full 100-character records, distinguishing
  blank records from EOF, failing on >256 overflow, and preserving
  caller-owned external queue items.
- **Budget enforcement:** `BMDRV` includes fractional `time('L')` in
  `START_TIME` accounting, takes the final dispatch allowance sample with
  zero blocking `SAY`s before `CALL` (skipping `CALL` if `< 1` whole work
  second remains before the 60 s cleanup cutoff), computes phase splits from
  `(BUDGET - SETUP)`, and samples the final whole-run deadline after all
  cleanup completes.
