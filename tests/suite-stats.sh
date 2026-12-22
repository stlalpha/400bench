#!/bin/sh
# Host-side C89 build, static REXX, and statistical validation tests for BMSTAT.
# Live OS/400 target execution of BMSTAT is qualified separately on target.
set -eu

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

for path in suite/c/BMSTAT.C suite/rexx/BMBUILD.REX suite/README.md; do
    test -f "$path" || {
        echo "missing stats suite file: $path" >&2
        exit 1
    }
done

# 1. Strict ANSI C89 compilation (host, __OS400__, and __ILEC400__ syntax check).
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic-errors -Wshadow -Wconversion \
    -o "$tmp/bmstat" suite/c/BMSTAT.C
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic-errors -Wshadow -Wconversion \
    -D__OS400__ -o "$tmp/bmstat_os400" suite/c/BMSTAT.C
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic-errors -Wshadow -Wconversion \
    -D__OS400__ -D__ILEC400__ -fsyntax-only suite/c/BMSTAT.C

if grep -Eq 'QSYSINC|long[[:space:]]+long|//|stdint\.h|stdbool\.h|inttypes\.h|FD_SET|select\(' \
    suite/c/BMSTAT.C; then
    echo "BMSTAT.C contains disallowed QSYSINC, C99 header, long long, //, or select/FD_SET" >&2
    exit 1
fi

# 2. Source width (<=100 cols, no tabs) and EBCDIC/CCSID-invariant REXX checks.
awk '
  /\t/ { print FILENAME ":" FNR ": tab in portable source"; bad=1 }
  length($0) > 100 {
    print FILENAME ":" FNR ": exceeds portable source width"; bad=1
  }
  END { exit bad }
' suite/c/BMSTAT.C suite/rexx/BMBUILD.REX

awk '
  /[][\\|$#@{}!^~`]/ {
    print FILENAME ":" FNR ": CCSID-variant character in REXX"; bad=1
  }
  /exit[[:space:]]+rc([^0-9A-Za-z_]|$)/ {
    print FILENAME ":" FNR ": non-numeric exit rc in REXX"; bad=1
  }
  END { exit bad }
' suite/rexx/BMBUILD.REX

# 3. Verify BMBUILD.REX builds BMSTAT with full fail-closed checks and README covers it.
awk '
  /CHKOBJ OBJ\(.*QCSRC\) OBJTYPE\(\*FILE\) MBR\(BMSTAT\)/ {
    src_chk = NR; state = "src_chk"
  }
  /CHKOBJ OBJ\(.*BMSTAT\) OBJTYPE\(\*PGM\)/ {
    if (!compile) {
      pre_chk = NR; state = "pre_chk"
    } else {
      post_chk = NR; state = "post_chk"
    }
  }
  /DLTPGM PGM\(.*BMSTAT\)/ && state == "pre_chk" {
    dlt = NR; state = "dlt"
  }
  /rc <> .CPF9801./ && state == "dlt_done" {
    notfound_guard = NR; state = "notfound_guard"
  }
  /CRTBNDC PGM\(.*BMSTAT\)/ {
    compile = NR; state = "compile"
  }
  /address command cmd/ && state == "compile" {
    compile_exec = NR; state = "compile_exec"
  }
  /if rc <> 0 then do/ {
    if (state == "src_chk") { src_guard = NR; state = "src_guard" }
    else if (state == "dlt") { dlt_guard = NR; state = "dlt_guard" }
    else if (state == "compile_exec") { compile_guard = NR; state = "compile_guard" }
    else if (state == "post_chk") { post_guard = NR; state = "post_guard" }
  }
  /BUILD STATUS=FAILED/ {
    if (state == "src_guard") src_fail = NR
    else if (state == "dlt_guard") dlt_fail = NR
    else if (state == "notfound_guard") notfound_fail = NR
    else if (state == "compile_guard") compile_fail = NR
    else if (state == "post_guard") post_fail = NR
  }
  /exit 8/ {
    if (state == "src_guard" && src_fail) { src_exit = NR; state = "src_done" }
    else if (state == "dlt_guard" && dlt_fail) { dlt_exit = NR; state = "dlt_done" }
    else if (state == "notfound_guard" && notfound_fail) { notfound_exit = NR; state = "pre_done" }
    else if (state == "compile_guard" && compile_fail) { compile_exit = NR; state = "compile_done" }
    else if (state == "post_guard" && post_fail) { post_exit = NR; state = "post_done" }
  }
  /BUILD OBJECT=.*\/BMSTAT TYPE=\*PGM/ { obj_out = NR }
  /BUILD STATUS=SUCCESS/ { success = NR }
  END {
    ok = (src_chk && src_guard && src_fail && src_exit) &&
         (pre_chk && dlt && dlt_guard && dlt_fail && dlt_exit) &&
         (notfound_guard && notfound_fail && notfound_exit) &&
         (compile && compile_exec && compile_guard && compile_fail && compile_exit) &&
         (post_chk && post_guard && post_fail && post_exit) &&
         (obj_out && success &&
          src_exit < pre_chk &&
          dlt_exit < notfound_guard &&
          notfound_exit < compile &&
          compile_exit < post_chk &&
          post_exit < obj_out &&
          obj_out < success)
    if (!ok) {
      print "BMBUILD.REX failed static BMSTAT guard/order verification" > "/dev/stderr"
      exit 1
    }
  }
' suite/rexx/BMBUILD.REX

grep -q 'ADDPFM FILE(BMSUITE/QCSRC) MBR(BMSTAT) SRCTYPE(C)' suite/README.md
grep -q 'put suite/c/BMSTAT.C BMSUITE/QCSRC.BMSTAT' suite/README.md
grep -q 'put suite/c/BMSTAT.C /QSYS.LIB/BMSUITE.LIB/QCSRC.FILE/BMSTAT.MBR' suite/README.md
grep -q 'BUILD OBJECT=BMSUITE/BMSTAT TYPE=\*PGM' suite/README.md

# 4. Analytical dataset, variability, correlation, insufficient-data, overflow,
#    and deadline-stop validation tests.
python3 - "$tmp/bmstat" "$tmp" "$tmp/bmstat_os400" <<'PY'
import math
import os
import subprocess
import sys
import threading
import time

bmstat = sys.argv[1]
tmp = sys.argv[2]
bmstat_os400 = sys.argv[3]

def run_stat(args, expect_rc=0):
    res = subprocess.run([bmstat] + args, capture_output=True, text=True)
    if res.returncode != expect_rc:
        raise AssertionError(
            f"rc={res.returncode} != {expect_rc} for {args}\n"
            f"stdout:\n{res.stdout}\nstderr:\n{res.stderr}"
        )
    kv = {}
    for line in res.stdout.splitlines():
        assert '=' in line, f"non-KV line: {line!r}"
        k, v = line.split('=', 1)
        kv[k] = v
    return kv

def assert_close(got_str, expected, tol=1e-4, label=""):
    got = float(got_str)
    if not math.isfinite(got):
        raise AssertionError(f"{label}: non-finite value {got_str!r}")
    if abs(got - expected) > tol:
        raise AssertionError(f"{label}: got {got} != expected {expected} (tol={tol})")

def write_samples(name, pairs):
    p = os.path.join(tmp, name)
    with open(p, 'w') as f:
        f.write("# work duration\n")
        for w, d in pairs:
            f.write(f"{w} {d}\n")
    return p

# --- Test 1: Raw rates with explicit dimensions, significant digits, & metadata ---
kv = run_stat([
    'MODE=RATE', 'NUMERATOR=5000000000', 'DENOMINATOR=2500',
    'UNIT=ITER', 'TIME_BASE=MS', 'CONFIDENCE=99',
])
assert kv['RATE_STATUS'] == 'OK'
assert kv['UNIT'] == 'ITER' and kv['TIME_BASE'] == 'MS' and kv['RATE_UNIT'] == 'ITER/SEC'
assert kv['NUMERATOR'] == '5000000000'
assert_close(kv['ELAPSED_SEC'], 2.5, 1e-6, 'elapsed_ms')
assert_close(kv['RAW_RATE'], 2000000000.0, 1e-2, 'rate_ms')
assert kv['SAMPLE_COUNT'] == '1' and kv['CONFIDENCE_LEVEL'] == '99'
assert kv['UNCERTAINTY_STATUS'] == 'UNAVAILABLE'
assert kv['UNCERTAINTY_REASON'] == 'INSUFFICIENT_SAMPLES'
assert kv['CI95_PCT'] == 'NA'

# Small denominator must NOT truncate to 0.000000
kv_tiny = run_stat([
    'MODE=RATE', 'NUMERATOR=1', 'DENOMINATOR=0.0000001',
    'UNIT=TX', 'TIME_BASE=SEC',
])
assert float(kv_tiny['DENOMINATOR']) > 0.0
assert float(kv_tiny['ELAPSED_SEC']) > 0.0
assert_close(kv_tiny['DENOMINATOR'], 1e-7, 1e-12, 'tiny_den')
assert_close(kv_tiny['ELAPSED_SEC'], 1e-7, 1e-12, 'tiny_el')
assert_close(kv_tiny['RAW_RATE'], 1e7, 1e-2, 'tiny_rate')

# Missing UNIT or TIME_BASE must fail closed (no silent TX/SEC defaults)
kv_no_unit = run_stat(['MODE=RATE', 'NUMERATOR=1', 'DENOMINATOR=1', 'TIME_BASE=SEC'], expect_rc=1)
assert kv_no_unit['ERROR_DETAIL'] == 'MISSING_UNIT'
kv_no_tb = run_stat(['MODE=RATE', 'NUMERATOR=1', 'DENOMINATOR=1', 'UNIT=TX'], expect_rc=1)
assert kv_no_tb['ERROR_DETAIL'] == 'MISSING_TIME_BASE'

# Conflicting RATE + SAMPLE inputs must fail closed
kv_conf1 = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC', 'SAMPLE=2:5', 'NUMERATOR=999', 'DENOMINATOR=0',
], expect_rc=1)
assert kv_conf1['ERROR_DETAIL'] == 'CONFLICTING_MODE_ARGS'
kv_conf2 = run_stat([
    'MODE=RATE', 'UNIT=TX', 'TIME_BASE=SEC',
    'NUMERATOR=1', 'DENOMINATOR=1', 'SAMPLE=1:0',
], expect_rc=1)
assert kv_conf2['ERROR_DETAIL'] == 'CONFLICTING_MODE_ARGS'

# --- Test 2: Reject zero/negative/invalid intervals, underflow, and overflow ---
for bad_den in ('0', '-1', '-0.001', 'nan', 'inf', 'abc', '1e-999'):
    kv = run_stat([
        'MODE=RATE', 'NUMERATOR=100', f'DENOMINATOR={bad_den}',
        'UNIT=TX', 'TIME_BASE=SEC',
    ], expect_rc=1)
    assert kv['STAT_STATUS'] == 'INVALID'
    assert kv['RAW_RATE'] == 'UNAVAILABLE'
    assert kv['RATE_STATUS'] in ('INVALID_INTERVAL', 'OVERFLOW')

kv = run_stat([
    'MODE=RATE', 'NUMERATOR=99999999999999999999999', 'DENOMINATOR=10',
    'UNIT=TX', 'TIME_BASE=SEC',
], expect_rc=1)
assert kv['RATE_STATUS'] == 'OVERFLOW' and kv['STAT_STATUS'] == 'INVALID'

kv = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC',
    'SAMPLE=18000000000000000000:5',
    'SAMPLE=18000000000000000000:5',
], expect_rc=1)
assert kv['RATE_STATUS'] == 'OVERFLOW' and kv['STAT_STATUS'] == 'INVALID'

# --- Test 3: Known analytical dataset (exact mean, SD, SEM, CV, Student-t CI) ---
known_args = [
    'UNIT=TX', 'TIME_BASE=SEC',
    'SAMPLE=500:5', 'SAMPLE=510:5', 'SAMPLE=490:5',
    'SAMPLE=520:5', 'SAMPLE=480:5',
]
kv95 = run_stat(known_args + ['CONFIDENCE=95'])
exp_sd = math.sqrt(10.0)
exp_sem = math.sqrt(2.0)
exp_half95 = 2.776445 * exp_sem
assert kv95['SAMPLE_COUNT'] == '5' and kv95['DF'] == '4'
assert kv95['NUMERATOR'] == '2500'
assert_close(kv95['ELAPSED_SEC'], 25.0, 1e-6, 'known_el')
assert_close(kv95['RAW_RATE'], 100.0, 1e-6, 'known_raw')
assert_close(kv95['SAMPLE_MEAN'], 100.0, 1e-6, 'known_mean')
assert_close(kv95['SAMPLE_SD'], exp_sd, 1e-5, 'known_sd')
assert_close(kv95['SAMPLE_SEM'], exp_sem, 1e-5, 'known_sem')
assert_close(kv95['SAMPLE_CV_PCT'], exp_sd, 1e-3, 'known_cv')
assert kv95['UNCERTAINTY_STATUS'] == 'AVAILABLE'
assert_close(kv95['T_CRIT'], 2.776445, 1e-5, 't95')
assert_close(kv95['CI_HALF'], exp_half95, 1e-4, 'ci_half95')
assert_close(kv95['CI95_PCT'], exp_half95, 1e-3, 'ci95_pct')
assert kv95['PRECISION_STATUS'] == 'MET'

# Packed SAMPLES= syntax (for OS/400 multi-bucket calls)
kv_packed = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC',
    'SAMPLES=500:5;510:5;490:5;520:5;480:5',
])
assert kv_packed['SAMPLE_COUNT'] == '5'
assert_close(kv_packed['CI95_PCT'], exp_half95, 1e-3, 'packed_ci95')

# --- Test 4: Unequal-duration buckets must NOT publish unweighted-mean CI ---
unequal_file = write_samples('unequal.txt', [(100, 1)] * 29 + [(0, 1000)])
kv_uneq = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC', f'SAMPLES_FILE={unequal_file}', 'CORR_CHECK=NO',
])
assert_close(kv_uneq['RAW_RATE'], 2900.0 / 1029.0, 1e-5, 'unequal_raw')
assert kv_uneq['UNCERTAINTY_STATUS'] == 'UNAVAILABLE'
assert kv_uneq['UNCERTAINTY_REASON'] == 'UNEQUAL_INTERVALS'
assert kv_uneq['CI95_PCT'] == 'NA'
assert kv_uneq['PRECISION_STATUS'] == 'UNAVAILABLE'

# --- Test 5: Multi-lag autocorrelation catches lag-2 AND period-9 dependence ---
lag2_file = write_samples('lag2.txt', [(100, 1), (100, 1), (99, 1), (99, 1)] * 8)
kv_lag2 = run_stat(['UNIT=TX', 'TIME_BASE=SEC', f'SAMPLES_FILE={lag2_file}'])
assert kv_lag2['MAX_AUTOCORR_LAG'] == '2'
assert abs(float(kv_lag2['MAX_AUTOCORR'])) > 0.90
assert kv_lag2['UNCERTAINTY_STATUS'] == 'UNAVAILABLE'
assert kv_lag2['UNCERTAINTY_REASON'] == 'CORRELATED_SAMPLES'
assert kv_lag2['CI95_PCT'] == 'NA'

lag9_file = write_samples('lag9.txt', ([(101, 1)] + [(100, 1)] * 8) * 16)
kv_lag9 = run_stat(['UNIT=TX', 'TIME_BASE=SEC', f'SAMPLES_FILE={lag9_file}'])
assert kv_lag9['MAX_AUTOCORR_LAG'] == '9'
assert float(kv_lag9['MAX_AUTOCORR']) > 0.90
assert kv_lag9['UNCERTAINTY_STATUS'] == 'UNAVAILABLE'
assert kv_lag9['UNCERTAINTY_REASON'] == 'CORRELATED_SAMPLES'
assert kv_lag9['CI95_PCT'] == 'NA'

# Two identical 10-bucket blocks -> overlap-normalized lag-10 autocorr == 1.0
blk10 = [101, 103, 91, 99, 103, 92, 100, 92, 94, 105]
rep10_file = write_samples('rep10.txt', [(v, 1) for v in blk10 * 2])
kv_rep10 = run_stat(['UNIT=TX', 'TIME_BASE=SEC', f'SAMPLES_FILE={rep10_file}'])
assert kv_rep10['MAX_AUTOCORR_LAG'] == '10'
assert float(kv_rep10['MAX_AUTOCORR']) > 0.999
assert kv_rep10['UNCERTAINTY_STATUS'] == 'UNAVAILABLE'
assert kv_rep10['UNCERTAINTY_REASON'] == 'CORRELATED_SAMPLES'
assert kv_rep10['CI95_PCT'] == 'NA'

# Scaling duration to 1e90 must NOT underflow sqrt(sxx)*sqrt(syy)
rep10_1e90 = write_samples('rep10_1e90.txt', [(v, '1e90') for v in blk10 * 2])
kv_rep10_s = run_stat(['UNIT=TX', 'TIME_BASE=SEC', f'SAMPLES_FILE={rep10_1e90}'])
assert kv_rep10_s['MAX_AUTOCORR_LAG'] == '10'
assert float(kv_rep10_s['MAX_AUTOCORR']) > 0.999
assert kv_rep10_s['UNCERTAINTY_STATUS'] == 'UNAVAILABLE'
assert kv_rep10_s['UNCERTAINTY_REASON'] == 'CORRELATED_SAMPLES'
assert kv_rep10_s['CI95_PCT'] == 'NA'

# --- Test 6: Constant series (even with >=384 work) has exact SD=0, undefined
#             autocorr, and UNAVAILABLE uncertainty; distinct 1e12 +/- 1 keeps SD=1 ---
kv_const6 = run_stat(['UNIT=TX', 'TIME_BASE=SEC'] + ['SAMPLE=1:10'] * 6)
assert_close(kv_const6['SAMPLE_SD'], 0.0, 1e-12, 'const6_sd')
assert kv_const6['LAG1_AUTOCORR'] == 'UNAVAILABLE'
assert kv_const6['UNCERTAINTY_STATUS'] == 'UNAVAILABLE'
assert kv_const6['UNCERTAINTY_REASON'] == 'ZERO_VARIANCE_UNJUSTIFIED'

kv_const384 = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=30',
    'SAMPLE=128:10', 'SAMPLE=128:10', 'SAMPLE=128:10',
])
assert kv_const384['NUMERATOR'] == '384'
assert kv_const384['UNCERTAINTY_STATUS'] == 'UNAVAILABLE'
assert kv_const384['UNCERTAINTY_REASON'] == 'ZERO_VARIANCE_UNJUSTIFIED'
assert kv_const384['PRECISION_STATUS'] == 'UNAVAILABLE'

# Shifted centering preserves exact SD=1 around 1e12 and distinct CI bounds
kv_big = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC',
    'SAMPLE=1000000000000:1', 'SAMPLE=1000000000001:1', 'SAMPLE=999999999999:1',
])
assert_close(kv_big['SAMPLE_SD'], 1.0, 1e-6, 'big_sd')
assert kv_big['UNCERTAINTY_STATUS'] == 'AVAILABLE'
assert float(kv_big['CI_LOW']) < float(kv_big['SAMPLE_MEAN']) < float(kv_big['CI_HIGH'])

# Round-trip %.17g preserves distinct bounds even at 2e16 +/- 4 (SD=4)
kv_2e16 = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC',
    'SAMPLE=20000000000000000:1',
    'SAMPLE=20000000000000004:1',
    'SAMPLE=19999999999999996:1',
])
assert_close(kv_2e16['SAMPLE_SD'], 4.0, 1e-6, '2e16_sd')
assert kv_2e16['UNCERTAINTY_STATUS'] == 'AVAILABLE'
assert float(kv_2e16['CI_LOW']) < float(kv_2e16['SAMPLE_MEAN']) < float(kv_2e16['CI_HIGH'])

# 3x 1:10 with DEADLINE_SEC=60 and EARLY_STOP=YES must NOT early-stop at 30s
kv_sparse3 = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=60', 'MIN_STEADY_SEC=30',
    'EARLY_STOP=YES',
    'SAMPLE=1:10', 'SAMPLE=1:10', 'SAMPLE=1:10', 'SAMPLE=2:10',
])
assert kv_sparse3['SAMPLE_COUNT'] == '4'
assert kv_sparse3['STOP_REASON'] == 'COMPLETE'

# --- Test 7: Decimal & tiny deadline boundaries (0.1+0.2=0.3 and 1e-10) ---
kv_dec = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=0.3',
    'SAMPLE=1:0.1', 'SAMPLE=2:0.2',
])
assert kv_dec['SAMPLE_COUNT'] == '2' and kv_dec['NUMERATOR'] == '3'
assert_close(kv_dec['ELAPSED_SEC'], 0.3, 1e-9, 'dec_el')
assert kv_dec['DEADLINE_REACHED'] == 'YES'

kv_tiny_dl = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=1e-10', 'SAMPLE=1:1e-10',
])
assert kv_tiny_dl['SAMPLE_COUNT'] == '1' and kv_tiny_dl['NUMERATOR'] == '1'
assert kv_tiny_dl['DEADLINE_REACHED'] == 'YES'
assert kv_tiny_dl['STAT_STATUS'] != 'OVERRUN'

# Genuinely late bucket on large budget (0.5s past 1e9s) must NOT be credited
kv_late_big = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=1000000000',
    'SAMPLE=1:1000000000.5',
])
assert kv_late_big['SAMPLE_COUNT'] == '0'
assert kv_late_big['STAT_STATUS'] == 'OVERRUN'
assert kv_late_big['STOP_REASON'] == 'DEADLINE_OVERRUN'
assert_close(kv_late_big['OVERRUN_ELAPSED_SEC'], 1000000000.5, 1e-3, 'late_big')

# Exact deadline reached AND precision met on final sample -> BOTH recorded!
kv_both = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=30', 'MIN_STEADY_SEC=30',
    'TARGET_CI_PCT=10', 'CORR_CHECK=NO',
    'SAMPLE=500:5', 'SAMPLE=510:5', 'SAMPLE=490:5',
    'SAMPLE=520:5', 'SAMPLE=480:5', 'SAMPLE=500:5',
])
assert kv_both['SAMPLE_COUNT'] == '6'
assert_close(kv_both['ELAPSED_SEC'], 30.0, 1e-6, 'both_el')
assert kv_both['DEADLINE_REACHED'] == 'YES'
assert kv_both['PRECISION_STATUS'] == 'MET'

# --- Test 8: Explicit DEADLINE_SEC=0 vs omitted, and underflow 1e-999 rejected ---
kv_dl0 = run_stat(['UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=0', 'SAMPLE=1:1'])
assert kv_dl0['DEADLINE_SEC'] == '0'
assert kv_dl0['DEADLINE_REACHED'] == 'YES'
assert kv_dl0['SAMPLE_COUNT'] == '0'
assert kv_dl0['RAW_RATE'] == 'UNAVAILABLE'
assert kv_dl0['STAT_STATUS'] == 'OVERRUN'

kv_dl_uf = run_stat(
    ['UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=1e-999', 'SAMPLE=1:1'],
    expect_rc=1,
)
assert kv_dl_uf['STAT_STATUS'] == 'INVALID'

# --- Test 9: Late bucket overrun diagnostics (first bucket AND subsequent bucket) ---
kv_overrun = run_stat(['UNIT=TX', 'TIME_BASE=SEC', 'SAMPLE=10:45', 'DEADLINE_SEC=30'])
assert kv_overrun['SAMPLE_COUNT'] == '0' and kv_overrun['NUMERATOR'] == '0'
assert kv_overrun['RAW_RATE'] == 'UNAVAILABLE'
assert_close(kv_overrun['OVERRUN_ELAPSED_SEC'], 45.0, 1e-6, 'overrun_diag')
assert kv_overrun['DEADLINE_REACHED'] == 'YES'
assert kv_overrun['STOP_REASON'] == 'DEADLINE_OVERRUN'
assert kv_overrun['STAT_STATUS'] == 'OVERRUN'

# Subsequent late bucket preserves eligible rate AND records OVERRUN_ELAPSED_SEC=40
kv_over2 = run_stat(['UNIT=TX', 'TIME_BASE=SEC', 'SAMPLES=1:20;2:20', 'DEADLINE_SEC=30'])
assert kv_over2['SAMPLE_COUNT'] == '1' and kv_over2['NUMERATOR'] == '1'
assert_close(kv_over2['ELAPSED_SEC'], 20.0, 1e-6, 'over2_el')
assert_close(kv_over2['OVERRUN_ELAPSED_SEC'], 40.0, 1e-6, 'over2_diag')
assert kv_over2['DEADLINE_REACHED'] == 'YES'
assert kv_over2['STAT_STATUS'] == 'DEADLINE_STOP'

# --- Test 10: Stop consuming input at cutoff (bounded pipe wait, trailing empty/bad
#              SAMPLE= skipped, CLI order preserved, embedded NUL & >255B handled) ---
for trailing in ('SAMPLE=bad', 'SAMPLE='):
    kv_cut_arg = run_stat([
        'UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=1',
        'SAMPLE=10:1', trailing,
    ])
    assert kv_cut_arg['SAMPLE_COUNT'] == '1' and kv_cut_arg['NUMERATOR'] == '10'
    assert kv_cut_arg['DEADLINE_REACHED'] == 'YES'

# Stalled pipe with partial budget (1:0.01 < 0.05) exits promptly via wall-time bound
r_fd, w_fd = os.pipe()
proc = subprocess.Popen(
    [bmstat, 'UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=0.05', 'SAMPLES_FILE=/dev/stdin'],
    stdin=r_fd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
)
os.close(r_fd)
os.write(w_fd, b'1:0.01\n')
try:
    out, err = proc.communicate(timeout=0.5)
finally:
    os.close(w_fd)
assert proc.returncode == 0, f"stalled pipe rc={proc.returncode}, err={err}"
kv_pipe = dict(line.split('=', 1) for line in out.splitlines())
assert kv_pipe['SAMPLE_COUNT'] == '1' and kv_pipe['NUMERATOR'] == '1'
assert kv_pipe['DEADLINE_REACHED'] == 'YES'

# Connected producer sending NO complete record before deadline preserves DEADLINE_REACHED
r_fd2, w_fd2 = os.pipe()
proc2 = subprocess.Popen(
    [bmstat, 'UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=0.05', 'SAMPLES_FILE=/dev/stdin'],
    stdin=r_fd2, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
)
os.close(r_fd2)
try:
    out2, err2 = proc2.communicate(timeout=0.5)
finally:
    os.close(w_fd2)
assert proc2.returncode == 0, f"empty pipe rc={proc2.returncode}, err={err2}"
kv_empty_pipe = dict(line.split('=', 1) for line in out2.splitlines())
assert kv_empty_pipe['SAMPLE_COUNT'] == '0'
assert kv_empty_pipe['RAW_RATE'] == 'UNAVAILABLE'
assert kv_empty_pipe['DEADLINE_REACHED'] == 'YES'
assert kv_empty_pipe['STOP_REASON'] == 'DEADLINE_REACHED'
assert kv_empty_pipe['STAT_STATUS'] == 'DEADLINE_STOP'

# Named FIFO with NO connected writer must NOT block on open() past deadline
fifo_path = os.path.join(tmp, 'nowriter.fifo')
os.mkfifo(fifo_path)
proc_fifo = subprocess.Popen(
    [bmstat, 'UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=0.05', f'SAMPLES_FILE={fifo_path}'],
    stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
)
out_f, err_f = proc_fifo.communicate(timeout=0.5)
assert proc_fifo.returncode == 0, f"fifo rc={proc_fifo.returncode}, err={err_f}"
kv_fifo = dict(line.split('=', 1) for line in out_f.splitlines())
assert kv_fifo['SAMPLE_COUNT'] == '0'
assert kv_fifo['RAW_RATE'] == 'UNAVAILABLE'
assert kv_fifo['DEADLINE_REACHED'] == 'YES'
assert kv_fifo['STAT_STATUS'] == 'DEADLINE_STOP'

# Named FIFO WITHOUT deadline waits cleanly for a delayed writer to connect
fifo_delay = os.path.join(tmp, 'delayed.fifo')
os.mkfifo(fifo_delay)
wr_ok = [False]
def delayed_writer():
    time.sleep(0.05)
    deadline = time.monotonic() + 2.0
    while time.monotonic() < deadline:
        try:
            fd_w = os.open(fifo_delay, os.O_WRONLY | os.O_NONBLOCK)
        except OSError:
            time.sleep(0.01)
            continue
        try:
            os.write(fd_w, b'10:1\n')
            wr_ok[0] = True
        finally:
            os.close(fd_w)
        return
t_wr = threading.Thread(target=delayed_writer)
t_wr.start()
proc_d = subprocess.Popen(
    [bmstat, 'UNIT=TX', 'TIME_BASE=SEC', f'SAMPLES_FILE={fifo_delay}'],
    stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
)
out_d, err_d = proc_d.communicate(timeout=1.0)
t_wr.join(timeout=3.0)
assert not t_wr.is_alive(), "delayed writer thread did not finish within timeout"
assert wr_ok[0], "delayed writer failed to connect to reader"
assert proc_d.returncode == 0, f"delayed fifo rc={proc_d.returncode}, err={err_d}"
kv_d = dict(line.split('=', 1) for line in out_d.splitlines())
assert kv_d['SAMPLE_COUNT'] == '1' and kv_d['NUMERATOR'] == '10'

# __OS400__ build rejects unseekable/stalled pipe AND writerless FIFO under DEADLINE_SEC
r_fd3, w_fd3 = os.pipe()
proc_os = subprocess.Popen(
    [bmstat_os400, 'UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=0.05', 'SAMPLES_FILE=/dev/stdin'],
    stdin=r_fd3, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
)
os.close(r_fd3)
try:
    out_os, err_os = proc_os.communicate(timeout=0.5)
finally:
    os.close(w_fd3)
assert proc_os.returncode != 0
kv_os = dict(line.split('=', 1) for line in out_os.splitlines())
assert kv_os['ERROR_DETAIL'] == 'DEADLINE_UNSUPPORTED_STREAM'
assert kv_os['STAT_STATUS'] == 'INVALID'

proc_os_fifo = subprocess.Popen(
    [bmstat_os400, 'UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=0.05', f'SAMPLES_FILE={fifo_path}'],
    stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
)
out_osf, err_osf = proc_os_fifo.communicate(timeout=0.5)
assert proc_os_fifo.returncode != 0
kv_osf = dict(line.split('=', 1) for line in out_osf.splitlines())
assert kv_osf['ERROR_DETAIL'] == 'DEADLINE_UNSUPPORTED_STREAM'
assert kv_osf['STAT_STATUS'] == 'INVALID'

# Relative LIB/PIPE writerless FIFO passes OS/400 spelling but MUST fail closed before fopen
rel_lib_dir = os.path.join(tmp, 'LIB')
os.makedirs(rel_lib_dir, exist_ok=True)
os.mkfifo(os.path.join(rel_lib_dir, 'PIPE'))
proc_os_rel = subprocess.Popen(
    [bmstat_os400, 'UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=2', 'SAMPLES_FILE=LIB/PIPE'],
    cwd=tmp, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
)
out_osr, err_osr = proc_os_rel.communicate(timeout=0.5)
assert proc_os_rel.returncode != 0
kv_osr = dict(line.split('=', 1) for line in out_osr.splitlines())
assert kv_osr['ERROR_DETAIL'] == 'DEADLINE_UNSUPPORTED_STREAM'
assert kv_osr['STAT_STATUS'] == 'INVALID'

# (c) CLI order preserved: SAMPLE=1:1 before SAMPLES_FILE=20:1 with DEADLINE_SEC=1
f_20 = write_samples('twenty.txt', [(20, 1)])
kv_ord = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=1',
    'SAMPLE=1:1', f'SAMPLES_FILE={f_20}',
])
assert kv_ord['NUMERATOR'] == '1' and kv_ord['SAMPLE_COUNT'] == '1'

# Repeated SAMPLES_FILE reads both in order
f_a = write_samples('part_a.txt', [(500, 5), (510, 5)])
f_b = write_samples('part_b.txt', [(490, 5), (520, 5)])
kv_rep = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC', f'SAMPLES_FILE={f_a}', f'SAMPLES_FILE={f_b}',
])
assert kv_rep['SAMPLE_COUNT'] == '4' and kv_rep['NUMERATOR'] == '2020'

# (d) Overlong >255-byte comment WITH embedded NUL does NOT inject trailing tokens
long_nul_comment = os.path.join(tmp, 'long_nul_comment.txt')
with open(long_nul_comment, 'wb') as f:
    f.write(b'#\x00' + (b' ' * 253) + b'17:1\n50:1\n')
kv_lnc = run_stat(['UNIT=TX', 'TIME_BASE=SEC', f'SAMPLES_FILE={long_nul_comment}'])
assert kv_lnc['SAMPLE_COUNT'] == '1' and kv_lnc['NUMERATOR'] == '50'

# Embedded NUL in a data line is rejected fail-closed
nul_data = os.path.join(tmp, 'nul_data.txt')
with open(nul_data, 'wb') as f:
    f.write(b'50\x00:1\n')
kv_nd = run_stat(['UNIT=TX', 'TIME_BASE=SEC', f'SAMPLES_FILE={nul_data}'], expect_rc=1)
assert kv_nd['ERROR_DETAIL'] == 'EMBEDDED_NUL'

# Overlong >255-byte data line rejected with LINE_TOO_LONG
long_data = os.path.join(tmp, 'long_data.txt')
with open(long_data, 'w') as f:
    f.write('50:1' + (' ' * 260) + '\n')
kv_ld = run_stat(
    ['UNIT=TX', 'TIME_BASE=SEC', f'SAMPLES_FILE={long_data}'],
    expect_rc=1,
)
assert kv_ld['ERROR_DETAIL'] == 'LINE_TOO_LONG'

# --- Test 11: Deadline-stop with unmet precision & sequential early-stop ---
noisy_stream = write_samples(
    'noisy20.txt',
    [(100 if i % 2 == 0 else 900, 5) for i in range(20)],
)
kv_dl = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC', f'SAMPLES_FILE={noisy_stream}',
    'DEADLINE_SEC=30', 'MIN_STEADY_SEC=15', 'TARGET_CI_PCT=10', 'CORR_CHECK=NO',
])
assert kv_dl['SAMPLE_COUNT'] == '6'
assert_close(kv_dl['ELAPSED_SEC'], 30.0, 1e-6, 'dl_elapsed')
assert kv_dl['DEADLINE_REACHED'] == 'YES'
assert kv_dl['STOP_REASON'] == 'DEADLINE_REACHED'
assert kv_dl['PRECISION_STATUS'] == 'UNMET'
assert kv_dl['STAT_STATUS'] == 'DEADLINE_STOP'

steady_stream = write_samples(
    'steady20.txt',
    [(500 + (i % 3 - 1) * 5, 5) for i in range(20)],
)
kv_early = run_stat([
    'UNIT=TX', 'TIME_BASE=SEC', f'SAMPLES_FILE={steady_stream}',
    'DEADLINE_SEC=100', 'MIN_STEADY_SEC=30', 'TARGET_CI_PCT=10',
    'EARLY_STOP=YES', 'CORR_CHECK=NO',
])
assert kv_early['SAMPLE_COUNT'] == '6'
assert_close(kv_early['ELAPSED_SEC'], 30.0, 1e-6, 'early_elapsed')
assert kv_early['DEADLINE_REACHED'] == 'NO'
assert kv_early['METHOD'] == 'STUDENT_T_SEQUENTIAL'
assert kv_early['STOP_REASON'] == 'PRECISION_MET'
assert kv_early['PRECISION_STATUS'] == 'MET'
assert kv_early['STAT_STATUS'] == 'OK'

# Monte Carlo sequential validity check (200 trials, seed 885, N(1000, 80^2))
import random
rng = random.Random(885)
covered_seq = 0
n_trials = 200
for _ in range(n_trials):
    buckets = ';'.join(f'{max(1, round(rng.gauss(1000, 80)))}:10' for _ in range(12))
    kv_mc = run_stat([
        'UNIT=TX', 'TIME_BASE=SEC', 'DEADLINE_SEC=120', 'MIN_STEADY_SEC=30',
        'EARLY_STOP=YES', 'CORR_CHECK=NO', f'SAMPLES={buckets}',
    ])
    assert kv_mc['UNCERTAINTY_STATUS'] == 'AVAILABLE'
    if float(kv_mc['CI_LOW']) <= 100.0 <= float(kv_mc['CI_HIGH']):
        covered_seq += 1
assert covered_seq >= int(0.95 * n_trials), (
    f"sequential coverage {covered_seq}/{n_trials} < 95%"
)

print("All BMSTAT statistical, regression, and deadline-stop tests passed")
PY

# 5. Verify BMSTAT aborts via signal on closed stdout (matching BMHELLO/BMDISC).
abort_rc=0
(ulimit -c 0 2>/dev/null || :; "$tmp/bmstat" MODE=RATE UNIT=TX TIME_BASE=SEC NUMERATOR=10 DENOMINATOR=2 >&-) 2>/dev/null || abort_rc=$?
if [ "$abort_rc" -le 128 ]; then
    echo "expected BMSTAT to abort via signal on closed stdout (got rc=$abort_rc)" >&2
    exit 1
fi

echo 'Portable suite statistical engine tests passed (live OS/400 target execution separate)'
