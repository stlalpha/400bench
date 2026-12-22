# Portable AS/400 Benchmark Suite — Structured Result Schema (v1.0)

This document specifies the versioned structured result schema, persistence
format, tagged-value semantics, legacy `BRESULT` preservation/migration policy,
and machine-readable export contracts implemented by `suite/c/BMRSLT.H`,
`suite/c/BMRSLT.C`, and `suite/rexx/BMRSLT.REX`.

## 1. Versioning & Comparison Compatibility Policy

Every persisted run records explicit version metadata:

| Field | Example | Meaning |
|---|---|---|
| `SCHEMA_VERSION` | `1.0` | `<major>.<minor>` schema version. Major version mismatch is rejected fail-closed. |
| `RUN_VERSION` | `1.0` | Suite runner/driver version (`BENCH_VER`). |
| `WORKLOAD_VERSION` | `1.0` | Overall workload definition version (or `LEGACY_V3R2_RPG` for migrated legacy runs). |
| `PHASE_ROW` `workload_ver` | `CPU_V1`, `PAGING_V1`, `TX_V1` | Per-phase workload kernel version. |
| `RUN_ID` | `20261221-100000-AS400SYS-001` | Unique identifier for the run. |

**Anti-silent-comparison rules (enforced by `bm_result_check_compat` / `MODE=CHECK_COMPAT`):**
- Two runs are **incompatible** if `SCHEMA_VERSION` major differs.
- Two runs are **incompatible** if `WORKLOAD_VERSION` differs (including comparing a
  migrated `LEGACY_V3R2_RPG` run against a `1.0` portable suite run).
- Two runs are **incompatible** if any shared `phase_name` has a different
  `workload_ver` or different `raw_rate_unit`.
- **Out of scope by design:** No normalized composite score is computed or stored,
  and no hosted tracker is required. Raw measurements and explicit units are
  preserved so a future community comparison table can group compatible runs.

## 2. Tagged Value Semantics (Distinct from Zero)

Every optional or measured field carries an explicit four-state tag
(`enum bm_val_state`):

| State | Canonical KV / CSV token | JSON representation | Meaning |
|---|---|---|---|
| `PRESENT` | Decimal digits / string (including `0`, `0.00`) | `{"state":"PRESENT","value":"0"}` | Valid measured or configured value. Numeric `0` is a real zero (e.g., `0` failures, `0` retries, `RNG_SEED=0`, `QPFRADJ=0`). |
| `MISSING` | `MISSING` | `{"state":"MISSING","value":null}` | Value was not supplied or not collected for this run. |
| `UNSUPPORTED` | `UNSUPPORTED` | `{"state":"UNSUPPORTED","value":null}` | Platform, OS release, API, or legacy format does not support this metric (e.g., `PROC_CAP` on V3R2 CISC). |
| `INVALID` | `INVALID` | `{"state":"INVALID","value":null}` | Collected data failed validation, overflowed, or was malformed (e.g., negative signed API counter). |

Non-present states are **never** encoded as `0` or empty string.

## 3. Large-Count & Fixed-Point Arithmetic

To support modern multi-core POWER IBM i systems without 32-bit wraparound or
floating-point drift across CISC/RISC/host targets:

- All integer counters and sizes (`MAIN_STG_KB`, `POOL_REQ_KB`, `POOL_GRANT_KB`,
  `DATASET_KB`, `INDEX_KB`, `RECORD_COUNT`, `work_count`, `failure_count`,
  `retry_count`, durations in ms, `RNG_SEED`) use a strict ANSI C89 two-word
  unsigned 64-bit representation (`bm_u64_t`: `hi`, `lo` masked to `0xFFFFFFFFUL`),
  supporting the full range `0` through `18446744073709551615` (`2^64 - 1`).
- Decimal rates and percentages (`PROC_CAP`, `DATASET_MULT`, `raw_rate`,
  `secondary_rate`, `cpu_pct`, `ci95_pct`, `rse_pct`) use integer fixed-point
  scaling (`bm_dec_field_t`) with exact decimal string formatting.
- In JSON exports, 64-bit integer and fixed-point decimal values are serialized as
  decimal strings so IEEE-754 JSON parsers (53-bit mantissa) never truncate counts
  exceeding `9007199254740991`.

## 4. Complete Field Reference

### 4.1 Identity & Provenance
- `SCHEMA_VERSION`, `RUN_VERSION`, `WORKLOAD_VERSION`, `RUN_ID` (all required; overlength rejected without truncation)
- `RUN_TIMESTAMP_UTC`, `INPUT_MODE` (`LIVE_OS400` / `HOST_CLI` / `FIXTURE`),
  `MIGRATED_FROM` (`MISSING` for native suite runs; `LEGACY_BRESULT` for migrated runs),
  `LEGACY_OMITTED_ROWS` (count of unmapped legacy auxiliary rows such as `diskcount`; `0` when complete)

### 4.2 Release, Architecture & Discovered Processing Facts
- `DISCOVERY_STATUS`, `OS_RELEASE`, `ARCH`, `MODEL`, `SYS_NAME`, `PRCFEAT`
- `THREADS`, `THREADS_SRC`, `PROC_CAP` (scale 2)
- `MAIN_STG_KB` (u64 KiB), `MAIN_STG_SRC`, `MAIN_STG_EXACT` (`YES`/`NO`)

### 4.3 Compiler/Build Settings & Seed
- `COMPILER_NAME`, `COMPILER_OPTS`, `BUILD_PROFILE`
- `RNG_SEED` (u64), `RNG_ALGO`

### 4.4 Pool, Activity Level & System Tuning
- `QPFRADJ`, `QMAXACTLVL`, `QBASPOOL_KB`, `QBASPOOL_EXACT` (`YES`/`NO`)
- `POOL_ID`, `POOL_NAME`, `POOL_SBS`, `POOL_SBSLIB`, `POOL_PAGING`
- `POOL_REQ_KB`, `POOL_GRANT_KB`, `POOL_GRANT_EXACT` (`YES`/`NO`), `ACTLVL_REQ`, `ACTLVL_GRANT`, `POOL_MATCH_STATUS`, `POOL_EFFECTIVE_MATCH`

### 4.5 Dataset & Index Accounting
- `DATASET_MULT` (scale 2), `DATASET_KB`, `INDEX_KB`, `TOTAL_STORAGE_KB`
- `RECORD_COUNT`, `RECORD_BYTES`, `KEY_BYTES`, `INDEX_COUNT`

### 4.6 Priming, Durability & Concurrency Settings
- `PRIMING_MODE`, `PRIMING_WARMUP_SEC`
- `DURABILITY_MODE`, `WAITRCD_SEC`
- `CONCURRENCY_MODE`, `SWEEP_SPEC`, `WALL_BUDGET_SEC`, `CLEANUP_RESERVE_SEC`

### 4.7 Aggregate Durations, Counts & Terminal Status
- `SETUP_DURATION_MS`, `TIMED_WORK_DURATION_MS`, `VERIFICATION_DURATION_MS`,
  `COLLECTION_OVERHEAD_MS`, `TOTAL_WALL_DURATION_MS`
- `TOTAL_WORK_COUNT`, `TOTAL_FAILURE_COUNT`, `TOTAL_RETRY_COUNT`
- `TERMINAL_STATUS` (`COMPLETED`, `DEGRADED`, `OVERRUN`, `ABORTED`, `FAILED`),
  `TERMINAL_REASON`

### 4.8 Per-Phase / Concurrency Sweep Rows (`PHASE_ROW`)
`PHASE_COUNT` precedes `PHASE_COUNT` lines of `PHASE_ROW=` with 25 comma-separated
fields in fixed order (index `idx` must match `0..PHASE_COUNT-1` sequentially;
duplicates, gaps, or out-of-order indices are rejected):

```text
idx,phase_name,phase_kind,workload_ver,workers_n,actlvl_req,actlvl_grant,
setup_ms,timed_work_ms,verify_ms,overhead_ms,work_count,failure_count,
retry_count,lock_timeouts,raw_rate,raw_rate_unit,secondary_rate,
secondary_rate_unit,cpu_pct,sample_count,sample_interval_ms,ci95_pct,
rse_pct,phase_status
```

## 5. Append-Safe Persistence Format (EBCDIC/CCSID-Safe)

Persisted result stores (e.g., `BMSUITE/BMRESULT` or host stream files) validate
all text against an explicit CCSID-invariant character repertoire (using
execution-character-set literals, rejecting `[ ] \ | $ # @ { } ! ^ ~ \`` and
control characters on both ASCII and EBCDIC targets). Each run is framed as:

```text
BEGIN_RUN
SCHEMA_VERSION=1.0
...
PHASE_COUNT=3
PHASE_ROW=0,CPU_4A,CPU,CPU_V1,...
RECORD_CHECKSUM=A1B2C3D4
END_RUN
```

- **Atomic serialized appends:** `bm_result_append_file` serializes the entire
  record into a single contiguous buffer (validating each line `<= 512` bytes
  for native `CRTPF RCDLEN(512)` compatibility), acquires an exclusive lock tied
  to the open store identity (`fcntl(F_SETLKW)` on POSIX hosts, automatically
  released on crash and shared across hard links; `ALCOBJ *EXCL` / `DLCOBJ` on
  OS/400), verifies the existing store tail integrity (including trailing newline
  on `END_RUN` and rejecting unreadable non-`ENOENT` stores), enforces `RUN_ID`
  uniqueness (`DUPLICATE_RUN_ID`), writes the complete record, and releases the
  lock.
- **CCSID-independent checksum:** `RECORD_CHECKSUM` is a deterministic 32-bit
  FNV-1a hash computed over the **canonical ISO-646/ASCII byte values** of every
  line between `BEGIN_RUN` and `RECORD_CHECKSUM` **including a canonical LF
  (`0x0A`) line separator**, so records transferred in text mode between EBCDIC
  (CCSID 37) and ASCII validate identically and lost newlines are detected.
- **Framed vs. unframed `APPEND`:** Framed input starting with `BEGIN_RUN` must
  pass full checksum and `END_RUN` validation; unframed producer input must
  explicitly provide `SCHEMA_VERSION`, `RUN_VERSION`, `WORKLOAD_VERSION`,
  `RUN_ID`, and `TERMINAL_STATUS`. Optional `DISC_FILE=<path>` ingests `BMDISC`
  output losslessly (mapping `UNAVAILABLE` -> `UNSUPPORTED`, `UNSPECIFIED` ->
  `MISSING`, `AMBIGUOUS`/`OVERFLOW` -> `INVALID`, and preserving exactness flags).
- **Same-file protection:** `MIGRATE_LEGACY`, `APPEND`, `READ`, and all `EXPORT_*`
  modes reject destinations that resolve to the source file (`SAME_SOURCE_AND_DEST`
  / `OUT_EQUALS_STORE`).

## 6. Machine-Readable Export Contracts (Community Table)

`BMRSLT` provides three deterministic export modes:

1. **`MODE=EXPORT_JSON` (`export_format_version: "1.0"`):**
   - Explicitly encodes every JSON syntax character and invariant field byte as
     UTF-8/ASCII bytes (opening `OUT=` in binary `"wb"` mode, and padding the
     final fixed-length native record with legal JSON whitespace `0x20` on
     `__OS400__` so no trailing `NUL` bytes appear) so even EBCDIC targets
     produce valid UTF-8/ASCII JSON bytes.
   - Contains top-level version/identity fields, grouped objects (`system`,
     `build`, `environment`, `dataset`, `settings`, `durations_ms`, `totals`),
     and `phases` array.
   - Every tagged field is `{"state":"PRESENT|MISSING|UNSUPPORTED|INVALID","value":...}`.
2. **`MODE=EXPORT_CSV` (`export_csv_version: "1.0"`):**
   - RFC-4180 CSV with a fixed 33-column header row (including `lock_timeouts`)
     and one row per phase (or a single `RUN_SUMMARY` row when `PHASE_COUNT=0`).
   - Preserves `0` vs `MISSING` / `UNSUPPORTED` / `INVALID` tokens verbatim.
3. **`MODE=EXPORT_KV`:**
   - Emits the canonical framed `BEGIN_RUN`..`END_RUN` EBCDIC-safe representation
     for lossless round-trip transfer off OS/400.

## 7. Legacy `BRESULT` Preservation & Migration Policy

The legacy V3R2 RPGLE benchmark writes 160-byte text rows (`native/BRESULT.PF`,
record format `RESULTREC`, field `LINE 160A`) into `DSKBENCH/BRESULT`.

- **Preservation & coexistence:** The portable suite (`BENCH_VER=1.0`,
  `SCHEMA_VERSION=1.0`) **never** modifies, truncates, or appends to
  `DSKBENCH/BRESULT` (and rejects `LEGACY_FILE` resolving to `STORE`).
- **Non-destructive migration (`MODE=MIGRATE_LEGACY`):** Opens the legacy
  `BRESULT` file strictly read-only, canonicalizes blank-padded fixed-width cells,
  requires unambiguous `RUN_ID` selection when multiple runs exist
  (`AMBIGUOUS_LEGACY_RUN_ID`), supports both 8-column (`force`-only, tagging
  `PRIMING_MODE=UNSUPPORTED`) and 9-column (`force,read_cache`) layouts,
  preserves `pool`, `poolstats`, `dhrystone`, and `VERIFIED` (`RECORD_COUNT`,
  `RECORD_BYTES`), counts unmapped `diskcount` rows in `LEGACY_OMITTED_ROWS`,
  tags malformed legacy numeric cells `INVALID` (never `MISSING`), and derives
  `TERMINAL_STATUS` strictly from `FAILED` (`FAILED`), `VERIFIED` (`COMPLETED`),
  or absence of both (`ABORTED` / `MISSING_VERIFIED_MARKER`).
  - Migrated records carry `WORKLOAD_VERSION=LEGACY_V3R2_RPG` and
    `MIGRATED_FROM=LEGACY_BRESULT`, so `CHECK_COMPAT` rejects silent comparison
    between legacy and portable suite runs.

## 8. Target Verification Status

Host C89 compilation, round-trip persistence, tagged-state isolation, >32-bit
counters, compatibility rejection, legacy `BRESULT` preservation/migration, and
JSON/CSV export contracts are verified by `tests/suite-results.sh`. Live OS/400
target compilation and execution on AS400SYS (`V3R2M0`) remain pending target
qualification (Wave 6).
