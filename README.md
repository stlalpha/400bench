# AS/400 Portable Benchmark Suite (PoC Branch — `benchmark-suite`)

> This branch develops the next-generation **portable, source-only AS/400 benchmark suite** under [`suite/`](suite/README.md) alongside the stable V3R2 RPG/CL disk benchmark on [`main`](https://github.com/stlalpha/400bench/tree/main).

## The Idea Behind the PoC

IBM never published simple clock-rate or MIPS comparisons for AS/400, and single-level storage means real performance depends on **CPU, memory pool sizing, paging, and disk activity together** (the same reason IBM created CPW). The goal of this PoC is a **single, source-only benchmark tree** that hobbyists can compile and run on anything from a 4–16 MiB **V2R3 CISC (IMPI)** machine up to a modern multi-core **POWER / IBM i** box—reporting honest, raw measurements with documented conditions instead of invented normalized scores.

### Core Design Principles
- **Source-only, minimal dependencies:** Portable ANSI C89 (`CRTBNDC`/`CRTCMOD`) + uncompiled base OS/400 REXX (`STRREXPRC`) + DDS/CL. No RPG, no SAVF binaries, no `QSYSINC` headers, no PASE/QShell.
- **Fixed-time, measure work done:** Every run fits inside a hard **30-minute wall-clock cap** (setup included, with a reserved cleanup tail) so an 8 MiB CISC machine finishes cleanly without hanging.
- **Discover, never hardcode:** Memory, processor/thread count, pool ceilings, activity levels, and dataset size (`2x` the private pool by default) are discovered at runtime from the target machine.
- **Dedicated private memory pool:** Runs workers inside a suite-owned subsystem and private pool (recording `QPFRADJ` without altering system-wide tuning) and reads back actual granted pool size, activity level, and worker routing.
- **Three complementary workloads:**
  1. **Raw integer CPU kernel** — small cache-resident synthetic mix reporting raw iterations/sec (no MIPS claims).
  2. **Sequential read / paging pass** — primes the dataset and measures setup + paging/fault behavior.
  3. **Multi-worker commercial transaction sweep** — keyed random read, small CPU step, update-in-place, balanced 1-in-20 insert/delete, and a statically bound second-module call across a hardware-derived concurrency curve (`1, 0.5x, 1x, 2x, 4x` discovered threads, deduplicated), reporting raw throughput, 95% confidence intervals, lock timeouts, paging, and CPU %.
- **EBCDIC/CCSID-safe raw output:** Canonical `KEY=VALUE` + CSV output (plus valid JSON export and fixed-width 80-column reports), preserving exact `0` vs. `MISSING`/`UNSUPPORTED`/`INVALID` states.

## Where We Are Now

**Phase 1 (Core Foundation & Plumbing) — Complete (7/7 components built & live-verified on physical V3R2M0):**

| Status | Component | What It Does |
| --- | --- | --- |
| Done | **Build & Launch (`BMBUILD.REX`, `BMRUN.REX`, `BMHELLO`)** | Release-profiled source-only compiler driver (`V2R3M0`–`V5R2M0`) and smoke worker |
| Done | **Capability Discovery (`BMDISC`)** | Discovers OS release, arch/model, main storage (`SSTS0300`), CPU/threads (`SSTS0200` + fallbacks), `QPFRADJ`, `QMAXACTLVL`, `QBASPOOL` |
| Done | **Deterministic Workload Primitives (`BMPRIM`)** | Portable C89 PRNG, integer/string kernels, and deterministic record/checksum primitives (host + big-endian OS/400 verified) |
| Done | **REXX Run Driver & Worker Exchange (`BMDRV.REX`, `BMREAD.REX`, `BMSTUB`)** | Uncompiled REXX orchestrator, safe `QTEMP` IPC readback, and dry-run/stub worker flow |
| Done | **Private Pool & Owned Subsystem (`BMPOOL`, `BMPOOL.REX`)** | Safe pool-size planning (`*BASE` floor reserve), `BMOWN`/`BMOWNB` ownership manifest, `QCAPCMD` worker submission, live `JOBI0150`/`SSTS0300` routing verification, and partial-failure rollback |
| Done | **Measurement Collector (`BMCOL`, `BMCOL.REX`)** | Phase-scoped `SSTS0200`/`SSTS0300`/`JOBI0150` (and optional `MATRMD`) snapshots with delta validation |
| Done | **Stats & Structured Results (`BMSTAT`, `BMRSLT`, `BMRSLT.REX`)** | Rate & empirical 95% CI engine, FNV-1a checksummed persistence, RFC 8259 JSON export, and legacy `BRESULT` CSV migration |

All 9 Phase 1 native targets have compiled cleanly with `BMBUILD.REX` (`BUILD STATUS=SUCCESS`) and passed live execution—including the full `BMPOOL` `PLAN → SETUP → START → RUN → STOP → CLEANUP` lifecycle—on a physical 16 MiB OS/400 V3R2M0 9402-200 system.

## What's Next

- **Phase 2 — First Workloads, Time Budget & Reports:**
  - Deterministic integer CPU workload (`BMCPU`)
  - Pool-relative keyed physical/logical dataset generator (`BMDATA`, default `2x` private pool)
  - 1,800-second whole-run time-budget allocator, 60 s cleanup tail, and safe cancellation
  - Fixed-width 80-column saved/spooled reports and comparable cross-machine exports
- **Phase 3 — Paging, Transactions & Recovery:**
  - Sequential-read / paging workload
  - Single-worker keyed transaction mix (`BMTXWORK` + statically bound `BMTXSUB`, `COMMIT(*NONE)`, `WAITRCD(2)` lock-timeout accounting, 1-in-20 insert/delete)
  - Interruption cleanup & stale-run reconciliation across crashes
- **Phase 4 — Multi-Worker Coordination & Determinism:**
  - Multi-job batch worker fan-out with shared start/stop deadline and aggregated metrics
  - End-to-end workload correctness and determinism verification
- **Phase 5 — Hardware-Derived Concurrency Sweep:**
  - Automated `1, 0.5x, 1x, 2x, 4x` thread sweep curve reporting throughput, CI95, paging, and CPU scaling
- **Phase 6 — Live Hardware Qualification & Release:**
  - Live failure/cancellation recovery tests on physical hardware
  - Multi-release qualification across CISC (`V2R3`–`V3R2`) and POWER (`V4R4`, `V5R2`, modern IBM i)
  - Release guide and community result-comparison methodology

See **[`suite/README.md`](suite/README.md)** for full source layout, release profiles, and OS/400 build/run instructions.

---

## Stable Native Benchmark (from `main`)

A native OS/400 disk and CPU benchmark written in fixed-format ILE RPG, CL, DDS, and ILE C for classic AS/400 systems (validated on OS/400 V3R2M0). No PASE or QShell is required.

![Native results card — purge-mode smoke run](diagnostics/native/cache-purge-card.png)

## What It Does

Each run executes a sequence of 4,096-byte database I/O workloads in a temporary `QTEMP` file, verifies every record written, captures system disk activity, and finishes with an integrated [Dhrystone 2.1](cpu/dhrystone/README.md) CPU pass:

| Phase | What It Measures |
| --- | --- |
| `RNGBASE` | Seeded random-number loop with no file I/O (CPU/loop overhead reference) |
| `SEQWRITE` | Sequential creation of 4,096-byte records, including allocation and close |
| `SEQREAD` | Input-only sequential read pass |
| `RANDREAD` | Random RRN reads with replacement (Park–Miller seed `1`) |
| `RANDUPDT` | Random `CHAIN` followed by `UPDATE` (read-modify-write) |
| `VERIFIED` | Full scan confirming record count, IDs, and payloads (required to pass) |
| Dhrystone 2.1 | 25,000 iterations in the same worker after disk windows close (separate CPU score) |

By default, the worker runs inside a dedicated **1,024 KiB private memory pool** (`DBPOOL` subsystem; see [docs/private-pool.md](docs/private-pool.md)) with forced writes (`FRCRATIO(1)`) and read-phase cache purging (`SETOBJACC POOL(*PURGE)`), while an interactive 5250 screen displays setup, between-phase progress, and a 24×80 results card. Every successful run also writes a held spooled report (including per-disk `MATRMD` counter deltas and `WRKDSKSTS` idle vs. workload snapshots) and appends CSV rows to `DSKBENCH/BRESULT`.

## Requirements

- OS/400 V3R2M0 or later (tested on V3R2M0)
- ILE RPG/400 (`CRTBNDRPG`), CL (`CRTCLPGM`, `CRTCMD`), DDS (`CRTPF`, `CRTDSPF`, `CRTPRTF`)
- ILE C/400 (`CRTBNDC`) and `QSYSINC` (5763-SS1 Option 13) for `DISKCNT` and `DHRYSTONE`

## Install & Compile

### 1. Create the library and source physical file

```text
CRTLIB LIB(DSKBENCH)
CRTSRCPF FILE(DSKBENCH/QSOURCE) RCDLEN(112)
```

### 2. Upload `native/` sources via ASCII FTP

Transfer all files as ASCII text (preserving leading spaces for fixed-format RPG and DDS):

```text
quote site namefmt 0
ascii
put native/BDATA.PF DSKBENCH/QSOURCE.BDATA
put native/BRESULT.PF DSKBENCH/QSOURCE.BRESULT
put native/BREPORT.PF DSKBENCH/QSOURCE.BREPORT
put native/BDISK.PF DSKBENCH/QSOURCE.BDISK
put native/BIDLE.PF DSKBENCH/QSOURCE.BIDLE
put native/BENCH.RPGLE DSKBENCH/QSOURCE.BENCH
put native/RUNBENCH.CLP DSKBENCH/QSOURCE.RUNBENCH
put native/PURGEREAD.CLP DSKBENCH/QSOURCE.PURGEREAD
put native/DSKBENCH.CMD DSKBENCH/QSOURCE.DSKBENCH
put native/BGUIDE.DSPF DSKBENCH/QSOURCE.BGUIDE
put native/GUIDE.RPGLE DSKBENCH/QSOURCE.GUIDE
put native/BSCREEN.DSPF DSKBENCH/QSOURCE.BSCREEN
put native/RPTVIEW.RPGLE DSKBENCH/QSOURCE.RPTVIEW
put native/REPORTS.CLP DSKBENCH/QSOURCE.REPORTS
put native/DSKREPORT.CMD DSKBENCH/QSOURCE.DSKREPORT
put native/BRPRINT.PRTF DSKBENCH/QSOURCE.BRPRINT
put native/PRTREPORT.RPGLE DSKBENCH/QSOURCE.PRTREPORT
put native/DISKCNT.C DSKBENCH/QSOURCE.DISKCNT
put native/DISKRPT.RPGLE DSKBENCH/QSOURCE.DISKRPT
put native/CPURPT.RPGLE DSKBENCH/QSOURCE.CPURPT
put native/RUNCORE.CLP DSKBENCH/QSOURCE.RUNCORE
put native/POOLSETUP.CLP DSKBENCH/QSOURCE.POOLSETUP
put native/DSKPOOL.CMD DSKBENCH/QSOURCE.DSKPOOL
put native/POOLINFO.CLP DSKBENCH/QSOURCE.POOLINFO
put native/POOLSTART.CLP DSKBENCH/QSOURCE.POOLSTART
put native/POOLSTOP.CLP DSKBENCH/QSOURCE.POOLSTOP
put native/POOLSTATE.CLP DSKBENCH/QSOURCE.POOLSTATE
put native/POOLCLEAN.CLP DSKBENCH/QSOURCE.POOLCLEAN
put native/PULSE.CLP DSKBENCH/QSOURCE.PULSE
put native/POOLWAIT.RPGLE DSKBENCH/QSOURCE.POOLWAIT
put native/POOLRPT.RPGLE DSKBENCH/QSOURCE.POOLRPT
put native/POOLWORK.CLP DSKBENCH/QSOURCE.POOLWORK
put native/DSKWORK.CMD DSKBENCH/QSOURCE.DSKWORK
put native/POOLRUN.CLP DSKBENCH/QSOURCE.POOLRUN
```

### 3. Create template files and persistent result history (once)

```text
CRTPF FILE(DSKBENCH/BDATA) SRCFILE(DSKBENCH/QSOURCE) SRCMBR(BDATA) SIZE(*NOMAX)
CRTDUPOBJ OBJ(BDATA) FROMLIB(DSKBENCH) OBJTYPE(*FILE) TOLIB(DSKBENCH) NEWOBJ(BREAD) DATA(*NO)
CRTPF FILE(DSKBENCH/BRESULT) SRCFILE(DSKBENCH/QSOURCE) SRCMBR(BRESULT) SIZE(*NOMAX)
CRTPF FILE(DSKBENCH/BREPORT) SRCFILE(DSKBENCH/QSOURCE) SRCMBR(BREPORT)
CRTPF FILE(DSKBENCH/BDISK) SRCFILE(DSKBENCH/QSOURCE) SRCMBR(BDISK)
CRTPF FILE(DSKBENCH/BIDLE) SRCFILE(DSKBENCH/QSOURCE) SRCMBR(BIDLE)
```

> Do not recreate or clear `BRESULT` when upgrading—it stores accumulated CSV history.

### 4. Build Dhrystone and compile native objects

First build [DHRYSTONE](cpu/dhrystone/README.md#os400-v3r2-build) into `DSKBENCH`. Then compile all benchmark programs, display/printer files, and commands:

```text
ADDLIBLE LIB(DSKBENCH)
ADDLIBLE LIB(QSYSINC)

CRTDSPF   FILE(DSKBENCH/BGUIDE)    SRCFILE(DSKBENCH/QSOURCE) SRCMBR(BGUIDE)
CRTBNDRPG PGM(DSKBENCH/GUIDE)      SRCFILE(DSKBENCH/QSOURCE) SRCMBR(GUIDE)     DFTACTGRP(*NO) ACTGRP(*CALLER)
CRTBNDRPG PGM(DSKBENCH/BENCH)      SRCFILE(DSKBENCH/QSOURCE) SRCMBR(BENCH)     DFTACTGRP(*NO) ACTGRP(*CALLER)
CRTDSPF   FILE(DSKBENCH/BSCREEN)   SRCFILE(DSKBENCH/QSOURCE) SRCMBR(BSCREEN)
CRTBNDRPG PGM(DSKBENCH/RPTVIEW)    SRCFILE(DSKBENCH/QSOURCE) SRCMBR(RPTVIEW)   DFTACTGRP(*NO) ACTGRP(*CALLER)
CRTPRTF   FILE(DSKBENCH/BRPRINT)   SRCFILE(DSKBENCH/QSOURCE) SRCMBR(BRPRINT)   PAGESIZE(66 80)
CRTBNDRPG PGM(DSKBENCH/PRTREPORT)  SRCFILE(DSKBENCH/QSOURCE) SRCMBR(PRTREPORT) DFTACTGRP(*NO) ACTGRP(*CALLER)

CRTCLPGM  PGM(DSKBENCH/PURGEREAD)  SRCFILE(DSKBENCH/QSOURCE) SRCMBR(PURGEREAD)
CRTCLPGM  PGM(DSKBENCH/POOLSETUP)  SRCFILE(DSKBENCH/QSOURCE) SRCMBR(POOLSETUP)
CRTCLPGM  PGM(DSKBENCH/POOLINFO)   SRCFILE(DSKBENCH/QSOURCE) SRCMBR(POOLINFO)
CRTCLPGM  PGM(DSKBENCH/POOLSTART)  SRCFILE(DSKBENCH/QSOURCE) SRCMBR(POOLSTART)
CRTCLPGM  PGM(DSKBENCH/POOLSTOP)   SRCFILE(DSKBENCH/QSOURCE) SRCMBR(POOLSTOP)
CRTCLPGM  PGM(DSKBENCH/POOLSTATE)  SRCFILE(DSKBENCH/QSOURCE) SRCMBR(POOLSTATE)
CRTCLPGM  PGM(DSKBENCH/POOLCLEAN)  SRCFILE(DSKBENCH/QSOURCE) SRCMBR(POOLCLEAN)
CRTCLPGM  PGM(DSKBENCH/PULSE)      SRCFILE(DSKBENCH/QSOURCE) SRCMBR(PULSE)

CRTBNDC   PGM(DSKBENCH/DISKCNT)    SRCFILE(DSKBENCH/QSOURCE) SRCMBR(DISKCNT)   OUTPUT(*PRINT) OPTIMIZE(*NONE)
CRTBNDRPG PGM(DSKBENCH/DISKRPT)    SRCFILE(DSKBENCH/QSOURCE) SRCMBR(DISKRPT)   DFTACTGRP(*NO) ACTGRP(*CALLER)
CRTBNDRPG PGM(DSKBENCH/CPURPT)     SRCFILE(DSKBENCH/QSOURCE) SRCMBR(CPURPT)    DFTACTGRP(*NO) ACTGRP(*CALLER)
CRTCLPGM  PGM(DSKBENCH/RUNCORE)    SRCFILE(DSKBENCH/QSOURCE) SRCMBR(RUNCORE)
CRTCLPGM  PGM(DSKBENCH/POOLWORK)   SRCFILE(DSKBENCH/QSOURCE) SRCMBR(POOLWORK)
CRTBNDRPG PGM(DSKBENCH/POOLWAIT)   SRCFILE(DSKBENCH/QSOURCE) SRCMBR(POOLWAIT)  DFTACTGRP(*NO) ACTGRP(*CALLER)
CRTBNDRPG PGM(DSKBENCH/POOLRPT)    SRCFILE(DSKBENCH/QSOURCE) SRCMBR(POOLRPT)   DFTACTGRP(*NO) ACTGRP(*CALLER)

CRTCMD    CMD(DSKBENCH/DSKPOOL)    PGM(DSKBENCH/POOLSETUP)   SRCFILE(DSKBENCH/QSOURCE) SRCMBR(DSKPOOL)
CRTCMD    CMD(DSKBENCH/DSKWORK)    PGM(DSKBENCH/POOLWORK)    SRCFILE(DSKBENCH/QSOURCE) SRCMBR(DSKWORK)
CRTCLPGM  PGM(DSKBENCH/POOLRUN)    SRCFILE(DSKBENCH/QSOURCE) SRCMBR(POOLRUN)
CRTCLPGM  PGM(DSKBENCH/RUNBENCH)   SRCFILE(DSKBENCH/QSOURCE) SRCMBR(RUNBENCH)
CRTCLPGM  PGM(DSKBENCH/REPORTS)    SRCFILE(DSKBENCH/QSOURCE) SRCMBR(REPORTS)
CRTCMD    CMD(DSKBENCH/DSKREPORT)  PGM(DSKBENCH/REPORTS)     SRCFILE(DSKBENCH/QSOURCE) SRCMBR(DSKREPORT)
CRTCMD    CMD(DSKBENCH/DSKBENCH)   PGM(DSKBENCH/RUNBENCH)    SRCFILE(DSKBENCH/QSOURCE) SRCMBR(DSKBENCH)
```

When upgrading an existing install, rebuild all programs, commands, and display files together with `REPLACE(*YES)` while no benchmark is running.

## Running the Benchmark

### Interactive (guided 5250 setup)

```text
DSKBENCH/DSKBENCH
```

Opens the setup screen (F6 explains the workload; F3/F12 cancels). After completion, the results card displays timings, logical ops/sec, MiB/sec, relative bars, Dhrystone CPU score, and verification status (F6 shows measurement notes, F12 returns, F3 exits).

![Guided benchmark setup](diagnostics/native/guide/setup.png)

### Command-line / batch examples

Passing `RECORDS(...)` skips the setup screen (required in batch jobs):

```text
/* Quick 256 KiB smoke check (default: forced writes, read purge, 1 MiB private pool) */
DSKBENCH/DSKBENCH RECORDS(64) RANDOMOPS(64)

/* 2 MiB dataset — exceeds the default 1 MiB private pool */
DSKBENCH/DSKBENCH RECORDS(512) RANDOMOPS(64)

/* Buffered writes, normal OS/400 caching, current job's memory pool */
DSKBENCH/DSKBENCH RECORDS(64) RANDOMOPS(64) FORCE(*NONE) READCACHE(*NORMAL) POOLKB(*CURRENT)
```

### Key options

| Parameter | Default | Range / Values | Notes |
| --- | --- | --- | --- |
| `RECORDS` | Guided (`64`) | `1`–`32767` | Number of 4,096-byte records (max ~128 MiB) |
| `RANDOMOPS` | `64` | `1`–`1000000` | Operations per random read/update phase |
| `FORCE` | `*EACH` | `*EACH`, `*NONE` | `*EACH` forces every write (`FRCRATIO(1)`); `*NONE` is buffered |
| `READCACHE` | `*PURGE` | `*PURGE`, `*NORMAL` | `*PURGE` runs `SETOBJACC POOL(*PURGE)` before `SEQREAD` and `RANDREAD` |
| `POOLKB` | `1024` | KiB or `*CURRENT` | Private worker pool size (`0` on guided screen = current job pool) |

### Cancelling a run

Use **SysReq → 2** (End previous request). Cancelled runs are incomplete and may leave scratch files in `QTEMP`; sign off and back on before running again (the benchmark intentionally refuses to overwrite pre-existing `QTEMP` scratch files).

## Viewing & Exporting Reports

List your held spooled reports on the AS/400 (enter `5` beside a report to view):

```text
DSKBENCH/DSKREPORT
```

Each saved `BRPRINT` report includes workload timings, verification status, Dhrystone results, `MATRMD` per-disk counter deltas (idle vs. benchmark window), and `WRKDSKSTS` snapshots, ending with `END OF REPORT`. Run benchmarks from 5250 or a submitted batch job (not FTP `RCMD`).

Download accumulated CSV results via FTP:

```text
ascii
get DSKBENCH/BRESULT.BRESULT results.csv
```

## Interpreting Results

- **Database I/O, not raw DASD:** Workloads measure synchronous, single-job OS/400 database I/O. `READCACHE(*PURGE)` and the private pool reduce host RAM caching, but read-ahead, controller/drive caches, and mirroring still affect physical disk traffic.
- **Check disk activity:** Compare the report's automatic idle vs. workload `MATRMD` counter deltas and `WRKDSKSTS` rates to verify work actually reached disk rather than staying cache-resident.
- **Compare like with like:** Keep `RECORDS`, `RANDOMOPS`, `FORCE`, `READCACHE`, `POOLKB`, and execution mode (interactive vs. batch) fixed across runs. Aim for ≥10 seconds per phase for stable measurements; `VERIFIED` is required for a valid run.
- **Separate CPU score:** Dhrystone 2.1 requires at least 10 measured CPU seconds to report a score (shorter runs withhold it; use the standalone `DHRYSTONE` command with higher iterations on faster machines).

## Additional Components

- **[docs/private-pool.md](docs/private-pool.md):** Private-pool (`DBPOOL`) sizing, allocation checks, cancellation, and cleanup details.
- **[cpu/dhrystone/README.md](cpu/dhrystone/README.md):** Standalone Dhrystone 2.1 build and execution instructions.
- **`native/USPROBE.C`:** Optional standalone ILE C user-space eviction probe (`_SETACST` + `MATRMD`), compiled with `CRTBNDC PGM(DSKBENCH/USPROBE) SRCFILE(DSKBENCH/QSOURCE) SRCMBR(USPROBE) OUTPUT(*PRINT) OPTIMIZE(*NONE)`.
- **`src/diskbench.c` & `make test`:** Local POSIX/IFS prototype and host regression checks (`make test` on Linux/macOS).
