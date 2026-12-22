#!/bin/sh
# Host-side C89 build, static REXX, and binary fixture tests for BMDISC.
# Live OS/400 target execution of BMDISC is qualified separately on target.
set -eu

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

for path in suite/c/BMDISC.C suite/rexx/BMDISC.REX suite/rexx/BMBUILD.REX suite/README.md; do
    test -f "$path" || {
        echo "missing discovery suite file: $path" >&2
        exit 1
    }
done

# 1. Strict ANSI C89 compilation (host + __OS400__ syntax check, no QSYSINC/C99).
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic \
    -o "$tmp/bmdisc" suite/c/BMDISC.C
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic \
    -Wno-unknown-pragmas -D__OS400__ -fsyntax-only suite/c/BMDISC.C

if grep -Eq 'QSYSINC|long[[:space:]]+long|//' suite/c/BMDISC.C; then
    echo "BMDISC.C contains disallowed QSYSINC, long long, or // comment" >&2
    exit 1
fi

# 2. Source width (<=100 cols, no tabs) and EBCDIC/CCSID-invariant REXX checks.
awk '
  /\t/ { print FILENAME ":" FNR ": tab in portable source"; bad=1 }
  length($0) > 100 {
    print FILENAME ":" FNR ": exceeds portable source width"; bad=1
  }
  END { exit bad }
' suite/c/BMDISC.C suite/rexx/BMDISC.REX suite/rexx/BMBUILD.REX

awk '
  /[][\\|$#@{}!^~`]/ {
    print FILENAME ":" FNR ": CCSID-variant character in REXX"; bad=1
  }
  /exit[[:space:]]+rc([^0-9A-Za-z_]|$)/ {
    print FILENAME ":" FNR ": non-numeric exit rc in REXX"; bad=1
  }
  END { exit bad }
' suite/rexx/BMDISC.REX suite/rexx/BMBUILD.REX

# 3. Static checks for BMDISC.REX (strict digits, POOL_ID, THREADS_OVERRIDE).
grep -q 'lib = strip(lib)' suite/rexx/BMDISC.REX
grep -q 'release = strip(release)' suite/rexx/BMDISC.REX
grep -q 'extra = strip(extra)' suite/rexx/BMDISC.REX
grep -q "if extra <> '' then do" suite/rexx/BMDISC.REX
grep -q "digits = '0123456789'" suite/rexx/BMDISC.REX
grep -q 'verify(pool_req, digits)' suite/rexx/BMDISC.REX
grep -q 'verify(actlvl_req, digits)' suite/rexx/BMDISC.REX
grep -q 'verify(pool_id, digits)' suite/rexx/BMDISC.REX
grep -q 'verify(threads_ovr, digits)' suite/rexx/BMDISC.REX
grep -q 'POOL_ID=' suite/rexx/BMDISC.REX
grep -q 'THREADS_OVERRIDE=' suite/rexx/BMDISC.REX
grep -q 'CHKOBJ OBJ(.lib./BMDISC) OBJTYPE(\*PGM)' suite/rexx/BMDISC.REX
grep -q 'CALL PGM(.lib./BMDISC) PARM(' suite/rexx/BMDISC.REX
grep -q 'DISCOVERY STATUS=FAILED' suite/rexx/BMDISC.REX
grep -q 'DISCOVERY STATUS=SUCCESS' suite/rexx/BMDISC.REX
if grep -q "datatype(" suite/rexx/BMDISC.REX; then
    echo "BMDISC.REX must use verify(..., digits) rather than signed datatype('W')" >&2
    exit 1
fi
if grep -Eiq 'CHGSYSVAL|CHGSHRPOOL|CHGSBSD' suite/rexx/BMDISC.REX suite/c/BMDISC.C; then
    echo "discovery code must never alter global tuning" >&2
    exit 1
fi

# Verify BMBUILD.REX builds BMDISC with full fail-closed checks.
awk '
  /CHKOBJ OBJ\(.*QCSRC\) OBJTYPE\(\*FILE\) MBR\(BMDISC\)/ {
    src_chk = NR; state = "src_chk"
  }
  /CHKOBJ OBJ\(.*BMDISC\) OBJTYPE\(\*PGM\)/ {
    if (!compile) {
      pre_chk = NR; state = "pre_chk"
    } else {
      post_chk = NR; state = "post_chk"
    }
  }
  /DLTPGM PGM\(.*BMDISC\)/ && state == "pre_chk" {
    dlt = NR; state = "dlt"
  }
  /rc <> .CPF9801./ && state == "dlt_done" {
    notfound_guard = NR; state = "notfound_guard"
  }
  /CRTBNDC PGM\(.*BMDISC\)/ {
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
  /BUILD OBJECT=.*\/BMDISC TYPE=\*PGM/ { obj_out = NR }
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
      print "BMBUILD.REX failed static BMDISC guard/order verification" > "/dev/stderr"
      exit 1
    }
  }
' suite/rexx/BMBUILD.REX

# 4. Binary fixture tests covering all 4 SUITE acceptance criteria.
python3 - "$tmp/bmdisc" "$tmp" <<'PY'
import os
import struct
import subprocess
import sys

bmdisc = sys.argv[1]
tmp = sys.argv[2]

def pad10(s):
    return s.encode('ascii').ljust(10, b' ')[:10]

def make_ssts0200(bytes_avail=68, bytes_ret=68, cpu_tenths=254,
                  main_stg_32=0, proc_cap=0, num_procs=0,
                  main_stg_64=0, sys_name="AS400SYS", actual_len=None):
    size = max(bytes_ret, 68) if actual_len is None else actual_len
    buf = bytearray(max(size, 148))
    struct.pack_into('>II', buf, 0, bytes_avail, bytes_ret)
    buf[16:24] = sys_name.encode('ascii').ljust(8, b' ')[:8]
    struct.pack_into('>I', buf, 32, cpu_tenths & 0xFFFFFFFF)
    if len(buf) >= 100:
        struct.pack_into('>I', buf, 72, main_stg_32 & 0xFFFFFFFF)
        struct.pack_into('>I', buf, 88, proc_cap & 0xFFFFFFFF)
        struct.pack_into('>I', buf, 96, num_procs & 0xFFFFFFFF)
    if len(buf) >= 148:
        # IBM SSTS0200 Main_Storage_Size_Long is at bytes 140..147.
        struct.pack_into('>Q', buf, 140, main_stg_64)
    return bytes(buf[:size])

def make_pool(pool_id, size_kb, actlvl, pool_name, sbs="", sbslib="",
              paging="*FIXED", db_faults=0, nondb_faults=0, stride=84,
              size_long=0):
    e = bytearray(stride)
    struct.pack_into('>IIIIIIII', e, 0,
                     pool_id & 0xFFFFFFFF, size_kb & 0xFFFFFFFF, 0,
                     actlvl & 0xFFFFFFFF, db_faults & 0xFFFFFFFF, 0,
                     nondb_faults & 0xFFFFFFFF, 0)
    e[44:54] = pad10(pool_name)
    e[54:64] = pad10(sbs)
    e[64:74] = pad10(sbslib)
    e[74:84] = pad10(paging)
    if stride >= 96:
        # IBM SSTS0300 Pool_Size_Long is 8 bytes at entry offsets 88..95.
        struct.pack_into('>Q', e, 88, size_long)
    return bytes(e)

def make_ssts0300(pools, off_pools=44, stride=84,
                  bytes_avail=None, bytes_ret=None,
                  num_pools_hdr=None, actual_len=None):
    total_len = off_pools + len(pools) * stride
    if bytes_avail is None:
        bytes_avail = total_len
    if bytes_ret is None:
        bytes_ret = total_len
    if num_pools_hdr is None:
        num_pools_hdr = len(pools)
    buf = bytearray(max(total_len, 44))
    struct.pack_into('>II', buf, 0, bytes_avail, bytes_ret)
    struct.pack_into('>III', buf, 32, num_pools_hdr, off_pools, stride)
    for i, p in enumerate(pools):
        pos = off_pools + i * stride
        buf[pos:pos + len(p)] = p
    if actual_len is not None:
        return bytes(buf[:actual_len])
    return bytes(buf[:total_len])

def make_qwcrsval(entries):
    n = len(entries)
    off = 4 + 4 * n
    offsets = []
    chunks = []
    for name, dtype, status, val in entries:
        offsets.append(off)
        if dtype == 'B':
            data = struct.pack('>I', val & 0xFFFFFFFF)
        else:
            data = val.encode('ascii')
        hdr = (pad10(name) + dtype.encode('ascii') + status.encode('ascii') +
               struct.pack('>I', len(data)))
        chunks.append(hdr + data)
        off += len(hdr) + len(data)
    out = bytearray(struct.pack('>I', n))
    for o in offsets:
        out.extend(struct.pack('>I', o))
    for c in chunks:
        out.extend(c)
    return bytes(out)

def write_bin(name, data):
    p = os.path.join(tmp, name)
    with open(p, 'wb') as f:
        f.write(data)
    return p

def run_disc(args, expect_rc=0):
    res = subprocess.run([bmdisc] + args, capture_output=True, text=True)
    if res.returncode != expect_rc:
        raise AssertionError(
            f"rc={res.returncode} != {expect_rc} for {args}\nstdout:\n{res.stdout}\nstderr:\n{res.stderr}"
        )
    kv = {}
    for line in res.stdout.splitlines():
        assert '=' in line, f"non-KV line: {line!r}"
        k, v = line.split('=', 1)
        kv[k] = v
    return kv

# --- Test 1: V3R2M0 AS400SYS-like (68B SSTS0200, 84B SSTS0300, QWCRSVAL) ---
f_s2_v3r2 = write_bin('s2_v3r2.bin', make_ssts0200(68, 68, cpu_tenths=254))
f_s3_v3r2 = write_bin('s3_v3r2.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE', db_faults=12, nondb_faults=34),
    make_pool(2, 12288, 10, '*BASE', db_faults=56, nondb_faults=78),
]))
# IBM QWCRSVAL QMAXACTLVL uses 32767 for *NOMAX.
f_sv_v3r2 = write_bin('sv_v3r2.bin', make_qwcrsval([
    ('QMODEL', 'C', ' ', '200 '),
    ('QPFRADJ', 'C', ' ', '0'),
    ('QMAXACTLVL', 'B', ' ', 32767),
    ('QBASPOOL', 'B', ' ', 500),
]))
kv = run_disc([
    'RELEASE=V3R2M0',
    f'SSTS0200_FILE={f_s2_v3r2}',
    f'SSTS0300_FILE={f_s3_v3r2}',
    f'SYSVAL_FILE={f_sv_v3r2}',
], expect_rc=0)
assert kv['INPUT_MODE'] == 'FIXTURE'
assert kv['DISCOVERY_STATUS'] == 'OK'
assert kv['SYSVAL_AVAIL'] == 'AVAILABLE'
assert kv['OS_RELEASE'] == 'V3R2M0'
assert kv['ARCH'] == 'CISC_IMPI' and kv['ARCH_SRC'] == 'RELEASE_TABLE'
assert kv['MODEL'] == '200' and kv['MODEL_SRC'] == 'FIXTURE_QWCRSVAL'
assert kv['MAIN_STG_KB'] == '16384' and kv['MAIN_STG_SRC'] == 'FIXTURE_SSTS0300_POOL_SUM'
assert kv['MAIN_STG_EXACT'] == 'YES'
assert kv['THREADS'] == '1' and kv['THREADS_SRC'] == 'FALLBACK_1' and kv['THREADS_AVAIL'] == 'FALLBACK'
assert kv['PROC_CAP'] == 'UNAVAILABLE' and kv['FAC_PROC_CAP'] == 'UNAVAILABLE'
assert kv['FAC_PROC_COUNT'] == 'UNAVAILABLE'
assert kv['CPU_PCT'] == '25.4' and kv['CPU_PCT_SRC'] == 'FIXTURE_SSTS0200'
assert kv['QPFRADJ'] == '0' and kv['QPFRADJ_SRC'] == 'FIXTURE_QWCRSVAL'
assert kv['QMAXACTLVL'] == '*NOMAX' and kv['QBASPOOL'] == '500' and kv['QBASPOOL_EXACT'] == 'YES'
assert kv['POOL_GRANT_KB'] == '12288' and kv['POOL_GRANT_SRC'] == 'FIXTURE_SSTS0300'
assert kv['POOL_DB_FAULT_RATE_TENTHS'] == '56' and kv['POOL_DB_FAULTS_SEC'] == '5.6'
assert kv['SYS_DB_FAULT_RATE_TENTHS'] == '68' and kv['SYS_DB_FAULTS_SEC'] == '6.8'
assert kv['SYS_NONDB_FAULT_RATE_TENTHS'] == '112' and kv['SYS_NONDB_FAULTS_SEC'] == '11.2'

# --- Test 2: V2R3M0 and V4R4M0 POWER (QPRCFEAT + THREADS_OVERRIDE) ---
f_s3_v2r3 = write_bin('s3_v2r3.bin', make_ssts0300([
    make_pool(1, 3072, 1, '*MACHINE'),
    make_pool(2, 5120, 4, '*BASE'),
]))
kv = run_disc([
    'RELEASE=V2R3M0', 'QMODEL=P02', 'QPFRADJ=1', 'QMAXACTLVL=16', 'QBASPOOL=512',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_v2r3}',
], expect_rc=0)
assert kv['ARCH'] == 'CISC_IMPI' and kv['MAIN_STG_KB'] == '8192' and kv['MODEL'] == 'P02'
assert kv['QPFRADJ'] == '1' and kv['QMAXACTLVL'] == '16' and kv['QBASPOOL'] == '512'

f_sv_v4r4 = write_bin('sv_v4r4.bin', make_qwcrsval([
    ('QMODEL', 'C', ' ', '720 '),
    ('QPFRADJ', 'C', ' ', '0'),
    ('QMAXACTLVL', 'B', ' ', 32767),
    ('QBASPOOL', 'B', ' ', 1024),
    ('QPRCFEAT', 'C', ' ', '206B'),
]))
kv = run_disc([
    'RELEASE=V4R4M0',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_v3r2}',
    f'SYSVAL_FILE={f_sv_v4r4}',
], expect_rc=0)
assert kv['ARCH'] == 'POWER'
assert kv['PRCFEAT'] == '206B' and kv['PRCFEAT_SRC'] == 'FIXTURE_QWCRSVAL'
assert kv['PRCFEAT_AVAIL'] == 'AVAILABLE'
assert kv['PRCFEAT_NOTE'] == 'FEATURE_CODE_ONLY_NO_THREAD_INFERENCE'
assert kv['THREADS'] == '1' and kv['THREADS_SRC'] == 'FALLBACK_1'

kv = run_disc([
    'RELEASE=V4R4M0', 'QPFRADJ=0', 'THREADS_OVERRIDE=4',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_v3r2}',
], expect_rc=0)
assert kv['THREADS'] == '4' and kv['THREADS_SRC'] == 'PARAM_OVERRIDE' and kv['THREADS_AVAIL'] == 'OVERRIDE'

# --- Test 3: V5R2M0 (>=100B SSTS0200 + extended SSTS0300 offset=64 stride=128) ---
f_s2_v5r2 = write_bin('s2_v5r2.bin', make_ssts0200(
    bytes_avail=132, bytes_ret=132, cpu_tenths=123,
    main_stg_32=1048576, proc_cap=450, num_procs=8,
))
f_s3_ext = write_bin('s3_ext.bin', make_ssts0300([
    make_pool(1, 262144, 1, '*MACHINE', stride=128),
    make_pool(2, 524288, 32, '*BASE', stride=128),
    make_pool(3, 262144, 8, 'DBPOOL', sbs='DBPOOL', sbslib='DSKBENCH', paging='*FIXED', stride=128),
], off_pools=64, stride=128))
kv = run_disc([
    'RELEASE=V5R2M0', 'QPFRADJ=2',
    'POOL_REQ_KB=262144', 'ACTLVL_REQ=8', 'POOL_SBS=DBPOOL',
    'POOL_SBSLIB=DSKBENCH', 'POOL_PAGING=*FIXED',
    f'SSTS0200_FILE={f_s2_v5r2}', f'SSTS0300_FILE={f_s3_ext}',
], expect_rc=0)
assert kv['DISCOVERY_STATUS'] == 'OK'
assert kv['THREADS'] == '8' and kv['THREADS_SRC'] == 'FIXTURE_SSTS0200_NUM_PROC'
assert kv['FAC_PROC_COUNT'] == 'AVAILABLE'
assert kv['PROC_CAP'] == '4.50' and kv['PROC_CAP_SRC'] == 'FIXTURE_SSTS0200'
assert kv['FAC_SSTS0200'] == 'EXTENDED_V5R2' and kv['SSTS0300_POOL_STRIDE'] == '128'
assert kv['QPFRADJ_NOTE'] == 'IPL_AND_DYNAMIC_ADJUST_SHARED_ONLY'
assert kv['POOL_MATCH_STATUS'] == 'MATCHED' and kv['POOL_EFFECTIVE_MATCH'] == 'MATCH'

# Verify QPFRADJ=3 note distinct from QPFRADJ=2 and QBASPOOL_EXACT=NO at 0x7FFFFFFF
kv = run_disc([
    'RELEASE=V5R2M0', 'QPFRADJ=3', 'QBASPOOL=2147483647',
    f'SSTS0200_FILE={f_s2_v5r2}', f'SSTS0300_FILE={f_s3_ext}',
], expect_rc=0)
assert kv['QPFRADJ_NOTE'] == 'DYNAMIC_ADJUST_SHARED_ONLY'
assert kv['QBASPOOL'] == '2147483647' and kv['QBASPOOL_EXACT'] == 'NO'

# --- Test 4: Exact 148B SSTS0200 long storage, >=96B SSTS0300 Pool_Size_Long, saturation ---
# 4a: Exact 148-byte SSTS0200 with Main_Storage_Size_Long at offset 140..147
f_s2_148 = write_bin('s2_148.bin', make_ssts0200(
    bytes_avail=148, bytes_ret=148, cpu_tenths=50,
    main_stg_32=0x7FFFFFFF, proc_cap=1600, num_procs=32,
    main_stg_64=1099511627776, actual_len=148,
))
kv = run_disc([
    'RELEASE=V5R2M0', 'QPFRADJ=0',
    f'SSTS0200_FILE={f_s2_148}', 'SSTS0300_ERR=CPF9898',
], expect_rc=1)
assert kv['DISCOVERY_STATUS'] == 'FAILED'
assert kv['MAIN_STG_KB'] == '1099511627776'
assert kv['MAIN_STG_SRC'] == 'FIXTURE_SSTS0200_LONG' and kv['MAIN_STG_EXACT'] == 'YES'

# 4b: 148-byte SSTS0200 where offset 140 is 0 -> must use 32-bit provenance, NOT LONG!
f_s2_148_zero = write_bin('s2_148_zero.bin', make_ssts0200(
    bytes_avail=148, bytes_ret=148, cpu_tenths=50,
    main_stg_32=524288, proc_cap=400, num_procs=4,
    main_stg_64=0, actual_len=148,
))
kv = run_disc([
    'RELEASE=V5R2M0', 'QPFRADJ=0',
    f'SSTS0200_FILE={f_s2_148_zero}', 'SSTS0300_ERR=CPF9898',
], expect_rc=1)
assert kv['MAIN_STG_KB'] == '524288' and kv['MAIN_STG_SRC'] == 'FIXTURE_SSTS0200_MAIN_STG'

# 4c: Conforming >=96-byte SSTS0300 entries with 0x7FFFFFFF short + 8-byte Pool_Size_Long
# 3 TiB (3221225472 KiB) + 4 TiB (4294967296 KiB) = 7516192768 KiB (7 TiB)
f_s3_long = write_bin('s3_long.bin', make_ssts0300([
    make_pool(1, 0x7FFFFFFF, 1, '*MACHINE', db_faults=2000000000, nondb_faults=1500000000,
              stride=96, size_long=4294967296),
    make_pool(2, 0x7FFFFFFF, 64, '*BASE', db_faults=2000000000, nondb_faults=1500000000,
              stride=96, size_long=3221225472),
], stride=96))
kv = run_disc([
    'RELEASE=V5R2M0', 'QPFRADJ=0', 'POOL_REQ_KB=3221225472', 'ACTLVL_REQ=64',
    f'SSTS0200_FILE={f_s2_v5r2}', f'SSTS0300_FILE={f_s3_long}',
], expect_rc=0)
assert kv['MAIN_STG_KB'] == '7516192768' and kv['MAIN_STG_EXACT'] == 'YES'
assert kv['POOL_GRANT_KB'] == '3221225472' and kv['POOL_GRANT_EXACT'] == 'YES'
assert kv['POOL_SIZE_MATCH'] == 'MATCH'
assert kv['SYS_DB_FAULT_RATE_TENTHS'] == '4000000000' and kv['SYS_DB_FAULTS_SEC'] == '400000000.0'

# 4d: Saturated 84-byte entry (0x7FFFFFFF without Pool_Size_Long) marks EXACT=NO,
# propagates INDETERMINATE for req >= 2147483647, MISMATCH for req < 2147483647,
# and prefers 148-byte SSTS0200_LONG for MAIN_STG_KB when available.
f_s3_sat = write_bin('s3_sat.bin', make_ssts0300([
    make_pool(1, 0x7FFFFFFF, 1, '*MACHINE', stride=84),
    make_pool(2, 0x7FFFFFFF, 64, '*BASE', stride=84),
], stride=84))
for sat_req in ('2147483647', '3221225472'):
    kv = run_disc([
        'RELEASE=V5R2M0', 'QPFRADJ=0', f'POOL_REQ_KB={sat_req}',
        f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_sat}',
    ], expect_rc=0)
    assert kv['MAIN_STG_EXACT'] == 'NO' and kv['POOL_GRANT_EXACT'] == 'NO'
    assert kv['POOL_SIZE_MATCH'] == 'INDETERMINATE'
    assert kv['POOL_EFFECTIVE_MATCH'] == 'INDETERMINATE'

kv = run_disc([
    'RELEASE=V5R2M0', 'QPFRADJ=0', 'POOL_REQ_KB=1048576',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_sat}',
], expect_rc=0)
assert kv['POOL_GRANT_EXACT'] == 'NO' and kv['POOL_SIZE_MATCH'] == 'MISMATCH'
assert kv['POOL_EFFECTIVE_MATCH'] == 'MISMATCH'

kv = run_disc([
    'RELEASE=V5R2M0', 'QPFRADJ=0',
    f'SSTS0200_FILE={f_s2_148}', f'SSTS0300_FILE={f_s3_sat}',
], expect_rc=0)
assert kv['MAIN_STG_KB'] == '1099511627776'
assert kv['MAIN_STG_SRC'] == 'FIXTURE_SSTS0200_LONG' and kv['MAIN_STG_EXACT'] == 'YES'

# 4e: Unsigned BINARY(8) with bit-63 set (0x8000000000000000) accepted cleanly,
# and true 64-bit sum overflow (> UINT64_MAX) sets MAIN_STG_AVAIL=OVERFLOW + FAILED.
f_s2_u64 = write_bin('s2_u64.bin', make_ssts0200(
    bytes_avail=148, bytes_ret=148, cpu_tenths=50,
    main_stg_32=0x7FFFFFFF, proc_cap=1600, num_procs=32,
    main_stg_64=0x8000000000000000, actual_len=148,
))
kv = run_disc([
    'RELEASE=V5R2M0', 'QPFRADJ=0',
    f'SSTS0200_FILE={f_s2_u64}', 'SSTS0300_ERR=CPF9898',
], expect_rc=1)
assert kv['MAIN_STG_KB'] == '9223372036854775808' and kv['MAIN_STG_SRC'] == 'FIXTURE_SSTS0200_LONG'

f_s3_u64 = write_bin('s3_u64.bin', make_ssts0300([
    make_pool(1, 0x7FFFFFFF, 1, '*MACHINE', stride=96, size_long=0x8000000000000000),
    make_pool(2, 1024, 10, '*BASE', stride=96, size_long=1024),
], stride=96))
kv = run_disc([
    'RELEASE=V5R2M0', 'QPFRADJ=0',
    f'SSTS0200_FILE={f_s2_v5r2}', f'SSTS0300_FILE={f_s3_u64}',
], expect_rc=0)
assert kv['MAIN_STG_KB'] == '9223372036854776832' and kv['MAIN_STG_AVAIL'] == 'AVAILABLE'

f_s3_u64_ovf = write_bin('s3_u64_ovf.bin', make_ssts0300([
    make_pool(1, 0x7FFFFFFF, 1, '*MACHINE', stride=96, size_long=0x9000000000000000),
    make_pool(2, 0x7FFFFFFF, 10, '*BASE', stride=96, size_long=0x9000000000000000),
], stride=96))
kv = run_disc([
    'RELEASE=V5R2M0', 'QPFRADJ=0',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_u64_ovf}',
], expect_rc=1)
assert kv['MAIN_STG_AVAIL'] == 'OVERFLOW' and kv['DISCOVERY_STATUS'] == 'FAILED'

# --- Test 5: Signed BINARY(4) negative value rejection ---
f_s2_neg = write_bin('s2_neg.bin', make_ssts0200(
    bytes_avail=132, bytes_ret=132, cpu_tenths=0xFFFFFFFF,
    main_stg_32=0xFFFFFFFF, proc_cap=0xFFFFFFFF, num_procs=0xFFFFFFFF,
))
kv = run_disc([
    'RELEASE=V5R2M0', 'QPFRADJ=0',
    f'SSTS0200_FILE={f_s2_neg}', f'SSTS0300_FILE={f_s3_v3r2}',
], expect_rc=0)
assert kv['CPU_PCT'] == 'UNAVAILABLE' and kv['PROC_CAP'] == 'UNAVAILABLE'
assert kv['THREADS'] == '1' and kv['THREADS_SRC'] == 'FALLBACK_1' and kv['THREADS_AVAIL'] == 'FALLBACK'

# Negative Bytes_Available (-1 = 0xFFFFFFFF) in SSTS0200 -> immediate MALFORMED
f_s2_negavail = write_bin('s2_negavail.bin', make_ssts0200(
    bytes_avail=0xFFFFFFFF, bytes_ret=100, cpu_tenths=254,
    main_stg_32=65536, proc_cap=100, num_procs=4, actual_len=100,
))
kv = run_disc([
    'RELEASE=V5R2M0', 'QPFRADJ=0',
    f'SSTS0200_FILE={f_s2_negavail}', f'SSTS0300_FILE={f_s3_v3r2}',
], expect_rc=0)
assert kv['FAC_SSTS0200'] == 'MALFORMED' and kv['CPU_PCT'] == 'UNAVAILABLE'
assert kv['THREADS'] == '1' and kv['THREADS_SRC'] == 'FALLBACK_1'

# Negative fault rate in SSTS0300 -> FAC_POOL_COUNTERS=UNAVAILABLE
f_s3_negrate = write_bin('s3_negrate.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE', db_faults=10),
    make_pool(2, 12288, 10, '*BASE', db_faults=0xFFFFFFFF),
]))
kv = run_disc([
    'RELEASE=V3R2M0', 'QPFRADJ=0',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_negrate}',
], expect_rc=0)
assert kv['FAC_POOL_COUNTERS'] == 'UNAVAILABLE'
assert kv['POOL_DB_FAULTS_SEC'] == 'UNAVAILABLE' and kv['SYS_DB_FAULTS_SEC'] == 'UNAVAILABLE'

# Negative Pool_Size (0x80000000) in 84-byte entry -> MALFORMED / FAILED
f_s3_negsz = write_bin('s3_negsz.bin', make_ssts0300([
    make_pool(1, 0x80000000, 1, '*MACHINE', stride=84),
], stride=84))
kv = run_disc([
    'RELEASE=V3R2M0', 'QPFRADJ=0',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_negsz}',
], expect_rc=1)
assert kv['FAC_SSTS0300'] == 'MALFORMED' and kv['DISCOVERY_STATUS'] == 'FAILED'

# --- Test 6: QWCRSVAL per-name type/width validation & atomic rollback ---
# 6a: Incompatible types (binary QPFRADJ/QMODEL, char QMAXACTLVL/QBASPOOL) rejected
f_sv_badtype = write_bin('sv_badtype.bin', make_qwcrsval([
    ('QMODEL', 'B', ' ', 200),
    ('QPFRADJ', 'B', ' ', 0),
    ('QMAXACTLVL', 'C', ' ', '16'),
    ('QBASPOOL', 'C', ' ', '500'),
]))
kv = run_disc([
    'RELEASE=V3R2M0',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_v3r2}',
    f'SYSVAL_FILE={f_sv_badtype}',
], expect_rc=0)
assert kv['SYSVAL_AVAIL'] == 'AVAILABLE'
assert kv['MODEL'] == 'UNAVAILABLE' and kv['QPFRADJ'] == 'UNAVAILABLE'
assert kv['QMAXACTLVL'] == 'UNAVAILABLE' and kv['QBASPOOL'] == 'UNAVAILABLE'
assert kv['DISCOVERY_STATUS'] == 'DEGRADED'

# 6b: Right-type, wrong-width char sysvals (2B QPFRADJ, 3B QMODEL, 5B QPRCFEAT) rejected
f_sv_badlen = write_bin('sv_badlen.bin', make_qwcrsval([
    ('QPFRADJ', 'C', ' ', '02'),
    ('QMODEL', 'C', ' ', '200'),
    ('QPRCFEAT', 'C', ' ', '2145A'),
]))
kv = run_disc([
    'RELEASE=V4R4M0',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_v3r2}',
    f'SYSVAL_FILE={f_sv_badlen}',
], expect_rc=0)
assert kv['SYSVAL_AVAIL'] == 'AVAILABLE'
assert kv['QPFRADJ'] == 'UNAVAILABLE' and kv['MODEL'] == 'UNAVAILABLE'
assert kv['PRCFEAT'] == 'UNAVAILABLE'

# 6c: SYSVAL_FILE takes precedence over synthetic PARAM on host
kv = run_disc([
    'RELEASE=V3R2M0', 'QPFRADJ=3',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_v3r2}',
    f'SYSVAL_FILE={f_sv_v3r2}',
], expect_rc=0)
assert kv['QPFRADJ'] == '0' and kv['QPFRADJ_SRC'] == 'FIXTURE_QWCRSVAL'

# 6d: Atomic rollback on structural corruption (OOB offset) and aliased/overlapping spans
good_sv = bytearray(make_qwcrsval([
    ('QMODEL', 'C', ' ', '200 '),
    ('QPFRADJ', 'C', ' ', '0'),
]))
struct.pack_into('>I', good_sv, 8, 9999)  # corrupt second entry offset
f_sv_corrupt = write_bin('sv_corrupt.bin', bytes(good_sv))
kv = run_disc([
    'RELEASE=V3R2M0',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_v3r2}',
    f'SYSVAL_FILE={f_sv_corrupt}',
], expect_rc=0)
assert kv['SYSVAL_AVAIL'] == 'FAILED'
assert kv['MODEL'] == 'UNAVAILABLE' and kv['QPFRADJ'] == 'UNAVAILABLE'
assert kv['DISCOVERY_STATUS'] == 'DEGRADED'

alias_sv = bytearray(make_qwcrsval([
    ('QPFRADJ', 'C', ' ', '0'),
    ('QMODEL', 'C', ' ', '200 '),
]))
first_off = struct.unpack_from('>I', alias_sv, 4)[0]
struct.pack_into('>I', alias_sv, 8, first_off)  # both slots alias QPFRADJ
f_sv_alias = write_bin('sv_alias.bin', bytes(alias_sv))
kv = run_disc([
    'RELEASE=V3R2M0',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_v3r2}',
    f'SYSVAL_FILE={f_sv_alias}',
], expect_rc=0)
assert kv['SYSVAL_AVAIL'] == 'FAILED' and kv['QPFRADJ'] == 'UNAVAILABLE'
assert kv['DISCOVERY_STATUS'] == 'DEGRADED'

# --- Test 7: Ambiguous multi-pool selection & POOL_ID disambiguation ---
f_s3_ambig = write_bin('s3_ambig.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE'),
    make_pool(2, 8192, 10, '*BASE'),
    make_pool(3, 2048, 2, 'POOL1', sbs='DBPOOL', sbslib='DSKBENCH', paging='*FIXED'),
    make_pool(4, 4096, 4, 'POOL2', sbs='DBPOOL', sbslib='DSKBENCH', paging='*FIXED'),
]))
kv = run_disc([
    'RELEASE=V3R2M0', 'QPFRADJ=0',
    'POOL_REQ_KB=4096', 'ACTLVL_REQ=4', 'POOL_SBS=DBPOOL', 'POOL_SBSLIB=DSKBENCH',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_ambig}',
], expect_rc=0)
assert kv['POOL_MATCH_STATUS'] == 'AMBIGUOUS' and kv['POOL_MATCH_COUNT'] == '2'
assert kv['POOL_GRANT_AVAIL'] == 'AMBIGUOUS' and kv['ACTLVL_GRANT_AVAIL'] == 'AMBIGUOUS'
assert kv['POOL_EFFECTIVE_MATCH'] == 'AMBIGUOUS'

kv = run_disc([
    'RELEASE=V3R2M0', 'QPFRADJ=0',
    'POOL_REQ_KB=4096', 'ACTLVL_REQ=4', 'POOL_SBS=DBPOOL',
    'POOL_SBSLIB=DSKBENCH', 'POOL_ID=4',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_ambig}',
], expect_rc=0)
assert kv['POOL_MATCH_STATUS'] == 'MATCHED' and kv['POOL_MATCH_COUNT'] == '1'
assert kv['POOL_ID'] == '4' and kv['POOL_GRANT_KB'] == '4096'
assert kv['POOL_EFFECTIVE_MATCH'] == 'MATCH'

# --- Test 8: Requested vs. effective CLAMPED / MISMATCH / NOT_FOUND ---
kv = run_disc([
    'RELEASE=V5R2M0', 'QPFRADJ=0',
    'POOL_REQ_KB=524288', 'ACTLVL_REQ=16', 'POOL_SBS=DBPOOL',
    'POOL_SBSLIB=DSKBENCH', 'POOL_PAGING=*FIXED',
    f'SSTS0200_FILE={f_s2_v5r2}', f'SSTS0300_FILE={f_s3_ext}',
], expect_rc=0)
assert kv['POOL_SIZE_MATCH'] == 'CLAMPED' and kv['ACTLVL_MATCH'] == 'CLAMPED'
assert kv['POOL_EFFECTIVE_MATCH'] == 'MISMATCH'

kv = run_disc([
    'RELEASE=V5R2M0', 'QPFRADJ=0', 'POOL_SBS=NOSBS',
    f'SSTS0200_FILE={f_s2_v5r2}', f'SSTS0300_FILE={f_s3_ext}',
], expect_rc=0)
assert kv['POOL_MATCH_STATUS'] == 'NOT_FOUND' and kv['POOL_EFFECTIVE_MATCH'] == 'MISMATCH'

# 8b: Unavailable activity level (max_actlvl=-1) aggregate POOL_EFFECTIVE_MATCH semantics
f_s3_negact = write_bin('s3_negact.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE'),
    make_pool(2, 12288, 0xFFFFFFFF, '*BASE'),
]))
# (a) matching size + unavailable activity -> POOL_EFFECTIVE_MATCH=UNAVAILABLE
kv = run_disc([
    'RELEASE=V3R2M0', 'QPFRADJ=0', 'POOL_REQ_KB=12288', 'ACTLVL_REQ=4',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_negact}',
], expect_rc=0)
assert kv['POOL_SIZE_MATCH'] == 'MATCH' and kv['ACTLVL_MATCH'] == 'UNAVAILABLE'
assert kv['POOL_EFFECTIVE_MATCH'] == 'UNAVAILABLE'

# (b) saturated size (INDETERMINATE) + unavailable activity -> UNAVAILABLE (not MISMATCH)
f_s3_sat_negact = write_bin('s3_sat_negact.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE', stride=84),
    make_pool(2, 0x7FFFFFFF, 0xFFFFFFFF, '*BASE', stride=84),
], stride=84))
kv = run_disc([
    'RELEASE=V5R2M0', 'QPFRADJ=0', 'POOL_REQ_KB=2147483647', 'ACTLVL_REQ=4',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_sat_negact}',
], expect_rc=0)
assert kv['POOL_SIZE_MATCH'] == 'INDETERMINATE' and kv['ACTLVL_MATCH'] == 'UNAVAILABLE'
assert kv['POOL_EFFECTIVE_MATCH'] == 'UNAVAILABLE'

# (c) confirmed size clamp + unavailable activity -> MISMATCH
kv = run_disc([
    'RELEASE=V3R2M0', 'QPFRADJ=0', 'POOL_REQ_KB=16384', 'ACTLVL_REQ=4',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_negact}',
], expect_rc=0)
assert kv['POOL_SIZE_MATCH'] == 'CLAMPED' and kv['ACTLVL_MATCH'] == 'UNAVAILABLE'
assert kv['POOL_EFFECTIVE_MATCH'] == 'MISMATCH'

# 8c: POOL_PAGING-only on SSTS0300 failure -> POOL_EFFECTIVE_MATCH=UNAVAILABLE
kv = run_disc([
    'RELEASE=V3R2M0', 'QPFRADJ=0', 'POOL_PAGING=*FIXED',
    f'SSTS0200_FILE={f_s2_v3r2}', 'SSTS0300_ERR=CPF9898',
], expect_rc=1)
assert kv['POOL_PAGING_MATCH'] == 'UNAVAILABLE' and kv['POOL_EFFECTIVE_MATCH'] == 'UNAVAILABLE'

# 8d: Optional QPRCFEAT reply isolation (wrong-name QPFRADJ=0 cannot overwrite core QPFRADJ=2)
f_sv_core2 = write_bin('sv_core2.bin', make_qwcrsval([
    ('QMODEL', 'C', ' ', '720 '),
    ('QPFRADJ', 'C', ' ', '2'),
    ('QMAXACTLVL', 'B', ' ', 32767),
    ('QBASPOOL', 'B', ' ', 1024),
]))
f_pf_wrong = write_bin('pf_wrong.bin', make_qwcrsval([
    ('QPFRADJ', 'C', ' ', '0'),
]))
kv = run_disc([
    'RELEASE=V4R4M0',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_v3r2}',
    f'SYSVAL_FILE={f_sv_core2}', f'PRCFEAT_FILE={f_pf_wrong}',
], expect_rc=0)
assert kv['QPFRADJ'] == '2' and kv['QPFRADJ_SRC'] == 'FIXTURE_QWCRSVAL'
assert kv['PRCFEAT'] == 'UNAVAILABLE' and kv['PRCFEAT_AVAIL'] == 'UNAVAILABLE'

# --- Test 9: Truncated, malformed, and genuine 128-byte bad_off layouts ---
f_s2_trunc = write_bin('s2_trunc.bin', make_ssts0200(68, 40, actual_len=40))
kv = run_disc([
    'RELEASE=V3R2M0', 'QPFRADJ=0',
    f'SSTS0200_FILE={f_s2_trunc}', f'SSTS0300_FILE={f_s3_v3r2}',
], expect_rc=0)
assert kv['FAC_SSTS0200'] == 'TRUNCATED' and kv['THREADS_SRC'] == 'FALLBACK_1'
assert kv['DISCOVERY_STATUS'] == 'DEGRADED'

f_s3_trunc = write_bin('s3_trunc.bin', make_ssts0300(
    [make_pool(1, 4096, 1, '*MACHINE')], bytes_avail=212, bytes_ret=128
))
kv = run_disc([
    'RELEASE=V3R2M0', 'QPFRADJ=0',
    f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={f_s3_trunc}',
], expect_rc=1)
assert kv['FAC_SSTS0300'] == 'TRUNCATED' and kv['MAIN_STG_KB'] == 'UNAVAILABLE'
assert kv['DISCOVERY_STATUS'] == 'FAILED'

# Genuine 128-byte bad_off fixture: bytes_avail=128, bytes_ret=128, ONLY Offset_Pool_Info=20
bad_off_buf = bytearray(make_ssts0300([make_pool(1, 4096, 1, '*MACHINE')]))
assert len(bad_off_buf) == 128
struct.pack_into('>I', bad_off_buf, 36, 20)

for label, bad_data in [
    ('bad_off', bytes(bad_off_buf)),
    ('bad_stride', make_ssts0300([make_pool(1, 4096, 1, '*MACHINE', stride=60)], off_pools=44, stride=60)),
    ('zero_pools', make_ssts0300([], num_pools_hdr=0)),
    ('ovf_count', make_ssts0300([make_pool(1, 4096, 1, '*MACHINE')], num_pools_hdr=0xFFFFFFFF)),
    ('dup_pool_id', make_ssts0300([
        make_pool(1, 4096, 1, '*MACHINE'),
        make_pool(2, 8192, 10, '*BASE'),
        make_pool(2, 4096, 4, '*BASE'),
    ])),
]:
    fp = write_bin(f's3_{label}.bin', bad_data)
    kv = run_disc([
        'RELEASE=V3R2M0', 'QPFRADJ=0',
        f'SSTS0200_FILE={f_s2_v3r2}', f'SSTS0300_FILE={fp}',
    ], expect_rc=1)
    assert kv['FAC_SSTS0300'] == 'MALFORMED', f"{label}: got {kv['FAC_SSTS0300']}"
    assert kv['MAIN_STG_KB'] == 'UNAVAILABLE' and kv['DISCOVERY_STATUS'] == 'FAILED'

# --- Test 10: Signed '+1' rejected in C args, API error fallback, no invention ---
res_plus = subprocess.run([bmdisc, 'RELEASE=V3R2M0', 'POOL_REQ_KB=+1'],
                          capture_output=True, text=True)
assert res_plus.returncode != 0

kv = run_disc([
    'RELEASE=V3R2M0', 'QPFRADJ=0',
    'SSTS0200_ERR=CPF9898', f'SSTS0300_FILE={f_s3_v3r2}',
], expect_rc=0)
assert kv['FAC_SSTS0200'] == 'FAILED' and kv['FAC_SSTS0200_ERR'] == 'CPF9898'
assert kv['THREADS'] == '1' and kv['THREADS_SRC'] == 'FALLBACK_1' and kv['DISCOVERY_STATUS'] == 'DEGRADED'

kv = run_disc(['RELEASE=V3R2M0'], expect_rc=1)
assert kv['DISCOVERY_STATUS'] == 'FAILED' and kv['MAIN_STG_KB'] == 'UNAVAILABLE'

print("All BMDISC binary fixture tests passed")
PY

# 5. Verify BMDISC aborts via signal on closed stdout (matching BMHELLO guard).
abort_rc=0
(ulimit -c 0 2>/dev/null || :; "$tmp/bmdisc" RELEASE=V3R2M0 >&-) 2>/dev/null || abort_rc=$?
if [ "$abort_rc" -le 128 ]; then
    echo "expected BMDISC to abort via signal on closed stdout (got rc=$abort_rc)" >&2
    exit 1
fi

echo 'Portable suite capability discovery tests passed (live OS/400 target execution separate)'
