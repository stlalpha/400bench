#!/bin/sh
# Host-side C89 build, EBCDIC charset, static REXX, round-trip, concurrency,
# export, BMDISC ingestion, safety, compat, and legacy BRESULT tests.
# Live OS/400 target execution is qualified separately on target hardware.
set -eu

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

for path in suite/c/BMRSLT.H suite/c/BMRSLT.C suite/rexx/BMRSLT.REX \
            suite/rexx/BMBUILD.REX suite/docs/result-schema.md \
            suite/README.md diagnostics/native/pool/results.csv \
            diagnostics/native/counters/history.txt \
            diagnostics/native/cpu/integrated/history.txt; do
    test -f "$path" || {
        echo "missing result schema suite file: $path" >&2
        exit 1
    }
done

# 1. Strict ANSI C89 compilation (host + __OS400__ + __OS400__/__EXTENDED__ + BMDISC).
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic-errors -Wshadow -Wconversion \
    -o "$tmp/bmrslt" suite/c/BMRSLT.C
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic-errors -Wshadow -Wconversion \
    -Wno-unknown-pragmas -D__OS400__ -fsyntax-only suite/c/BMRSLT.C

mkdir -p "$tmp/mock_os400"
cat > "$tmp/mock_os400/xxfdbk.h" <<'EOF'
#ifndef MOCK_XXFDBK_H
#define MOCK_XXFDBK_H
typedef struct {
    unsigned short pgm_record_len;
} _XXOPFB_T;
#endif
EOF
cat > "$tmp/mock_os400/recio.h" <<'EOF'
#ifndef MOCK_RECIO_H
#define MOCK_RECIO_H
#include <xxfdbk.h>
typedef struct { int dummy; } _RFILE;
_RFILE *_Ropen(const char *filename, const char *mode, ...);
_XXOPFB_T *_Ropnfbk(_RFILE *fp);
int _Rclose(_RFILE *fp);
#endif
EOF
${CC:-cc} -x c -std=c89 -I"$tmp/mock_os400" -Wall -Wextra -Werror -pedantic-errors \
    -Wshadow -Wconversion -Wno-unknown-pragmas -D__OS400__ -D__EXTENDED__ \
    -fsyntax-only suite/c/BMRSLT.C

${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic \
    -o "$tmp/bmdisc" suite/c/BMDISC.C

if grep -Eq 'QSYSINC|long[[:space:]]+long|//|stdint\.h|stdbool\.h|inttypes\.h' \
        suite/c/BMRSLT.H suite/c/BMRSLT.C; then
    echo "BMRSLT contains disallowed QSYSINC, C99 header, long long, or //" >&2
    exit 1
fi

# 1b. Internal C API, OS/400 alias, newline-checksum, and IBM037 EBCDIC tests.
cat > "$tmp/ebcdic_probe.c" <<'EOF'
#define BM_TEST_INTERNAL 1
#define main bmrslt_main_unused
#include "suite/c/BMRSLT.C"
#undef main

int main(int argc, char **argv)
{
    bm_result_t r;
    unsigned long h1;
    unsigned long h2;
    unsigned long h_split;
    unsigned long h_merged;
    char err[64];

    (void)argv;
    if (has_bad_chars("1.0", 1) != 0) {
        return 11;
    }
    if (has_bad_chars("RUN0001", 1) != 0) {
        return 12;
    }
    if (has_bad_chars("{bad}", 0) == 0 || has_bad_chars("[x]", 0) == 0) {
        return 13;
    }
    /* Canonical ASCII FNV-1a including LF (0x0A) must match across charsets. */
    h1 = fnv_update_line_ascii(BM_FNV_OFFSET, "RUN_VERSION=1.0");
    h2 = fnv_update_byte(0x61C49419UL, 0x0AUL);
    if (h1 != h2) {
        return 14;
    }
    /* Lost newline between adjacent lines MUST alter the checksum. */
    h_split = fnv_update_line_ascii(BM_FNV_OFFSET, "MODEL=200");
    h_split = fnv_update_line_ascii(h_split, "SYS_NAME=S1");
    h_merged = fnv_update_line_ascii(BM_FNV_OFFSET, "MODEL=200SYS_NAME=S1");
    if (h_split == h_merged) {
        return 15;
    }
    /* Conservative OS/400 *FIRST / *LIBL / special-char / fail-closed alias checks. */
    if (!os400_native_paths_may_alias("BMSUITE/BMRESULT",
                                      "bmsuite/bmresult(*first)") ||
        !os400_native_paths_may_alias("BMSUITE/BMRESULT",
                                      "BMSUITE/BMRESULT(BMRESULT)") ||
        !os400_native_paths_may_alias("BMSUITE/BMRESULT(*ALL)",
                                      "BMSUITE/BMRESULT(RESULTS)") ||
        !os400_native_paths_may_alias("BMRESULT",
                                      "BMSUITE/BMRESULT(RESULTS)") ||
        !os400_native_paths_may_alias("BMSUITE/BM$HIST",
                                      "BMSUITE/BM$HIST(RESULTS)") ||
        !os400_native_paths_may_alias("BMSUITE/R.S(M1)",
                                      "bmsuite/r.s(m1)") ||
        !os400_native_paths_may_alias("/ifs/unparsed", "BMSUITE/BMRESULT") ||
        os400_native_paths_may_alias("BMSUITE/BMRESULT(M1)",
                                     "BMSUITE/BMRESULT(M2)")) {
        return 16;
    }
    /* Public C API rejects trailing spaces and wrong decimal scales. */
    bm_result_init(&r);
    if (bm_str_field_set(&r.model, "200 ") != 0) {
        return 17;
    }
    if (!copy_str_exact(r.run_id, sizeof(r.run_id), "O'BRIEN-001") ||
        !bm_str_field_set(&r.model, "200") ||
        !bm_str_field_set(&r.os_release, "V3R2M0")) {
        return 18;
    }
    bm_u64_field_set(&r.main_stg_kb, bm_u64_from_u32(16384UL));
    r.proc_cap.scale = 3U;
    if (bm_result_validate(&r, err, sizeof(err)) != 0) {
        return 19;
    }
    r.proc_cap.scale = 2U;
    if (!bm_result_validate(&r, err, sizeof(err))) {
        return 20;
    }
    /* argc == 1 -> emit UTF-8 JSON; argc > 1 -> emit complete KV frame. */
    if (argc > 1) {
        if (!bm_result_write_kv(stdout, &r) || fflush(stdout) == EOF) {
            return 21;
        }
    } else {
        if (!bm_result_export_json(stdout, &r) || fflush(stdout) == EOF) {
            return 22;
        }
    }
    return 0;
}
EOF
${CC:-cc} -I. -std=c89 -Wall -Wextra -Werror -pedantic -Wshadow \
    -o "$tmp/probe_ascii" "$tmp/ebcdic_probe.c"
"$tmp/probe_ascii" > "$tmp/probe_ascii.json"
"$tmp/probe_ascii" kv > "$tmp/probe_ascii.kv"

# Probe -fexec-charset=IBM037 support separately; when supported, REQUIRE build+run.
if printf 'int main(void){return (unsigned char)"1"[0]==0xF1?0:1;}\n' | \
    ${CC:-cc} -x c -std=c89 -fexec-charset=IBM037 -o "$tmp/cc_037_chk" - 2>/dev/null && \
    "$tmp/cc_037_chk"; then
    # -Wno-format is needed only for GCC's ASCII-based printf format checker
    # when cross-compiling string literals to IBM037 execution charset.
    ${CC:-cc} -I. -std=c89 -fexec-charset=IBM037 -Wall -Wextra -Werror \
        -Wno-format -pedantic -Wshadow \
        -o "$tmp/probe_037" "$tmp/ebcdic_probe.c"
    "$tmp/probe_037" > "$tmp/probe_037.json"
    cmp "$tmp/probe_ascii.json" "$tmp/probe_037.json"
    # Emit complete IBM037 KV frame, transcode cp037->ASCII, and validate with ASCII bmrslt!
    "$tmp/probe_037" kv > "$tmp/probe_037.ebcdic.kv"
    python3 - "$tmp/probe_037.ebcdic.kv" "$tmp/probe_037.ascii.kv" "$tmp/probe_037.json" "$tmp/bmrslt" "$tmp" <<'PY'
import json, os, subprocess, sys
raw_ebcdic = open(sys.argv[1], 'rb').read()
# IBM037 newline is 0x25; decode via cp037 -> ASCII/UTF-8 text transfer
text = raw_ebcdic.decode('cp037')
assert 'BEGIN_RUN\n' in text and 'END_RUN\n' in text
assert "RUN_ID=O'BRIEN-001\n" in text
assert 'MODEL=200\n' in text
assert 'MAIN_STG_KB=16384\n' in text
open(sys.argv[2], 'w', encoding='ascii', newline='\n').write(text)

# Validate transcoded IBM037 frame directly with ASCII bmrslt (proving checksum match!)
bmrslt, tmp = sys.argv[4], sys.argv[5]
res = subprocess.run([bmrslt, 'MODE=VALIDATE', f'STORE={sys.argv[2]}', 'INDEX=0'],
                     capture_output=True, text=True)
assert res.returncode == 0, f"Transcoded IBM037 frame failed VALIDATE:\n{res.stderr}"
assert 'RESULT_STATUS=VALID' in res.stdout
assert "RUN_ID=O'BRIEN-001" in res.stdout

# Also validate complete UTF-8 JSON emitted by IBM037 binary
d = json.loads(open(sys.argv[3], 'rb').read().decode('utf-8'))
assert d['run_id'] == "O'BRIEN-001"
assert d['system']['model'] == {'state': 'PRESENT', 'value': '200'}
assert d['system']['main_stg_kb'] == {'state': 'PRESENT', 'value': '16384'}
PY
fi

# 2. Source width (<=100 cols, no tabs) and EBCDIC/CCSID-invariant REXX checks.
awk '
  /\t/ { print FILENAME ":" FNR ": tab in portable source"; bad=1 }
  length($0) > 100 {
    print FILENAME ":" FNR ": exceeds portable source width"; bad=1
  }
  END { exit bad }
' suite/c/BMRSLT.H suite/c/BMRSLT.C suite/rexx/BMRSLT.REX suite/rexx/BMBUILD.REX

awk '
  /[][\\|$#@{}!^~`]/ {
    print FILENAME ":" FNR ": CCSID-variant character in REXX"; bad=1
  }
  /exit[[:space:]]+rc([^0-9A-Za-z_]|$)/ {
    print FILENAME ":" FNR ": non-numeric exit rc in REXX"; bad=1
  }
  END { exit bad }
' suite/rexx/BMRSLT.REX suite/rexx/BMBUILD.REX

# 3. Static checks for BMRSLT.REX, BMBUILD.REX preflight order, and suite/README.md.
grep -q '^parse arg lib mode store arg4 arg5 extra$' suite/rexx/BMRSLT.REX
grep -q 'lib = translate(strip(lib))' suite/rexx/BMRSLT.REX
grep -q 'extra = strip(extra)' suite/rexx/BMRSLT.REX
grep -q "if extra <> '' then do" suite/rexx/BMRSLT.REX
grep -q "digits = '0123456789'" suite/rexx/BMRSLT.REX
grep -q 'verify(idx_val, digits)' suite/rexx/BMRSLT.REX
grep -q "left(arg4_up, 7) = 'RUN_ID='" suite/rexx/BMRSLT.REX
grep -q "left(arg4_up, 6) = 'INDEX='" suite/rexx/BMRSLT.REX
grep -q "quote_cl('RUN_ID='rid_val)" suite/rexx/BMRSLT.REX
grep -q '^quote_cl: procedure$' suite/rexx/BMRSLT.REX
grep -q 'DISC_FILE=' suite/rexx/BMRSLT.REX
grep -q 'CHKOBJ OBJ(.lib./BMRSLT) OBJTYPE(\*PGM)' suite/rexx/BMRSLT.REX
grep -q 'CALL PGM(.lib./BMRSLT) PARM(' suite/rexx/BMRSLT.REX
grep -q 'RESULT STATUS=FAILED' suite/rexx/BMRSLT.REX
grep -q 'RESULT STATUS=SUCCESS' suite/rexx/BMRSLT.REX
if grep -q 'datatype(' suite/rexx/BMRSLT.REX; then
    echo "BMRSLT.REX must use verify(..., digits) rather than datatype()" >&2
    exit 1
fi

grep -q 'CRTSRCPF FILE(BMSUITE/H) RCDLEN(112) CCSID(37)' suite/README.md
grep -q 'ADDPFM FILE(BMSUITE/QCSRC) MBR(BMRSLT) SRCTYPE(C)' suite/README.md
grep -q 'ADDPFM FILE(BMSUITE/H) MBR(BMRSLT) SRCTYPE(C)' suite/README.md
grep -q 'ADDPFM FILE(BMSUITE/QREXSRC) MBR(BMRSLT) SRCTYPE(REXX)' suite/README.md
grep -q 'suite/c/BMRSLT.C.*BMSUITE/QCSRC(BMRSLT)' suite/README.md
grep -q 'suite/c/BMRSLT.H.*BMSUITE/H(BMRSLT)' suite/README.md
grep -q 'suite/rexx/BMRSLT.REX.*BMSUITE/QREXSRC(BMRSLT)' suite/README.md
grep -q 'CRTPF FILE(BMSUITE/BMRESULT) RCDLEN(512) MBR(RESULTS)' suite/README.md
grep -q 'CRTPF FILE(BMSUITE/BMEXPORT) RCDLEN(1024) MBR(OUTJSON)' suite/README.md
grep -q 'BUILD OBJECT=BMSUITE/BMRSLT TYPE=\*PGM' suite/README.md

# Verify BMBUILD.REX preflights H(BMRSLT) and QCSRC(BMRSLT) BEFORE first DLTPGM!
awk '
  /CHKOBJ OBJ\(.*H\) OBJTYPE\(\*FILE\) MBR\(BMRSLT\)/ {
    hdr_chk = NR; state = "hdr_chk"
  }
  /CHKOBJ OBJ\(.*QCSRC\) OBJTYPE\(\*FILE\) MBR\(BMRSLT\)/ {
    src_chk = NR; state = "src_chk"
  }
  /DLTPGM / && !first_dlt { first_dlt = NR }
  /CHKOBJ OBJ\(.*BMRSLT\) OBJTYPE\(\*PGM\)/ {
    if (!compile) {
      pre_chk = NR; state = "pre_chk"
    } else {
      post_chk = NR; state = "post_chk"
    }
  }
  /DLTPGM PGM\(.*BMRSLT\)/ && state == "pre_chk" {
    dlt = NR; state = "dlt"
  }
  /rc <> .CPF9801./ && state == "dlt_done" {
    notfound_guard = NR; state = "notfound_guard"
  }
  /CRTBNDC PGM\(.*BMRSLT\)/ {
    compile = NR; state = "compile"
  }
  /address command cmd/ && state == "compile" {
    compile_exec = NR; state = "compile_exec"
  }
  /if rc <> 0 then do/ {
    if (state == "hdr_chk") { hdr_guard = NR; state = "hdr_guard" }
    else if (state == "src_chk") { src_guard = NR; state = "src_guard" }
    else if (state == "dlt") { dlt_guard = NR; state = "dlt_guard" }
    else if (state == "compile_exec") { compile_guard = NR; state = "compile_guard" }
    else if (state == "post_chk") { post_guard = NR; state = "post_guard" }
  }
  /BUILD STATUS=FAILED/ {
    if (state == "hdr_guard") hdr_fail = NR
    else if (state == "src_guard") src_fail = NR
    else if (state == "dlt_guard") dlt_fail = NR
    else if (state == "notfound_guard") notfound_fail = NR
    else if (state == "compile_guard") compile_fail = NR
    else if (state == "post_guard") post_fail = NR
  }
  /exit 8/ {
    if (state == "hdr_guard" && hdr_fail) { hdr_exit = NR; state = "hdr_done" }
    else if (state == "src_guard" && src_fail) { src_exit = NR; state = "src_done" }
    else if (state == "dlt_guard" && dlt_fail) { dlt_exit = NR; state = "dlt_done" }
    else if (state == "notfound_guard" && notfound_fail) { notfound_exit = NR; state = "pre_done" }
    else if (state == "compile_guard" && compile_fail) { compile_exit = NR; state = "compile_done" }
    else if (state == "post_guard" && post_fail) { post_exit = NR; state = "post_done" }
  }
  /BUILD OBJECT=.*\/BMRSLT TYPE=\*PGM/ { obj_out = NR }
  /BUILD STATUS=SUCCESS/ { success = NR }
  END {
    ok = (hdr_chk && hdr_guard && hdr_fail && hdr_exit) &&
         (src_chk && src_guard && src_fail && src_exit) &&
         (first_dlt && hdr_exit < first_dlt && src_exit < first_dlt) &&
         (pre_chk && dlt && dlt_guard && dlt_fail && dlt_exit) &&
         (notfound_guard && notfound_fail && notfound_exit) &&
         (compile && compile_exec && compile_guard && compile_fail && compile_exit) &&
         (post_chk && post_guard && post_fail && post_exit) &&
         (obj_out && success &&
          dlt_exit < notfound_guard &&
          notfound_exit < compile &&
          compile_exit < post_chk &&
          post_exit < obj_out &&
          obj_out < success)
    if (!ok) {
      print "BMBUILD.REX failed static BMRSLT preflight/guard verification" > "/dev/stderr"
      exit 1
    }
  }
' suite/rexx/BMBUILD.REX

# 4. Complete end-to-end functional, concurrency, compat, BMDISC, safety,
#    and real checked-in legacy BRESULT regression suite.
python3 - "$tmp/bmrslt" "$tmp/bmdisc" "$tmp" <<'PY'
import csv
import hashlib
import io
import json
import os
import struct
import subprocess
import sys

bmrslt = sys.argv[1]
bmdisc = sys.argv[2]
tmp = sys.argv[3]

def run_cmd(args, expect_rc=0):
    res = subprocess.run([bmrslt] + args, capture_output=True, text=True)
    if res.returncode != expect_rc:
        raise AssertionError(
            f"rc={res.returncode} != {expect_rc} for {args}\n"
            f"stdout:\n{res.stdout}\nstderr:\n{res.stderr}"
        )
    return res

def write_file(name, text):
    p = os.path.join(tmp, name)
    with open(p, 'w', encoding='ascii') as f:
        f.write(text)
    return p

# --- Test 1, 2, 3: Full round-trip + 4 states + >32-bit + max-width phase ---
maxu64 = '18446744073709551615'
run1_kv = f"""\
SCHEMA_VERSION=1.0
RUN_VERSION=1.0
WORKLOAD_VERSION=1.0
RUN_ID=20261221-100000-AS400SYS-001
RUN_TIMESTAMP_UTC=2026-12-21T10:00:00Z
INPUT_MODE=FIXTURE
MIGRATED_FROM=MISSING
OS_RELEASE=V3R2M0
ARCH=CISC_IMPI
MODEL=200
SYS_NAME=AS400SYS
PRCFEAT=UNSUPPORTED
THREADS=1
THREADS_SRC=FALLBACK_1
PROC_CAP=UNSUPPORTED
MAIN_STG_KB=1099511627776
MAIN_STG_SRC=SSTS0200_LONG
MAIN_STG_EXACT=YES
COMPILER_NAME=CRTBNDC
COMPILER_OPTS=OUTPUT(*PRINT) OPTIMIZE(*BASIC)
BUILD_PROFILE=V3R2M0
RNG_SEED=0
RNG_ALGO=LCG32_V1
QPFRADJ=0
QMAXACTLVL=*NOMAX
QBASPOOL_KB=500
QBASPOOL_EXACT=YES
POOL_ID=3
POOL_NAME=BMPOOL
POOL_SBS=BMSBS
POOL_SBSLIB=BMSUITE
POOL_PAGING=*FIXED
POOL_REQ_KB=8192
POOL_GRANT_KB=8192
POOL_GRANT_EXACT=YES
ACTLVL_REQ=4
ACTLVL_GRANT=4
POOL_MATCH_STATUS=MATCHED
POOL_EFFECTIVE_MATCH=MATCH
DATASET_MULT=2.00
DATASET_KB=16384
INDEX_KB=MISSING
TOTAL_STORAGE_KB=16384
RECORD_COUNT=4096
RECORD_BYTES=4096
KEY_BYTES=INVALID
INDEX_COUNT=1
PRIMING_MODE=WARM_FROM_PAGING
PRIMING_WARMUP_SEC=10
DURABILITY_MODE=COMMIT_NONE
WAITRCD_SEC=2
CONCURRENCY_MODE=SBMJOB_SWEEP
SWEEP_SPEC=1,2,4
WALL_BUDGET_SEC=1800
CLEANUP_RESERVE_SEC=60
SETUP_DURATION_MS=12500
TIMED_WORK_DURATION_MS=180000
VERIFICATION_DURATION_MS=2100
COLLECTION_OVERHEAD_MS=450
TOTAL_WALL_DURATION_MS=195050
TOTAL_WORK_COUNT={maxu64}
TOTAL_FAILURE_COUNT=0
TOTAL_RETRY_COUNT=0
TERMINAL_STATUS=COMPLETED
TERMINAL_REASON=MISSING
PHASE_COUNT=3
PHASE_ROW=0,CPU_4A,CPU,CPU_V1,1,1,1,100,60000,50,10,5000000000000,0,0,0,83333333.333,iter/s,0.000,NONE,99.4,12,5000,1.25,0.58,OK
PHASE_ROW=1,PAGING_4B,PAGING,PAGING_V1,1,1,1,200,60000,100,20,409600,0,0,UNSUPPORTED,6826.667,rec/s,142.500,faults/s,INVALID,12,5000,UNSUPPORTED,MISSING,OK
PHASE_ROW=2,TX_4C_N4,TX_SWEEP,TX_V1,{maxu64},{maxu64},{maxu64},{maxu64},{maxu64},{maxu64},{maxu64},9223372036854775808,0,17,21,0.000,tx/s,55.250,faults/s,88.2,{maxu64},{maxu64},4.10,1.95,TIME_CAPPED
"""

in1 = write_file('run1.kv', run1_kv)
store = os.path.join(tmp, 'results.store')

res = run_cmd(['MODE=APPEND', f'STORE={store}', f'INPUT={in1}'])
assert 'RESULT_STATUS=APPENDED' in res.stdout

# Duplicate RUN_ID must be rejected
r_dup = run_cmd(['MODE=APPEND', f'STORE={store}', f'INPUT={in1}'], expect_rc=1)
assert 'DUPLICATE_RUN_ID' in r_dup.stderr

# Append a second compatible run (with apostrophe in RUN_ID)
run2_kv = run1_kv.replace(
    'RUN_ID=20261221-100000-AS400SYS-001',
    "RUN_ID=O'BRIEN-20261221-002"
).replace('RNG_SEED=0', 'RNG_SEED=9223372036854775808')
in2 = write_file('run2.kv', run2_kv)
run_cmd(['MODE=APPEND', f'STORE={store}', f'INPUT={in2}'])

# Round-trip KV check (CCSID-invariant, all lines <= 512 bytes)
kv_out = run_cmd(['MODE=EXPORT_KV', f'STORE={store}', 'INDEX=0']).stdout
for line in kv_out.splitlines():
    assert len(line) <= 512, f"line exceeds 512 native RCDLEN: {len(line)}"
for ch in '[]\\|$#@{}!^~`':
    assert ch not in kv_out
reimport_in = write_file('reimport.kv', kv_out)
store2 = os.path.join(tmp, 'results2.store')
run_cmd(['MODE=APPEND', f'STORE={store2}', f'INPUT={reimport_in}'])
assert kv_out == run_cmd(['MODE=EXPORT_KV', f'STORE={store2}', 'INDEX=0']).stdout

# Tampered framed reimport (MODEL=200 -> MODEL=201) & lost newline MUST fail
bad_frame1 = write_file('bad_frame1.kv', kv_out.replace('MODEL=200', 'MODEL=201', 1))
assert 'CHECKSUM_MISMATCH' in run_cmd(
    ['MODE=APPEND', f'STORE={tmp}/bf.store', f'INPUT={bad_frame1}'], expect_rc=1
).stderr
bad_nl = write_file('bad_nl.kv', kv_out.replace('MODEL=200\nSYS_NAME=AS400SYS', 'MODEL=200SYS_NAME=AS400SYS', 1))
assert 'CHECKSUM_MISMATCH' in run_cmd(
    ['MODE=APPEND', f'STORE={tmp}/bf.store', f'INPUT={bad_nl}'], expect_rc=1
).stderr

# --- Test 4: Two-process concurrent POSIX append duplicate-ID race test ---
race_store = os.path.join(tmp, 'race.store')
for round_i in range(6):
    race_in = write_file(
        f'race_{round_i}.kv',
        run1_kv.replace('20261221-100000-AS400SYS-001', f'RACE-RUN-{round_i}')
    )
    p1 = subprocess.Popen([bmrslt, 'MODE=APPEND', f'STORE={race_store}', f'INPUT={race_in}'],
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    p2 = subprocess.Popen([bmrslt, 'MODE=APPEND', f'STORE={race_store}', f'INPUT={race_in}'],
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    o1, e1 = p1.communicate()
    o2, e2 = p2.communicate()
    rcs = sorted([p1.returncode, p2.returncode])
    assert rcs == [0, 1], f"round {round_i}: expected [0, 1], got {rcs} ({e1!r}, {e2!r})"
    err_loser = e1 if p1.returncode != 0 else e2
    assert 'DUPLICATE_RUN_ID' in err_loser, f"expected DUPLICATE_RUN_ID, got {err_loser!r}"
run_cmd(['MODE=VALIDATE', f'STORE={race_store}', 'RUN_ID=RACE-RUN-5'])

# --- Test 5: JSON & multi-phase CSV export + validation rejections ---
json_file = os.path.join(tmp, 'run1.json')
run_cmd(['MODE=EXPORT_JSON', f'STORE={store}', 'INDEX=0', f'OUT={json_file}'])
doc = json.loads(open(json_file, 'rb').read().decode('utf-8'))
assert doc['export_format_version'] == '1.0'
assert 'normalized_score' not in doc
assert doc['totals']['work_count'] == {'state': 'PRESENT', 'value': maxu64}
assert doc['system']['main_stg_kb'] == {'state': 'PRESENT', 'value': '1099511627776'}
assert doc['build']['rng_seed'] == {'state': 'PRESENT', 'value': '0'}
assert doc['system']['prcfeat'] == {'state': 'UNSUPPORTED', 'value': None}
assert doc['dataset']['index_kb'] == {'state': 'MISSING', 'value': None}
assert doc['dataset']['key_bytes'] == {'state': 'INVALID', 'value': None}
assert doc['phases'][2]['failure_count'] == {'state': 'PRESENT', 'value': '0'}
assert doc['phases'][2]['retry_count'] == {'state': 'PRESENT', 'value': '17'}
assert doc['phases'][2]['lock_timeouts'] == {'state': 'PRESENT', 'value': '21'}
assert doc['environment']['pool_match_status'] == {'state': 'PRESENT', 'value': 'MATCHED'}
assert doc['environment']['pool_effective_match'] == {'state': 'PRESENT', 'value': 'MATCH'}

# Multi-phase CSV assertions (distinct retry_count vs lock_timeouts, 64-bit, 4 states)
mp_csv = run_cmd(['MODE=EXPORT_CSV', f'STORE={store}', 'INDEX=0']).stdout
mp_rows = list(csv.DictReader(io.StringIO(mp_csv)))
assert len(mp_rows) == 3
assert mp_rows[0]['main_stg_kb'] == '1099511627776'
assert mp_rows[0]['index_kb'] == 'MISSING'
assert mp_rows[0]['rng_seed'] == '0'
assert mp_rows[0]['work_count'] == '5000000000000'
assert mp_rows[0]['failure_count'] == '0'
assert mp_rows[1]['ci95_pct'] == 'UNSUPPORTED'
assert mp_rows[1]['lock_timeouts'] == 'UNSUPPORTED'
assert mp_rows[2]['retry_count'] == '17'
assert mp_rows[2]['lock_timeouts'] == '21'
assert mp_rows[2]['raw_rate'] == '0.000'

# Validation rejections: missing required keys, bad PHASE_ROW index, overflow, overlength, braces
in_min_bad = write_file('min_bad.kv', 'RUN_ID=ONE\n')
assert 'MISSING_REQUIRED_FIELD' in run_cmd(
    ['MODE=APPEND', f'STORE={tmp}/bad.store', f'INPUT={in_min_bad}'], expect_rc=1
).stderr
for bad_lbl, mut in [
    ('bad_idx', ('PHASE_ROW=1,', 'PHASE_ROW=0,')),
    ('overlen', ('WORKLOAD_VERSION=1.0', 'WORKLOAD_VERSION=' + ('W' * 64))),
    ('u64_ovf', (f'TOTAL_WORK_COUNT={maxu64}', 'TOTAL_WORK_COUNT=18446744073709551616')),
    ('neg_val', ('RNG_SEED=0', 'RNG_SEED=-1')),
    ('plus_val', ('RNG_SEED=0', 'RNG_SEED=+1')),
    ('bad_sch', ('SCHEMA_VERSION=1.0', 'SCHEMA_VERSION=2.0')),
    ('braces', ('MODEL=200', 'MODEL={200}')),
]:
    bi = write_file(f'bad_{bad_lbl}.kv', run1_kv.replace(mut[0], mut[1]))
    run_cmd(['MODE=APPEND', f'STORE={tmp}/bad.store', f'INPUT={bi}'], expect_rc=1)

long_ok_ver = 'WORKLOAD_SUITE_PORTABLE_V1_EXTENDED_40CH'
in_z = write_file('zero_phase.kv', f"""\
SCHEMA_VERSION=1.0
RUN_VERSION=1.0
WORKLOAD_VERSION={long_ok_ver}
RUN_ID=ZERO-PHASE-001
TERMINAL_STATUS=COMPLETED
""")
z_store = os.path.join(tmp, 'z.store')
run_cmd(['MODE=APPEND', f'STORE={z_store}', f'INPUT={in_z}'])
z_rows = list(csv.DictReader(io.StringIO(
    run_cmd(['MODE=EXPORT_CSV', f'STORE={z_store}', 'INDEX=0']).stdout
)))
assert len(z_rows) == 1 and z_rows[0]['phase_workload_ver'] == long_ok_ver

# --- Test 6: Missing-LF END_RUN, 1016-space END_RUN+BEGIN_RUN, and stray EOF NUL ---
with open(store, 'r', encoding='ascii') as f:
    raw_store = f.read()
no_nl_store = write_file('no_nl.store', raw_store.rstrip('\n'))
in3 = write_file('run3.kv', run1_kv.replace('20261221-100000-AS400SYS-001', 'RUN-AFTER-NONL'))
assert 'CORRUPT_STORE_TAIL' in run_cmd(
    ['MODE=APPEND', f'STORE={no_nl_store}', f'INPUT={in3}'], expect_rc=1
).stderr
no_nl_single = write_file('no_nl_single.store', kv_out.rstrip('\n'))
assert 'TRUNCATED_RUN_RECORD' in run_cmd(
    ['MODE=VALIDATE', f'STORE={no_nl_single}', 'INDEX=0'], expect_rc=1
).stderr
assert 'TRUNCATED_RUN_RECORD' in run_cmd(
    ['MODE=APPEND', f'STORE={tmp}/nonl_out.store', f'INPUT={no_nl_single}'], expect_rc=1
).stderr

# 6d: Two-frame store with END_RUN + 1016 spaces + BEGIN_RUN without LF -> rejected!
kv_out2 = run_cmd(['MODE=EXPORT_KV', f'STORE={store}', 'INDEX=1']).stdout
merged_two = kv_out.rstrip('\n') + (' ' * 1016) + kv_out2
merged_store = write_file('merged_two.store', merged_two)
assert 'CORRUPT_STORE_TAIL' in run_cmd(
    ['MODE=APPEND', f'STORE={merged_store}', f'INPUT={in3}'], expect_rc=1
).stderr
run_cmd(['MODE=VALIDATE', f'STORE={merged_store}', 'INDEX=0'], expect_rc=1)

# 6e: Valid frame followed by stray NUL at EOF -> APPEND rejects & leaves store unchanged!
nul_store = os.path.join(tmp, 'stray_nul.store')
nul_bytes = kv_out.encode('ascii') + b'\x00'
open(nul_store, 'wb').write(nul_bytes)
assert 'CORRUPT_STORE_TAIL' in run_cmd(
    ['MODE=APPEND', f'STORE={nul_store}', f'INPUT={in3}'], expect_rc=1
).stderr
assert open(nul_store, 'rb').read() == nul_bytes

# Write-only existing store MUST fail cleanly (never silently append as new store)
if os.geteuid() != 0:
    wo_store = write_file('writeonly.store', raw_store)
    os.chmod(wo_store, 0o200)
    try:
        r_wo = run_cmd(['MODE=APPEND', f'STORE={wo_store}', f'INPUT={in3}'], expect_rc=1)
        assert 'OPEN_STORE_FAILED' in r_wo.stderr or 'READ_STORE_FAILED' in r_wo.stderr
    finally:
        os.chmod(wo_store, 0o600)

# --- Test 7: Same-file preservation (direct + symlink) AND distinct POSIX case ---
store_sha_before = hashlib.sha256(open(store, 'rb').read()).hexdigest()
store_link = os.path.join(tmp, 'results_link.store')
os.symlink(store, store_link)
for out_target in (store, store_link):
    r_same = run_cmd(['MODE=EXPORT_JSON', f'STORE={store}', 'INDEX=0', f'OUT={out_target}'], expect_rc=1)
    assert 'OUT_EQUALS_STORE' in r_same.stderr
assert hashlib.sha256(open(store, 'rb').read()).hexdigest() == store_sha_before

# Distinct case-sensitive POSIX filenames (history vs HISTORY) MUST be allowed!
case_store = os.path.join(tmp, 'history')
case_out = os.path.join(tmp, 'HISTORY')
run_cmd(['MODE=APPEND', f'STORE={case_store}', f'INPUT={in1}'])
run_cmd(['MODE=EXPORT_JSON', f'STORE={case_store}', 'INDEX=0', f'OUT={case_out}'])
assert json.loads(open(case_out, 'rb').read().decode('utf-8'))['run_id'] == '20261221-100000-AS400SYS-001'

# --- Test 8: CHECK_COMPAT (compatible, workload mismatch, phase mismatch) ---
c_ok = run_cmd(['MODE=CHECK_COMPAT', f'STORE_A={store}', 'INDEX_A=0',
                f'STORE_B={store}', 'INDEX_B=1'], expect_rc=0)
assert 'COMPAT_STATUS=COMPATIBLE' in c_ok.stdout

in_w2 = write_file('run_w2.kv', run1_kv.replace('WORKLOAD_VERSION=1.0', 'WORKLOAD_VERSION=2.0'))
store_w2 = os.path.join(tmp, 'w2.store')
run_cmd(['MODE=APPEND', f'STORE={store_w2}', f'INPUT={in_w2}'])
c_w2 = run_cmd(['MODE=CHECK_COMPAT', f'STORE_A={store}', 'INDEX_A=0',
                f'STORE_B={store_w2}', 'INDEX_B=0'], expect_rc=1)
assert 'COMPAT_REASON=WORKLOAD_VERSION_MISMATCH' in c_w2.stdout

in_p2 = write_file('run_p2.kv', run1_kv.replace(',CPU_V1,', ',CPU_V2,'))
store_p2 = os.path.join(tmp, 'p2.store')
run_cmd(['MODE=APPEND', f'STORE={store_p2}', f'INPUT={in_p2}'])
c_p2 = run_cmd(['MODE=CHECK_COMPAT', f'STORE_A={store}', 'INDEX_A=0',
                f'STORE_B={store_p2}', 'INDEX_B=0'], expect_rc=1)
assert 'COMPAT_REASON=PHASE_WORKLOAD_VER_MISMATCH' in c_p2.stdout

# --- Test 9: Lossless BMDISC ingestion ---
def pad10(s):
    return s.encode('ascii').ljust(10, b' ')[:10]

s2 = bytearray(68)
struct.pack_into('>II', s2, 0, 68, 68)
s2[16:24] = b'AS400SYS'
struct.pack_into('>I', s2, 32, 254)
s2_p = os.path.join(tmp, 's2.bin')
open(s2_p, 'wb').write(s2)

s3 = bytearray(44 + 2 * 84)
struct.pack_into('>II', s3, 0, len(s3), len(s3))
struct.pack_into('>III', s3, 32, 2, 44, 84)
struct.pack_into('>IIIIIIII', s3, 44, 1, 4096, 0, 1, 0, 0, 0, 0)
s3[44 + 44:44 + 54] = pad10('*MACHINE')
s3[44 + 74:44 + 84] = pad10('*FIXED')
struct.pack_into('>IIIIIIII', s3, 44 + 84, 2, 12288, 0, 10, 0, 0, 0, 0)
s3[44 + 84 + 44:44 + 84 + 54] = pad10('*BASE')
s3[44 + 84 + 74:44 + 84 + 84] = pad10('*FIXED')
s3_p = os.path.join(tmp, 's3.bin')
open(s3_p, 'wb').write(s3)

disc_res = subprocess.run([
    bmdisc, 'RELEASE=V3R2M0', 'QPFRADJ=0', 'QBASPOOL=2147483647',
    f'SSTS0200_FILE={s2_p}', f'SSTS0300_FILE={s3_p}'
], capture_output=True, text=True)
assert disc_res.returncode == 0, disc_res.stderr
disc_file = write_file('bmdisc.out', disc_res.stdout)

min_run = write_file('min_run.kv', """\
SCHEMA_VERSION=1.0
RUN_VERSION=1.0
WORKLOAD_VERSION=1.0
RUN_ID=DISC-INGEST-001
TERMINAL_STATUS=COMPLETED
""")
disc_store = os.path.join(tmp, 'disc.store')
run_cmd(['MODE=APPEND', f'STORE={disc_store}', f'INPUT={min_run}', f'DISC_FILE={disc_file}'])
d_doc = json.loads(run_cmd(['MODE=EXPORT_JSON', f'STORE={disc_store}', 'INDEX=0']).stdout)
assert d_doc['environment']['pool_match_status'] == {'state': 'PRESENT', 'value': 'MATCHED'}
assert d_doc['environment']['pool_effective_match'] == {'state': 'MISSING', 'value': None}
assert d_doc['environment']['qbaspool_exact'] == {'state': 'PRESENT', 'value': 'NO'}

disc_unk = write_file('disc_unk.out', """\
DISCOVERY_STATUS=DEGRADED
OS_RELEASE=V9R9M0
ARCH=UNKNOWN
ARCH_AVAIL=UNAVAILABLE
MAIN_STG_KB=16384
""")
disc_unk_store = os.path.join(tmp, 'disc_unk.store')
run_cmd(['MODE=APPEND', f'STORE={disc_unk_store}', f'INPUT={min_run}', f'DISC_FILE={disc_unk}'])
du_doc = json.loads(run_cmd(['MODE=EXPORT_JSON', f'STORE={disc_unk_store}', 'INDEX=0']).stdout)
assert du_doc['system']['arch'] == {'state': 'UNSUPPORTED', 'value': None}

disc_trunc = write_file('disc_trunc.out', 'BENCH_VER=1.0\n')
assert 'INCOMPLETE_DISC_FILE' in run_cmd(
    ['MODE=APPEND', f'STORE={tmp}/dt.store', f'INPUT={min_run}', f'DISC_FILE={disc_trunc}'],
    expect_rc=1
).stderr

# --- Test 10: Legacy BRESULT (preservation, ambiguity, 8-col, incomplete, poolstats, Dhrystone) ---
pool_csv = 'diagnostics/native/pool/results.csv'
hist_txt = 'diagnostics/native/counters/history.txt'
cpu_hist = 'diagnostics/native/cpu/integrated/history.txt'

# 10a: LEGACY_FILE == STORE rejected & preserved
legacy_copy = write_file('legacy_same.csv', open(pool_csv, 'r', encoding='ascii').read())
legacy_copy_sha = hashlib.sha256(open(legacy_copy, 'rb').read()).hexdigest()
assert 'SAME_SOURCE_AND_DEST' in run_cmd(
    ['MODE=MIGRATE_LEGACY', f'LEGACY_FILE={legacy_copy}', f'STORE={legacy_copy}',
     'RUN_ID=20261130125046789'], expect_rc=1
).stderr
assert hashlib.sha256(open(legacy_copy, 'rb').read()).hexdigest() == legacy_copy_sha

# 10b: Ambiguous multi-run legacy file without RUN_ID rejected
assert 'AMBIGUOUS_LEGACY_RUN_ID' in run_cmd(
    ['MODE=MIGRATE_LEGACY', f'LEGACY_FILE={pool_csv}', f'STORE={tmp}/amb.store'], expect_rc=1
).stderr

# 10c: Checked-in poolstats (duration + fault rates + page rates)
mig_pool_store = os.path.join(tmp, 'mig_pool.store')
run_cmd(['MODE=MIGRATE_LEGACY', f'LEGACY_FILE={pool_csv}',
         f'STORE={mig_pool_store}', 'RUN_ID=20261130125046789'])
mp_doc = json.loads(run_cmd(['MODE=EXPORT_JSON', f'STORE={mig_pool_store}',
                             'RUN_ID=20261130125046789']).stdout)
assert len(mp_doc['phases']) == 9
by_name = {p['phase_name']: p for p in mp_doc['phases']}
assert by_name['POOLSTATS_WORKLOAD']['timed_work_ms'] == {'state': 'PRESENT', 'value': '31000'}
assert by_name['POOLSTATS_WORKLOAD_PAGES']['raw_rate'] == {'state': 'PRESENT', 'value': '31.500'}
assert by_name['POOLSTATS_WORKLOAD_PAGES']['secondary_rate'] == {'state': 'PRESENT', 'value': '17.900'}

# 10d: 8-column history & incomplete (missing VERIFIED) run
mig_h8 = os.path.join(tmp, 'mig_h8.store')
run_cmd(['MODE=MIGRATE_LEGACY', f'LEGACY_FILE={hist_txt}',
         f'STORE={mig_h8}', 'RUN_ID=20261129234235398'])
h8_doc = json.loads(run_cmd(['MODE=EXPORT_JSON', f'STORE={mig_h8}',
                             'RUN_ID=20261129234235398']).stdout)
assert h8_doc['terminal_status'] == 'COMPLETED' and len(h8_doc['phases']) == 5
assert h8_doc['settings']['priming_mode'] == {'state': 'UNSUPPORTED', 'value': None}

mig_inc = os.path.join(tmp, 'mig_inc.store')
run_cmd(['MODE=MIGRATE_LEGACY', f'LEGACY_FILE={hist_txt}',
         f'STORE={mig_inc}', 'RUN_ID=20261130092458588'])
inc_doc = json.loads(run_cmd(['MODE=EXPORT_JSON', f'STORE={mig_inc}',
                              'RUN_ID=20261130092458588']).stdout)
assert inc_doc['terminal_status'] == 'ABORTED'
assert inc_doc['terminal_reason'] == {'state': 'PRESENT', 'value': 'MISSING_VERIFIED_MARKER'}

# 10e: Checked-in integrated CPU Dhrystone run 20261201210406022
mig_cpu_store = os.path.join(tmp, 'mig_cpu.store')
run_cmd(['MODE=MIGRATE_LEGACY', f'LEGACY_FILE={cpu_hist}',
         f'STORE={mig_cpu_store}', 'RUN_ID=20261201210406022'])
mc_doc = json.loads(run_cmd(['MODE=EXPORT_JSON', f'STORE={mig_cpu_store}',
                             'RUN_ID=20261201210406022']).stdout)
dhry_phases = [p for p in mc_doc['phases'] if p['phase_name'] == 'LEGACY_DHRYSTONE']
assert len(dhry_phases) == 1
dp = dhry_phases[0]
assert dp['raw_rate'] == {'state': 'PRESENT', 'value': '1358.400'}
assert dp['secondary_rate'] == {'state': 'PRESENT', 'value': '0.773'}
assert dp['work_count'] == {'state': 'PRESENT', 'value': '25000'}
assert dp['timed_work_ms'] == {'state': 'PRESENT', 'value': '18404'}

# 10f: Dhrystone withheld-score form (under 10 CPU seconds; score withheld)
withheld_leg = write_file('withheld_dhry.csv', """\
run,phase,operations,record_bytes,elapsed_ms,logical_ops_s,mib_s,force,read_cache
RUNWH,VERIFIED,64,4096,,,,*NONE,*NORMAL
dhrystone,RUNWH,Dhrystone 2.1: PASS, under 10 CPU seconds; score withheld.
dhrystone,RUNWH,Iterations: 5000; CPU seconds: 3.250000; validation PASS
""")
mig_wh = os.path.join(tmp, 'mig_wh.store')
run_cmd(['MODE=MIGRATE_LEGACY', f'LEGACY_FILE={withheld_leg}', f'STORE={mig_wh}'])
wh_doc = json.loads(run_cmd(['MODE=EXPORT_JSON', f'STORE={mig_wh}', 'INDEX=0']).stdout)
assert len(wh_doc['phases']) == 1
whp = wh_doc['phases'][0]
assert whp['raw_rate'] == {'state': 'UNSUPPORTED', 'value': None}
assert whp['secondary_rate'] == {'state': 'UNSUPPORTED', 'value': None}
assert whp['work_count'] == {'state': 'PRESENT', 'value': '5000'}
assert whp['timed_work_ms'] == {'state': 'PRESENT', 'value': '3250'}
assert whp['phase_status'] == 'DEGRADED'

# 10g: Cross-version compatibility rejection between legacy and portable runs
c_leg = run_cmd(['MODE=CHECK_COMPAT', f'STORE_A={store}', 'INDEX_A=0',
                 f'STORE_B={mig_pool_store}', 'INDEX_B=0'], expect_rc=1)
assert 'COMPAT_REASON=WORKLOAD_VERSION_MISMATCH' in c_leg.stdout

print("All BMRSLT Round-3 regression tests passed")
PY

# 5. Verify BMRSLT aborts via signal on closed stdout.
cat > "$tmp/min.kv" <<'EOF'
SCHEMA_VERSION=1.0
RUN_VERSION=1.0
WORKLOAD_VERSION=1.0
RUN_ID=ABORT-TEST-001
TERMINAL_STATUS=COMPLETED
EOF
"$tmp/bmrslt" MODE=APPEND "STORE=$tmp/abort.store" "INPUT=$tmp/min.kv" > /dev/null
abort_rc=0
(ulimit -c 0 2>/dev/null || :; "$tmp/bmrslt" MODE=EXPORT_KV "STORE=$tmp/abort.store" INDEX=0 >&-) 2>/dev/null || abort_rc=$?
if [ "$abort_rc" -le 128 ]; then
    echo "expected BMRSLT to abort via signal on closed stdout (got rc=$abort_rc)" >&2
    exit 1
fi

echo 'Portable suite structured result tests passed (live OS/400 target execution separate)'
