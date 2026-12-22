#!/bin/sh
# Host-side C89 build, static REXX, binary fixture, and executable REXX
# lifecycle harness tests for BMPOOL.
# Live OS/400 target execution of BMPOOL is qualified separately on target.
set -eu

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

for path in suite/c/BMPOOL.C suite/rexx/BMPOOL.REX suite/rexx/BMBUILD.REX suite/README.md; do
    test -f "$path" || {
        echo "missing pool suite file: $path" >&2
        exit 1
    }
done

# 1. Strict ANSI C89 compilation (host + __OS400__ syntax check, no QSYSINC/C99).
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic -Wshadow \
    -o "$tmp/bmpool" suite/c/BMPOOL.C
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic -Wshadow \
    -Wno-unknown-pragmas -D__OS400__ -fsyntax-only suite/c/BMPOOL.C

if grep -Eq 'QSYSINC|long[[:space:]]+long|//|stdint\.h|stdbool\.h|inttypes\.h' \
    suite/c/BMPOOL.C; then
    echo "BMPOOL.C contains disallowed header, long long, or // comment" >&2
    exit 1
fi

# 2. Source width (<=100 cols, no tabs) and EBCDIC/CCSID-invariant REXX checks.
awk '
  /\t/ { print FILENAME ":" FNR ": tab in portable source"; bad=1 }
  length($0) > 100 {
    print FILENAME ":" FNR ": exceeds portable source width"; bad=1
  }
  END { exit bad }
' suite/c/BMPOOL.C suite/rexx/BMPOOL.REX suite/rexx/BMBUILD.REX

awk '
  /[][\\|$#@{}!^~`]/ {
    print FILENAME ":" FNR ": CCSID-variant character in REXX"; bad=1
  }
  /exit[[:space:]]+rc([^0-9A-Za-z_]|$)/ {
    print FILENAME ":" FNR ": non-numeric exit rc in REXX"; bad=1
  }
  END { exit bad }
' suite/rexx/BMPOOL.REX suite/rexx/BMBUILD.REX

# 3. Static prohibitions & README/BMBUILD alignment checks.
if grep -q "datatype(" suite/rexx/BMPOOL.REX; then
    echo "BMPOOL.REX must use verify(..., digits) rather than datatype()" >&2
    exit 1
fi
if grep -Eq 'CPF1619|CLRJOBQ|HLDJOBQ|RLSJOBQ|OVRDBF FILE\(STDOUT\)' suite/rexx/BMPOOL.REX; then
    echo "BMPOOL.REX contains forbidden destructive/stream pattern" >&2
    exit 1
fi
if grep -Eiq 'CHGSYSVAL|CHGSHRPOOL' suite/rexx/BMPOOL.REX suite/c/BMPOOL.C; then
    echo "pool lifecycle must never alter QPFRADJ or shared pools" >&2
    exit 1
fi
if grep -Eq 'MAXJOBS\(1\)|MAXACT\(1\)' suite/rexx/BMPOOL.REX; then
    echo "BMPOOL.REX must not retain single-worker laboratory ceilings" >&2
    exit 1
fi

grep -q 'MBR(BMPOOL) SRCTYPE(C)' suite/README.md
grep -q 'MBR(BMPOOL) SRCTYPE(REXX)' suite/README.md
grep -q 'put suite/c/BMPOOL.C' suite/README.md
grep -q 'put suite/rexx/BMPOOL.REX' suite/README.md

# Verify BMBUILD.REX builds BMPOOL with full fail-closed checks.
awk '
  /CHKOBJ OBJ\(.*QCSRC\) OBJTYPE\(\*FILE\) MBR\(BMPOOL\)/ {
    src_chk = NR; state = "src_chk"
  }
  /CHKOBJ OBJ\(.*BMPOOL\) OBJTYPE\(\*PGM\)/ {
    if (!compile) {
      pre_chk = NR; state = "pre_chk"
    } else {
      post_chk = NR; state = "post_chk"
    }
  }
  /ALCOBJ OBJ\(\(.*BMBLDLK \*DTAARA \*EXCL\)\)/ {
    alc = NR
  }
  /bm_exists = 1/ && state == "pre_chk" {
    ver_done = NR; state = "ver_done"
  }
  /rc <> .CPF9801./ && state == "ver_done" {
    notfound_guard = NR; state = "notfound_guard"
  }
  /CRTBNDC PGM\(.*BMPOOL\)/ {
    compile = NR; state = "compile"
  }
  /address command cmd/ && state == "compile" {
    compile_exec = NR; state = "compile_exec"
  }
  /if rc <> 0 then do/ {
    if (state == "src_chk") { src_guard = NR; state = "src_guard" }
    else if (state == "compile_exec") { compile_guard = NR; state = "compile_guard" }
    else if (state == "post_chk") { post_guard = NR; state = "post_guard" }
  }
  /BUILD STATUS=FAILED/ {
    if (state == "src_guard") src_fail = NR
    else if (state == "notfound_guard") notfound_fail = NR
    else if (state == "compile_guard") compile_fail = NR
    else if (state == "post_guard") post_fail = NR
  }
  /exit 8/ {
    if (state == "src_guard" && src_fail) { src_exit = NR; state = "src_done" }
    else if (state == "notfound_guard" && notfound_fail) { notfound_exit = NR; state = "pre_done" }
    else if (state == "compile_guard" && compile_fail) { compile_exit = NR; state = "compile_done" }
    else if (state == "post_guard" && post_fail) { post_exit = NR; state = "post_done" }
  }
  /DLCOBJ OBJ\(\(.*BMBLDLK \*DTAARA \*EXCL\)\)/ && state == "post_done" {
    dlc_ok = NR
  }
  /BUILD OBJECT=.*\/BMPOOL TYPE=\*PGM/ { obj_out = NR }
  /BUILD STATUS=SUCCESS/ { success = NR }
  END {
    ok = (src_chk && src_guard && src_fail && src_exit) &&
         (alc && pre_chk && ver_done && alc < pre_chk) &&
         (notfound_guard && notfound_fail && notfound_exit) &&
         (compile && compile_exec && compile_guard && compile_fail && compile_exit) &&
         (post_chk && post_guard && post_fail && post_exit && dlc_ok) &&
         (obj_out && success &&
          src_exit < alc &&
          ver_done < notfound_guard &&
          notfound_exit < compile &&
          compile_exit < post_chk &&
          post_exit < dlc_ok &&
          dlc_ok < obj_out &&
          obj_out < success)
    if (!ok) {
      print "BMBUILD.REX failed static BMPOOL guard/order verification" > "/dev/stderr"
      exit 1
    }
  }
' suite/rexx/BMBUILD.REX

# 4. Binary fixture tests + case-folding REXX/400 lifecycle harness.
python3 - "$tmp/bmpool" "$tmp" "suite/rexx/BMPOOL.REX" <<'PY'
import os
import re
import struct
import subprocess
import sys

bmpool = sys.argv[1]
tmp = sys.argv[2]
rexx_path = sys.argv[3]

def pad10(s):
    return s.encode('ascii').ljust(10, b' ')[:10]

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
        struct.pack_into('>Q', e, 88, size_long)
    return bytes(e)

def make_ssts0300(pools, off_pools=44, stride=84):
    total_len = off_pools + len(pools) * stride
    buf = bytearray(max(total_len, 44))
    struct.pack_into('>II', buf, 0, total_len, total_len)
    struct.pack_into('>III', buf, 32, len(pools), off_pools, stride)
    for i, p in enumerate(pools):
        pos = off_pools + i * stride
        buf[pos:pos + len(p)] = p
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

def make_sbsi0100(status='*INACTIVE', max_jobs=0xFFFFFFFF, active_jobs=0,
                  num_pools=2, pool1_name='*BASE', pool2_name='*USERPOOL',
                  pool2_size=2048, pool2_act=4, pool2_unit='K'):
    buf = bytearray(136)
    struct.pack_into('>II', buf, 0, 136, 136)
    buf[28:38] = pad10(status)
    struct.pack_into('>III', buf, 68, max_jobs & 0xFFFFFFFF,
                     active_jobs & 0xFFFFFFFF, num_pools & 0xFFFFFFFF)
    struct.pack_into('>I', buf, 80, 1)
    buf[84:94] = pad10(pool1_name)
    struct.pack_into('>I', buf, 108, 2)
    buf[112:122] = pad10(pool2_name)
    buf[122] = ord(pool2_unit[0]) if pool2_unit else ord(' ')
    struct.pack_into('>II', buf, 128, pool2_size & 0xFFFFFFFF,
                     pool2_act & 0xFFFFFFFF)
    return bytes(buf)

def make_jobi0150(job='B800100001', user='BENCHUSR', num='410001', jtype='B',
                  runpty=50, slice_ms=2000, pool_id=3):
    buf = bytearray(116)
    struct.pack_into('>II', buf, 0, 116, 116)
    buf[8:18] = pad10(job)
    buf[18:28] = pad10(user)
    buf[28:34] = num.encode('ascii').ljust(6, b'0')[:6]
    buf[60] = ord(jtype)
    struct.pack_into('>II', buf, 64, runpty & 0xFFFFFFFF, slice_ms & 0xFFFFFFFF)
    struct.pack_into('>I', buf, 100, pool_id & 0xFFFFFFFF)
    return bytes(buf)

def make_jobi0200(job_status='*OUTQ'):
    buf = bytearray(64)
    struct.pack_into('>II', buf, 0, 64, 64)
    buf[50:60] = pad10(job_status)
    return bytes(buf)

def make_objd0200(name='SBSA', lib='BMSUITE', otype='*SBSD',
                  crt_ts='1261221110000', text='BMSUITE_OWN:BMSUITE/SBSA SBSD',
                  obj_attr=None):
    buf = bytearray(150)
    struct.pack_into('>II', buf, 0, 150, 150)
    buf[8:18] = pad10(name)
    buf[18:28] = pad10(lib)
    buf[28:38] = pad10(otype)
    buf[64:77] = crt_ts.encode('ascii').ljust(13, b'0')[:13]
    if obj_attr is None:
        obj_attr = 'PF' if otype == '*FILE' else ''
    buf[90:100] = pad10(obj_attr)
    buf[100:150] = text.encode('ascii').ljust(50, b' ')[:50]
    return bytes(buf)

def make_usra0100(obj_aut='*EXCLUDE', flags='NNNNNNNN', autl='*NONE',
                  data_exec='N', obj_alter='N', obj_ref='N', rec_len=93):
    buf = bytearray(max(96, rec_len))
    struct.pack_into('>II', buf, 0, rec_len, rec_len)
    buf[8:18] = pad10(obj_aut)
    buf[18:26] = flags.encode('ascii').ljust(8, b'N')[:8]
    buf[26:36] = pad10(autl)
    if rec_len >= 81:
        buf[80] = ord(data_exec)
    if rec_len >= 92:
        buf[91] = ord(obj_alter)
    if rec_len >= 93:
        buf[92] = ord(obj_ref)
    return bytes(buf)

def make_mbrd0100(text=''):
    buf = bytearray(134)
    struct.pack_into('>II', buf, 0, 134, 134)
    buf[84:134] = text.encode('ascii').ljust(50, b' ')[:50]
    return bytes(buf)

def make_jobq0100(num_jobs=0, status='RELEASED', sbs_name='', sbs_lib='', size=144):
    buf = bytearray(size)
    struct.pack_into('>II', buf, 0, size, size)
    struct.pack_into('>I', buf, 48, num_jobs)
    buf[52:62] = pad10(status)
    buf[62:72] = pad10(sbs_name)
    if size >= 132:
        buf[122:132] = pad10(sbs_lib)
    return bytes(buf)

def write_bin(name, data):
    p = os.path.join(tmp, name)
    with open(p, 'wb') as f:
        f.write(data)
    return p

def run_pool(args, expect_rc=0):
    res = subprocess.run([bmpool] + args, capture_output=True, text=True)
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

# =====================================================================
# PART A: BMPOOL.C Binary Fixture & Regression Tests
# =====================================================================
f_s3_4mb = write_bin('s3_4mb.bin', make_ssts0300([
    make_pool(1, 2048, 1, '*MACHINE'),
    make_pool(2, 2048, 4, '*BASE'),
]))
f_s3_16mb = write_bin('s3_16mb.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE'),
    make_pool(2, 12288, 16, '*BASE'),
]))
f_s3_8tb = write_bin('s3_8tb.bin', make_ssts0300([
    make_pool(1, 0x7FFFFFFF, 1, '*MACHINE', stride=96, size_long=2147483648),
    make_pool(2, 0x7FFFFFFF, 512, '*BASE', stride=96, size_long=6442450944),
], stride=96))
f_s3_reuse = write_bin('s3_reuse.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE'),
    make_pool(2, 4096, 10, '*BASE'),
    make_pool(3, 8192, 8, 'BMPOOL', sbs='BMPOOL', sbslib='BMSUITE', paging='*FIXED'),
]))
f_s3_nobase = write_bin('s3_nobase.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE'),
    make_pool(3, 2048, 2, 'BMPOOL', sbs='BMPOOL', sbslib='BMSUITE', paging='*FIXED'),
]))
f_s3_inexact_base = write_bin('s3_inexact_base.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE'),
    make_pool(2, 0x7FFFFFFF, 10, '*BASE'),
    make_pool(3, 2048, 2, 'BMPOOL', sbs='BMPOOL', sbslib='BMSUITE', paging='*FIXED'),
]))
f_s3_zero_grant = write_bin('s3_zero_grant.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE'),
    make_pool(2, 8192, 10, '*BASE'),
    make_pool(3, 0, 2, 'BMPOOL', sbs='BMPOOL', sbslib='BMSUITE', paging='*FIXED'),
]))
f_s3_zero_act = write_bin('s3_zero_act.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE'),
    make_pool(2, 8192, 10, '*BASE'),
    make_pool(3, 2048, 0, 'BMPOOL', sbs='BMPOOL', sbslib='BMSUITE', paging='*FIXED'),
]))
f_sv_v2r3 = write_bin('sv_v2r3.bin', make_qwcrsval([
    ('QPFRADJ', 'C', ' ', '0'),
    ('QMAXACTLVL', 'B', ' ', 16),
    ('QBASPOOL', 'B', ' ', 500),
]))
f_sv_v3r2 = write_bin('sv_v3r2.bin', make_qwcrsval([
    ('QPFRADJ', 'C', ' ', '2'),
    ('QMAXACTLVL', 'B', ' ', 16),
    ('QBASPOOL', 'B', ' ', 1524),
]))
f_sv_nomax = write_bin('sv_nomax.bin', make_qwcrsval([
    ('QPFRADJ', 'C', ' ', '2'),
    ('QMAXACTLVL', 'B', ' ', 32767),
    ('QBASPOOL', 'B', ' ', 500),
]))
f_sv_sat_base = write_bin('sv_sat_base.bin', make_qwcrsval([
    ('QPFRADJ', 'C', ' ', '2'),
    ('QMAXACTLVL', 'B', ' ', 32767),
    ('QBASPOOL', 'B', ' ', 2147483647),
]))
f_sv_no_qbas = write_bin('sv_no_qbas.bin', make_qwcrsval([
    ('QPFRADJ', 'C', ' ', '2'),
    ('QMAXACTLVL', 'B', ' ', 32767),
]))
f_sbs_ok = write_bin('sbs_ok.bin', make_sbsi0100(
    status='*INACTIVE', max_jobs=0xFFFFFFFF, pool2_name='*USERPOOL',
    pool2_size=2048, pool2_act=2))
f_sbs_act0 = write_bin('sbs_act0.bin', make_sbsi0100(status='*ACTIVE', active_jobs=0))
f_sbs_act2 = write_bin('sbs_act2.bin', make_sbsi0100(status='*ACTIVE', active_jobs=2))

# A1. Restored sizing regressions: 4 MiB CISC, 16 MiB V3R2 (lab ceiling removed),
#     8 TiB V5R2, and incremental reuse.
kv = run_pool([
    'ACTION=PLAN', 'RELEASE=V2R3M0', 'POOL_REQ_KB=*AUTO', 'ACTLVL_REQ=2',
    f'SSTS0300_FILE={f_s3_4mb}', f'SYSVAL_FILE={f_sv_v2r3}',
], expect_rc=0)
assert kv['POOL_PLAN_STATUS'] == 'CLAMPED'
assert kv['POOL_POLICY_CLAMPED'] == 'YES'
assert kv['QPFRADJ'] == '0' and kv['QPFRADJ_ALTERED'] == 'NO'
assert int(kv['POOL_EFF_TARGET_KB']) == 524  # 2048 - 500(QBASPOOL) - 1024(reserve)

kv = run_pool([
    'ACTION=PLAN', 'RELEASE=V3R2M0', 'POOL_REQ_KB=*AUTO', 'ACTLVL_REQ=32',
    f'SSTS0300_FILE={f_s3_16mb}', f'SYSVAL_FILE={f_sv_v3r2}',
], expect_rc=0)
assert kv['POOL_PLAN_STATUS'] == 'CLAMPED'
assert kv['ACTLVL_POLICY_CLAMPED'] == 'YES'
assert kv['POOL_EFF_TARGET_KB'] == '4096'
assert kv['ACTLVL_REQ'] == '32' and kv['QMAXACTLVL'] == '16'

# Lab 4096 KiB ceiling removed: 8192 KiB accepted on 16 MiB V3R2!
kv = run_pool([
    'ACTION=PLAN', 'RELEASE=V3R2M0', 'POOL_REQ_KB=8192', 'ACTLVL_REQ=8',
    f'SSTS0300_FILE={f_s3_16mb}', f'SYSVAL_FILE={f_sv_v3r2}',
], expect_rc=0)
assert kv['POOL_PLAN_STATUS'] == 'OK' and kv['POOL_EFF_TARGET_KB'] == '8192'

# 8 TiB V5R2 large-RAM fixture + release bound rejection
kv = run_pool([
    'ACTION=PLAN', 'RELEASE=V5R2M0', 'POOL_REQ_KB=1048576', 'ACTLVL_REQ=64',
    f'SSTS0300_FILE={f_s3_8tb}', f'SYSVAL_FILE={f_sv_nomax}',
], expect_rc=0)
assert kv['POOL_PLAN_STATUS'] == 'OK' and kv['POOL_EFF_TARGET_KB'] == '1048576'
assert kv['MAIN_STG_KB'] == '8589934592'

kv = run_pool([
    'ACTION=PLAN', 'RELEASE=V5R2M0', 'POOL_REQ_KB=9999999999', 'ACTLVL_REQ=64',
    f'SSTS0300_FILE={f_s3_8tb}', f'SYSVAL_FILE={f_sv_nomax}',
], expect_rc=1)
assert kv['POOL_PLAN_STATUS'] == 'REJECTED'

# Incremental reuse: 8192 KiB already active, *BASE has 4096 KiB, QBASPOOL=1524
# -> 0 incremental KiB needed, so PLAN accepts 8192 KiB!
kv = run_pool([
    'ACTION=PLAN', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL', 'POOL_SBSLIB=BMSUITE',
    'POOL_REQ_KB=8192', 'ACTLVL_REQ=8',
    f'SSTS0300_FILE={f_s3_reuse}', f'SYSVAL_FILE={f_sv_v3r2}',
], expect_rc=0)
assert kv['POOL_PLAN_STATUS'] == 'OK'

# A2. Restored exact *BASE floor & zero-grant checks in VERIFY_ALLOC.
for s3f, svf in [
    (f_s3_nobase, f_sv_nomax),
    (f_s3_inexact_base, f_sv_nomax),
    (f_s3_reuse, f_sv_sat_base),
    (f_s3_reuse, f_sv_no_qbas),
    (f_s3_zero_grant, f_sv_nomax),
    (f_s3_zero_act, f_sv_nomax),
]:
    kv = run_pool([
        'ACTION=VERIFY_ALLOC', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
        'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
        f'SSTS0300_FILE={s3f}', f'SYSVAL_FILE={svf}',
    ], expect_rc=1)
    assert kv['VERIFY_STATUS'] != 'VERIFIED', f"should fail: {kv}"

# A3. EVERY C action rejects missing AND unsupported RELEASE=V9R9M0!
all_actions = (
    'PLAN', 'INSPECT_SBS', 'PREPARE', 'VERIFY_ALLOC', 'VERIFY_WORKER',
    'OWN_SAVE', 'OWN_READ', 'VERIFY_OBJ', 'VERIFY_PF', 'WRITE_RTAG',
    'CHECK_RTAG', 'PRINT_WRK', 'CHECK_STOP_ID', 'CHECK_INACTIVE',
    'CHECK_JOB_END', 'SUBMIT_WORKER',
)
for act in all_actions:
    no_out = os.path.join(tmp, f'no_out_{act}.txt')
    if os.path.exists(no_out):
        os.remove(no_out)
    for rel_arg in ([], ['RELEASE=V9R9M0']):
        res = subprocess.run(
            [bmpool, f'ACTION={act}', 'POOL_SBS=BMPOOL', 'POOL_SBSLIB=BMSUITE',
             f'OUT_FILE={no_out}'] + rel_arg,
            capture_output=True, text=True)
        assert res.returncode == 1, f"{act} {rel_arg}: rc={res.returncode}"
        assert 'UNSUPPORTED_RELEASE' in (res.stderr + res.stdout), (
            f"{act} {rel_arg}: out={res.stdout} err={res.stderr}")
        assert not os.path.exists(no_out), f"{act} opened OUT_FILE before release check!"

# A4. PREPARE rejects unverified/drifted JOBQE/RTGE, shadowing routes,
#     non-QSYS QCMD, and replaced dependencies (*SBSD/*JOBD/*JOBQ/*CLS)!
own_p = os.path.join(tmp, 'own_prep.txt')
f_sbsd_ok = write_bin('sbsd_ok.bin', make_objd0200(
    name='BMPOOL', lib='BMSUITE', otype='*SBSD', crt_ts='1261221110010',
    text='BMSUITE_OWN:BMSUITE/BMPOOL SBSD'))
f_jobd_ok = write_bin('jobd_ok.bin', make_objd0200(
    name='BMPOOL', lib='BMSUITE', otype='*JOBD', crt_ts='1261221110011',
    text='BMSUITE_OWN:BMSUITE/BMPOOL JOBD'))
f_jobq_ok = write_bin('jobq_ok.bin', make_objd0200(
    name='BMPOOL', lib='BMSUITE', otype='*JOBQ', crt_ts='1261221110012',
    text='BMSUITE_OWN:BMSUITE/BMPOOL JOBQ'))
f_cls_ok = write_bin('cls_ok.bin', make_objd0200(
    name='BMPOOL', lib='BMSUITE', otype='*CLS', crt_ts='1261221110013',
    text='BMSUITE_OWN:BMSUITE/BMPOOL CLS'))
for flag, otype, ofile in [
    ('SET_SBSD=1', '*SBSD', f_sbsd_ok),
    ('SET_JOBD=1', '*JOBD', f_jobd_ok),
    ('SET_JOBQ=1', '*JOBQ', f_jobq_ok),
    ('SET_CLS=1', '*CLS', f_cls_ok),
]:
    run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
              'POOL_SBSLIB=BMSUITE', f'OWN_FILE={own_p}', flag,
              'CAPTURE_OBJ=YES', f'OBJ_TYPE={otype}', f'OBJD0200_FILE={ofile}'],
             expect_rc=0)
dep_args = [
    f'OBJD0200_FILE={f_sbsd_ok}', f'OBJD_JOBD_FILE={f_jobd_ok}',
    f'OBJD_JOBQ_FILE={f_jobq_ok}', f'OBJD_CLS_FILE={f_cls_ok}',
]
kv = run_pool([
    'ACTION=PREPARE', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL', 'POOL_SBSLIB=BMSUITE',
    'SBS_EXISTS=YES', f'OWN_FILE={own_p}',
    f'SSTS0300_FILE={f_s3_reuse}', f'SYSVAL_FILE={f_sv_nomax}',
    f'SBSI0100_FILE={f_sbs_ok}',
] + dep_args, expect_rc=1)
assert kv['SBS_REUSE_REASON'] == 'ROUTING_OR_QUEUE_UNVERIFIED'

ent_drift = os.path.join(tmp, 'ent_drift.txt')
with open(ent_drift, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
            "ROUTING ENTRIES\n  9999  QCMD  QSYS  *ANY  1  BMPOOL  BMSUITE  *NOMAX\n")
kv = run_pool([
    'ACTION=PREPARE', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL', 'POOL_SBSLIB=BMSUITE',
    'SBS_EXISTS=YES', f'OWN_FILE={own_p}', f'SBS_ENTRIES_FILE={ent_drift}',
    f'SSTS0300_FILE={f_s3_reuse}', f'SYSVAL_FILE={f_sv_nomax}',
    f'SBSI0100_FILE={f_sbs_ok}',
] + dep_args, expect_rc=1)
assert kv['SBS_REUSE_REASON'] == 'RTGE_POOLID_DRIFT_REJECTED'

# Earlier shadowing route (seq 10 -> pool 1) before seq 9999 -> pool 2 MUST fail!
ent_shadow = os.path.join(tmp, 'ent_shadow.txt')
with open(ent_shadow, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
            "ROUTING ENTRIES\n"
            "  10    QCMD  QSYS  *ANY  1  BMPOOL  BMSUITE  *NOMAX\n"
            "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
kv = run_pool([
    'ACTION=PREPARE', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL', 'POOL_SBSLIB=BMSUITE',
    'SBS_EXISTS=YES', f'OWN_FILE={own_p}', f'SBS_ENTRIES_FILE={ent_shadow}',
    f'SSTS0300_FILE={f_s3_reuse}', f'SYSVAL_FILE={f_sv_nomax}',
    f'SBSI0100_FILE={f_sbs_ok}',
] + dep_args, expect_rc=1)
assert kv['SBS_REUSE_REASON'] == 'RTGE_POOLID_DRIFT_REJECTED'

# Non-QSYS QCMD routing program MUST fail!
ent_badpgm = os.path.join(tmp, 'ent_badpgm.txt')
with open(ent_badpgm, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
            "ROUTING ENTRIES\n  9999  QCMD  OTHER  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
kv = run_pool([
    'ACTION=PREPARE', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL', 'POOL_SBSLIB=BMSUITE',
    'SBS_EXISTS=YES', f'OWN_FILE={own_p}', f'SBS_ENTRIES_FILE={ent_badpgm}',
    f'SSTS0300_FILE={f_s3_reuse}', f'SYSVAL_FILE={f_sv_nomax}',
    f'SBSI0100_FILE={f_sbs_ok}',
] + dep_args, expect_rc=1)
assert kv['SBS_REUSE_REASON'] == 'RTGE_PROGRAM_DRIFT_REJECTED'

# Foreign extra attached JOBQE alongside expected queue MUST be rejected!
ent_forjq = os.path.join(tmp, 'ent_forjq.txt')
with open(ent_forjq, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n"
            "  10  BMPOOL  BMSUITE   *NOMAX  MAXPTY5=*NOMAX\n"
            "  20  OTHERQ  OTHERLIB  *NOMAX\n"
            "ROUTING ENTRIES\n"
            "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
kv = run_pool([
    'ACTION=PREPARE', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL', 'POOL_SBSLIB=BMSUITE',
    'SBS_EXISTS=YES', f'OWN_FILE={own_p}', f'SBS_ENTRIES_FILE={ent_forjq}',
    f'SSTS0300_FILE={f_s3_reuse}', f'SYSVAL_FILE={f_sv_nomax}',
    f'SBSI0100_FILE={f_sbs_ok}',
] + dep_args, expect_rc=1)
assert kv['SBS_REUSE_REASON'] == 'FOREIGN_JOBQE_ATTACHED_REJECTED'

# Two-route QCMDI vs *ANY: seq 10 QCMDI MUST NOT mask seq 20 foreign *ANY!
ent_qcmdi = os.path.join(tmp, 'ent_qcmdi.txt')
with open(ent_qcmdi, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
            "ROUTING ENTRIES\n"
            "  10  QCMD  QSYS   QCMDI  1  2  BMPOOL  BMSUITE  *NOMAX\n"
            "  20  QCMD  OTHER  *ANY      2  BMPOOL  BMSUITE  *NOMAX\n")
kv = run_pool([
    'ACTION=PREPARE', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL', 'POOL_SBSLIB=BMSUITE',
    'SBS_EXISTS=YES', f'OWN_FILE={own_p}', f'SBS_ENTRIES_FILE={ent_qcmdi}',
    f'SSTS0300_FILE={f_s3_reuse}', f'SYSVAL_FILE={f_sv_nomax}',
    f'SBSI0100_FILE={f_sbs_ok}',
] + dep_args, expect_rc=1)
assert kv['SBS_REUSE_REASON'] == 'RTGE_PROGRAM_DRIFT_REJECTED'

# Foreign extra attached JOBQE alongside expected queue MUST be rejected!
ent_forjq = os.path.join(tmp, 'ent_forjq.txt')
with open(ent_forjq, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n"
            "  10  BMPOOL  BMSUITE   *NOMAX  MAXPTY5=*NOMAX\n"
            "  20  OTHERQ  OTHERLIB  *NOMAX\n"
            "ROUTING ENTRIES\n"
            "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
kv = run_pool([
    'ACTION=PREPARE', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL', 'POOL_SBSLIB=BMSUITE',
    'SBS_EXISTS=YES', f'OWN_FILE={own_p}', f'SBS_ENTRIES_FILE={ent_forjq}',
    f'SSTS0300_FILE={f_s3_reuse}', f'SYSVAL_FILE={f_sv_nomax}',
    f'SBSI0100_FILE={f_sbs_ok}',
] + dep_args, expect_rc=1)
assert kv['SBS_REUSE_REASON'] == 'FOREIGN_JOBQE_ATTACHED_REJECTED'

# Two-route CMPVAL(CMDB 2) at 1-based offset 2 MUST match QCMDB and reject!
ent_off2 = os.path.join(tmp, 'ent_off2.txt')
with open(ent_off2, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
            "ROUTING ENTRIES\n"
            "  10  QCMD  OTHER  CMDB   2  2  BMPOOL  BMSUITE  *NOMAX\n"
            "  20  QCMD  QSYS   *ANY      2  BMPOOL  BMSUITE  *NOMAX\n")
kv = run_pool([
    'ACTION=PREPARE', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL', 'POOL_SBSLIB=BMSUITE',
    'SBS_EXISTS=YES', f'OWN_FILE={own_p}', f'SBS_ENTRIES_FILE={ent_off2}',
    f'SSTS0300_FILE={f_s3_reuse}', f'SYSVAL_FILE={f_sv_nomax}',
    f'SBSI0100_FILE={f_sbs_ok}',
] + dep_args, expect_rc=1)
assert kv['SBS_REUSE_REASON'] == 'RTGE_PROGRAM_DRIFT_REJECTED'

# Foreign extra attached JOBQE alongside expected queue MUST be rejected!
ent_forjq = os.path.join(tmp, 'ent_forjq.txt')
with open(ent_forjq, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n"
            "  10  BMPOOL  BMSUITE   *NOMAX  MAXPTY5=*NOMAX\n"
            "  20  OTHERQ  OTHERLIB  *NOMAX\n"
            "ROUTING ENTRIES\n"
            "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
kv = run_pool([
    'ACTION=PREPARE', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL', 'POOL_SBSLIB=BMSUITE',
    'SBS_EXISTS=YES', f'OWN_FILE={own_p}', f'SBS_ENTRIES_FILE={ent_forjq}',
    f'SSTS0300_FILE={f_s3_reuse}', f'SYSVAL_FILE={f_sv_nomax}',
    f'SBSI0100_FILE={f_sbs_ok}',
] + dep_args, expect_rc=1)
assert kv['SBS_REUSE_REASON'] == 'FOREIGN_JOBQE_ATTACHED_REJECTED'

# A5. CHECK_STOP_ID: distinct ALREADY_INACTIVE vs VERIFIED_ACTIVE vs BUSY.
kv = run_pool(['ACTION=CHECK_STOP_ID', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
               'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}'], expect_rc=1)
assert kv['STOP_SAFE'] == 'ALREADY_INACTIVE'
kv = run_pool(['ACTION=CHECK_STOP_ID', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
               'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_act0}'], expect_rc=0)
assert kv['STOP_SAFE'] == 'VERIFIED_ACTIVE'
kv = run_pool(['ACTION=CHECK_STOP_ID', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
               'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_act2}'], expect_rc=1)
assert kv['STOP_REASON'] == 'SUBSYSTEM_BUSY_DO_NOT_STEAL'

# A6. Crash-safe generation-monotonic OWN_SAVE + 2nd interruption + guard checks!
crash_own = os.path.join(tmp, 'crash_own.txt')
crash_bak = os.path.join(tmp, 'crash_own.bak')
f_sbsa_sbsd = write_bin('sbsa_sbsd.bin', make_objd0200(
    name='SBSA', lib='BMSUITE', otype='*SBSD', crt_ts='1261221110020',
    text='BMSUITE_OWN:BMSUITE/SBSA SBSD'))
f_sbsa_jobq = write_bin('sbsa_jobq.bin', make_objd0200(
    name='SBSA', lib='BMSUITE', otype='*JOBQ', crt_ts='1261221110021',
    text='BMSUITE_OWN:BMSUITE/SBSA JOBQ'))
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={crash_own}', f'OWN_BAK={crash_bak}',
          'SET_SBSD=1', 'CAPTURE_OBJ=YES', 'OBJ_TYPE=*SBSD',
          f'OBJD0200_FILE={f_sbsa_sbsd}'], expect_rc=0)
# Tightening crash (SET_UNRESOLVED=B100100001): backup gets gen 2 FIRST!
kv = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={crash_own}',
               f'OWN_BAK={crash_bak}', 'SET_UNRESOLVED=B100100001',
               'FAIL_OWN_WRITE=YES'], expect_rc=1)
assert kv['OWN_SAVE_STATUS'] == 'WRITE_FAILED'
# 2nd crash ON FIRST SAVE AFTER RECOVERY: backup (gen 2) MUST survive untouched!
kv = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={crash_own}',
               f'OWN_BAK={crash_bak}', 'SET_STARTED=1', 'FAIL_OWN_WRITE=YES'],
              expect_rc=1)
assert kv['OWN_SAVE_STATUS'] == 'WRITE_FAILED'
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={crash_own}',
               f'OWN_BAK={crash_bak}'], expect_rc=0)
assert kv['OWN_VALID'] == 'YES' and kv['OWN_RECOVERED_FROM_BAK'] == 'YES'
assert kv['OWN_UNRESOLVED'] == 'B100100001' and kv['OWN_GEN'] == '2'
# Primary unavailable after tightening -> backup (gen 2) still has guard!
os.remove(crash_own)
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={crash_own}',
               f'OWN_BAK={crash_bak}'], expect_rc=0)
assert kv['OWN_VALID'] == 'YES' and kv['OWN_UNRESOLVED'] == 'B100100001'
# Restore primary via relaxing save (gen 3), then test relaxing crash!
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={crash_own}', f'OWN_BAK={crash_bak}',
          'SET_UNRESOLVED=NONE'], expect_rc=0)
kv = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={crash_own}',
               f'OWN_BAK={crash_bak}', 'SET_SBSD=0', 'FAIL_OWN_WRITE=YES'],
              expect_rc=1)
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={crash_own}',
               f'OWN_BAK={crash_bak}'], expect_rc=0)
assert kv['OWN_VALID'] == 'YES' and kv['OWN_SBSD'] == '1' and kv['OWN_GEN'] == '3'

# Foreign primary MUST NOT be overridden by stale valid backup!
for_pri = os.path.join(tmp, 'for_pri.txt')
with open(for_pri, 'w') as f:
    f.write("UNRELATED FOREIGN PRIMARY CONTENT\n")
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={for_pri}',
               f'OWN_BAK={crash_bak}'], expect_rc=1)
assert kv['OWN_VALID'] == 'NO'
kv = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={for_pri}',
               f'OWN_BAK={crash_bak}', 'SET_SBSD=1'], expect_rc=1)
assert kv['OWN_SAVE_STATUS'] == 'COLLISION_REJECTED'

# Foreign backup MUST be rejected and preserved untouched!
clean_pri = os.path.join(tmp, 'clean_pri.txt')
for_bak = os.path.join(tmp, 'for_bak.txt')
with open(for_bak, 'w') as f:
    f.write("UNRELATED FOREIGN BACKUP\n")
kv = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={clean_pri}',
               f'OWN_BAK={for_bak}', 'SET_SBSD=1'], expect_rc=1)
assert kv['OWN_SAVE_STATUS'] == 'BACKUP_COLLISION_REJECTED'
with open(for_bak) as f:
    assert f.read() == "UNRELATED FOREIGN BACKUP\n"

# Magic-bearing manifest for DIFFERENT subsystem (SBSB) MUST NOT be overridden
# or overwritten in EITHER primary or backup!
sbsb_own = os.path.join(tmp, 'sbsb_own.txt')
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSB',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={sbsb_own}', 'SET_SBSD=0'],
         expect_rc=0)
# Direction 1: SBSB valid primary + SBSA valid backup -> SBSA read/save rejects!
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={sbsb_own}',
               f'OWN_BAK={crash_bak}'], expect_rc=1)
assert kv['OWN_VALID'] == 'NO' and kv['OWN_COLLISION'] == 'YES'
kv = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={sbsb_own}',
               f'OWN_BAK={crash_bak}', 'SET_SBSD=1'], expect_rc=1)
assert kv['OWN_SAVE_STATUS'] == 'COLLISION_REJECTED'
# Direction 2: empty SBSA primary + SBSB valid backup -> SBSA save rejects!
kv = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={clean_pri}',
               f'OWN_BAK={sbsb_own}', 'SET_SBSD=1'], expect_rc=1)
assert kv['OWN_SAVE_STATUS'] == 'BACKUP_COLLISION_REJECTED'
# Direction 3: VALID SBSA primary + SBSB valid backup -> OWN_READ MUST reject!
sbsa_ok = os.path.join(tmp, 'sbsa_ok.txt')
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={sbsa_ok}', 'SET_SBSD=0'],
         expect_rc=0)
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={sbsa_ok}',
               f'OWN_BAK={sbsb_own}'], expect_rc=1)
assert kv['OWN_VALID'] == 'NO' and kv['OWN_COLLISION'] == 'YES'
# Direction 4: VALID SBSA primary + MALFORMED foreign backup (magic + SBSB + bad line)!
mal_bak = os.path.join(tmp, 'mal_bak.txt')
with open(mal_bak, 'w') as f:
    f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_SBS=SBSB\nNO_EQUALS_LINE\n")
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={sbsa_ok}',
               f'OWN_BAK={mal_bak}'], expect_rc=1)
assert kv['OWN_VALID'] == 'NO' and kv['OWN_COLLISION'] == 'YES'
# Direction 5: Blank-only backup AND unreadable directory (ferror) MUST reject!
blank_bak = os.path.join(tmp, 'blank_bak.txt')
with open(blank_bak, 'w') as f:
    f.write("   \n\n")
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={sbsa_ok}',
               f'OWN_BAK={blank_bak}'], expect_rc=1)
assert kv['OWN_VALID'] == 'NO' and kv['OWN_COLLISION'] == 'YES'
dir_bak = os.path.join(tmp, 'dir_bak')
os.makedirs(dir_bak, exist_ok=True)
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={sbsa_ok}',
               f'OWN_BAK={dir_bak}'], expect_rc=1)
assert kv['OWN_VALID'] == 'NO' and kv['OWN_COLLISION'] == 'YES'
# Direction 6: Conflicting OWN_SBS=SBSB followed by OWN_SBS=SBSA in backup with
# missing primary MUST NOT recover or set valid=1!
dup_bak = os.path.join(tmp, 'dup_bak.txt')
with open(dup_bak, 'w') as f:
    f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSB\n"
            "OWN_SBS=SBSA\nOWN_GEN=1\nOWN_JOBQ=0\nOWN_CLS=0\nOWN_JOBD=0\n"
            "OWN_SBSD=0\nOWN_STARTED=0\nOWN_CHGD=0\nOWN_STARTING=0\n"
            "OWN_CHANGING=0\nOWN_PREV_KB=0\nOWN_PREV_ACT=0\n"
            "OWN_CRT_JOBQ=NONE\nOWN_CRT_CLS=NONE\nOWN_CRT_JOBD=NONE\n"
            "OWN_CRT_SBSD=NONE\nOWN_UNRESOLVED=NONE\nOWN_RTAG=NONE\n"
            "OWN_CREATING=NONE\nOWN_END=1\n")
absent_pri = os.path.join(tmp, 'absent_pri_dup.txt')
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={absent_pri}',
               f'OWN_BAK={dup_bak}'], expect_rc=1)
assert kv['OWN_VALID'] == 'NO'
# Direction 7: Empty OWN_LIB= / OWN_SBS= followed by valid value MUST reject!
for bad_line in ("OWN_LIB=\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\n",
                 "OWN_LIB=BMSUITE\nOWN_SBS=\nOWN_SBS=SBSA\n"):
    eb = os.path.join(tmp, 'empty_id_bak.txt')
    with open(eb, 'w') as f:
        f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\n" + bad_line +
                "OWN_GEN=1\nOWN_JOBQ=0\nOWN_CLS=0\nOWN_JOBD=0\nOWN_SBSD=0\n"
                "OWN_STARTED=0\nOWN_CHGD=0\nOWN_STARTING=0\nOWN_CHANGING=0\n"
                "OWN_PREV_KB=0\nOWN_PREV_ACT=0\nOWN_CRT_JOBQ=NONE\n"
                "OWN_CRT_CLS=NONE\nOWN_CRT_JOBD=NONE\nOWN_CRT_SBSD=NONE\n"
                "OWN_UNRESOLVED=NONE\nOWN_RTAG=NONE\nOWN_CREATING=NONE\nOWN_END=1\n")
    kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', f'OWN_FILE={absent_pri}',
                   f'OWN_BAK={eb}'], expect_rc=1)
    assert kv['OWN_VALID'] == 'NO'
# Direction 8: Trailing OWN_SBS after OWN_END=1, bare OWN_SBS, AND malformed
# non-id line BEFORE conflicting OWN_SBS MUST all reject without backup recovery!
for label, bad_pri_txt in [
    ('trailing_id',
     "OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\n"
     "OWN_GEN=1\nOWN_JOBQ=0\nOWN_CLS=0\nOWN_JOBD=0\nOWN_SBSD=0\nOWN_STARTED=0\n"
     "OWN_CHGD=0\nOWN_STARTING=0\nOWN_CHANGING=0\nOWN_PREV_KB=0\n"
     "OWN_PREV_ACT=0\nOWN_CRT_JOBQ=NONE\nOWN_CRT_CLS=NONE\nOWN_CRT_JOBD=NONE\n"
     "OWN_CRT_SBSD=NONE\nOWN_UNRESOLVED=NONE\nOWN_RTAG=NONE\n"
     "OWN_CREATING=NONE\nOWN_END=1\nOWN_SBS=SBSB\n"),
    ('bare_id',
     "OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_SBS\n"),
    ('malformed_before_conflict',
     "OWN_MAGIC=BMSUITE_POOL_OWN_V1\nBAD_NON_ID_LINE\nOWN_SBS=SBSB\n"),
]:
    bp = os.path.join(tmp, f'pri_{label}.txt')
    with open(bp, 'w') as f:
        f.write(bad_pri_txt)
    kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', f'OWN_FILE={bp}',
                   f'OWN_BAK={crash_bak}'], expect_rc=1)
    assert kv['OWN_VALID'] == 'NO' and kv['OWN_COLLISION'] == 'YES', label

# Direction 9: Oversized, missing, or duplicate singleton keys fail!
for label, body in [
    ('oversized_unres',
     "OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\nOWN_GEN=1\n"
     "OWN_JOBQ=0\nOWN_CLS=0\nOWN_JOBD=0\nOWN_SBSD=0\nOWN_STARTED=0\nOWN_CHGD=0\n"
     "OWN_STARTING=0\nOWN_CHANGING=0\nOWN_PREV_KB=0\nOWN_PREV_ACT=0\n"
     "OWN_CRT_JOBQ=NONE\nOWN_CRT_CLS=NONE\nOWN_CRT_JOBD=NONE\nOWN_CRT_SBSD=NONE\n"
     "OWN_UNRESOLVED=WAYTOOLONGJOBNAME123\nOWN_RTAG=NONE\nOWN_CREATING=NONE\nOWN_END=1\n"),
    ('missing_rtag',
     "OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\nOWN_GEN=1\n"
     "OWN_JOBQ=0\nOWN_CLS=0\nOWN_JOBD=0\nOWN_SBSD=0\nOWN_STARTED=0\nOWN_CHGD=0\n"
     "OWN_STARTING=0\nOWN_CHANGING=0\nOWN_PREV_KB=0\nOWN_PREV_ACT=0\n"
     "OWN_CRT_JOBQ=NONE\nOWN_CRT_CLS=NONE\nOWN_CRT_JOBD=NONE\nOWN_CRT_SBSD=NONE\n"
     "OWN_UNRESOLVED=NONE\nOWN_CREATING=NONE\nOWN_END=1\n"),
    ('dup_unres',
     "OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\nOWN_GEN=1\n"
     "OWN_JOBQ=0\nOWN_CLS=0\nOWN_JOBD=0\nOWN_SBSD=0\nOWN_STARTED=0\nOWN_CHGD=0\n"
     "OWN_STARTING=0\nOWN_CHANGING=0\nOWN_PREV_KB=0\nOWN_PREV_ACT=0\n"
     "OWN_CRT_JOBQ=NONE\nOWN_CRT_CLS=NONE\nOWN_CRT_JOBD=NONE\nOWN_CRT_SBSD=NONE\n"
     "OWN_UNRESOLVED=B100100001\nOWN_UNRESOLVED=NONE\nOWN_RTAG=NONE\n"
     "OWN_CREATING=NONE\nOWN_END=1\n"),
    ('dup_started',
     "OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\nOWN_GEN=1\n"
     "OWN_JOBQ=0\nOWN_CLS=0\nOWN_JOBD=0\nOWN_SBSD=0\nOWN_STARTED=0\nOWN_STARTED=1\n"
     "OWN_CHGD=0\nOWN_STARTING=0\nOWN_CHANGING=0\nOWN_PREV_KB=0\nOWN_PREV_ACT=0\n"
     "OWN_CRT_JOBQ=NONE\nOWN_CRT_CLS=NONE\nOWN_CRT_JOBD=NONE\nOWN_CRT_SBSD=NONE\n"
     "OWN_UNRESOLVED=NONE\nOWN_RTAG=NONE\nOWN_CREATING=NONE\nOWN_END=1\n"),
]:
    gp = os.path.join(tmp, f'guard_{label}.txt')
    with open(gp, 'w') as f:
        f.write(body)
    kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', f'OWN_FILE={gp}'], expect_rc=1)
    assert kv['OWN_VALID'] == 'NO', label

# A7. Strict CAPTURE_OBJ + VERIFY_OBJ (failed capture, NONE ts, unowned bit, mismatch)
f_obj_good = write_bin('obj_good.bin', make_objd0200(
    name='SBSA', lib='BMSUITE', otype='*JOBD', crt_ts='1261221110001',
    text='BMSUITE_OWN:BMSUITE/SBSA JOBD'))
f_obj_repl = write_bin('obj_repl.bin', make_objd0200(
    name='SBSA', lib='BMSUITE', otype='*JOBD', crt_ts='1261221115959',
    text='BMSUITE_OWN:BMSUITE/SBSA JOBD'))
obj_own = os.path.join(tmp, 'obj_own.txt')
# Failed capture (no OBJD0200_FILE) fails OWN_SAVE!
kv = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={obj_own}', 'SET_JOBD=1',
               'CAPTURE_OBJ=YES', 'OBJ_TYPE=*JOBD'], expect_rc=1)
assert kv['OWN_SAVE_STATUS'] == 'CAPTURE_OBJ_FAILED'
# Save with SET_JOBD=1 and no capture MUST fail closed without writing!
kv = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={obj_own}', 'SET_JOBD=1'],
              expect_rc=1)
assert kv['OWN_SAVE_STATUS'] == 'INVALID_STATE_REJECTED'
# Save with real capture -> MATCH on original, MISMATCH on replacement!
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={obj_own}', 'SET_JOBD=1',
          'CAPTURE_OBJ=YES', 'OBJ_TYPE=*JOBD', f'OBJD0200_FILE={f_obj_good}'],
         expect_rc=0)
kv = run_pool(['ACTION=VERIFY_OBJ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', 'OBJ_TYPE=*JOBD', f'OWN_FILE={obj_own}',
               f'OBJD0200_FILE={f_obj_good}'], expect_rc=0)
assert kv['OBJ_VERIFY_STATUS'] == 'MATCH'
kv = run_pool(['ACTION=VERIFY_OBJ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', 'OBJ_TYPE=*JOBD', f'OWN_FILE={obj_own}',
               f'OBJD0200_FILE={f_obj_repl}'], expect_rc=1)
assert kv['OBJ_VERIFY_STATUS'] == 'REPLACED_TIMESTAMP_MISMATCH'

# A8. CHECK_JOB_END (*OUTQ / CPF3C53 = ENDED; *ACTIVE / CPF1363 = STILL_ACTIVE)
f_j2_outq = write_bin('j2_outq.bin', make_jobi0200('*OUTQ'))
f_j2_act = write_bin('j2_act.bin', make_jobi0200('*ACTIVE'))
kv = run_pool(['ACTION=CHECK_JOB_END', 'RELEASE=V3R2M0',
               'QUAL_JOB=410001/BENCHUSR/B100100001',
               f'JOBI0200_FILE={f_j2_outq}'], expect_rc=0)
assert kv['JOB_END_STATUS'] == 'ENDED_OUTQ'
kv = run_pool(['ACTION=CHECK_JOB_END', 'RELEASE=V3R2M0',
               'QUAL_JOB=410001/BENCHUSR/B100100001',
               'JOBI0200_ERR=CPF3C53'], expect_rc=0)
assert kv['JOB_END_STATUS'] == 'ENDED_ABSENT'
kv = run_pool(['ACTION=CHECK_JOB_END', 'RELEASE=V3R2M0',
               'QUAL_JOB=410001/BENCHUSR/B100100001',
               f'JOBI0200_FILE={f_j2_act}'], expect_rc=1)
assert kv['JOB_END_STATUS'] == 'STILL_ACTIVE_OR_PENDING'
kv = run_pool(['ACTION=CHECK_JOB_END', 'RELEASE=V3R2M0',
               'QUAL_JOB=410001/BENCHUSR/B100100001',
               'JOBI0200_ERR=CPF1363'], expect_rc=1)
assert kv['JOB_END_STATUS'] == 'STILL_ACTIVE_OR_PENDING'
# CPF3C54 (temporarily unavailable) MUST stay pending!
kv = run_pool(['ACTION=CHECK_JOB_END', 'RELEASE=V3R2M0',
               'QUAL_JOB=410001/BENCHUSR/B100100001',
               'JOBI0200_ERR=CPF3C54'], expect_rc=1)
assert kv['JOB_END_STATUS'] == 'STILL_ACTIVE_OR_PENDING'

# A9. Multi-record P<tag> (>5 workers) + correlated SUBMIT_WORKER + dup reject!
pjob_own = os.path.join(tmp, 'pjob_own.txt')
pjob_bak = os.path.join(tmp, 'pjob_own.bak')
pjob_log_a9 = os.path.join(tmp, 'pjob_log_a9.txt')
f_mbrd_a9 = write_bin('mbrd_a9.bin', make_mbrd0100('BMPOOL PJOB BMSUITE/SBSA'))
open(pjob_log_a9, 'w').close()
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={pjob_own}', f'OWN_BAK={pjob_bak}',
          'SET_RTAG=9001'], expect_rc=0)
cf_q = os.path.join(tmp, 'cpc_queue.txt')
open(cf_q, 'w').close()
for wi in range(1, 9):
    jn = f'B9001{wi:05d}'
    qj = f'{410000 + wi}/BENCHUSR/{jn}'
    # Append to queue (earlier completions remain queued!) to verify *LAST + EXPECT_JOB
    with open(cf_q, 'a') as f:
        f.write(qj + '\n')
    kv = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=8',
                   'WORKER_PGM=BMWORK', 'RUN_TAG=9001', f'WRK_IDX={wi}',
                   f'OWN_FILE={pjob_own}', f'OWN_BAK={pjob_bak}',
                   f'PJOB_LOG={pjob_log_a9}', 'PJOB_MBR=P9001',
                   f'MBRD0100_FILE={f_mbrd_a9}',
                   f'EXPECT_JOB={jn}', f'CPC1221_FILE={cf_q}'], expect_rc=0)
    assert kv['CAPTURED_QJOB'] == qj
# Mismatched EXPECT_JOB MUST fail AND leave uncorrelated message intact!
with open(cf_q, 'a') as f:
    f.write('410099/OTHER/UNRELATED\n')
kv = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=9',
               'WORKER_PGM=BMWORK', 'RUN_TAG=9001', 'WRK_IDX=9',
               f'OWN_FILE={pjob_own}', f'OWN_BAK={pjob_bak}',
               f'PJOB_LOG={pjob_log_a9}', 'PJOB_MBR=P9001',
               f'MBRD0100_FILE={f_mbrd_a9}',
               'EXPECT_JOB=B900100009', f'CPC1221_FILE={cf_q}'], expect_rc=1)
assert kv['SUBMIT_STATUS'] == 'POST_SUBMIT_FAILED'
with open(cf_q) as f:
    assert '410099/OTHER/UNRELATED' in f.read()
# Duplicate qualified job ID MUST be rejected by OWN_SAVE ADD_PJOB too!
pjob_dup_own = os.path.join(tmp, 'pjob_dup_own.txt')
pjob_dup_bak = os.path.join(tmp, 'pjob_dup_own.bak')
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={pjob_dup_own}',
          f'OWN_BAK={pjob_dup_bak}', 'SET_RTAG=9001',
          'ADD_PJOB=410008/BENCHUSR/B900100008'],
         expect_rc=0)
kv_dup_p = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                     'POOL_SBSLIB=BMSUITE', f'OWN_FILE={pjob_dup_own}',
                     f'OWN_BAK={pjob_dup_bak}',
                     'ADD_PJOB=410008/BENCHUSR/B900100008'], expect_rc=1)
assert kv_dup_p['OWN_SAVE_STATUS'] == 'DUPLICATE_PJOB_REJECTED', kv_dup_p
kv_dup_rd = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                      'POOL_SBSLIB=BMSUITE', f'OWN_FILE={pjob_dup_own}',
                      f'OWN_BAK={pjob_dup_bak}'], expect_rc=0)
assert kv_dup_rd['OWN_PJOB_COUNT'] == '1', kv_dup_rd
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={pjob_own}', f'OWN_BAK={pjob_bak}',
          'SET_UNRESOLVED=NONE'], expect_rc=0)
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={pjob_own}', f'OWN_BAK={pjob_bak}',
               f'PJOB_LOG={pjob_log_a9}', 'PJOB_MBR=P9001',
               f'MBRD0100_FILE={f_mbrd_a9}'], expect_rc=0)
assert kv['OWN_PJOB_COUNT'] == '8'
assert kv['OWN_PJOB_8'] == '410008/BENCHUSR/B900100008'

# A10. CHECK_RTAG rejects duplicate owner keys AND trailing records after RTAG_END=1
f_mbrd_a10 = write_bin('mbrd_a10.bin', make_mbrd0100('BMPOOL RTAG BMSUITE/SBSA'))
for label, txt in [
    ('dup_sbs',
     "RTAG_MAGIC=BMSUITE_RTAG_V1\nRTAG_LIB=BMSUITE\nRTAG_SBS=SBSB\n"
     "RTAG_SBS=SBSA\nRTAG_END=1\n"),
    ('trailing',
     "RTAG_MAGIC=BMSUITE_RTAG_V1\nRTAG_LIB=BMSUITE\nRTAG_SBS=SBSA\n"
     "RTAG_END=1\nRTAG_SBS=SBSB\n"),
]:
    rf = os.path.join(tmp, f'rtag_{label}.txt')
    with open(rf, 'w') as f:
        f.write(txt)
    for exp in ('YES', 'NO'):
        kv = run_pool(['ACTION=CHECK_RTAG', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                       'POOL_SBSLIB=BMSUITE', f'RTAG_FILE={rf}',
                       f'MBRD0100_FILE={f_mbrd_a10}',
                       f'EXPECT_OWNER={exp}'], expect_rc=1)
        assert kv['RTAG_OWNER_STATUS'] == 'INVALID_OR_FOREIGN', (label, exp, kv)

# =====================================================================
# PART B: Case-Folding REXX/400 Lifecycle Harness (Scenarios A-N)
# =====================================================================
class MockOS400:
    def __init__(self):
        self.objs = {
            ('BMSUITE', 'BMPOOL', '*PGM'): ('1261221000001', 'BMPOOL'),
            ('BMSUITE', 'BMWORK', '*PGM'): ('1261221000002', 'BMWORK'),
        }
        self.files = {}
        self.pf_text = {}        # (lib, fname) -> TEXT(...)
        self.mbr_text = {}       # (lib, fname, mbr) -> TEXT(...)
        self.file_max_recs = {}  # (lib, fname) -> int or None (*NOMAX)
        self.file_mbr_base = {}  # (lib, fname) -> extra member count for boundary tests
        self.fail_clear_pjobs = False
        self.fail_set_rtag_none = False
        self.fail_write_rtag = False
        self.fail_save_match = None
        self.fail_grtobjaut = False
        self.time_sec = 1000
        self.cur_worker_qjob = None
        self.pf_attr = {}
        self.pf_pub_aut = {}
        self.chkobj_err = {}
        self.delay_job_end_polls = 0
        self.worker_pool_id = 3
        self.locks = set()
        self.sbs_state = {}
        self.sbs_entries = {}  # (lib, sbs) -> {'jobqe_att':bool, 'maxact':str, 'poolid':int, 'cls':str}
        self.queue_jobs = {}
        self.job_status = {}   # qjob -> '*ACTIVE' / '*JOBQ' / '*OUTQ'
        self.queue_held = {}
        self.cmd_log = []
        self.fail_on = {}
        self.breach_base = False
        self.drop_private_pool_row = False
        self.cpf1606_left = 0
        self.endjob_returns_cpf1363 = False
        self.auto_run_workers = True
        self.sbm_fail_at = 0
        self.fail_clear_own_write = False
        self.fail_post_submit_pri = False
        self.sbm_count = 0
        self.job_num_seq = 410000  # Independent of run_tag!
        self.sbm_cpc_queue = []
        self.fail_capture_sbm = False
        self.jobi0150_err = ''
        self.sv_file = f_sv_nomax
        self.jobq_status = {}
        self.jobq_alloc = {}
        self.spools = []
        self.spools_by_name = {}
        self.prtf_ovr = {}
        self.ts_seq = 100
        self.fs_dir = os.path.join(tmp, f'mock_fs_{id(self)}')
        os.makedirs(self.fs_dir, exist_ok=True)

    def next_ts(self):
        self.ts_seq += 1
        hh = (self.ts_seq // 3600) % 24
        mm = (self.ts_seq // 60) % 60
        ss = self.ts_seq % 60
        return f'1261221{hh:02d}{mm:02d}{ss:02d}'

    def path_for(self, lib, fname, mbr=None):
        key = f"{lib}_{fname}_{mbr or 'MAIN'}.dat"
        return os.path.join(self.fs_dir, key)

    def make_live_bins(self, lib, sbs):
        st = self.sbs_state.get((lib, sbs))
        pools = [
            make_pool(1, 4096, 1, '*MACHINE'),
            make_pool(2, 1000 if self.breach_base else 8192, 10, '*BASE'),
        ]
        if st and st['status'] == '*ACTIVE' and not self.drop_private_pool_row:
            pools.append(make_pool(3, st['kb'], st['act'], sbs,
                                   sbs=sbs, sbslib=lib, paging='*FIXED'))
        s3_p = write_bin('live_s3.bin', make_ssts0300(pools))
        sbs_p = None
        if st:
            sbs_p = write_bin('live_sbs.bin', make_sbsi0100(
                status=st['status'], max_jobs=0xFFFFFFFF,
                active_jobs=st['active_jobs'], pool2_name='*USERPOOL',
                pool2_size=st['kb'], pool2_act=st['act']))
        return s3_p, self.sv_file, sbs_p

    def exec_cmd(self, cmd, rexx_ctx):
        self.cmd_log.append(cmd)
        if re.search(r'OVRDBF\s+FILE\(STDOUT\)', cmd):
            raise AssertionError(f"REXX/400 violation: OVRDBF STDOUT: {cmd}")
        if re.search(r'CLRJOBQ|HLDJOBQ|RLSJOBQ', cmd):
            raise AssertionError(f"Destructive queue op forbidden: {cmd}")
        if re.search(r'OVRDBF\s+FILE\(STDIN\)', cmd):
            if rexx_ctx['stdin_opened']:
                raise AssertionError(f"REXX/400 violation: 2nd OVRDBF STDIN: {cmd}")
            rexx_ctx['stdin_opened'] = True
            m = re.search(r'TOFILE\(([^/]+)/([^)]+)\)', cmd)
            rexx_ctx['stdin_open_file'] = (m.group(1), m.group(2))
            p = self.files[(m.group(1), m.group(2), None)]
            with open(p) as f:
                rexx_ctx['stdin_lines'] = [ln.rstrip('\r\n') for ln in f]
            return 0
        if re.search(r'DLTOVR\s+FILE\(STDIN\)', cmd):
            rexx_ctx['stdin_lines'] = []
            # Real OS/400 REXX/400 keeps stdin_open_file locked until invocation exit!
            return 0
        if cmd.startswith('STRREXPRC '):
            if 'STRREXPRC' in self.fail_on:
                val = self.fail_on['STRREXPRC']
                r = val(cmd) if callable(val) else val
                if r is not None:
                    return r
            mp = re.search(r"PARM\('([^']*)'\)", cmd)
            rc_sub, _ = run_rexx(self, mp.group(1), ext_queue=rexx_ctx['ext_queue'])
            return 0 if rc_sub == 0 else 'CPF7CFF'

        op = cmd.split()[0]
        if op in self.fail_on:
            val = self.fail_on[op]
            if callable(val):
                r = val(cmd)
                if r is not None:
                    return r
            else:
                return val

        if op == 'CHKOBJ':
            m = re.search(r'OBJ\(([^/]+)/([^)]+)\)\s+OBJTYPE\(([^)]+)\)(?:\s+MBR\(([^)]+)\))?', cmd)
            lib, obj, otype, mbr = m.group(1), m.group(2), m.group(3), m.group(4)
            if otype == '*FILE' and mbr:
                file_exists = any(k[:2] == (lib, obj) for k in self.files)
                if not file_exists:
                    return 'CPF9801'
                return 0 if (lib, obj, mbr) in self.files else 'CPF9815'
            if otype == '*FILE':
                return 0 if any(k[:2] == (lib, obj) for k in self.files) else 'CPF9801'
            return 0 if (lib, obj, otype) in self.objs else 'CPF9801'

        if op == 'CRTDTAARA':
            m = re.search(r'DTAARA\(([^/]+)/([^)]+)\)', cmd)
            mt = re.search(r"TEXT\('([^']*)'\)", cmd)
            self.objs[(m.group(1), m.group(2), '*DTAARA')] = (
                self.next_ts(), mt.group(1) if mt else '')
            return 0
        if op == 'ALCOBJ':
            m = re.search(r'OBJ\(\(([^/]+)/(\S+)\s+(\*\S+)', cmd)
            k = (m.group(1), m.group(2), m.group(3))
            # Real OS/400 ALCOBJ rejects *JOBD, *CLS, *JOBQ!
            if k[2] not in ('*DTAARA', '*SBSD', '*FILE', '*PGM'):
                return 'CPD0084'
            if k[2] != '*DTAARA' and k not in self.objs:
                return 'CPF9801'
            if k in self.locks:
                return 'CPF1002'
            self.locks.add(k)
            return 0
        if op == 'DLCOBJ':
            m = re.search(r'OBJ\(\(([^/]+)/(\S+)\s+(\*\S+)', cmd)
            k = (m.group(1), m.group(2), m.group(3))
            if k[2] not in ('*DTAARA', '*SBSD', '*FILE', '*PGM'):
                return 'CPD0084'
            self.locks.discard(k)
            return 0
        if op == 'CRTPF':
            m = re.search(r'FILE\(([^/]+)/([^)]+)\)', cmd)
            lib, fname = m.group(1), m.group(2)
            mt = re.search(r"TEXT\('([^']*)'\)", cmd)
            p = self.path_for(lib, fname, None)
            open(p, 'w').close()
            self.files[(lib, fname, None)] = p
            self.pf_text[(lib, fname)] = mt.group(1) if mt else ''
            self.file_max_recs[(lib, fname)] = None if 'SIZE(*NOMAX)' in cmd else 13000
            if 'MBR(*NONE)' not in cmd:
                # Default IBM CRTPF creates an initial member consuming 1 of 32767 slots!
                mp = self.path_for(lib, fname, fname)
                open(mp, 'w').close()
                self.files[(lib, fname, fname)] = mp
            return 0
        if op == 'CHGPF':
            m = re.search(r'FILE\(([^/]+)/([^)]+)\)', cmd)
            lib, fname = m.group(1), m.group(2)
            if not any(k[:2] == (lib, fname) for k in self.files):
                return 'CPF9812'
            if 'SIZE(*NOMAX)' in cmd:
                self.file_max_recs[(lib, fname)] = None
            return 0
        if op == 'ADDPFM':
            m = re.search(r'FILE\(([^/]+)/([^)]+)\)\s+MBR\(([^)]+)\)', cmd)
            lib, fname, mbr = m.group(1), m.group(2), m.group(3)
            mt = re.search(r"TEXT\('([^']*)'\)", cmd)
            cur_mbrs = sum(1 for k in self.files if k[0] == lib and k[1] == fname and k[2] is not None)
            cur_mbrs += self.file_mbr_base.get((lib, fname), 0)
            if cur_mbrs >= 32767:
                return 'CPF7302'
            p = self.path_for(lib, fname, mbr)
            if not os.path.exists(p):
                open(p, 'w').close()
            self.files[(lib, fname, mbr)] = p
            self.mbr_text[(lib, fname, mbr)] = mt.group(1) if mt else ''
            return 0
        if op == 'RMVM':
            m = re.search(r'FILE\(([^/]+)/([^)]+)\)\s+MBR\(([^)]+)\)', cmd)
            lib, fname, mbr = m.group(1), m.group(2), m.group(3)
            if not any(k[:2] == (lib, fname) for k in self.files):
                return 'CPF9812'
            k = (lib, fname, mbr)
            if k not in self.files:
                return 'CPF7310'
            p = self.files.pop(k)
            if os.path.exists(p):
                os.remove(p)
            return 0
        if op == 'DLTF':
            m = re.search(r'FILE\(([^/]+)/([^)]+)\)', cmd)
            lib, fname = m.group(1), m.group(2)
            # Real OS/400 REXX/400 rejects DLTF while STDIN is bound in same invocation!
            if rexx_ctx.get('stdin_open_file') == (lib, fname):
                return 'CPF3202'
            for k in [k for k in list(self.files.keys()) if k[0] == lib and k[1] == fname]:
                p = self.files.pop(k)
                if os.path.exists(p):
                    os.remove(p)
            return 0
        if op == 'OVRPRTF':
            mf = re.search(r'FILE\(([^)]+)\)', cmd)
            ms = re.search(r'SPLFNAME\(([^)]+)\)', cmd)
            mh = 'HOLD(*YES)' in cmd
            if mf:
                self.prtf_ovr[mf.group(1)] = (ms.group(1) if ms else mf.group(1), mh)
            return 0
        if op == 'DLTOVR':
            mf = re.search(r'FILE\(([^)]+)\)', cmd)
            if mf:
                self.prtf_ovr.pop(mf.group(1), None)
            return 0
        if op == 'CHGSPLFA':
            mf = re.search(r'FILE\(([^)]+)\)', cmd)
            sn = mf.group(1) if mf else 'QPRTSBSD'
            return 0 if self.spools_by_name.get(sn, []) else 'CPF3303'
        if op == 'DLTSPLF':
            mf = re.search(r'FILE\(([^)]+)\)', cmd)
            sn = mf.group(1) if mf else 'QPRTSBSD'
            lst = self.spools_by_name.get(sn, [])
            if not lst:
                return 'CPF3303'
            lst.pop()
            return 0
        if op == 'DSPSBSD':
            m = re.search(r'SBSD\(([^/]+)/([^)]+)\)', cmd)
            lib, sbs = m.group(1), m.group(2)
            ent = self.sbs_entries.get((lib, sbs), {
                'jobqe_att': True, 'maxact': '*NOMAX', 'poolid': 2, 'cls': sbs
            })
            lines = ['JOB QUEUE ENTRIES']
            if ent['jobqe_att']:
                p5 = ent.get('maxpty5', '*NOMAX')
                lines.append(f"  10  {sbs}  {lib}  {ent['maxact']}  MAXPTY5={p5}")
            for xjq in ent.get('extra_jobqes', []):
                lines.append(xjq)
            lines.append('ROUTING ENTRIES')
            for xr in ent.get('extra_rtges', []):
                lines.append(xr)
            pgmlib = ent.get('pgmlib', 'QSYS')
            rtge_ma = ent.get('rtge_maxact', '*NOMAX')
            lines.append(
                f"  9999  QCMD  {pgmlib}  *ANY  {ent['poolid']}  "
                f"{ent['cls']}  {lib}  {rtge_ma}"
            )
            txt = '\n'.join(lines) + '\n'
            self.spools.append(txt)
            sn = self.prtf_ovr.get('QPRTSBSD', ('QPRTSBSD', False))[0]
            self.spools_by_name.setdefault(sn, []).append(txt)
            return 0
        if op == 'CPYSPLF':
            mf = re.search(r'FILE\(([^)]+)\)', cmd)
            m = re.search(r'TOFILE\(([^/]+)/([^)]+)\)', cmd)
            sn = mf.group(1) if mf else 'QPRTSBSD'
            lst = self.spools_by_name.get(sn, [])
            if not lst:
                return 'CPF3303'
            if 'SPLNBR(*LAST)' not in cmd and len(lst) > 1:
                return 'CPF3340'  # Ambiguous *ONLY when >1 spool exists!
            p = self.files[(m.group(1), m.group(2), None)]
            with open(p, 'w') as f:
                f.write(lst[-1])
            return 0
        if op == 'GRTOBJAUT':
            return 'CPF2207' if self.fail_grtobjaut else 0
        if op in ('ADDJOBQE', 'ADDRTGE', 'DLYJOB'):
            return 0
        if op == 'CRTJOBQ':
            m = re.search(r'JOBQ\(([^/]+)/([^)]+)\).*TEXT\(\'([^\']*)\'\)', cmd)
            k = (m.group(1), m.group(2), '*JOBQ')
            if k in self.objs:
                return 'CPF2112'
            self.objs[k] = (self.next_ts(), m.group(3))
            self.queue_jobs.setdefault((m.group(1), m.group(2)), [])
            return 0
        if op == 'CRTCLS':
            m = re.search(r'CLS\(([^/]+)/([^)]+)\).*TEXT\(\'([^\']*)\'\)', cmd)
            k = (m.group(1), m.group(2), '*CLS')
            if k in self.objs:
                return 'CPF2112'
            self.objs[k] = (self.next_ts(), m.group(3))
            return 0
        if op == 'CRTJOBD':
            m = re.search(r'JOBD\(([^/]+)/([^)]+)\).*TEXT\(\'([^\']*)\'\)', cmd)
            k = (m.group(1), m.group(2), '*JOBD')
            if k in self.objs:
                return 'CPF2112'
            self.objs[k] = (self.next_ts(), m.group(3))
            return 0
        if op == 'CRTSBSD':
            m = re.search(r'SBSD\(([^/]+)/([^)]+)\)\s+POOLS\(\(1 \*BASE\) \(2 (\d+) (\d+)\)\).*TEXT\(\'([^\']*)\'\)', cmd)
            lib, sbs, kb, act, txt = m.group(1), m.group(2), int(m.group(3)), int(m.group(4)), m.group(5)
            self.objs[(lib, sbs, '*SBSD')] = (self.next_ts(), txt)
            self.sbs_state[(lib, sbs)] = {'status': '*INACTIVE', 'kb': kb, 'act': act, 'active_jobs': 0}
            self.sbs_entries[(lib, sbs)] = {'jobqe_att': True, 'maxact': '*NOMAX', 'poolid': 2, 'cls': sbs}
            return 0
        if op == 'CHGSBSD':
            m = re.search(r'SBSD\(([^/]+)/([^)]+)\)\s+POOLS\(\(2 (\d+) (\d+)\)\)', cmd)
            lib, sbs, kb, act = m.group(1), m.group(2), int(m.group(3)), int(m.group(4))
            self.sbs_state[(lib, sbs)]['kb'] = kb
            self.sbs_state[(lib, sbs)]['act'] = act
            return 0
        if op == 'STRSBS':
            m = re.search(r'SBSD\(([^/]+)/([^)]+)\)', cmd)
            st = self.sbs_state[(m.group(1), m.group(2))]
            if st['status'] == '*ACTIVE':
                return 'CPF1010'
            st['status'] = '*ACTIVE'
            return 0
        if op == 'ENDSBS':
            m = re.search(r'SBS\(([^)]+)\)', cmd)
            sbs = m.group(1)
            for (l, s), st in self.sbs_state.items():
                if s == sbs and st['status'] == '*ACTIVE':
                    st['status'] = '*INACTIVE'
                    st['active_jobs'] = 0
                    return 0
            return 'CPF1054'
        if op == 'DLTSBSD':
            m = re.search(r'SBSD\(([^/]+)/([^)]+)\)', cmd)
            self.objs.pop((m.group(1), m.group(2), '*SBSD'), None)
            self.locks.discard((m.group(1), m.group(2), '*SBSD'))
            self.sbs_state.pop((m.group(1), m.group(2)), None)
            return 0
        if op == 'DLTJOBD':
            m = re.search(r'JOBD\(([^/]+)/([^)]+)\)', cmd)
            self.objs.pop((m.group(1), m.group(2), '*JOBD'), None)
            self.locks.discard((m.group(1), m.group(2), '*JOBD'))
            return 0
        if op == 'DLTCLS':
            m = re.search(r'CLS\(([^/]+)/([^)]+)\)', cmd)
            self.objs.pop((m.group(1), m.group(2), '*CLS'), None)
            self.locks.discard((m.group(1), m.group(2), '*CLS'))
            return 0
        if op == 'DLTJOBQ':
            m = re.search(r'JOBQ\(([^/]+)/([^)]+)\)', cmd)
            self.objs.pop((m.group(1), m.group(2), '*JOBQ'), None)
            self.locks.discard((m.group(1), m.group(2), '*JOBQ'))
            return 0
        if op == 'SBMJOB':
            assert 'RTGDTA(QCMDB)' in cmd, f"SBMJOB must specify RTGDTA(QCMDB): {cmd}"
            self.sbm_count += 1
            if self.sbm_fail_at and self.sbm_count == self.sbm_fail_at:
                return 'CPF1338'
            mj = re.search(r'JOB\(([^)]+)\)', cmd)
            mq = re.search(r'JOBQ\(([^/]+)/([^)]+)\)', cmd)
            mp = re.search(r"PARM\('([^']+)'\)", cmd)
            jname = mj.group(1)
            qkey = (mq.group(1), mq.group(2))
            self.job_num_seq += 1
            qjob = f"{self.job_num_seq:06d}/BENCHUSR/{jname}"
            self.sbm_cpc_queue.append(qjob)
            self.queue_jobs.setdefault(qkey, []).append(qjob)
            self.job_status[qjob] = '*JOBQ'
            if self.auto_run_workers and not self.queue_held.get(qkey, False):
                run_rexx(self, mp.group(1))
                self.job_status[qjob] = '*OUTQ'
                if qjob in self.queue_jobs[qkey]:
                    self.queue_jobs[qkey].remove(qjob)
            return 0
        if op == 'ENDJOB':
            mj = re.search(r'JOB\(([^)]+)\)', cmd)
            qjob = mj.group(1)
            assert '/' in qjob, f"ENDJOB must use qualified num/user/name, got {qjob}"
            if self.endjob_returns_cpf1363:
                return 'CPF1363'
            if qjob in self.job_status and self.job_status[qjob] != '*OUTQ':
                self.job_status[qjob] = '*OUTQ'
                for qk, jl in self.queue_jobs.items():
                    if qjob in jl:
                        jl.remove(qjob)
                return 0
            return 'CPF1362'
        if op == 'CALL':
            m = re.search(r'PGM\(([^/]+)/([^)]+)\)(?:\s+PARM\((.*)\))?$', cmd)
            lib, pgm, raw_p = m.group(1), m.group(2), m.group(3) or ''
            if pgm != 'BMPOOL':
                return 0
            c_args = re.findall(r"'([^']*)'", raw_p)
            mapped = []
            sbs_n, lib_n, act_n, otype_n, qjob_n, pf_n, rmbr_n, pmbr_n = 'BMPOOL', lib, '', '', '', '', '', ''
            for a in c_args:
                if a.startswith('POOL_SBS='): sbs_n = a.split('=', 1)[1]
                elif a.startswith('POOL_SBSLIB='): lib_n = a.split('=', 1)[1]
                elif a.startswith('ACTION='): act_n = a.split('=', 1)[1]
                elif a.startswith('OBJ_TYPE='): otype_n = a.split('=', 1)[1]
                elif a.startswith('QUAL_JOB='): qjob_n = a.split('=', 1)[1]
                elif a.startswith('PF_NAME='): pf_n = a.split('=', 1)[1]
                elif a.startswith('RTAG_MBR='): rmbr_n = a.split('=', 1)[1]
                elif a.startswith('PJOB_MBR='): pmbr_n = a.split('=', 1)[1]
                if a == 'CLEAR_PJOBS=YES' and self.fail_clear_pjobs:
                    return 'CEE9901'
                if a == 'SET_RTAG=NONE' and self.fail_set_rtag_none:
                    return 'CEE9901'
                if a == 'ACTION=WRITE_RTAG' and self.fail_write_rtag:
                    return 'CEE9901'
                if self.fail_save_match:
                    if callable(self.fail_save_match):
                        if self.fail_save_match(c_args):
                            return 'CEE9901'
                    elif self.fail_save_match in a:
                        return 'CEE9901'
                if a.startswith('OWN_FILE='):
                    mo = re.match(r'OWN_FILE=([^/]+)/([^(]+)\(([^)]+)\)', a)
                    mapped.append(f'OWN_FILE={self.path_for(mo.group(1), mo.group(2), mo.group(3))}')
                elif a.startswith('OWN_BAK='):
                    mo = re.match(r'OWN_BAK=([^/]+)/([^(]+)\(([^)]+)\)', a)
                    mapped.append(f'OWN_BAK={self.path_for(mo.group(1), mo.group(2), mo.group(3))}')
                elif a.startswith('RTAG_FILE='):
                    mo = re.match(r'RTAG_FILE=([^/]+)/([^(]+)\(([^)]+)\)', a)
                    mapped.append(f'RTAG_FILE={self.path_for(mo.group(1), mo.group(2), mo.group(3))}')
                elif a.startswith('PJOB_LOG='):
                    mo = re.match(r'PJOB_LOG=([^/]+)/([^(]+)\(([^)]+)\)', a)
                    mapped.append(f'PJOB_LOG={self.path_for(mo.group(1), mo.group(2), mo.group(3))}')
                elif a.startswith('WRK_FILE='):
                    mo = re.match(r'WRK_FILE=([^/]+)/([^(]+)\(([^)]+)\)', a)
                    mapped.append(f'WRK_FILE={self.path_for(mo.group(1), mo.group(2), mo.group(3))}')
                elif a.startswith('OUT_FILE='):
                    mo = re.match(r'OUT_FILE=([^/]+)/([^(]+)(?:\(([^)]+)\))?$', a)
                    olib, ofn, ombr = mo.group(1), mo.group(2), mo.group(3)
                    if ombr is not None and (olib, ofn, ombr) not in self.files:
                        cur_m = sum(1 for k in self.files
                                    if k[0] == olib and k[1] == ofn and k[2] is not None)
                        cur_m += self.file_mbr_base.get((olib, ofn), 0)
                        if cur_m >= 32767:
                            return 'CPF7302'
                    p = self.path_for(olib, ofn, ombr)
                    self.files[(olib, ofn, ombr)] = p
                    mapped.append(f'OUT_FILE={p}')
                elif a.startswith('SBS_ENTRIES_FILE='):
                    mo = re.match(r'SBS_ENTRIES_FILE=([^/]+)/([^)]+)$', a)
                    p = self.files[(mo.group(1), mo.group(2), None)]
                    mapped.append(f'SBS_ENTRIES_FILE={p}')
                else:
                    mapped.append(a)
            s3_p, sv_p, sbs_p = self.make_live_bins(lib_n, sbs_n)
            mapped.extend([f'SSTS0300_FILE={s3_p}', f'SYSVAL_FILE={sv_p}'])
            if act_n == 'CHECK_INACTIVE' and self.cpf1606_left > 0:
                self.cpf1606_left -= 1
                mapped.append('SBSI0100_ERR=CPF1606')
            elif sbs_p:
                mapped.append(f'SBSI0100_FILE={sbs_p}')
            if act_n == 'VERIFY_WORKER':
                if self.jobi0150_err:
                    mapped.append(f'JOBI0150_ERR={self.jobi0150_err}')
                elif self.cur_worker_qjob:
                    qn, qu, qj = self.cur_worker_qjob.split('/')
                    jp = write_bin('live_job.bin', make_jobi0150(
                        job=qj, user=qu, num=qn,
                        pool_id=self.worker_pool_id, jtype='B'))
                    mapped.append(f'JOBI0150_FILE={jp}')
                else:
                    kv_v = dict(x.split('=', 1) for x in c_args if '=' in x)
                    exp_j = kv_v.get('EXPECT_JOB', 'B800100001')
                    jp = write_bin('live_job.bin', make_jobi0150(
                        job=exp_j, pool_id=self.worker_pool_id, jtype='B'))
                    mapped.append(f'JOBI0150_FILE={jp}')
            if act_n == 'SUBMIT_WORKER':
                self.sbm_count += 1
                kv_s = dict(x.split('=', 1) for x in c_args if '=' in x)
                jname = kv_s['EXPECT_JOB']
                if self.sbm_fail_at and self.sbm_count == self.sbm_fail_at:
                    # Route CPF1338 through real BMPOOL.C Stage 1 -> Stage 2
                    # guard save -> QCAPCMD CPF1338 -> internal clear -> CEE9901!
                    mapped.append('SUBMIT_ERR=CPF1338')
                    if self.fail_clear_own_write:
                        mapped.append('FAIL_CLEAR_OWN_WRITE=YES')
                else:
                    qkey = (lib_n, sbs_n)
                    self.job_num_seq += 1
                    qjob = f"{self.job_num_seq:06d}/BENCHUSR/{jname}"
                    self.sbm_cpc_queue.append(qjob)
                    self.queue_jobs.setdefault(qkey, []).append(qjob)
                    self.job_status[qjob] = '*JOBQ'
                    if self.auto_run_workers and not self.queue_held.get(qkey, False):
                        w_i5 = f"{int(kv_s['WRK_IDX']):05d}"
                        wparm = (f"{lib_n} {kv_s['RELEASE']} WORKER_RUN {sbs_n} "
                                 f"{kv_s['POOL_REQ_KB']} {kv_s['ACTLVL_REQ']} "
                                 f"{kv_s['WORKER_PGM']} {kv_s['RUN_TAG']} {w_i5}")
                        prev_wq = self.cur_worker_qjob
                        self.cur_worker_qjob = qjob
                        run_rexx(self, wparm)
                        self.cur_worker_qjob = prev_wq
                        self.job_status[qjob] = '*OUTQ'
                        if qjob in self.queue_jobs[qkey]:
                            self.queue_jobs[qkey].remove(qjob)
                    if self.fail_capture_sbm:
                        cf = os.path.join(self.fs_dir, 'cpc1221_empty.txt')
                        open(cf, 'w').close()
                        mapped.append(f'CPC1221_FILE={cf}')
                    else:
                        cf = os.path.join(self.fs_dir, 'cpc1221.txt')
                        with open(cf, 'w') as f:
                            f.write('\n'.join(self.sbm_cpc_queue) + '\n')
                        mapped.append(f'CPC1221_FILE={cf}')
            if act_n == 'CHECK_JOB_END':
                if not qjob_n:
                    if self.delay_job_end_polls > 0:
                        self.delay_job_end_polls -= 1
                        j2p = write_bin('live_j2.bin', make_jobi0200('*ACTIVE'))
                    elif any(v != '*OUTQ' for v in self.job_status.values()):
                        j2p = write_bin('live_j2.bin', make_jobi0200('*ACTIVE'))
                    else:
                        j2p = write_bin('live_j2.bin', make_jobi0200('*OUTQ'))
                    mapped.append(f'JOBI0200_FILE={j2p}')
                else:
                    st_j = self.job_status.get(qjob_n)
                    if st_j is None:
                        mapped.append('JOBI0200_ERR=CPF3C53')
                    elif st_j.startswith('CPF'):
                        mapped.append(f'JOBI0200_ERR={st_j}')
                    else:
                        j2p = write_bin('live_j2.bin', make_jobi0200(st_j))
                        mapped.append(f'JOBI0200_FILE={j2p}')
            if act_n in ('CHECK_RTAG', 'WRITE_RTAG') and rmbr_n and (lib_n, 'BMWRKT', rmbr_n) in self.files:
                mt = self.mbr_text.get((lib_n, 'BMWRKT', rmbr_n), '')
                mp_f = write_bin('live_mbrd.bin', make_mbrd0100(text=mt))
                mapped.append(f'MBRD0100_FILE={mp_f}')
            elif pmbr_n and (lib_n, 'BMWRKT', pmbr_n) in self.files:
                mt = self.mbr_text.get((lib_n, 'BMWRKT', pmbr_n), '')
                mp_f = write_bin('live_mbrd_p.bin', make_mbrd0100(text=mt))
                mapped.append(f'MBRD0100_FILE={mp_f}')
            elif act_n == 'OWN_READ':
                # Mirror OS/400 OWN_READ: if BMWRKT(P<rtag>) exists, supply it
                # (checking BMOWN then BMOWNB when primary is truncated)!
                if not any(a.startswith('PJOB_LOG=') for a in c_args):
                    rt_v = ''
                    for mf_n in ('BMOWN', 'BMOWNB'):
                        own_p = self.path_for(lib_n, mf_n, sbs_n)
                        if os.path.exists(own_p):
                            with open(own_p, 'rb') as fp_r:
                                for ln_r in fp_r.read().splitlines():
                                    if ln_r.startswith(b'OWN_RTAG='):
                                        rt_v = ln_r[9:].decode('ascii', 'ignore').strip()
                                        break
                        if rt_v:
                            break
                    if rt_v and rt_v != 'NONE' and (lib_n, 'BMWRKT', 'P' + rt_v) in self.files:
                        mt = self.mbr_text.get((lib_n, 'BMWRKT', 'P' + rt_v), '')
                        mp_f = write_bin('live_mbrd_o.bin', make_mbrd0100(text=mt))
                        mapped.append(f'MBRD0100_FILE={mp_f}')
                        mapped.append(f"PJOB_LOG={self.path_for(lib_n, 'BMWRKT', 'P' + rt_v)}")
            if act_n == 'PRINT_WRK':
                wmbr_n = ''
                for a in c_args:
                    if a.startswith('WRK_MBR='):
                        wmbr_n = a.split('=', 1)[1]
                if wmbr_n and (lib_n, 'BMWRKW', wmbr_n) in self.files:
                    wmt = self.mbr_text.get((lib_n, 'BMWRKW', wmbr_n), '')
                    wmp_f = write_bin('live_mbrd_w.bin', make_mbrd0100(text=wmt))
                    mapped.append(f'WRK_MBRD_FILE={wmp_f}')
            if act_n == 'VERIFY_LOCK':
                ts_l, txt_l = self.objs.get((lib_n, 'BMLOCK', '*DTAARA'), ('', ''))
                paut_l = self.pf_pub_aut.get((lib_n, 'BMLOCK'), '*EXCLUDE')
                op_f = write_bin('live_lock.bin', make_objd0200(
                    name='BMLOCK', lib=lib_n, otype='*DTAARA',
                    crt_ts=ts_l or '1261221000010', text=txt_l))
                ua_f = write_bin('live_usra_lk.bin', make_usra0100(obj_aut=paut_l))
                mapped.append(f'OBJD0200_FILE={op_f}')
                mapped.append(f'USRA0100_FILE={ua_f}')
            if act_n == 'VERIFY_PF' and pf_n:
                txt = self.pf_text.get((lib_n, pf_n), '')
                attr = self.pf_attr.get((lib_n, pf_n), 'PF')
                paut = self.pf_pub_aut.get((lib_n, pf_n), '*EXCLUDE')
                op_f = write_bin('live_pf.bin', make_objd0200(
                    name=pf_n, lib=lib_n, otype='*FILE', crt_ts='1261221000010',
                    text=txt, obj_attr=attr))
                ua_f = write_bin('live_usra.bin', make_usra0100(obj_aut=paut))
                mapped.append(f'OBJD0200_FILE={op_f}')
                mapped.append(f'USRA0100_FILE={ua_f}')
            elif act_n == 'PREPARE':
                for ot, argk, fn in [
                    ('*SBSD', 'OBJD0200_FILE', 'live_objd_sbsd.bin'),
                    ('*JOBD', 'OBJD_JOBD_FILE', 'live_objd_jobd.bin'),
                    ('*JOBQ', 'OBJD_JOBQ_FILE', 'live_objd_jobq.bin'),
                    ('*CLS',  'OBJD_CLS_FILE',  'live_objd_cls.bin'),
                ]:
                    if (lib_n, sbs_n, ot) in self.objs:
                        ts, txt = self.objs[(lib_n, sbs_n, ot)]
                        op_f = write_bin(fn, make_objd0200(
                            name=sbs_n, lib=lib_n, otype=ot, crt_ts=ts, text=txt))
                        mapped.append(f'{argk}={op_f}')
                if (lib_n, sbs_n, '*JOBQ') in self.objs:
                    jq_cnt = len(self.queue_jobs.get((lib_n, sbs_n), []))
                    jq_st = self.jobq_status.get((lib_n, sbs_n), 'RELEASED')
                    if (lib_n, sbs_n) in self.jobq_alloc:
                        jq_sn, jq_sl = self.jobq_alloc[(lib_n, sbs_n)]
                    elif self.sbs_state.get((lib_n, sbs_n), {}).get('status') == '*ACTIVE':
                        jq_sn, jq_sl = sbs_n, lib_n
                    else:
                        jq_sn, jq_sl = '', ''
                    jq_f = write_bin('live_jobq.bin', make_jobq0100(
                        jq_cnt, status=jq_st, sbs_name=jq_sn, sbs_lib=jq_sl))
                    mapped.append(f'JOBQ0100_FILE={jq_f}')
            elif otype_n and (lib_n, sbs_n, otype_n) in self.objs:
                ts, txt = self.objs[(lib_n, sbs_n, otype_n)]
                op_f = write_bin('live_objd.bin', make_objd0200(
                    name=sbs_n, lib=lib_n, otype=otype_n, crt_ts=ts, text=txt))
                mapped.append(f'OBJD0200_FILE={op_f}')
            if act_n == 'PRINT_WRK_ALL':
                mapped.append(f"WRK_FILE={os.path.join(self.fs_dir, lib_n + '_BMWRKW_')}")
            res = subprocess.run([bmpool] + mapped, capture_output=True, text=True)
            if act_n == 'SUBMIT_WORKER' and res.returncode == 0:
                cf = os.path.join(self.fs_dir, 'cpc1221.txt')
                if os.path.exists(cf):
                    with open(cf) as f:
                        self.sbm_cpc_queue = [x.strip() for x in f if x.strip()]
                if act_n == 'SUBMIT_WORKER' and self.fail_post_submit_pri:
                    f_op = self.path_for(lib_n, 'BMOWN', sbs_n)
                    with open(f_op, 'w') as fp_t:
                        fp_t.write(f'OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB={lib_n}\nOWN_SBS={sbs_n}\n')
                    return 'CEE9901'
            if act_n in ('PRINT_WRK', 'PRINT_WRK_ALL'):
                for ln in res.stdout.splitlines():
                    rexx_ctx['says'].append(ln)
            # Enforce IBM CRTPF default 13,000-record limit when SIZE(*NOMAX) omitted!
            for a in c_args:
                for pfx in ('OUT_FILE=', 'OWN_FILE=', 'OWN_BAK='):
                    if a.startswith(pfx):
                        mo = re.match(rf'{pfx}([^/]+)/([^(]+)(?:\(([^)]+)\))?$', a)
                        if mo:
                            lim = self.file_max_recs.get((mo.group(1), mo.group(2)))
                            fp_chk = self.path_for(mo.group(1), mo.group(2), mo.group(3))
                            if lim is not None and os.path.exists(fp_chk):
                                with open(fp_chk) as fchk:
                                    if sum(1 for _ in fchk) > lim:
                                        return 'CPF5014'
            return 0 if res.returncode == 0 else 'CEE9901'
        raise AssertionError(f"Unhandled mock CL command: {cmd}")

def check_and_strip_rexx_comments(path):
    with open(path) as f:
        text = f.read()
    depth = 0
    in_q = None
    i = 0
    out_chars = []
    line = 1
    while i < len(text):
        ch = text[i]
        if ch == '\n':
            line += 1
            out_chars.append('\n')
            i += 1
            continue
        if depth == 0:
            if in_q:
                out_chars.append(ch)
                if ch == in_q:
                    if i + 1 < len(text) and text[i + 1] == in_q:
                        out_chars.append(text[i + 1])
                        i += 2
                        continue
                    in_q = None
                i += 1
                continue
            if ch in ("'", '"'):
                in_q = ch
                out_chars.append(ch)
                i += 1
                continue
            if text[i:i + 2] == '/*':
                depth = 1
                i += 2
                continue
            if text[i:i + 2] == '*/':
                raise AssertionError(f"{path}:{line}: unmatched */ in REXX")
            out_chars.append(ch)
            i += 1
        else:
            if text[i:i + 2] == '/*':
                depth += 1
                i += 2
                continue
            if text[i:i + 2] == '*/':
                depth -= 1
                i += 2
                continue
            i += 1
    if depth != 0:
        raise AssertionError(f"{path}: EOF with unclosed REXX comment depth={depth}")
    return ''.join(out_chars)

def parse_rexx_lines(path):
    stripped = check_and_strip_rexx_comments(path)
    out = []
    buf = ''
    for ln in stripped.splitlines():
        s = ln.strip()
        if not s:
            continue
        buf = (buf + ' ' + s) if buf else s
        if buf.endswith(','):
            buf = buf[:-1].strip()
        else:
            out.append(buf)
            buf = ''
    if buf:
        out.append(buf)
    return out

REXX_STMTS = parse_rexx_lines(rexx_path)

def run_rexx(env_os, arg_str, ext_queue=None):
    stmts = REXX_STMTS
    labels = {}
    for idx, st in enumerate(stmts):
        if re.match(r'^[A-Za-z_][A-Za-z0-9_]*:(\s|$)', st):
            labels[st.split(':', 1)[0].upper()] = idx

    rexx_ctx = {
        'stdin_opened': False, 'stdin_lines': [], 'says': [],
        'ext_queue': ext_queue if ext_queue is not None else [],
    }
    v = {'RC': 0}

    def get_var(name):
        un = name.upper()
        if '.' in un:
            stem, tail = un.split('.', 1)
            if tail == '':
                return ''
            tk = str(v[tail]) if tail in v else tail
            if (stem + '.', tk) in v:
                return v[(stem + '.', tk)]
            return v.get(stem + '.', '')
        return v.get(un, '')

    def set_var(name, val):
        un = name.upper()
        if '.' in un:
            stem, tail = un.split('.', 1)
            if tail == '':
                for k in list(v.keys()):
                    if isinstance(k, tuple) and k[0] == stem + '.':
                        del v[k]
                v[stem + '.'] = val
                return
            tk = str(v[tail]) if tail in v else tail
            v[(stem + '.', tk)] = val
        else:
            v[un] = val

    def eval_expr(expr):
        expr = expr.strip()
        if ' & ' in expr:
            return 1 if all(eval_expr(p) for p in expr.split(' & ')) else 0
        for op in ('<>', '>=', '<=', '=', '>', '<'):
            m = re.search(rf'\s+{re.escape(op)}\s+', expr)
            if m:
                lv = eval_expr(expr[:m.start()])
                rv = eval_expr(expr[m.end():])
                try:
                    ln, rn = int(str(lv)), int(str(rv))
                    if op == '=': return int(ln == rn)
                    if op == '<>': return int(ln != rn)
                    if op == '>': return int(ln > rn)
                    if op == '<': return int(ln < rn)
                    if op == '>=': return int(ln >= rn)
                    if op == '<=': return int(ln <= rn)
                except ValueError:
                    ls, rs = str(lv), str(rv)
                    if op == '=': return int(ls == rs)
                    if op == '<>': return int(ls != rs)
                    if op == '>': return int(ls > rs)
                    if op == '<': return int(ls < rs)
                    if op == '>=': return int(ls >= rs)
                    if op == '<=': return int(ls <= rs)
        m = re.match(r'^([A-Za-z0-9_.]+)\s*([+-])\s*([A-Za-z0-9_.]+)$', expr)
        if m:
            a, b = int(str(eval_expr(m.group(1)))), int(str(eval_expr(m.group(3))))
            return a + b if m.group(2) == '+' else a - b
        res = ''
        i = 0
        n = len(expr)
        need_space = False
        while i < n:
            if expr[i] == ' ':
                need_space = True
                i += 1
                continue
            if res and need_space:
                res += ' '
            need_space = False
            if expr[i] in ("'", '"'):
                q = expr[i]
                j = i + 1
                while j < n and expr[j] != q:
                    j += 1
                res += expr[i+1:j]
                i = j + 1
            else:
                m = re.match(r'([A-Za-z0-9_.]+)\(', expr[i:])
                if m:
                    fn = m.group(1)
                    depth = 1
                    j = i + len(fn) + 1
                    in_q = None
                    while j < n and depth > 0:
                        c = expr[j]
                        if in_q:
                            if c == in_q: in_q = None
                        else:
                            if c in ("'", '"'): in_q = c
                            elif c == '(': depth += 1
                            elif c == ')': depth -= 1
                        j += 1
                    arg_raw = expr[i+len(fn)+1:j-1]
                    fargs = []
                    cur = ''
                    d = 0
                    iq = None
                    for c in arg_raw:
                        if iq:
                            cur += c
                            if c == iq: iq = None
                        else:
                            if c in ("'", '"'): iq = c; cur += c
                            elif c == '(': d += 1; cur += c
                            elif c == ')': d -= 1; cur += c
                            elif c == ',' and d == 0:
                                fargs.append(eval_expr(cur)); cur = ''
                            else: cur += c
                    if arg_raw.strip():
                        fargs.append(eval_expr(cur))
                    res += str(call_fn(fn, fargs))
                    i = j
                else:
                    m2 = re.match(r'([A-Za-z0-9_.]+)', expr[i:])
                    tok = m2.group(1)
                    res += tok if tok.isdigit() else str(get_var(tok))
                    i += len(tok)
        return res

    def split_call_args(raw):
        out = []
        cur = ''
        iq = None
        for c in raw:
            if iq:
                cur += c
                if c == iq: iq = None
            else:
                if c in ("'", '"'): iq = c; cur += c
                elif c == ',': out.append(eval_expr(cur)); cur = ''
                else: cur += c
        if raw.strip():
            out.append(eval_expr(cur))
        return out

    def call_fn(fn, fargs):
        fl = fn.lower()
        if fl == 'queued': return len(rexx_ctx['ext_queue'])
        if fl == 'strip': return str(fargs[0]).strip()
        if fl == 'length': return len(str(fargs[0]))
        if fl == 'substr':
            s = str(fargs[0])
            st = int(fargs[1]) - 1
            ln = int(fargs[2]) if len(fargs) > 2 else len(s) - st
            return s[st:st+ln]
        if fl == 'verify':
            s, ref = str(fargs[0]), str(fargs[1])
            for idx_c, ch in enumerate(s, 1):
                if ch not in ref: return idx_c
            return 0
        if fl == 'right':
            s, ln, pad = str(fargs[0]), int(fargs[1]), str(fargs[2])
            return s.rjust(ln, pad)[-ln:]
        if fl == 'pos':
            idx_p = str(fargs[1]).find(str(fargs[0]))
            return idx_p + 1 if idx_p >= 0 else 0
        if fl == 'time':
            env_os.time_sec += 1
            return str(env_os.time_sec)
        if fn.upper() in labels:
            return safe_exec(labels[fn.upper()] + 1, fargs)
        raise AssertionError(f"Unknown REXX function: {fn}")

    def find_end(start_idx):
        depth = 1
        i = start_idx
        while i < len(stmts):
            s = stmts[i]
            if s.endswith(' do') or s == 'do' or s.startswith('do ') or s == 'select':
                depth += 1
            elif s == 'end':
                depth -= 1
                if depth == 0: return i
            i += 1
        raise AssertionError(f"Unmatched do/select at {start_idx}")

    def exec_single(st):
        if st == 'leave': return '__LEAVE__'
        if st.startswith('return '): return ('__RET__', eval_expr(st[7:]))
        if st == 'return': return ('__RET__', 0)
        if st.startswith('exit '): raise SystemExit(int(str(eval_expr(st[5:]))))
        if st.startswith('say '): rexx_ctx['says'].append(str(eval_expr(st[4:]))); return None
        if st.startswith('push '): rexx_ctx['ext_queue'].insert(0, str(eval_expr(st[5:]))); return None
        if st.startswith('address command '):
            v['RC'] = env_os.exec_cmd(str(eval_expr(st[len('address command '):])), rexx_ctx)
            return None
        if st.startswith('call '):
            parts = st[5:].strip().split(None, 1)
            fa = split_call_args(parts[1]) if len(parts) > 1 else []
            call_fn(parts[0], fa)
            return None
        if '=' in st:
            lhs, rhs = st.split('=', 1)
            set_var(lhs.strip(), eval_expr(rhs))
            return None
        raise AssertionError(f"Unhandled single stmt: {st}")

    def exec_block_range(a, b):
        j = a
        while j < b:
            sj = stmts[j]
            if sj.startswith('if ') or sj.startswith('else '):
                try:
                    j = exec_if_chain(j); continue
                except KeyError:
                    return '__LEAVE__'
            if sj.startswith('do '):
                m = re.match(r'^do\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+?)\s+to\s+(.+)$', sj)
                ej = find_end(j + 1)
                var, lo, hi = m.group(1), int(str(eval_expr(m.group(2)))), int(str(eval_expr(m.group(3))))
                for val in range(lo, hi + 1):
                    set_var(var, val)
                    r = exec_block_range(j + 1, ej)
                    if r == '__LEAVE__': break
                    if r is not None: return r
                j = ej + 1; continue
            if sj == 'leave': return '__LEAVE__'
            if sj == 'return' or sj.startswith('return '):
                return ('__RET__', eval_expr(sj[7:]) if len(sj) > 6 else 0)
            if sj.startswith('parse pull '):
                nm = sj[len('parse pull '):].strip()
                if rexx_ctx['ext_queue']:
                    ln = rexx_ctx['ext_queue'].pop(0)
                else:
                    ln = rexx_ctx['stdin_lines'].pop(0) if rexx_ctx['stdin_lines'] else ''
                set_var(nm, ln)
                j += 1; continue
            if sj.startswith('parse linein '):
                nm = sj[len('parse linein '):].strip()
                ln = rexx_ctx['stdin_lines'].pop(0) if rexx_ctx['stdin_lines'] else ''
                set_var(nm, ln)
                j += 1; continue
            exec_single(sj)
            j += 1
        return None

    def exec_if_chain(idx):
        j = idx
        taken = False
        while j < len(stmts):
            sj = stmts[j]
            if j == idx and sj.startswith('if '):
                cond, body = sj[3:].split(' then', 1)
                body = body.strip()
                cond_val = bool(eval_expr(cond))
                if not body:
                    if cond_val:
                        taken = True
                        r = exec_single(stmts[j + 1])
                        if r == '__LEAVE__': raise KeyError('leave')
                        if isinstance(r, tuple) and r[0] == '__RET__': raise StopIteration(r[1])
                    j += 2
                elif body == 'do':
                    ej = find_end(j + 1)
                    if cond_val:
                        taken = True
                        r = exec_block_range(j + 1, ej)
                        if r == '__LEAVE__': raise KeyError('leave')
                        if isinstance(r, tuple) and r[0] == '__RET__': raise StopIteration(r[1])
                    j = ej + 1
                else:
                    if cond_val:
                        taken = True
                        r = exec_single(body)
                        if r == '__LEAVE__': raise KeyError('leave')
                        if isinstance(r, tuple) and r[0] == '__RET__': raise StopIteration(r[1])
                    j += 1
            elif sj.startswith('else if '):
                cond, body = sj[8:].split(' then', 1)
                body = body.strip()
                cond_val = (not taken) and bool(eval_expr(cond))
                if not body:
                    if cond_val:
                        taken = True
                        r = exec_single(stmts[j + 1])
                        if r == '__LEAVE__': raise KeyError('leave')
                        if isinstance(r, tuple) and r[0] == '__RET__': raise StopIteration(r[1])
                    j += 2
                elif body == 'do':
                    ej = find_end(j + 1)
                    if cond_val:
                        taken = True
                        r = exec_block_range(j + 1, ej)
                        if r == '__LEAVE__': raise KeyError('leave')
                        if isinstance(r, tuple) and r[0] == '__RET__': raise StopIteration(r[1])
                    j = ej + 1
                else:
                    if cond_val:
                        taken = True
                        r = exec_single(body)
                        if r == '__LEAVE__': raise KeyError('leave')
                        if isinstance(r, tuple) and r[0] == '__RET__': raise StopIteration(r[1])
                    j += 1
            elif sj == 'else do':
                ej = find_end(j + 1)
                if not taken:
                    r = exec_block_range(j + 1, ej)
                    if r == '__LEAVE__': raise KeyError('leave')
                    if isinstance(r, tuple) and r[0] == '__RET__': raise StopIteration(r[1])
                j = ej + 1; break
            elif sj.startswith('else '):
                if not taken:
                    r = exec_single(sj[5:].strip())
                    if r == '__LEAVE__': raise KeyError('leave')
                    if isinstance(r, tuple) and r[0] == '__RET__': raise StopIteration(r[1])
                j += 1; break
            else:
                break
        return j

    def exec_block(start_idx, call_args=None):
        i = start_idx
        loop_stack = []
        while i < len(stmts):
            s = stmts[i]
            if re.match(r'^[A-Za-z_][A-Za-z0-9_]*:(\s|$)', s):
                return 0
            if s.startswith('parse upper arg '):
                names = s[len('parse upper arg '):].split()
                toks = arg_str.upper().split()
                for idx_n, nm in enumerate(names):
                    if idx_n == len(names) - 1:
                        set_var(nm, ' '.join(toks[idx_n:]))
                    else:
                        set_var(nm, toks[idx_n] if idx_n < len(toks) else '')
                i += 1; continue
            if s.startswith('parse arg '):
                names = [x.strip() for x in s[len('parse arg '):].split(',')]
                for idx_n, nm in enumerate(names):
                    set_var(nm, call_args[idx_n] if call_args and idx_n < len(call_args) else '')
                i += 1; continue
            if s.startswith('parse pull '):
                nm = s[len('parse pull '):].strip()
                if rexx_ctx['ext_queue']:
                    ln = rexx_ctx['ext_queue'].pop(0)
                else:
                    ln = rexx_ctx['stdin_lines'].pop(0) if rexx_ctx['stdin_lines'] else ''
                set_var(nm, ln)
                i += 1; continue
            if s.startswith('exit '):
                raise SystemExit(int(str(eval_expr(s[5:]))))
            if s == 'return' or s.startswith('return '):
                return eval_expr(s[7:]) if len(s) > 6 else 0
            if s == 'leave':
                lp = loop_stack.pop()
                i = lp['end'] + 1; continue
            if s.startswith('say '):
                rexx_ctx['says'].append(str(eval_expr(s[4:])))
                i += 1; continue
            if s.startswith('address command '):
                v['RC'] = env_os.exec_cmd(str(eval_expr(s[len('address command '):])), rexx_ctx)
                i += 1; continue
            if s.startswith('call '):
                parts = s[5:].strip().split(None, 1)
                fa = split_call_args(parts[1]) if len(parts) > 1 else []
                call_fn(parts[0], fa)
                i += 1; continue
            if s == 'select':
                end_i = find_end(i + 1)
                j = i + 1
                matched = False
                while j < end_i:
                    sj = stmts[j]
                    if sj.startswith('when '):
                        cond, body = sj[5:].split(' then ', 1)
                        if not matched and eval_expr(cond):
                            matched = True
                            if body == 'do':
                                exec_block_range(j + 1, find_end(j + 1))
                            else:
                                r = exec_single(body)
                                if isinstance(r, tuple) and r[0] == '__RET__': return r[1]
                        j = find_end(j + 1) + 1 if body == 'do' else j + 1
                    elif sj.startswith('otherwise'):
                        body = sj[9:].strip()
                        if not matched:
                            if body == 'do':
                                exec_block_range(j + 1, find_end(j + 1))
                            else:
                                r = exec_single(body)
                                if isinstance(r, tuple) and r[0] == '__RET__': return r[1]
                        j = end_i
                    else:
                        j += 1
                i = end_i + 1; continue
            if s.startswith('do '):
                m = re.match(r'^do\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+?)\s+to\s+(.+)$', s)
                end_i = find_end(i + 1)
                var, lo, hi = m.group(1), int(str(eval_expr(m.group(2)))), int(str(eval_expr(m.group(3))))
                if lo > hi:
                    i = end_i + 1; continue
                set_var(var, lo)
                loop_stack.append({'var': var, 'cur': lo, 'hi': hi, 'body': i + 1, 'end': end_i})
                i += 1; continue
            if s == 'end':
                if loop_stack and loop_stack[-1]['end'] == i:
                    lp = loop_stack[-1]
                    lp['cur'] += 1
                    if lp['cur'] <= lp['hi']:
                        set_var(lp['var'], lp['cur'])
                        i = lp['body']; continue
                    loop_stack.pop()
                i += 1; continue
            if s.startswith('if ') or s.startswith('else '):
                try:
                    i = exec_if_chain(i)
                except KeyError:
                    lp = loop_stack.pop()
                    i = lp['end'] + 1
                continue
            if '=' in s:
                lhs, rhs = s.split('=', 1)
                set_var(lhs.strip(), eval_expr(rhs))
                i += 1; continue
            raise AssertionError(f"Unhandled REXX stmt at {i}: {s}")
        return 0

    def safe_exec(start_idx, call_args=None):
        try:
            return exec_block(start_idx, call_args)
        except StopIteration as si:
            return si.value

    try:
        rc_val = safe_exec(0)
    except SystemExit as se:
        rc_val = int(se.code)
    return rc_val, rexx_ctx['says']

# --- Scenario A: SETUP -> START -> STOP -> CLEANUP (CPF9815 + case folding!) ---
os1 = MockOS400()
rc, out = run_rexx(os1, 'BMSUITE V3R2M0 SETUP SBSA *AUTO 2 *NONE 1001')
assert rc == 0, f"SETUP failed: {out}"
rc, out = run_rexx(os1, 'BMSUITE V3R2M0 START SBSA *AUTO 2 *NONE 1002')
assert rc == 0, f"START failed: {out}"
rc, out = run_rexx(os1, 'BMSUITE V3R2M0 STOP SBSA *AUTO 2 *NONE 1003')
assert rc == 0, f"STOP failed: {out}"
rc, out = run_rexx(os1, 'BMSUITE V3R2M0 CLEANUP SBSA *AUTO 2 *NONE 1004')
assert rc == 0, f"CLEANUP failed: {out}"
for t in ('*SBSD', '*JOBD', '*CLS', '*JOBQ'):
    assert ('BMSUITE', 'SBSA', t) not in os1.objs

# --- Scenario B (restored): Failed DLTSBSD retains dependencies & manifest ---
os2 = MockOS400()
assert run_rexx(os2, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 2001')[0] == 0
os2.fail_on['DLTSBSD'] = 'CPF2114'
rc, out = run_rexx(os2, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 2 *NONE 2002')
assert rc == 8
for t in ('*SBSD', '*JOBD', '*CLS', '*JOBQ'):
    assert ('BMSUITE', 'SBSA', t) in os2.objs
assert ('BMSUITE', 'BMOWN', 'SBSA') in os2.files

# --- Scenario C: STOP & CLEANUP refuse externally started SBSA ---
os3 = MockOS400()
assert run_rexx(os3, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 3001')[0] == 0
os3.sbs_state[('BMSUITE', 'SBSA')]['status'] = '*ACTIVE'
rc, out = run_rexx(os3, 'BMSUITE V3R2M0 STOP SBSA 2048 2 *NONE 3002')
assert rc == 8 and os3.sbs_state[('BMSUITE', 'SBSA')]['status'] == '*ACTIVE'
rc, out = run_rexx(os3, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 2 *NONE 3003')
assert rc == 8 and os3.sbs_state[('BMSUITE', 'SBSA')]['status'] == '*ACTIVE'

# --- Scenario D: Replaced *SBSD or dependency (*JOBD/*JOBQ/*CLS) rejected ---
os4 = MockOS400()
assert run_rexx(os4, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 4001')[0] == 0
assert run_rexx(os4, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 4002')[0] == 0
# Replace *SBSD with a new object (new creation timestamp!) while active & idle
os4.objs[('BMSUITE', 'SBSA', '*SBSD')] = ('1261221235959', 'BMSUITE_OWN:BMSUITE/SBSA SBSD')
rc, out = run_rexx(os4, 'BMSUITE V3R2M0 STOP SBSA 2048 2 *NONE 4003')
assert rc == 8 and os4.sbs_state[('BMSUITE', 'SBSA')]['status'] == '*ACTIVE'
rc, out = run_rexx(os4, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 2 *NONE 4004')
assert rc == 8 and os4.sbs_state[('BMSUITE', 'SBSA')]['status'] == '*ACTIVE'
rc, out = run_rexx(os4, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 4005')
assert rc == 8

# Replace *JOBD between SETUP and START/RUN -> reuse MUST be rejected!
os4b = MockOS400()
assert run_rexx(os4b, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 4101')[0] == 0
os4b.objs[('BMSUITE', 'SBSA', '*JOBD')] = ('1261221235858', 'BMSUITE_OWN:BMSUITE/SBSA JOBD')
assert run_rexx(os4b, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 4102')[0] == 8
assert run_rexx(os4b, 'BMSUITE V3R2M0 RUN SBSA 2048 2 BMWORK 4103')[0] == 8

# --- Scenario E: Routing/queue drift, shadowing route, non-QSYS, multi-spool ---
os5 = MockOS400()
assert run_rexx(os5, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 5001')[0] == 0
# Seed an earlier retained QPRTSBSD spool so CPYSPLF MUST use SPLNBR(*LAST)!
os5.spools.append("STALE EARLIER SPOOL\n")
os5.sbs_entries[('BMSUITE', 'SBSA')]['extra_rtges'] = [
    "  10  QCMD  QSYS  *ANY  1  SBSA  BMSUITE"
]
assert run_rexx(os5, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 5002')[0] == 8
os5.sbs_entries[('BMSUITE', 'SBSA')]['extra_rtges'] = []
os5.sbs_entries[('BMSUITE', 'SBSA')]['pgmlib'] = 'OTHER'
assert run_rexx(os5, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 5003')[0] == 8
# Two-route QCMDI vs *ANY: seq 10 QCMDI MUST NOT mask seq 9999 OTHER/QCMD!
os5.sbs_entries[('BMSUITE', 'SBSA')]['extra_rtges'] = [
    "  10  QCMD  QSYS  QCMDI  1  2  SBSA  BMSUITE"
]
assert run_rexx(os5, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 5006')[0] == 8
# Two-route CMPVAL(CMDB 2): offset-2 match on QCMDB MUST select seq 10 OTHER!
os5.sbs_entries[('BMSUITE', 'SBSA')]['pgmlib'] = 'QSYS'
os5.sbs_entries[('BMSUITE', 'SBSA')]['extra_rtges'] = [
    "  10  QCMD  OTHER  CMDB  2  2  SBSA  BMSUITE"
]
assert run_rexx(os5, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 5007')[0] == 8
os5.sbs_entries[('BMSUITE', 'SBSA')]['extra_rtges'] = []
# Foreign extra attached JOBQE alongside expected queue MUST be rejected!
os5.sbs_entries[('BMSUITE', 'SBSA')]['extra_jobqes'] = [
    "  20  OTHERQ  OTHERLIB  *NOMAX"
]
assert run_rexx(os5, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 5008')[0] == 8
os5.sbs_entries[('BMSUITE', 'SBSA')]['extra_jobqes'] = []
os5.sbs_entries[('BMSUITE', 'SBSA')]['jobqe_att'] = False
assert run_rexx(os5, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 5004')[0] == 8
# Restore clean entries -> repeated reuse with multiple spools succeeds via SPLNBR(*LAST)!
os5.sbs_entries[('BMSUITE', 'SBSA')]['jobqe_att'] = True
assert run_rexx(os5, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 5005')[0] == 0

# --- Scenario G: Partial submission + CHECK_JOB_END (*ACTIVE & CPF3C54 -> *OUTQ) ---
os7 = MockOS400()
assert run_rexx(os7, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 7001')[0] == 0
assert run_rexx(os7, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 7002')[0] == 0
# Pre-existing queued job blocks reuse via QSPRJOBQ JOBQ_NOT_EMPTY!
os7.queue_jobs[('BMSUITE', 'SBSA')].append('099999/OTHER/B700300001')
rc_ne, _ = run_rexx(os7, 'BMSUITE V3R2M0 RUN SBSA 2048 2 BMWORK 7003')
assert rc_ne == 8
assert '099999/OTHER/B700300001' in os7.queue_jobs[('BMSUITE', 'SBSA')]
os7.queue_jobs[('BMSUITE', 'SBSA')].clear()
os7.auto_run_workers = False
os7.sbm_fail_at = 2
rc, out = run_rexx(os7, 'BMSUITE V3R2M0 RUN SBSA 2048 2 BMWORK 7003')
assert rc == 8
assert '410001/BENCHUSR/B700300001' in os7.queue_jobs[('BMSUITE', 'SBSA')]
# 1. While job is *ACTIVE, RECONCILE retains it and keeps STOP/CLEANUP blocked!
os7.job_status['410001/BENCHUSR/B700300001'] = '*ACTIVE'
rc, out = run_rexx(os7, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 2 *NONE 7004')
assert rc == 8 and 'PENDING_REMAINING=1' in out
# 2. While job returns CPF3C54 (temporarily unavailable), RECONCILE STILL retains it!
os7.job_status['410001/BENCHUSR/B700300001'] = 'CPF3C54'
rc, out = run_rexx(os7, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 2 *NONE 7005')
assert rc == 8 and 'PENDING_REMAINING=1' in out
assert run_rexx(os7, 'BMSUITE V3R2M0 STOP SBSA 2048 2 *NONE 7006')[0] == 8
assert run_rexx(os7, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 2 *NONE 7007')[0] == 8
# 3. Once job reaches *OUTQ, RECONCILE clears it, then STOP & CLEANUP succeed!
os7.job_status['410001/BENCHUSR/B700300001'] = '*OUTQ'
rc, out = run_rexx(os7, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 2 *NONE 7008')
assert rc == 0 and 'PENDING_REMAINING=0' in out
assert run_rexx(os7, 'BMSUITE V3R2M0 STOP SBSA 2048 2 *NONE 7009')[0] == 0
assert run_rexx(os7, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 2 *NONE 7010')[0] == 0

# --- Scenario H: 6+ workers (N=6) exceeds 128-byte limit + routing output! ---
os8a = MockOS400()
rc, out = run_rexx(os8a, 'BMSUITE V3R2M0 RUN SBSA 2048 6 BMWORK 7501')
assert rc == 0 and 'WORKERS_VERIFIED=6' in out
# Verify observed per-worker routing evidence was emitted before retirement!
assert 'WORKER_1_POOL_ID=3' in out
assert 'WORKER_1_SBS=SBSA' in out
assert 'WORKER_1_ROUTING=VERIFIED_PRIVATE_POOL' in out
assert any(s.startswith('WORKER_1_JOB=') and 'UNAVAILABLE' not in s for s in out)

# --- Scenario I: Injective worker encoding (1 vs 1001) + separate BMWRKW/BMWRKD ---
os9 = MockOS400()
assert run_rexx(os9, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 7601')[0] == 0
assert run_rexx(os9, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 7602')[0] == 0
for wpf in ('BMWRKW', 'BMWRKD', 'BMWRKT'):
    os9.files[('BMSUITE', wpf, None)] = os9.path_for('BMSUITE', wpf, None)
    os9.pf_text[('BMSUITE', wpf)] = f'BMSUITE_PF:{wpf}'
tp = os9.path_for('BMSUITE', 'BMWRKT', 'T7603')
with open(tp, 'w') as f:
    f.write("RTAG_MAGIC=BMSUITE_RTAG_V1\nRTAG_LIB=BMSUITE\nRTAG_SBS=SBSA\nRTAG_END=1\n")
os9.files[('BMSUITE', 'BMWRKT', 'T7603')] = tp
os9.mbr_text[('BMSUITE', 'BMWRKT', 'T7603')] = 'BMPOOL RTAG BMSUITE/SBSA'
# Direct WORKER_RUN for index 1 and 1001 under same run_tag 7603 -> distinct!
assert run_rexx(os9, 'BMSUITE V3R2M0 WORKER_RUN SBSA 2048 2 BMWORK 7603 1')[0] == 0
assert run_rexx(os9, 'BMSUITE V3R2M0 WORKER_RUN SBSA 2048 2 BMWORK 7603 1001')[0] == 0
assert ('BMSUITE', 'BMWRKD', 'D760300001') in os9.files
assert ('BMSUITE', 'BMWRKD', 'D760301001') in os9.files
assert ('BMSUITE', 'BMWRKW', 'W760300001') in os9.files
assert ('BMSUITE', 'BMWRKW', 'W760301001') in os9.files
# Preflight rejects stale F member in BMWRKD even when D is absent!
os9.files[('BMSUITE', 'BMWRKD', 'F760400001')] = os9.path_for('BMSUITE', 'BMWRKD', 'F760400001')
rc, out = run_rexx(os9, 'BMSUITE V3R2M0 RUN SBSA 2048 2 BMWORK 7604')
assert rc == 8 and any('COLLISION' in s for s in out)

# --- Scenario J: Two consecutive RUNs + held-queue timeout + RECONCILE retires markers ---
os8 = MockOS400()
os8.cpf1606_left = 2
rc, out = run_rexx(os8, 'BMSUITE V3R2M0 RUN SBSA 2048 2 BMWORK 8001')
assert rc == 0 and 'WORKERS_VERIFIED=2' in out
# Markers from completed run 8001 were retired automatically!
assert ('BMSUITE', 'BMWRKD', 'D800100001') not in os8.files
assert ('BMSUITE', 'BMWRKW', 'W800100001') not in os8.files
os8.queue_held[('BMSUITE', 'SBSA')] = True
rc, out = run_rexx(os8, 'BMSUITE V3R2M0 RUN SBSA 2048 2 BMWORK 8002')
assert rc == 8 and any('DID NOT COMPLETE' in s for s in out)
rc, out = run_rexx(os8, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 2 *NONE 8003')
assert rc == 8 and any('UNRECONCILED PENDING JOBS' in s for s in out)
# Workers from timed-out run 8002 finish (leaving D/W markers) and reach *OUTQ:
os8.files[('BMSUITE', 'BMWRKD', 'D800200001')] = os8.path_for('BMSUITE', 'BMWRKD', 'D800200001')
w8002 = os8.path_for('BMSUITE', 'BMWRKW', 'W800200001')
qj_8002 = [k for k in os8.job_status if k.endswith('/B800200001')][0]
with open(w8002, 'w') as f:
    f.write("BENCH_VER=1.0\nPOOL_SBS=SBSA\nPOOL_SBSLIB=BMSUITE\n"
            f"WORKER_JOB={qj_8002}\nWORKER_SYS_POOL_ID=3\n"
            "POOL_GRANT_KB=2048\nACTLVL_GRANT=2\nVERIFY_STATUS=VERIFIED\n"
            "ROUTING_STATUS=VERIFIED_PRIVATE_POOL\nBMPOOL_END=1\n")
os8.files[('BMSUITE', 'BMWRKW', 'W800200001')] = w8002
for qj in list(os8.job_status.keys()):
    os8.job_status[qj] = '*OUTQ'
rc, out = run_rexx(os8, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 2 *NONE 8004')
assert rc == 0 and 'PENDING_REMAINING=0' in out
# RECONCILE retired the completed markers so the tag is clean!
assert ('BMSUITE', 'BMWRKD', 'D800200001') not in os8.files
assert ('BMSUITE', 'BMWRKW', 'W800200001') not in os8.files

# --- Scenario K: Foreign BMOWN & BMOWNB preserved (including capacity!) ---
os10 = MockOS400()
fp_for = os10.path_for('BMSUITE', 'BMOWN', 'SBSA')
with open(fp_for, 'w') as f:
    f.write("FOREIGN MANIFEST DATA\n")
os10.files[('BMSUITE', 'BMOWN', 'SBSA')] = fp_for
os10.file_max_recs[('BMSUITE', 'BMOWN')] = 5000
os10.objs[('BMSUITE', 'SBSA', '*JOBQ')] = ('1261221000139', 'FOREIGN JOBQ')
rc, out = run_rexx(os10, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 8101')
assert rc == 8 and ('BMSUITE', 'BMOWN', 'SBSA') in os10.files
assert os10.file_max_recs[('BMSUITE', 'BMOWN')] == 5000  # CHGPF NOT called!
with open(fp_for) as f:
    assert f.read() == "FOREIGN MANIFEST DATA\n"

# Foreign BMOWNB(SBSA) with absent primary survives SETUP & rollback (no CHGPF)!
os10b = MockOS400()
fb_for = os10b.path_for('BMSUITE', 'BMOWNB', 'SBSA')
with open(fb_for, 'w') as f:
    f.write("FOREIGN BACKUP MEMBER\n")
os10b.files[('BMSUITE', 'BMOWNB', 'SBSA')] = fb_for
os10b.pf_text[('BMSUITE', 'BMOWNB')] = 'FOREIGN APP FILE'
os10b.file_max_recs[('BMSUITE', 'BMOWNB')] = 5000
rc, out = run_rexx(os10b, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 8102')
assert rc == 8 and ('BMSUITE', 'BMOWNB', 'SBSA') in os10b.files
assert os10b.file_max_recs[('BMSUITE', 'BMOWNB')] == 5000  # CHGPF NOT called!
with open(fb_for) as f:
    assert f.read() == "FOREIGN BACKUP MEMBER\n"

# Foreign BMOWN PF containing ONLY a DIFFERENTLY NAMED member OTHERMBR ->
# SETUP for SBSA MUST reject WITHOUT adding BMOWN(SBSA) or calling CHGPF!
os10c = MockOS400()
fp_oth = os10c.path_for('BMSUITE', 'BMOWN', 'OTHERMBR')
with open(fp_oth, 'w') as f:
    f.write("UNRELATED OTHER MEMBER\n")
os10c.files[('BMSUITE', 'BMOWN', 'OTHERMBR')] = fp_oth
os10c.pf_text[('BMSUITE', 'BMOWN')] = 'FOREIGN APP FILE'
os10c.file_max_recs[('BMSUITE', 'BMOWN')] = 5000
rc, out = run_rexx(os10c, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 8103')
assert rc == 8
assert ('BMSUITE', 'BMOWN', 'SBSA') not in os10c.files
assert os10c.file_max_recs[('BMSUITE', 'BMOWN')] == 5000  # CHGPF NOT called!

# --- Scenario L: *BASE fallback rollback with NO private-pool row ---
os11 = MockOS400()
assert run_rexx(os11, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 8201')[0] == 0
os11.drop_private_pool_row = True
rc, out = run_rexx(os11, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 8202')
assert rc == 8 and os11.sbs_state[('BMSUITE', 'SBSA')]['status'] == '*INACTIVE'

# --- Scenario M: Replaced foreign *JOBD preserved by CLEANUP ---
os12 = MockOS400()
assert run_rexx(os12, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 8301')[0] == 0
os12.objs[('BMSUITE', 'SBSA', '*JOBD')] = ('1261221235959', 'FOREIGN REPLACEMENT')
rc, out = run_rexx(os12, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 2 *NONE 8302')
assert rc == 8 and ('BMSUITE', 'SBSA', '*JOBD') in os12.objs

# --- Scenario N: Failed RMVM BMOWNB fails closed leaving primary retryable ---
os13 = MockOS400()
assert run_rexx(os13, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 8401')[0] == 0
os13.fail_on['RMVM'] = lambda c: 'CPF7315' if 'BMOWNB' in c else None
rc, out = run_rexx(os13, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 2 *NONE 8402')
assert rc == 8 and ('BMSUITE', 'BMOWN', 'SBSA') in os13.files

# --- Scenario O: Pre-SBMJOB unresolved guard blocks teardown on capture failure ---
os14 = MockOS400()
assert run_rexx(os14, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 8501')[0] == 0
assert run_rexx(os14, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 8502')[0] == 0
os14.auto_run_workers = False
os14.fail_capture_sbm = True
rc, out = run_rexx(os14, 'BMSUITE V3R2M0 RUN SBSA 2048 2 BMWORK 8503')
assert rc == 8
# OWN_UNRESOLVED persists: STOP, CLEANUP, RECONCILE, and START all stay blocked!
assert run_rexx(os14, 'BMSUITE V3R2M0 STOP SBSA 2048 2 *NONE 8504')[0] == 8
assert run_rexx(os14, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 2 *NONE 8505')[0] == 8
assert run_rexx(os14, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 2 *NONE 8506')[0] == 8
assert run_rexx(os14, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 8507')[0] == 8

# --- Scenario P: Large manifest (>=505 pending IDs) recovered via REXX RECONCILE ---
os15 = MockOS400()
assert run_rexx(os15, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 8601')[0] == 0
own_big = os15.path_for('BMSUITE', 'BMOWN', 'SBSA')
bak_big = os15.path_for('BMSUITE', 'BMOWNB', 'SBSA')
with open(own_big) as f:
    lines = []
    for ln in f.read().splitlines():
        if ln == 'OWN_END=1':
            continue
        if ln.startswith('OWN_RTAG='):
            lines.append('OWN_RTAG=8602')
        else:
            lines.append(ln)
for bi in range(1, 506):
    lines.append(f'OWN_PJOB={500000 + bi}/BENCHUSR/B8602{bi:05d}')
lines.append('OWN_END=1')
body_big = '\n'.join(lines) + '\n'
with open(own_big, 'w') as f:
    f.write(body_big)
with open(bak_big, 'w') as f:
    f.write(body_big)
# Seed matching owned BMWRKT(T8602) reservation for the 505 pending jobs!
os15.files[('BMSUITE', 'BMWRKT', None)] = os15.path_for('BMSUITE', 'BMWRKT', None)
os15.pf_text[('BMSUITE', 'BMWRKT')] = 'BMSUITE_PF:BMWRKT'
tp8602 = os15.path_for('BMSUITE', 'BMWRKT', 'T8602')
with open(tp8602, 'w') as f:
    f.write("RTAG_MAGIC=BMSUITE_RTAG_V1\nRTAG_LIB=BMSUITE\nRTAG_SBS=SBSA\nRTAG_END=1\n")
os15.files[('BMSUITE', 'BMWRKT', 'T8602')] = tp8602
os15.mbr_text[('BMSUITE', 'BMWRKT', 'T8602')] = 'BMPOOL RTAG BMSUITE/SBSA'
rc, out = run_rexx(os15, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 2 *NONE 8603')
assert rc == 0 and 'PENDING_REMAINING=0' in out
# Verify BMOWN, BMOWNB, and QTEMP receiver were created with SIZE(*NOMAX)!
assert os15.file_max_recs[('BMSUITE', 'BMOWN')] is None
assert os15.file_max_recs[('BMSUITE', 'BMOWNB')] is None
assert any('CRTPF FILE(QTEMP/' in c and 'SIZE(*NOMAX)' in c for c in os15.cmd_log)

# --- Scenario Q: Valid primary + mismatched backup on CLEANUP retry ---
os16 = MockOS400()
assert run_rexx(os16, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 8701')[0] == 0
# Simulate CLEANUP retry: clear ownership flags in primary, put SBSB manifest in BMOWNB(SBSA)!
p_sbsa = os16.path_for('BMSUITE', 'BMOWN', 'SBSA')
b_sbsa = os16.path_for('BMSUITE', 'BMOWNB', 'SBSA')
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_sbsa}', f'OWN_BAK={b_sbsa}',
          'SET_SBSD=0', 'SET_JOBD=0', 'SET_CLS=0', 'SET_JOBQ=0'], expect_rc=0)
with open(b_sbsa, 'w') as f:
    f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSB\n"
            "OWN_GEN=1\nOWN_JOBQ=1\nOWN_CLS=1\nOWN_JOBD=1\nOWN_SBSD=1\n"
            "OWN_STARTED=0\nOWN_CHGD=0\nOWN_STARTING=0\nOWN_CHANGING=0\n"
            "OWN_PREV_KB=0\nOWN_PREV_ACT=0\nOWN_CRT_JOBQ=NONE\n"
            "OWN_CRT_CLS=NONE\nOWN_CRT_JOBD=NONE\nOWN_CRT_SBSD=NONE\n"
            "OWN_UNRESOLVED=NONE\nOWN_RTAG=NONE\nOWN_CREATING=NONE\nOWN_END=1\n")
rc, out = run_rexx(os16, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 2 *NONE 8702')
assert rc == 8
# Foreign SBSB backup member MUST remain untouched!
assert ('BMSUITE', 'BMOWNB', 'SBSA') in os16.files
with open(b_sbsa) as f:
    assert 'OWN_SBS=SBSB' in f.read()
# Malformed foreign backup (magic + OWN_SBS=SBSB + bad line) MUST ALSO be rejected!
with open(b_sbsa, 'w') as f:
    f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_SBS=SBSB\nBROKEN_RECORD\n")
rc, out = run_rexx(os16, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 2 *NONE 8703')
assert rc == 8 and ('BMSUITE', 'BMOWNB', 'SBSA') in os16.files

# --- Scenario R: MBR(*NONE) on BMWRKW/BMWRKD + independent exhaustion tests ---
os17 = MockOS400()
assert run_rexx(os17, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 8801')[0] == 0
assert run_rexx(os17, 'BMSUITE V3R2M0 START SBSA 2048 1 *NONE 8802')[0] == 0
# Simulate 32,766 pre-existing members in BMWRKW/BMWRKD -> 32,767th worker MUST succeed!
os17.file_mbr_base[('BMSUITE', 'BMWRKW')] = 32766
os17.file_mbr_base[('BMSUITE', 'BMWRKD')] = 32766
rc, out = run_rexx(os17, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 8803')
assert rc == 0 and 'WORKERS_VERIFIED=1' in out
# Confirm initial default member was NOT created (MBR(*NONE) used)!
assert ('BMSUITE', 'BMWRKW', 'BMWRKW') not in os17.files
assert ('BMSUITE', 'BMWRKD', 'BMWRKD') not in os17.files
# Exhaust BMWRKW ONLY (32,767) while BMWRKD has room -> WORKER_RUN MUST fail!
tp8804 = os17.path_for('BMSUITE', 'BMWRKT', 'T8804')
with open(tp8804, 'w') as f:
    f.write("RTAG_MAGIC=BMSUITE_RTAG_V1\nRTAG_LIB=BMSUITE\nRTAG_SBS=SBSA\nRTAG_END=1\n")
os17.files[('BMSUITE', 'BMWRKT', 'T8804')] = tp8804
os17.mbr_text[('BMSUITE', 'BMWRKT', 'T8804')] = 'BMPOOL RTAG BMSUITE/SBSA'
os17.file_mbr_base[('BMSUITE', 'BMWRKW')] = 32767
os17.file_mbr_base[('BMSUITE', 'BMWRKD')] = 0
assert run_rexx(os17, 'BMSUITE V3R2M0 WORKER_RUN SBSA 2048 1 BMWORK 8804 1')[0] == 8
# Exhaust BMWRKD ONLY (32,767) while BMWRKW has room -> WORKER_RUN MUST fail!
tp8805 = os17.path_for('BMSUITE', 'BMWRKT', 'T8805')
with open(tp8805, 'w') as f:
    f.write("RTAG_MAGIC=BMSUITE_RTAG_V1\nRTAG_LIB=BMSUITE\nRTAG_SBS=SBSA\nRTAG_END=1\n")
os17.files[('BMSUITE', 'BMWRKT', 'T8805')] = tp8805
os17.mbr_text[('BMSUITE', 'BMWRKT', 'T8805')] = 'BMPOOL RTAG BMSUITE/SBSA'
os17.file_mbr_base[('BMSUITE', 'BMWRKW')] = 0
os17.file_mbr_base[('BMSUITE', 'BMWRKD')] = 32767
assert run_rexx(os17, 'BMSUITE V3R2M0 WORKER_RUN SBSA 2048 1 BMWORK 8805 1')[0] == 8

# --- Scenario S: CPF7310 with member STILL PRESENT keeps pending IDs for retry ---
os18 = MockOS400()
os18.fail_on['RMVM'] = lambda c: 'CPF7310' if 'BMWRKD' in c else None
rc, out = run_rexx(os18, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 8901')
assert rc == 8
assert ('BMSUITE', 'BMWRKD', 'D890100001') in os18.files
# RECONCILE under CPF7310 with member still present MUST STILL retain pending ID!
rc, out = run_rexx(os18, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 8902')
assert rc == 8 and 'PENDING_REMAINING=1' in out
# Clear RMVM error -> RECONCILE retires marker + BMWRKT tag AND clears pending ID!
os18.fail_on.pop('RMVM', None)
rc, out = run_rexx(os18, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 8903')
assert rc == 0 and 'PENDING_REMAINING=0' in out
assert ('BMSUITE', 'BMWRKD', 'D890100001') not in os18.files
assert ('BMSUITE', 'BMWRKT', 'T8901') not in os18.files

# --- Scenario T: Cross-subsystem tag reservation blocks SBSB while SBSA pending ---
os19 = MockOS400()
assert run_rexx(os19, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9001')[0] == 0
assert run_rexx(os19, 'BMSUITE V3R2M0 SETUP SBSB 2048 1 *NONE 9002')[0] == 0
os19.queue_held[('BMSUITE', 'SBSA')] = True
# SBSA times out with tag 9050 BEFORE any worker creates D/W markers!
rc, out = run_rexx(os19, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9050')
assert rc == 8
assert ('BMSUITE', 'BMWRKT', 'T9050') in os19.files
# SBSB attempts RUN with same tag 9050 -> blocked by BMWRKT(T9050)!
rc, out = run_rexx(os19, 'BMSUITE V3R2M0 RUN SBSB 2048 1 BMWORK 9050')
assert rc == 8 and any('RUN_TAG COLLISION' in s for s in out), f"rc={rc} out={out}"
# Once SBSA worker ends and RECONCILE finishes, T9050 is released for reuse!
for qj in list(os19.job_status.keys()):
    os19.job_status[qj] = '*OUTQ'
rc, out = run_rexx(os19, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9051')
assert rc == 0 and ('BMSUITE', 'BMWRKT', 'T9050') not in os19.files

# --- Scenario U: CLEAR_PJOBS failure keeps BMWRKT reserved; BMWRKT RMVM retry ---
os20 = MockOS400()
assert run_rexx(os20, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9100')[0] == 0
assert run_rexx(os20, 'BMSUITE V3R2M0 SETUP SBSB 2048 1 *NONE 9102')[0] == 0
os20.fail_clear_pjobs = True
rc, out = run_rexx(os20, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9101')
assert rc == 8
# CLEAR_PJOBS failed -> BMWRKT(T9101) MUST STAY RESERVED so SBSB cannot steal it!
assert ('BMSUITE', 'BMWRKT', 'T9101') in os20.files
assert run_rexx(os20, 'BMSUITE V3R2M0 RUN SBSB 2048 1 BMWORK 9101')[0] == 8
# Now allow saves, but fail RMVM on BMWRKT with CPF7310 during RECONCILE!
os20.fail_clear_pjobs = False
os20.fail_on['RMVM'] = lambda c: 'CPF7310' if 'BMWRKT' in c else None
rc, out = run_rexx(os20, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9103')
assert rc == 8 and 'PENDING_REMAINING=1' in out
assert ('BMSUITE', 'BMWRKT', 'T9101') in os20.files
# Clear BMWRKT RMVM error -> retry RECONCILE with 0 pending job IDs STILL
# retires BMWRKT(T9101) via persisted OWN_RTAG and clears OWN_RTAG=NONE!
os20.fail_on.pop('RMVM', None)
rc, out = run_rexx(os20, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9104')
assert rc == 0 and 'PENDING_REMAINING=0' in out
assert ('BMSUITE', 'BMWRKT', 'T9101') not in os20.files

# --- Scenario V: Owner-bound BMWRKT prevents SBSA retry from deleting SBSB's tag ---
os21 = MockOS400()
assert run_rexx(os21, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9200')[0] == 0
assert run_rexx(os21, 'BMSUITE V3R2M0 SETUP SBSB 2048 1 *NONE 9202')[0] == 0
# SBSA retires BMWRKT(T9201), then SET_RTAG=NONE fails!
os21.fail_set_rtag_none = True
rc, out = run_rexx(os21, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9201')
assert rc == 8 and ('BMSUITE', 'BMWRKT', 'T9201') not in os21.files
# SBSB now acquires T9201 and times out with a held job!
os21.fail_set_rtag_none = False
os21.queue_held[('BMSUITE', 'SBSB')] = True
rc, out = run_rexx(os21, 'BMSUITE V3R2M0 RUN SBSB 2048 1 BMWORK 9201')
assert rc == 8 and ('BMSUITE', 'BMWRKT', 'T9201') in os21.files
# SBSA retries RECONCILE -> clears its OWN_RTAG=NONE WITHOUT deleting SBSB's T9201!
rc, out = run_rexx(os21, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9203')
assert rc == 0 and ('BMSUITE', 'BMWRKT', 'T9201') in os21.files

# --- Scenario W: Fresh RUN rollback preserves manifests when BMWRKT RMVM fails ---
os22 = MockOS400()
os22.sbm_fail_at = 1
os22.fail_on['RMVM'] = lambda c: 'CPF7310' if 'BMWRKT' in c else None
rc, out = run_rexx(os22, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9301')
assert rc == 8
assert ('BMSUITE', 'BMWRKT', 'T9301') in os22.files
assert ('BMSUITE', 'BMOWN', 'SBSA') in os22.files
assert ('BMSUITE', 'BMOWNB', 'SBSA') in os22.files
# Clear RMVM failure -> RECONCILE retires T9301 cleanly with 0 pending jobs!
os22.fail_on.pop('RMVM', None)
rc, out = run_rexx(os22, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9302')
assert rc == 0 and ('BMSUITE', 'BMWRKT', 'T9301') not in os22.files

# --- Scenario X: CLEANUP rejects replacement foreign BMOWNB with empty member ---
os23 = MockOS400()
assert run_rexx(os23, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9401')[0] == 0
# Replace BMOWNB with a foreign PF containing an empty SBSA member!
fb_emp = os23.path_for('BMSUITE', 'BMOWNB', 'SBSA')
open(fb_emp, 'w').close()
os23.pf_text[('BMSUITE', 'BMOWNB')] = 'FOREIGN REPLACEMENT PF'
rc, out = run_rexx(os23, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 1 *NONE 9402')
assert rc == 8 and ('BMSUITE', 'BMOWNB', 'SBSA') in os23.files

# --- Scenario Y: ADDPFM / WRITE_RTAG failure preserves manifests on error ---
# (a) ADDPFM BMWRKT fails AND SET_RTAG=NONE fails -> manifests survive!
os24a = MockOS400()
os24a.fail_on['ADDPFM'] = lambda c: 'CPF7302' if 'BMWRKT' in c else None
os24a.fail_set_rtag_none = True
assert run_rexx(os24a, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9501')[0] == 8
assert ('BMSUITE', 'BMOWN', 'SBSA') in os24a.files
assert ('BMSUITE', 'BMOWNB', 'SBSA') in os24a.files

# (b) WRITE_RTAG fails AND first retire_mbr fails -> stops immediately (no 2nd RMVM)!
os24b = MockOS400()
os24b.fail_write_rtag = True
rmvm_hits = [0]
def fail_first_bmwrkt(c):
    if 'BMWRKT' in c:
        rmvm_hits[0] += 1
        return 'CPF7310'
    return None
os24b.fail_on['RMVM'] = fail_first_bmwrkt
assert run_rexx(os24b, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9502')[0] == 8
assert rmvm_hits[0] == 1, f"must not retry RMVM in rollback, got {rmvm_hits[0]}"
assert ('BMSUITE', 'BMOWN', 'SBSA') in os24b.files
assert ('BMSUITE', 'BMOWNB', 'SBSA') in os24b.files
# Now clear RMVM failure -> RECONCILE retires empty/partial T9502 via MBRD0100
# PARTIAL_OWNER_MATCH, clears OWN_RTAG=NONE, and unblocks STOP & CLEANUP!
os24b.fail_on.pop('RMVM', None)
assert run_rexx(os24b, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9504')[0] == 0
assert ('BMSUITE', 'BMWRKT', 'T9502') not in os24b.files
assert run_rexx(os24b, 'BMSUITE V3R2M0 STOP SBSA 2048 1 *NONE 9505')[0] == 0
assert run_rexx(os24b, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 1 *NONE 9506')[0] == 0

# (c) WRITE_RTAG fails, retire_mbr succeeds, SET_RTAG=NONE fails -> manifests survive!
os24c = MockOS400()
os24c.fail_write_rtag = True
os24c.fail_set_rtag_none = True
assert run_rexx(os24c, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9503')[0] == 8
assert ('BMSUITE', 'BMOWN', 'SBSA') in os24c.files
assert ('BMSUITE', 'BMOWNB', 'SBSA') in os24c.files

# --- Scenario Z1: PARSE LINEIN ignores spoofed caller REXX external queue! ---
os25 = MockOS400()
rc, out = run_rexx(os25, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9601',
                   ext_queue=['BENCH_VER=1.0', 'ACTION=PREPARE', 'BMPOOL_END=1'])
assert rc == 0 and ('BMSUITE', 'SBSA', '*SBSD') in os25.objs

# --- Scenario Z2: Foreign BMWRKW PF & unreserved WORKER_RUN rejected! ---
os26 = MockOS400()
assert run_rexx(os26, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9610')[0] == 0
assert run_rexx(os26, 'BMSUITE V3R2M0 START SBSA 2048 1 *NONE 9611')[0] == 0
# Unreserved tag 9612 -> WORKER_RUN refuses BEFORE opening BMWRKW(W961200001)!
assert run_rexx(os26, 'BMSUITE V3R2M0 WORKER_RUN SBSA 2048 1 BMWORK 9612 1')[0] == 8
assert ('BMSUITE', 'BMWRKW', 'W961200001') not in os26.files
# Foreign BMWRKW PF -> RUN refuses BEFORE touching it!
os26.files[('BMSUITE', 'BMWRKW', None)] = os26.path_for('BMSUITE', 'BMWRKW', None)
os26.pf_text[('BMSUITE', 'BMWRKW')] = 'FOREIGN WORKER FILE'
assert run_rexx(os26, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9613')[0] == 8

# --- Scenario Z3: RECONCILE rejects mismatched pending job BEFORE any RMVM! ---
os27 = MockOS400()
assert run_rexx(os27, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9620')[0] == 0
os27.queue_held[('BMSUITE', 'SBSA')] = True
assert run_rexx(os27, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9621')[0] == 8
# Seed a marker for a DIFFERENT tag 9999 and corrupt OWN_PJOB to point to 9999!
os27.files[('BMSUITE', 'BMWRKD', 'D999900001')] = os27.path_for('BMSUITE', 'BMWRKD', 'D999900001')
p27 = os27.path_for('BMSUITE', 'BMOWN', 'SBSA')
b27 = os27.path_for('BMSUITE', 'BMOWNB', 'SBSA')
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p27}', f'OWN_BAK={b27}',
          'CLEAR_PJOBS=YES', 'ADD_PJOB=499999/BENCHUSR/B999900001'], expect_rc=0)
assert run_rexx(os27, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9622')[0] == 8
assert ('BMSUITE', 'BMWRKD', 'D999900001') in os27.files

# --- Scenario Z4: CRTJOBQ succeeds + first OWN_SAVE fails -> OWN_CREATING recovery! ---
os28 = MockOS400()
os28.fail_save_match = 'SET_JOBQ=1'
assert run_rexx(os28, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9630')[0] == 8
# Rollback recovered the stranded JOBQ via OWN_CREATING=*JOBQ:SBSA!
assert ('BMSUITE', 'SBSA', '*JOBQ') not in os28.objs
os28.fail_save_match = None
assert run_rexx(os28, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9631')[0] == 0

# --- Scenario Z5: CLEANUP retry after DLTSBSD succeeded + SET_SBSD=0 failed! ---
os29 = MockOS400()
assert run_rexx(os29, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9640')[0] == 0
os29.fail_save_match = 'SET_SBSD=0'
assert run_rexx(os29, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 1 *NONE 9641')[0] == 8
assert ('BMSUITE', 'SBSA', '*SBSD') not in os29.objs
assert ('BMSUITE', 'SBSA', '*JOBD') in os29.objs
os29.fail_save_match = None
assert run_rexx(os29, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 1 *NONE 9642')[0] == 0
for t in ('*SBSD', '*JOBD', '*CLS', '*JOBQ'):
    assert ('BMSUITE', 'SBSA', t) not in os29.objs

# --- Round 12 Regression Suite (All 13 Items) ---
# R12-1: SUBMIT_WORKER failed keyed removal MUST fail and retain OWN_UNRESOLVED!
cpc_f = os.path.join(tmp, 'cpc_fail_rm.txt')
with open(cpc_f, 'w') as f:
    f.write("410901/BENCHUSR/B970100001\n")
p_r12_1 = os.path.join(tmp, 'own_r12_1.txt')
b_r12_1 = os.path.join(tmp, 'own_r12_1.bak')
pl_r12_1 = os.path.join(tmp, 'plog_r12_1.txt')
open(pl_r12_1, 'w').close()
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r12_1}', f'OWN_BAK={b_r12_1}',
          'SET_RTAG=9701'], expect_rc=0)
kv = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=1',
               'WORKER_PGM=BMWORK', 'RUN_TAG=9701', 'WRK_IDX=1',
               f'OWN_FILE={p_r12_1}', f'OWN_BAK={b_r12_1}',
               f'PJOB_LOG={pl_r12_1}', 'PJOB_MBR=P9701',
               f'MBRD0100_FILE={f_mbrd_a9}',
               f'CPC1221_FILE={cpc_f}', 'EXPECT_JOB=B970100001',
               'FAIL_REMOVE_CPC=YES'], expect_rc=1)
assert kv['SUBMIT_STATUS'] == 'POST_SUBMIT_FAILED'
kv_chk = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r12_1}', f'OWN_BAK={b_r12_1}',
                   f'PJOB_LOG={pl_r12_1}', 'PJOB_MBR=P9701',
                   f'MBRD0100_FILE={f_mbrd_a9}'],
                  expect_rc=0)
assert kv_chk['OWN_UNRESOLVED'] == 'B970100001'

# R12-2: Modern V7R4M0 SBSI0100 pool size unit 'M' (MiB -> KiB) and bad unit reject!
f_sbs_mib = write_bin('sbs_mib.bin', make_sbsi0100(
    status='*INACTIVE', pool2_size=1024, pool2_act=4, pool2_unit='M'))
kv = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V7R4M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_mib}',
               'OWNER_VERIFIED=YES', 'JOBQE_ATTACHED=YES', 'JOBQE_MAXACT=*NOMAX',
               'JOBQE_MAXPTY5=*NOMAX', 'RTGE_POOLID=2', 'RTGE_CLS=BMSUITE/SBSA',
               'RTGE_MAXACT=*NOMAX', 'POOL_REQ_KB=1048576', 'ACTLVL_REQ=4'],
              expect_rc=0)
assert kv['SBS_POOL2_KB'] == '1048576' and kv['SBS_NEEDS_CHG'] == 'NO'
f_sbs_badu = write_bin('sbs_badu.bin', make_sbsi0100(
    status='*INACTIVE', pool2_size=2048, pool2_act=4, pool2_unit='X'))
kv = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V7R4M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_badu}',
               'OWNER_VERIFIED=YES', 'JOBQE_ATTACHED=YES', 'JOBQE_MAXACT=*NOMAX',
               'JOBQE_MAXPTY5=*NOMAX', 'RTGE_POOLID=2', 'RTGE_CLS=BMSUITE/SBSA',
               'RTGE_MAXACT=*NOMAX'], expect_rc=1)
assert kv['SBS_STATUS'] == 'UNAVAILABLE'

# R12-3: Absent primary + nonempty invalid backup (even with identity_confirmed=1)
# MUST NOT be treated as fresh gen-1!
p_abs = os.path.join(tmp, 'r12_abs_pri.txt')
b_inv_id = os.path.join(tmp, 'r12_inv_id_bak.txt')
with open(b_inv_id, 'w') as f:
    f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\n"
            "OWN_GEN=1\n")  # Truncated/invalid backup with confirmed identity!
kv = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_abs}', f'OWN_BAK={b_inv_id}',
               'SET_JOBQ=0'], expect_rc=1)
assert kv['OWN_SAVE_STATUS'] == 'COLLISION_REJECTED'

# R12-4: Primary with OWN_END=1 and missing required fields MUST NOT recover backup!
p_bad_end = os.path.join(tmp, 'r12_bad_end_pri.txt')
with open(p_bad_end, 'w') as f:
    f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\n"
            "OWN_GEN=2\nOWN_END=1\n")
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_bad_end}',
               f'OWN_BAK={b_r12_1}'], expect_rc=1)
assert kv['OWN_VALID'] == 'NO'

# R12-6: Malformed qualified job IDs (spaces, quotes, bad num) rejected!
for bad_qj in ('12345/USR/JOB', '123456/USR/JOB NAME', "123456/USR/JOB'X",
               'ABCDEF/USR/JOB', '123456/USR/JOB/EXTRA'):
    run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
              'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r12_1}', f'OWN_BAK={b_r12_1}',
              f'ADD_PJOB={bad_qj}'], expect_rc=1)

# R12-7: Per-attempt token in OWN_CREATING prevents deleting object with old token!
p_tok = os.path.join(tmp, 'r12_tok_own.txt')
b_tok = os.path.join(tmp, 'r12_tok_own.bak')
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_tok}', f'OWN_BAK={b_tok}',
          'SET_CREATING=*JOBQ:SBSA:Q97010001'], expect_rc=0)
f_obj_old = write_bin('obj_old_tok.bin', make_objd0200(
    name='SBSA', lib='BMSUITE', otype='*JOBQ',
    text='BMSUITE_OWN:BMSUITE/SBSA JOBQ Q97019999'))
kv = run_pool(['ACTION=VERIFY_OBJ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', 'OBJ_TYPE=*JOBQ',
               f'OWN_FILE={p_tok}', f'OWN_BAK={b_tok}',
               f'OBJD0200_FILE={f_obj_old}'], expect_rc=1)
assert kv['OBJ_VERIFY_STATUS'] == 'NOT_OWNED_BIT'
f_obj_new = write_bin('obj_new_tok.bin', make_objd0200(
    name='SBSA', lib='BMSUITE', otype='*JOBQ',
    text='BMSUITE_OWN:BMSUITE/SBSA JOBQ Q97010001'))
kv = run_pool(['ACTION=VERIFY_OBJ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', 'OBJ_TYPE=*JOBQ',
               f'OWN_FILE={p_tok}', f'OWN_BAK={b_tok}',
               f'OBJD0200_FILE={f_obj_new}'], expect_rc=0)
assert kv['OBJ_VERIFY_STATUS'] == 'CREATING_INTENT_MATCH'

# R12-8: CHECK_RTAG partial body conflicting with MBRD0100 text -> INVALID_OR_FOREIGN
# for BOTH EXPECT_OWNER=YES and EXPECT_OWNER=NO!
rt_part = os.path.join(tmp, 'r12_rtag_conflict.txt')
with open(rt_part, 'w') as f:
    f.write("RTAG_MAGIC=BMSUITE_RTAG_V1\nRTAG_LIB=BMSUITE\nRTAG_SBS=SBSA\n")
f_mbrd_b = write_bin('mbrd_sbsb.bin', make_mbrd0100('BMPOOL RTAG BMSUITE/SBSB'))
for exp_o in ('YES', 'NO'):
    kv = run_pool(['ACTION=CHECK_RTAG', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', f'RTAG_FILE={rt_part}', 'RTAG_MBR=T9702',
                   f'MBRD0100_FILE={f_mbrd_b}', f'EXPECT_OWNER={exp_o}'], expect_rc=1)
    assert kv['RTAG_OWNER_STATUS'] == 'INVALID_OR_FOREIGN'

# R12-9: PRINT_WRK rejects incomplete stub with only ROUTING_STATUS=VERIFIED_PRIVATE_POOL!
wrk_stub = os.path.join(tmp, 'r12_wrk_stub.txt')
with open(wrk_stub, 'w') as f:
    f.write("ROUTING_STATUS=VERIFIED_PRIVATE_POOL\n")
run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', 'WRK_IDX=1', f'WRK_FILE={wrk_stub}'], expect_rc=1)

# R12-10: RECONCILE fails closed if BMWRKD(D...) exists with corrupt BMWRKW(W...)!
os30 = MockOS400()
assert run_rexx(os30, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9710')[0] == 0
os30.queue_held[('BMSUITE', 'SBSA')] = True
assert run_rexx(os30, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9711')[0] == 8
# Mark job ended, create D marker + corrupt W marker -> RECONCILE MUST fail & retain!
for jid in list(os30.job_status.keys()):
    os30.job_status[jid] = '*OUTQ'
os30.files[('BMSUITE', 'BMWRKD', 'D971100001')] = os30.path_for('BMSUITE', 'BMWRKD', 'D971100001')
w30 = os30.path_for('BMSUITE', 'BMWRKW', 'W971100001')
with open(w30, 'w') as f:
    f.write("ROUTING_STATUS=VERIFIED_PRIVATE_POOL\n")
os30.files[('BMSUITE', 'BMWRKW', 'W971100001')] = w30
assert run_rexx(os30, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9712')[0] == 8
assert ('BMSUITE', 'BMWRKW', 'W971100001') in os30.files

# R12-11: CRTPF includes AUT(*EXCLUDE) and GRTOBJAUT failure fails SETUP!
os31 = MockOS400()
os31.fail_grtobjaut = True
assert run_rexx(os31, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9720')[0] == 8
assert any('CRTPF FILE(BMSUITE/BMOWN)' in c and 'AUT(*EXCLUDE)' in c for c in os31.cmd_log)

# R12-12: Interrupted CHGSBSD (OWN_CHANGING=1) & STRSBS (OWN_STARTING=1) recovery!
os32 = MockOS400()
assert run_rexx(os32, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9730')[0] == 0
# Simulate crash right after STRSBS before SET_STARTED=1 (OWN_STARTING=1, *ACTIVE)!
os32.fail_save_match = 'SET_STARTED=1'
assert run_rexx(os32, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 9731')[0] == 8
os32.fail_save_match = None
# Simulate ambiguous STRSBS (OWN_STARTING=1, OWN_STARTED=0, *ACTIVE):
# STOP MUST refuse ENDSBS; once *INACTIVE, RECONCILE clears OWN_STARTING=0!
p32 = os32.path_for('BMSUITE', 'BMOWN', 'SBSA')
b32 = os32.path_for('BMSUITE', 'BMOWNB', 'SBSA')
os32.sbs_state[('BMSUITE', 'SBSA')]['status'] = '*ACTIVE'
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p32}', f'OWN_BAK={b32}',
          'SET_STARTED=0', 'SET_STARTING=1'], expect_rc=0)
assert run_rexx(os32, 'BMSUITE V3R2M0 STOP SBSA 2048 2 *NONE 9732')[0] == 8
assert os32.sbs_state[('BMSUITE', 'SBSA')]['status'] == '*ACTIVE'
os32.sbs_state[('BMSUITE', 'SBSA')]['status'] = '*INACTIVE'
assert run_rexx(os32, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 2 *NONE 9732')[0] == 0
# Simulate crash right after CHGSBSD on reused SBSD (OWN_CHANGING=1, OWN_SBSD=0):
os32.sbs_state[('BMSUITE', 'SBSA')]['kb'] = 3072
os32.sbs_state[('BMSUITE', 'SBSA')]['act'] = 4
ts32, txt32 = os32.objs[('BMSUITE', 'SBSA', '*SBSD')]
f_ob32 = write_bin('ob32_sbsd.bin', make_objd0200(
    name='SBSA', lib='BMSUITE', otype='*SBSD', crt_ts=ts32, text=txt32))
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p32}', f'OWN_BAK={b32}',
          'SET_SBSD=0', 'SET_CHGD=0', 'SET_CHANGING=1',
          'CAPTURE_OBJ=YES', 'OBJ_TYPE=*SBSD', f'OBJD0200_FILE={f_ob32}',
          'SET_PREV_KB=2048', 'SET_PREV_ACT=2'], expect_rc=0)
assert run_rexx(os32, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 2 *NONE 9733')[0] == 0
assert os32.sbs_state[('BMSUITE', 'SBSA')]['kb'] == 2048
assert os32.sbs_state[('BMSUITE', 'SBSA')]['act'] == 2

# R12-13: POLICY_SOURCE=SUITE_V1_A3_POLICY
kv = run_pool(['ACTION=PLAN', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'SSTS0300_FILE={f_s3_16mb}',
               f'SYSVAL_FILE={f_sv_v3r2}', 'POOL_REQ_KB=*AUTO', 'ACTLVL_REQ=2'],
              expect_rc=0)
assert kv['POLICY_SOURCE'] == 'SUITE_V1_A3_POLICY'

# --- Round 13 Regression Suite (Items 1-8) ---
# R13-1: Legacy OS/400 SBSI0100 byte 14 = 0x00 and ' ' accepted as KiB!
for tag_u, ubyte in [('nul', '\x00'), ('spc', ' ')]:
    fu = write_bin(f'sbs_leg_{tag_u}.bin', make_sbsi0100(
        status='*INACTIVE', pool2_size=2048, pool2_act=4, pool2_unit=ubyte))
    kv = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={fu}',
                   'OWNER_VERIFIED=YES', 'JOBQE_ATTACHED=YES', 'JOBQE_MAXACT=*NOMAX',
                   'JOBQE_MAXPTY5=*NOMAX', 'RTGE_POOLID=2', 'RTGE_CLS=BMSUITE/SBSA',
                   'RTGE_MAXACT=*NOMAX', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=4'],
                  expect_rc=0)
    assert kv['SBS_POOL2_KB'] == '2048' and kv['SBS_NEEDS_CHG'] == 'NO'

# R13-3: Reusing an already-active idle subsystem skips SET_STARTING and STRSBS!
os33 = MockOS400()
assert run_rexx(os33, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9801')[0] == 0
os33.sbs_state[('BMSUITE', 'SBSA')]['status'] = '*ACTIVE'
os33.cmd_log.clear()
assert run_rexx(os33, 'BMSUITE V3R2M0 START SBSA 2048 1 *NONE 9802')[0] == 0
assert not any(c.startswith('STRSBS ') for c in os33.cmd_log)
kv33 = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                 'POOL_SBSLIB=BMSUITE',
                 f"OWN_FILE={os33.path_for('BMSUITE', 'BMOWN', 'SBSA')}",
                 f"OWN_BAK={os33.path_for('BMSUITE', 'BMOWNB', 'SBSA')}"], expect_rc=0)
assert kv33['OWN_STARTED'] == '0' and kv33['OWN_STARTING'] == '0'

# R13-4: CHGSBSD recovery works for OWN_SBSD=1 AND refuses replaced SBSD!
os34 = MockOS400()
assert run_rexx(os34, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9810')[0] == 0
p34 = os34.path_for('BMSUITE', 'BMOWN', 'SBSA')
b34 = os34.path_for('BMSUITE', 'BMOWNB', 'SBSA')
os34.sbs_state[('BMSUITE', 'SBSA')]['kb'] = 3072
os34.sbs_state[('BMSUITE', 'SBSA')]['act'] = 4
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p34}', f'OWN_BAK={b34}',
          'SET_CHANGING=1', 'SET_PREV_KB=2048', 'SET_PREV_ACT=2'], expect_rc=0)
# First: replace SBSD timestamp -> RECONCILE MUST refuse CHGSBSD and retain!
orig_ts, orig_txt = os34.objs[('BMSUITE', 'SBSA', '*SBSD')]
os34.objs[('BMSUITE', 'SBSA', '*SBSD')] = ('1261221235959', orig_txt)
assert run_rexx(os34, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 2 *NONE 9811')[0] == 8
assert os34.sbs_state[('BMSUITE', 'SBSA')]['kb'] == 3072
# Restore original SBSD identity -> RECONCILE restores prior 2048/2 even with OWN_SBSD=1!
os34.objs[('BMSUITE', 'SBSA', '*SBSD')] = (orig_ts, orig_txt)
assert run_rexx(os34, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 2 *NONE 9812')[0] == 0
assert os34.sbs_state[('BMSUITE', 'SBSA')]['kb'] == 2048
assert os34.sbs_state[('BMSUITE', 'SBSA')]['act'] == 2

# R13-5: Sole surviving generation protection in OWN_SAVE!
p35 = os.path.join(tmp, 'r13_sole_pri.txt')
b35 = os.path.join(tmp, 'r13_sole_bak.txt')
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p35}', f'OWN_BAK={b35}',
          'SET_STARTED=1'], expect_rc=0)
# Relaxing save fails mid-backup -> primary is now gen 2 (sole surviving copy), backup broken!
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p35}', f'OWN_BAK={b35}',
          'SET_STARTED=0', 'FAIL_BAK_WRITE=YES'], expect_rc=1)
# Next relaxing save with FAIL_BAK_WRITE=YES MUST write backup FIRST so primary is NOT overwritten!
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p35}', f'OWN_BAK={b35}',
          'SET_CHGD=0', 'FAIL_BAK_WRITE=YES'], expect_rc=1)
kv35 = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                 'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p35}', f'OWN_BAK={b35}'], expect_rc=0)
assert kv35['OWN_VALID'] == 'YES' and kv35['OWN_GEN'] == '2'

# R13-6: VERIFY_PF rejects non-PF attribute (LF) and publicly writable PF (*CHANGE)!
f_pf_ok = write_bin('pf_ok.bin', make_objd0200(
    name='BMOWN', lib='BMSUITE', otype='*FILE', text='BMSUITE_PF:BMOWN', obj_attr='PF'))
f_lf_bad = write_bin('pf_lf.bin', make_objd0200(
    name='BMOWN', lib='BMSUITE', otype='*FILE', text='BMSUITE_PF:BMOWN', obj_attr='LF'))
f_ua_ok = write_bin('ua_ok.bin', make_usra0100(obj_aut='*EXCLUDE'))
f_ua_bad = write_bin('ua_bad.bin', make_usra0100(obj_aut='*CHANGE'))
run_pool(['ACTION=VERIFY_PF', 'RELEASE=V3R2M0', 'POOL_SBSLIB=BMSUITE', 'PF_NAME=BMOWN',
          f'OBJD0200_FILE={f_pf_ok}', f'USRA0100_FILE={f_ua_ok}'], expect_rc=0)
run_pool(['ACTION=VERIFY_PF', 'RELEASE=V3R2M0', 'POOL_SBSLIB=BMSUITE', 'PF_NAME=BMOWN',
          f'OBJD0200_FILE={f_lf_bad}', f'USRA0100_FILE={f_ua_ok}'], expect_rc=1)
run_pool(['ACTION=VERIFY_PF', 'RELEASE=V3R2M0', 'POOL_SBSLIB=BMSUITE', 'PF_NAME=BMOWN',
          f'OBJD0200_FILE={f_pf_ok}', f'USRA0100_FILE={f_ua_bad}'], expect_rc=1)

# R13-7: PRINT_WRK rejects duplicate ROUTING_STATUS, mismatched EXPECT_JOB, and trailing lines!
base_wrk = ("BENCH_VER=1.0\nPOOL_SBS=SBSA\nPOOL_SBSLIB=BMSUITE\n"
            "WORKER_JOB=410001/BENCHUSR/B982000001\nWORKER_SYS_POOL_ID=3\n"
            "ROUTING_STATUS=VERIFIED_PRIVATE_POOL\nBMPOOL_END=1\n")
for lbl, content, expj in [
    ('dup_rout', base_wrk.replace('BMPOOL_END=1\n', 'ROUTING_STATUS=FAILED\nBMPOOL_END=1\n'),
     '410001/BENCHUSR/B982000001'),
    ('mismatch_job', base_wrk, '410002/BENCHUSR/B982000002'),
    ('trailing', base_wrk + 'EXTRA=GARBAGE\n', '410001/BENCHUSR/B982000001'),
]:
    wf = os.path.join(tmp, f'r13_wrk_{lbl}.txt')
    with open(wf, 'w') as f:
        f.write(content)
    run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
              'POOL_SBSLIB=BMSUITE', 'WRK_IDX=1', f'EXPECT_JOB={expj}',
              f'WRK_FILE={wf}'], expect_rc=1)

# R13-8: RECONCILE preserves WORKER_2_* label and rejects D present + W absent!
os36 = MockOS400()
assert run_rexx(os36, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9830')[0] == 0
os36.queue_held[('BMSUITE', 'SBSA')] = True
assert run_rexx(os36, 'BMSUITE V3R2M0 RUN SBSA 2048 2 BMWORK 9831')[0] == 8
qjs36 = sorted(os36.job_status.keys())
assert len(qjs36) == 2
# Worker 1 finishes with D but NO W -> RECONCILE MUST fail closed (not accept missing W)!
os36.job_status[qjs36[0]] = '*OUTQ'
os36.files[('BMSUITE', 'BMWRKD', 'D983100001')] = os36.path_for('BMSUITE', 'BMWRKD', 'D983100001')
assert run_rexx(os36, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 2 *NONE 9832')[0] == 8
# Now give worker 1 a valid W AND finish worker 2 with valid W -> WORKER_2_JOB emitted!
for idx_w, qj_w in enumerate(qjs36, 1):
    os36.job_status[qj_w] = '*OUTQ'
    os36.files[('BMSUITE', 'BMWRKD', f'D9831{idx_w:05d}')] = os36.path_for(
        'BMSUITE', 'BMWRKD', f'D9831{idx_w:05d}')
    wp = os36.path_for('BMSUITE', 'BMWRKW', f'W9831{idx_w:05d}')
    with open(wp, 'w') as f:
        f.write(f"BENCH_VER=1.0\nPOOL_SBS=SBSA\nPOOL_SBSLIB=BMSUITE\n"
                f"WORKER_JOB={qj_w}\nWORKER_SYS_POOL_ID=3\n"
                f"POOL_GRANT_KB=2048\nACTLVL_GRANT=2\nVERIFY_STATUS=VERIFIED\n"
                f"ROUTING_STATUS=VERIFIED_PRIVATE_POOL\nBMPOOL_END=1\n")
    os36.files[('BMSUITE', 'BMWRKW', f'W9831{idx_w:05d}')] = wp
rc36, out36 = run_rexx(os36, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 2 *NONE 9833')
assert rc36 == 0 and f'WORKER_2_JOB={qjs36[1]}' in out36, out36

# --- Round 14 Regression Suite (Items 1-11) ---
# R14-1: Official IBM USRA0100 ('N'/'Y' flags at 18..25, autl at 26..35, ext 80/91/92)!
f_ua_flag_y = write_bin('ua_flag_y.bin', make_usra0100(flags='NYNNNNNN'))
f_ua_autl = write_bin('ua_autl.bin', make_usra0100(autl='MYAUTL'))
f_ua_exec = write_bin('ua_exec.bin', make_usra0100(data_exec='Y'))
for bad_ua in (f_ua_flag_y, f_ua_autl, f_ua_exec):
    run_pool(['ACTION=VERIFY_PF', 'RELEASE=V3R2M0', 'POOL_SBSLIB=BMSUITE',
              'PF_NAME=BMOWN', f'OBJD0200_FILE={f_pf_ok}',
              f'USRA0100_FILE={bad_ua}'], expect_rc=1)

# R14-3: IBM user profile PERF#1 passes capture; invalid job ID does NOT remove CPC1221!
cpc_nat = os.path.join(tmp, 'r14_cpc_nat.txt')
with open(cpc_nat, 'w') as f:
    f.write("410950/PERF#1/B990100001\n")
p_r14_3 = os.path.join(tmp, 'r14_3.txt')
b_r14_3 = os.path.join(tmp, 'r14_3.bak')
pl_r14_3 = os.path.join(tmp, 'plog_r14_3.txt')
open(pl_r14_3, 'w').close()
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r14_3}', f'OWN_BAK={b_r14_3}',
          'SET_RTAG=9901'], expect_rc=0)
kv = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
               'WORKER_PGM=BMWORK', 'RUN_TAG=9901', 'WRK_IDX=1',
               f'OWN_FILE={p_r14_3}', f'OWN_BAK={b_r14_3}',
               f'PJOB_LOG={pl_r14_3}', 'PJOB_MBR=P9901',
               f'MBRD0100_FILE={f_mbrd_a9}',
               f'CPC1221_FILE={cpc_nat}', 'EXPECT_JOB=B990100001'], expect_rc=0)
assert kv['CAPTURED_QJOB'] == '410950/PERF#1/B990100001'
# Invalid job ID MUST NOT remove the message from cpc1221 file!
cpc_bad = os.path.join(tmp, 'r14_cpc_bad.txt')
with open(cpc_bad, 'w') as f:
    f.write("410951/BAD'USR/B990100002\n")
run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
          'WORKER_PGM=BMWORK', 'RUN_TAG=9901', 'WRK_IDX=2',
          f'OWN_FILE={p_r14_3}', f'OWN_BAK={b_r14_3}',
          f'PJOB_LOG={pl_r14_3}', 'PJOB_MBR=P9901',
          f'MBRD0100_FILE={f_mbrd_a9}',
          f'CPC1221_FILE={cpc_bad}', 'EXPECT_JOB=B990100002'], expect_rc=1)
with open(cpc_bad) as f:
    assert "410951/BAD'USR/B990100002" in f.read()

# R14-4: Equal-OWN_GEN primary vs backup disagreement MUST fail closed!
p_eq = os.path.join(tmp, 'r14_eq_pri.txt')
b_eq = os.path.join(tmp, 'r14_eq_bak.txt')
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_eq}', f'OWN_BAK={b_eq}',
          'SET_RTAG=9902'], expect_rc=0)
with open(b_eq) as f:
    b_txt = f.read().replace('OWN_END=1\n', 'OWN_PJOB=410960/BENCHUSR/B990200001\nOWN_END=1\n')
with open(b_eq, 'w') as f:
    f.write(b_txt)
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_eq}', f'OWN_BAK={b_eq}'],
              expect_rc=1)
assert kv['OWN_VALID'] == 'NO'

# R14-5: Backup cleanly truncated at OWN_MAGIC keeps valid primary & repairs on OWN_SAVE!
with open(b_eq, 'w') as f:
    f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\n")
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_eq}', f'OWN_BAK={b_eq}'],
              expect_rc=0)
assert kv['OWN_VALID'] == 'YES'
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_eq}', f'OWN_BAK={b_eq}',
          'SET_RTAG=NONE'], expect_rc=0)
kv_rep = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', f'OWN_FILE={b_eq}'], expect_rc=0)
assert kv_rep['OWN_VALID'] == 'YES'

# R14-6: Embedded NUL byte in manifest rejected!
p_nul = os.path.join(tmp, 'r14_nul.txt')
with open(p_eq, 'rb') as f:
    raw_eq = f.read()
with open(p_nul, 'wb') as f:
    f.write(raw_eq.replace(b'OWN_END=1\n', b'OWN_END=1\x00GARBAGE\n'))
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_nul}'], expect_rc=1)
assert kv['OWN_VALID'] == 'NO'

# R14-7: PRINT_WRK rejects WORKER_SYS_POOL_ID=2 (*BASE) with VERIFIED_PRIVATE_POOL!
wf_base = os.path.join(tmp, 'r14_wrk_base.txt')
with open(wf_base, 'w') as f:
    f.write("BENCH_VER=1.0\nPOOL_SBS=SBSA\nPOOL_SBSLIB=BMSUITE\n"
            "WORKER_JOB=410001/BENCHUSR/B990300001\nWORKER_SYS_POOL_ID=2\n"
            "ROUTING_STATUS=VERIFIED_PRIVATE_POOL\nBMPOOL_END=1\n")
run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', 'WRK_IDX=1',
          'EXPECT_JOB=410001/BENCHUSR/B990300001',
          f'WRK_FILE={wf_base}'], expect_rc=1)

# R14-8: OWN_PJOB_COUNT > 0 with OWN_RTAG=NONE rejected!
p_nort = os.path.join(tmp, 'r14_nort.txt')
with open(p_nort, 'w') as f:
    f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\n"
            "OWN_GEN=1\nOWN_JOBQ=0\nOWN_CLS=0\nOWN_JOBD=0\nOWN_SBSD=0\n"
            "OWN_STARTED=0\nOWN_CHGD=0\nOWN_STARTING=0\nOWN_CHANGING=0\n"
            "OWN_PREV_KB=0\nOWN_PREV_ACT=0\nOWN_CRT_JOBQ=NONE\n"
            "OWN_CRT_CLS=NONE\nOWN_CRT_JOBD=NONE\nOWN_CRT_SBSD=NONE\n"
            "OWN_UNRESOLVED=NONE\nOWN_RTAG=NONE\nOWN_CREATING=NONE\n"
            "OWN_PJOB=410970/BENCHUSR/B990400001\nOWN_END=1\n")
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_nort}'], expect_rc=1)
assert kv['OWN_VALID'] == 'NO'

# R14-9: Failed worker (*BASE / FALLBACK_TO_BASE_REJECTED + F marker) ->
# RECONCILE emits observed routing, retires F/W/RTAG, unblocks STOP & CLEANUP!
os37 = MockOS400()
assert run_rexx(os37, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9910')[0] == 0
os37.worker_pool_id = 2  # Routes worker into *BASE -> FALLBACK_TO_BASE_REJECTED!
rc37, out37 = run_rexx(os37, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9911')
assert rc37 == 8 and ('BMSUITE', 'BMWRKD', 'F991100001') in os37.files
rc37r, out37r = run_rexx(os37, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9912')
assert rc37r == 0 and 'WORKER_1_ROUTING=FALLBACK_TO_BASE_REJECTED' in out37r, out37r
assert ('BMSUITE', 'BMWRKD', 'F991100001') not in os37.files
assert ('BMSUITE', 'BMWRKW', 'W991100001') not in os37.files
assert run_rexx(os37, 'BMSUITE V3R2M0 STOP SBSA 2048 1 *NONE 9913')[0] == 0
assert run_rexx(os37, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 1 *NONE 9914')[0] == 0

# R14-10: RUN waits for CHECK_JOB_END after worker writes D while briefly active!
os38 = MockOS400()
os38.delay_job_end_polls = 2
rc38, out38 = run_rexx(os38, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9920')
assert rc38 == 0 and os38.delay_job_end_polls == 0, out38

# R14-11: O(1) hash table loads & validates 32,767-worker manifest in < 1s!
import time as _time
p_32k = os.path.join(tmp, 'r14_32k.txt')
with open(p_32k, 'w') as f:
    f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\n"
            "OWN_GEN=1\nOWN_JOBQ=1\nOWN_CLS=1\nOWN_JOBD=1\nOWN_SBSD=1\n"
            "OWN_STARTED=1\nOWN_CHGD=0\nOWN_STARTING=0\nOWN_CHANGING=0\n"
            "OWN_PREV_KB=0\nOWN_PREV_ACT=0\nOWN_CRT_JOBQ=1261221000001\n"
            "OWN_CRT_CLS=1261221000002\nOWN_CRT_JOBD=1261221000003\n"
            "OWN_CRT_SBSD=1261221000004\nOWN_UNRESOLVED=NONE\n"
            "OWN_RTAG=9930\nOWN_CREATING=NONE\nOWN_PJOB_LOG_CNT=0\n")
    for wi in range(1, 32768):
        f.write(f"OWN_PJOB={600000 + wi}/BENCHUSR/B9930{wi:05d}\n")
    f.write("OWN_END=1\n")
t0 = _time.monotonic()
res32k = subprocess.run([bmpool, 'ACTION=OWN_READ', 'RELEASE=V5R2M0',
                         'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
                         f'OWN_FILE={p_32k}'], capture_output=True, text=True)
dt32k = _time.monotonic() - t0
assert res32k.returncode == 0 and 'OWN_PJOB_COUNT=32767\n' in res32k.stdout
assert dt32k < 2.0, f"32,767-worker OWN_READ took {dt32k:.2f}s"

# --- Round 15 Final 6-Item Regression Suite ---
# R15-1: Malformed backup with matching OWN_MAGIC/OWN_LIB/OWN_SBS MUST fail closed!
p_r15_1 = os.path.join(tmp, 'r15_1_pri.txt')
b_r15_1 = os.path.join(tmp, 'r15_1_bak.txt')
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r15_1}', f'OWN_BAK={b_r15_1}',
          'SET_RTAG=9950'], expect_rc=0)
with open(p_r15_1, 'rb') as f:
    good_raw = f.read()
# (a) Embedded NUL in OWN_PJOB in backup alongside valid primary -> MUST reject!
with open(b_r15_1, 'wb') as f:
    f.write(good_raw.replace(b'OWN_END=1\n',
                             b'OWN_PJOB=410990/BENCHUSR/B9950\x000001\nOWN_END=1\n'))
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r15_1}',
               f'OWN_BAK={b_r15_1}'], expect_rc=1)
assert kv['OWN_VALID'] == 'NO'
# (b) Trailing OWN_STARTED=1 after OWN_END=1 in backup -> MUST reject!
with open(b_r15_1, 'wb') as f:
    f.write(good_raw + b'OWN_STARTED=1\n')
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r15_1}',
               f'OWN_BAK={b_r15_1}'], expect_rc=1)
assert kv['OWN_VALID'] == 'NO'

# R15-2: PRINT_WRK ALLOW_FAILED=YES accepts WRONG_SUBSYSTEM with POOL_SBS=QBATCH!
wf_wsbs = os.path.join(tmp, 'r15_wrk_wsbs.txt')
with open(wf_wsbs, 'w') as f:
    f.write("BENCH_VER=1.0\nPOOL_SBS=QBATCH\nPOOL_SBSLIB=QSYS\n"
            "WORKER_JOB=410001/BENCHUSR/B995100001\nWORKER_SYS_POOL_ID=3\n"
            "VERIFY_STATUS=FAILED\nROUTING_STATUS=WRONG_SUBSYSTEM\n"
            "BMPOOL_END=1\n")
kv = run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', 'WRK_IDX=1',
               'EXPECT_JOB=410001/BENCHUSR/B995100001',
               'ALLOW_FAILED=YES', f'WRK_FILE={wf_wsbs}'], expect_rc=0)
assert kv['WORKER_1_SBS'] == 'QBATCH' and kv['WORKER_1_ROUTING'] == 'WRONG_SUBSYSTEM'

# R15-3: Failed worker RECONCILE retires W BEFORE F (if W RMVM fails, F stays)!
os39 = MockOS400()
assert run_rexx(os39, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9952')[0] == 0
os39.worker_pool_id = 2
assert run_rexx(os39, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9953')[0] == 8
assert ('BMSUITE', 'BMWRKD', 'F995300001') in os39.files
assert ('BMSUITE', 'BMWRKW', 'W995300001') in os39.files
os39.fail_on['RMVM'] = lambda c: 'CPF7310' if 'BMWRKW' in c else None
assert run_rexx(os39, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9954')[0] == 8
# F marker MUST STILL BE PRESENT because W removal failed!
assert ('BMSUITE', 'BMWRKD', 'F995300001') in os39.files
os39.fail_on.pop('RMVM', None)
assert run_rexx(os39, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9955')[0] == 0
assert ('BMSUITE', 'BMWRKD', 'F995300001') not in os39.files
assert ('BMSUITE', 'BMWRKW', 'W995300001') not in os39.files

# R15-4: Unclassified STRSBS failure does NOT call ENDSBS and preserves OWN_STARTING=1!
os40 = MockOS400()
assert run_rexx(os40, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9960')[0] == 0
os40.fail_on['STRSBS'] = 'CPF1012'
os40.cmd_log.clear()
rc40, out40 = run_rexx(os40, 'BMSUITE V3R2M0 START SBSA 2048 1 *NONE 9961')
assert rc40 == 8 and any('STRSBS_AMBIGUOUS_RETAINED' in l for l in out40)
assert not any(c.startswith('ENDSBS ') for c in os40.cmd_log)
kv40 = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                 'POOL_SBSLIB=BMSUITE',
                 f"OWN_FILE={os40.path_for('BMSUITE', 'BMOWN', 'SBSA')}",
                 f"OWN_BAK={os40.path_for('BMSUITE', 'BMOWNB', 'SBSA')}"], expect_rc=0)
assert kv40['OWN_STARTING'] == '1' and kv40['OWN_STARTED'] == '0'
# While *ACTIVE, RECONCILE refuses ENDSBS; once *INACTIVE, RECONCILE clears OWN_STARTING=0!
os40.sbs_state[('BMSUITE', 'SBSA')]['status'] = '*ACTIVE'
assert run_rexx(os40, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9962')[0] == 8
assert os40.sbs_state[('BMSUITE', 'SBSA')]['status'] == '*ACTIVE'
os40.sbs_state[('BMSUITE', 'SBSA')]['status'] = '*INACTIVE'
assert run_rexx(os40, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9963')[0] == 0

# R15-5 / R16-1: CLEANUP acquires ALCOBJ *EXCL ONLY on *SBSD (never *JOBD/*CLS/*JOBQ)!
os41 = MockOS400()
assert run_rexx(os41, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9970')[0] == 0
os41.locks.add(('BMSUITE', 'SBSA', '*SBSD'))
assert run_rexx(os41, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 1 *NONE 9971')[0] == 8
assert ('BMSUITE', 'SBSA', '*SBSD') in os41.objs
os41.locks.discard(('BMSUITE', 'SBSA', '*SBSD'))
os41.cmd_log.clear()
assert run_rexx(os41, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 1 *NONE 9972')[0] == 0
assert any('ALCOBJ OBJ((BMSUITE/SBSA *SBSD *EXCL))' in c for c in os41.cmd_log)
for bad_t in ('*JOBD', '*CLS', '*JOBQ'):
    assert not any(f'ALCOBJ OBJ((BMSUITE/SBSA {bad_t}' in c for c in os41.cmd_log)

# R15-6: O(N) APPEND_PJOB + LOAD_PJOB_LOG + SYNC_PJOB_LOG at 32,767 workers (< 2s)!
plog_32k = os.path.join(tmp, 'r15_plog_32k.txt')
f_mbrd_p = write_bin('r15_mbrd_p.bin', make_mbrd0100('BMPOOL PJOB BMSUITE/SBSA'))
open(plog_32k, 'w').close()
run_pool(['ACTION=APPEND_PJOB', 'RELEASE=V5R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'PJOB_LOG={plog_32k}', 'PJOB_MBR=P9980',
          f'MBRD0100_FILE={f_mbrd_p}',
          'ADD_PJOB=700001/BENCHUSR/B998000001'], expect_rc=0)
with open(plog_32k, 'a') as f:
    for wi in range(2, 32768):
        f.write(f"PJOB={700000 + wi}/BENCHUSR/B9980{wi:05d}\n")
t1 = _time.monotonic()
res_pl = subprocess.run([bmpool, 'ACTION=LOAD_PJOB_LOG', 'RELEASE=V5R2M0',
                         'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
                         f'PJOB_LOG={plog_32k}', 'PJOB_MBR=P9980',
                         f'MBRD0100_FILE={f_mbrd_p}'],
                        capture_output=True, text=True)
dt_pl = _time.monotonic() - t1
assert res_pl.returncode == 0 and 'OWN_PJOB_COUNT=32767\n' in res_pl.stdout
assert dt_pl < 2.0, f"32,767-worker LOAD_PJOB_LOG took {dt_pl:.2f}s"
run_pool(['ACTION=SYNC_PJOB_LOG', 'RELEASE=V5R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'PJOB_LOG={plog_32k}', 'PJOB_MBR=P9980',
          f'MBRD0100_FILE={f_mbrd_p}', 'CLEAR_PJOBS=YES'], expect_rc=0)

# --- Round 16 Regression Suite (All 10 Items) ---
# R16-2: ADDPFM P<tag> collision preserves pre-existing P<tag> member on rollback!
os42 = MockOS400()
assert run_rexx(os42, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9981')[0] == 0
os42.files[('BMSUITE', 'BMWRKT', None)] = os42.path_for('BMSUITE', 'BMWRKT', None)
os42.pf_text[('BMSUITE', 'BMWRKT')] = 'BMSUITE_PF:BMWRKT'
p_pre = os42.path_for('BMSUITE', 'BMWRKT', 'P9982')
with open(p_pre, 'w') as f:
    f.write("PREEXISTING FOREIGN P9982\n")
os42.files[('BMSUITE', 'BMWRKT', 'P9982')] = p_pre
os42.fail_on['ADDPFM'] = lambda c: 'CPF7306' if 'MBR(P9982)' in c else None
assert run_rexx(os42, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9982')[0] == 8
assert ('BMSUITE', 'BMWRKT', 'P9982') in os42.files

# R16-3: OWN_READ fails closed on P<tag> malformed line, owner mismatch, or truncation!
os43 = MockOS400()
assert run_rexx(os43, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9983')[0] == 0
os43.queue_held[('BMSUITE', 'SBSA')] = True
assert run_rexx(os43, 'BMSUITE V3R2M0 RUN SBSA 2048 2 BMWORK 9984')[0] == 8
p43 = os43.path_for('BMSUITE', 'BMOWN', 'SBSA')
b43 = os43.path_for('BMSUITE', 'BMOWNB', 'SBSA')
pl43 = os43.path_for('BMSUITE', 'BMWRKT', 'P9984')
with open(pl43) as f:
    pl43_good = f.read()
# (a) Valid job followed by malformed line in P<tag> -> fail closed!
with open(pl43, 'w') as f:
    f.write(pl43_good.splitlines()[0] + '\nBAD_LINE\n')
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p43}', f'OWN_BAK={b43}',
               f'PJOB_LOG={pl43}', f'MBRD0100_FILE={f_mbrd_p}'], expect_rc=1)
assert kv['OWN_VALID'] == 'NO'
# (b) Clean truncation at record boundary (1 of 2 jobs) -> fail closed!
with open(pl43, 'w') as f:
    f.write(pl43_good.splitlines()[0] + '\n')
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p43}', f'OWN_BAK={b43}',
               f'PJOB_LOG={pl43}', f'MBRD0100_FILE={f_mbrd_p}'], expect_rc=1)
assert kv['OWN_VALID'] == 'NO'
# (c) Owner-text mismatch on P<tag> -> fail closed!
with open(pl43, 'w') as f:
    f.write(pl43_good)
f_mbrd_badp = write_bin('r16_mbrd_badp.bin', make_mbrd0100('BMPOOL PJOB BMSUITE/SBSB'))
kv = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
               'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p43}', f'OWN_BAK={b43}',
               f'PJOB_LOG={pl43}', f'MBRD0100_FILE={f_mbrd_badp}'], expect_rc=1)
assert kv['OWN_VALID'] == 'NO'

# R16-4 & R16-5: BMWRKT SIZE(*NOMAX) + multi-worker RUN uses ONE PRINT_WRK_ALL + SBSLIB!
os44 = MockOS400()
rc44, out44 = run_rexx(os44, 'BMSUITE V3R2M0 RUN SBSA 2048 2 BMWORK 9985')
assert rc44 == 0, out44
assert os44.file_max_recs[('BMSUITE', 'BMWRKT')] is None
assert any('ACTION=PRINT_WRK_ALL' in c for c in os44.cmd_log)
assert not any('ACTION=PRINT_WRK ' in c for c in os44.cmd_log)
assert 'WORKER_1_SBSLIB=BMSUITE' in out44 and 'WORKER_2_SBSLIB=BMSUITE' in out44
# Reused BMWRKT gets upgraded via CHGPF SIZE(*NOMAX):
os44.file_max_recs[('BMSUITE', 'BMWRKT')] = 13000
rc44b, _ = run_rexx(os44, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9986')
assert rc44b == 0 and os44.file_max_recs[('BMSUITE', 'BMWRKT')] is None

# R16-6: CHGSBSD CPF1001 retains OWN_CHANGING=1 and prior settings; RECONCILE restores!
os45 = MockOS400()
assert run_rexx(os45, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9987')[0] == 0
os45.fail_on['CHGSBSD'] = 'CPF1001'
assert run_rexx(os45, 'BMSUITE V3R2M0 SETUP SBSA 3072 2 *NONE 9988')[0] == 8
kv45 = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                 'POOL_SBSLIB=BMSUITE',
                 f"OWN_FILE={os45.path_for('BMSUITE', 'BMOWN', 'SBSA')}",
                 f"OWN_BAK={os45.path_for('BMSUITE', 'BMOWNB', 'SBSA')}"], expect_rc=0)
assert kv45['OWN_CHANGING'] == '1' and kv45['OWN_PREV_KB'] == '2048'
os45.fail_on.pop('CHGSBSD', None)
os45.sbs_state[('BMSUITE', 'SBSA')]['kb'] = 3072
assert run_rexx(os45, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 2 *NONE 9989')[0] == 0
assert os45.sbs_state[('BMSUITE', 'SBSA')]['kb'] == 2048

# R16-7: SET_CHANGING rejects replaced SBSD (different crt_ts) & preserves original TS!
p46 = os45.path_for('BMSUITE', 'BMOWN', 'SBSA')
b46 = os45.path_for('BMSUITE', 'BMOWNB', 'SBSA')
orig_ts46, orig_txt46 = os45.objs[('BMSUITE', 'SBSA', '*SBSD')]
f_rep_sbsd = write_bin('r16_rep_sbsd.bin', make_objd0200(
    name='SBSA', lib='BMSUITE', otype='*SBSD', crt_ts='1261221235858', text=orig_txt46))
kv46 = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                 'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p46}', f'OWN_BAK={b46}',
                 'SET_CHANGING=1', 'CAPTURE_OBJ=YES', 'OBJ_TYPE=*SBSD',
                 f'OBJD0200_FILE={f_rep_sbsd}'], expect_rc=1)
assert kv46['OWN_SAVE_STATUS'] == 'SBSD_TS_MISMATCH'

# R16-8: Out-of-order prefix backup (OWN_MAGIC + OWN_STARTED=1) rejected, never overwritten!
with open(b46, 'w') as f:
    f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_STARTED=1\n")
kv46b = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                  'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p46}', f'OWN_BAK={b46}'],
                 expect_rc=1)
assert kv46b['OWN_VALID'] == 'NO'
kv46c = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                  'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p46}', f'OWN_BAK={b46}',
                  'SET_STARTED=0'], expect_rc=1)
assert kv46c['OWN_SAVE_STATUS'] == 'BACKUP_COLLISION_REJECTED'

# R16-9: PRINT_WRK ALLOW_FAILED=YES accepts SHARED_POOL_REJECTED, UNEXPECTED_PAGING_OPTION,
# POOL_ID_NOT_FOUND, WRONG_SUBSYSTEM_LIB and emits WORKER_1_SBSLIB!
for st_f in ('SHARED_POOL_REJECTED', 'UNEXPECTED_PAGING_OPTION',
             'POOL_ID_NOT_FOUND', 'WRONG_SUBSYSTEM_LIB'):
    wf_f = os.path.join(tmp, f'r16_wrk_{st_f}.txt')
    with open(wf_f, 'w') as f:
        f.write("BENCH_VER=1.0\nPOOL_SBS=QBATCH\nPOOL_SBSLIB=QSYS\n"
                "WORKER_JOB=410001/BENCHUSR/B999000001\nWORKER_SYS_POOL_ID=3\n"
                f"VERIFY_STATUS=FAILED\nROUTING_STATUS={st_f}\nBMPOOL_END=1\n")
    kv_f = run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                     'POOL_SBSLIB=BMSUITE', 'WRK_IDX=1',
                     'EXPECT_JOB=410001/BENCHUSR/B999000001',
                     'ALLOW_FAILED=YES', f'WRK_FILE={wf_f}'], expect_rc=0)
    assert kv_f['WORKER_1_SBSLIB'] == 'QSYS' and kv_f['WORKER_1_ROUTING'] == st_f

# R16-10: Legacy V3R2M0 ignores reserved byte 14 ('M' and 0xFF decode directly as KiB)!
for tag_l, ub_l in [('m', 'M'), ('ff', '\xff')]:
    raw_l = bytearray(make_sbsi0100(status='*INACTIVE', pool2_size=2048, pool2_act=4))
    raw_l[122] = ord(ub_l) if isinstance(ub_l, str) else ub_l
    fl = write_bin(f'r16_leg_{tag_l}.bin', bytes(raw_l))
    kv_l = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                     'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={fl}',
                     'OWNER_VERIFIED=YES', 'JOBQE_ATTACHED=YES', 'JOBQE_MAXACT=*NOMAX',
                     'JOBQE_MAXPTY5=*NOMAX', 'RTGE_POOLID=2', 'RTGE_CLS=BMSUITE/SBSA',
                     'RTGE_MAXACT=*NOMAX', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=4'],
                    expect_rc=0)
    assert kv_l['SBS_POOL2_KB'] == '2048'

# --- Round 17 Final 8-Item Regression Suite ---
# R17-1: Nesting-aware balanced REXX comment check across ALL suite/rexx/*.REX!
import glob as _glob
for rex_p in sorted(_glob.glob('suite/rexx/*.REX')):
    check_and_strip_rexx_comments(rex_p)

# R17-2: Foreign P<tag> with OWN_PJOB_LOG_CNT=0 -> RECONCILE fails closed & preserves P<tag>!
os47 = MockOS400()
assert run_rexx(os47, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9991')[0] == 0
p47 = os47.path_for('BMSUITE', 'BMOWN', 'SBSA')
b47 = os47.path_for('BMSUITE', 'BMOWNB', 'SBSA')
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p47}', f'OWN_BAK={b47}',
          'SET_RTAG=9992'], expect_rc=0)
os47.files[('BMSUITE', 'BMWRKT', None)] = os47.path_for('BMSUITE', 'BMWRKT', None)
os47.pf_text[('BMSUITE', 'BMWRKT')] = 'BMSUITE_PF:BMWRKT'
t47 = os47.path_for('BMSUITE', 'BMWRKT', 'T9992')
with open(t47, 'w') as f:
    f.write("RTAG_MAGIC=BMSUITE_RTAG_V1\nRTAG_LIB=BMSUITE\nRTAG_SBS=SBSA\nRTAG_END=1\n")
os47.files[('BMSUITE', 'BMWRKT', 'T9992')] = t47
os47.mbr_text[('BMSUITE', 'BMWRKT', 'T9992')] = 'BMPOOL RTAG BMSUITE/SBSA'
pf47 = os47.path_for('BMSUITE', 'BMWRKT', 'P9992')
with open(pf47, 'w') as f:
    f.write("FOREIGN P9992\n")
os47.files[('BMSUITE', 'BMWRKT', 'P9992')] = pf47
os47.mbr_text[('BMSUITE', 'BMWRKT', 'P9992')] = 'FOREIGN MEMBER'
assert run_rexx(os47, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9992')[0] == 8
assert ('BMSUITE', 'BMWRKT', 'P9992') in os47.files

# R17-3: 2-worker P<tag> missing worker 2 -> PRINT_WRK_ALL & CHECK_JOB_END fail closed!
pl_inc = os.path.join(tmp, 'r17_plog_inc.txt')
with open(pl_inc, 'w') as f:
    f.write("PJOB=710001/BENCHUSR/B999300001\n")
run_pool(['ACTION=PRINT_WRK_ALL', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'PJOB_LOG={pl_inc}', 'PJOB_MBR=P9993',
          'EXPECT_COUNT=2', 'RUN_TAG=9993', f'MBRD0100_FILE={f_mbrd_p}'],
         expect_rc=1)
f_j2_ok = write_bin('r17_j2_ok.bin', make_jobi0200('*OUTQ'))
run_pool(['ACTION=CHECK_JOB_END', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'PJOB_LOG={pl_inc}', 'PJOB_MBR=P9993',
          'EXPECT_COUNT=2', 'RUN_TAG=9993', f'MBRD0100_FILE={f_mbrd_p}',
          f'JOBI0200_FILE={f_j2_ok}'], expect_rc=1)

# R17-4: Restore path holds ALCOBJ *SBSD *EXCL across VERIFY_OBJ + CHGSBSD!
os48 = MockOS400()
assert run_rexx(os48, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9994')[0] == 0
os48.cmd_log.clear()
rc48, out48 = run_rexx(os48, 'BMSUITE V3R2M0 RUN SBSA 3072 1 BMWORK 9995')
assert rc48 == 0, out48
assert sum(1 for c in os48.cmd_log if 'ALCOBJ OBJ((BMSUITE/SBSA *SBSD *EXCL))' in c) >= 2
# R17-8b: Historical SBS_STARTED_BY_RUN=1 and SBS_CONFIG_CHANGED=1 after teardown!
assert 'SBS_STARTED_BY_RUN=1' in out48 and 'SBS_CONFIG_CHANGED=1' in out48, out48

# R17-5: CHECK_RTAG with missing/failed MBRD0100 returns INDETERMINATE for YES & NO!
rt_ok = os.path.join(tmp, 'r17_rtag_ok.txt')
with open(rt_ok, 'w') as f:
    f.write("RTAG_MAGIC=BMSUITE_RTAG_V1\nRTAG_LIB=BMSUITE\nRTAG_SBS=SBSA\nRTAG_END=1\n")
for exp_o in ('YES', 'NO'):
    kv_ind = run_pool(['ACTION=CHECK_RTAG', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                       'POOL_SBSLIB=BMSUITE', f'RTAG_FILE={rt_ok}',
                       f'EXPECT_OWNER={exp_o}'], expect_rc=1)
    assert kv_ind['RTAG_OWNER_STATUS'] == 'INDETERMINATE'

# R17-6: PRINT_WRK ALLOW_FAILED=YES accepts UNAVAILABLE (rejected without ALLOW_FAILED)!
wf_unav = os.path.join(tmp, 'r17_wrk_unav.txt')
with open(wf_unav, 'w') as f:
    f.write("BENCH_VER=1.0\nPOOL_SBS=UNAVAILABLE\nPOOL_SBSLIB=UNAVAILABLE\n"
            "WORKER_JOB=410001/BENCHUSR/B999600001\nWORKER_SYS_POOL_ID=3\n"
            "VERIFY_STATUS=FAILED\nROUTING_STATUS=UNAVAILABLE\nBMPOOL_END=1\n")
run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', 'WRK_IDX=1',
          'EXPECT_JOB=410001/BENCHUSR/B999600001',
          f'WRK_FILE={wf_unav}'], expect_rc=1)
kv_u = run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                 'POOL_SBSLIB=BMSUITE', 'WRK_IDX=1',
                 'EXPECT_JOB=410001/BENCHUSR/B999600001',
                 'ALLOW_FAILED=YES', f'WRK_FILE={wf_unav}'], expect_rc=0)
assert kv_u['WORKER_1_ROUTING'] == 'UNAVAILABLE'

# R17-7: Out-of-order OWN_CREATING -> OWN_PJOB -> OWN_PJOB_LOG_CNT rejected!
b_ooo = os.path.join(tmp, 'r17_bak_ooo.txt')
with open(b_ooo, 'w') as f:
    f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\n"
            "OWN_GEN=1\nOWN_JOBQ=0\nOWN_CLS=0\nOWN_JOBD=0\nOWN_SBSD=0\n"
            "OWN_STARTED=0\nOWN_CHGD=0\nOWN_STARTING=0\nOWN_CHANGING=0\n"
            "OWN_PREV_KB=0\nOWN_PREV_ACT=0\nOWN_CRT_JOBQ=NONE\n"
            "OWN_CRT_CLS=NONE\nOWN_CRT_JOBD=NONE\nOWN_CRT_SBSD=NONE\n"
            "OWN_UNRESOLVED=NONE\nOWN_RTAG=9997\nOWN_CREATING=NONE\n"
            "OWN_PJOB=710002/BENCHUSR/B999700001\nOWN_PJOB_LOG_CNT=0\n")
kv_ooo = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p47}', f'OWN_BAK={b_ooo}'],
                  expect_rc=1)
assert kv_ooo['OWN_VALID'] == 'NO'

# R17-8a: Foreign BMLOCK *DTAARA rejected WITHOUT acquiring ALCOBJ!
os49 = MockOS400()
os49.objs[('BMSUITE', 'BMLOCK', '*DTAARA')] = ('1261221000001', 'FOREIGN APP LOCK')
rc49, out49 = run_rexx(os49, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9998')
assert rc49 == 8 and any('FOREIGN BMLOCK COLLISION' in l for l in out49)
assert not any('ALCOBJ OBJ((BMSUITE/BMLOCK' in c for c in os49.cmd_log)

# --- Round 18 Regressions ---
# R18-1: Base-pool reserve deficit deducted from combined (*BASE + existing)!
f_s3_def = write_bin('r18_s3_def.bin', make_ssts0300([
    make_pool(1, 2048, 1, '*MACHINE'),
    make_pool(2, 1024, 10, '*BASE'),
    make_pool(3, 2048, 2, 'SBSA', sbs='SBSA', sbslib='BMSUITE', paging='*FIXED'),
]))
kv_def = run_pool(['ACTION=PLAN', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=*AUTO', 'ACTLVL_REQ=2',
                   f'SSTS0300_FILE={f_s3_def}', f'SYSVAL_FILE={f_sv_nomax}'],
                  expect_rc=0)
assert kv_def['BASE_POOL_KB'] == '1024'
assert kv_def['BASE_FLOOR_KB'] == '1524'
assert kv_def['EXISTING_POOL_KB'] == '2048'
assert kv_def['AVAIL_FOR_POOL_KB'] == '1548', kv_def

# R18-2: RECONCILE CHKOBJ on P<tag> returning CPF9802 fails closed, retains T<tag>!
os50 = MockOS400()
assert run_rexx(os50, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9801')[0] == 0
p50 = os50.path_for('BMSUITE', 'BMOWN', 'SBSA')
b50 = os50.path_for('BMSUITE', 'BMOWNB', 'SBSA')
m50 = (
    "OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\n"
    "OWN_GEN=2\nOWN_JOBQ=1\nOWN_CLS=1\nOWN_JOBD=1\nOWN_SBSD=1\n"
    "OWN_STARTED=0\nOWN_CHGD=0\nOWN_STARTING=0\nOWN_CHANGING=0\n"
    "OWN_PREV_KB=0\nOWN_PREV_ACT=0\nOWN_CRT_JOBQ=1261221000001\n"
    "OWN_CRT_CLS=1261221000002\nOWN_CRT_JOBD=1261221000003\n"
    "OWN_CRT_SBSD=1261221000004\nOWN_UNRESOLVED=NONE\n"
    "OWN_RTAG=9802\nOWN_CREATING=NONE\nOWN_PJOB_LOG_CNT=0\nOWN_END=1\n"
)
with open(p50, 'w') as f: f.write(m50)
with open(b50, 'w') as f: f.write(m50)
os50.files[('BMSUITE', 'BMWRKT', None)] = os50.path_for('BMSUITE', 'BMWRKT')
os50.pf_text[('BMSUITE', 'BMWRKT')] = 'BMSUITE_PF:BMWRKT'
t50 = os50.path_for('BMSUITE', 'BMWRKT', 'T9802')
with open(t50, 'w') as f:
    f.write("RTAG_MAGIC=BMSUITE_RTAG_V1\nRTAG_LIB=BMSUITE\nRTAG_SBS=SBSA\nRTAG_END=1\n")
os50.files[('BMSUITE', 'BMWRKT', 'T9802')] = t50
os50.mbr_text[('BMSUITE', 'BMWRKT', 'T9802')] = 'BMPOOL RTAG BMSUITE/SBSA'
os50.fail_on['CHKOBJ'] = lambda c: 'CPF9802' if 'MBR(P9802)' in c else None
assert run_rexx(os50, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9802')[0] == 8
assert ('BMSUITE', 'BMWRKT', 'T9802') in os50.files

# R18-3: Crash between APPEND_PJOB on worker 2 and OWN_SAVE recovers cleanly!
os51 = MockOS400()
assert run_rexx(os51, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9810')[0] == 0
p51 = os51.path_for('BMSUITE', 'BMOWN', 'SBSA')
b51 = os51.path_for('BMSUITE', 'BMOWNB', 'SBSA')
m51 = (
    "OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\n"
    "OWN_GEN=5\nOWN_JOBQ=1\nOWN_CLS=1\nOWN_JOBD=1\nOWN_SBSD=1\n"
    "OWN_STARTED=0\nOWN_CHGD=0\nOWN_STARTING=0\nOWN_CHANGING=0\n"
    "OWN_PREV_KB=0\nOWN_PREV_ACT=0\nOWN_CRT_JOBQ=1261221000001\n"
    "OWN_CRT_CLS=1261221000002\nOWN_CRT_JOBD=1261221000003\n"
    "OWN_CRT_SBSD=1261221000004\nOWN_UNRESOLVED=B981100002\n"
    "OWN_RTAG=9811\nOWN_CREATING=NONE\nOWN_PJOB_LOG_CNT=1\nOWN_END=1\n"
)
with open(p51, 'w') as f: f.write(m51)
with open(b51, 'w') as f: f.write(m51)
os51.files[('BMSUITE', 'BMWRKT', None)] = os51.path_for('BMSUITE', 'BMWRKT')
os51.pf_text[('BMSUITE', 'BMWRKT')] = 'BMSUITE_PF:BMWRKT'
t51 = os51.path_for('BMSUITE', 'BMWRKT', 'T9811')
with open(t51, 'w') as f:
    f.write("RTAG_MAGIC=BMSUITE_RTAG_V1\nRTAG_LIB=BMSUITE\nRTAG_SBS=SBSA\nRTAG_END=1\n")
os51.files[('BMSUITE', 'BMWRKT', 'T9811')] = t51
os51.mbr_text[('BMSUITE', 'BMWRKT', 'T9811')] = 'BMPOOL RTAG BMSUITE/SBSA'
pl51 = os51.path_for('BMSUITE', 'BMWRKT', 'P9811')
with open(pl51, 'w') as f:
    f.write("PJOB=810001/BENCHUSR/B981100001\nPJOB=810002/BENCHUSR/B981100002\n")
os51.files[('BMSUITE', 'BMWRKT', 'P9811')] = pl51
os51.mbr_text[('BMSUITE', 'BMWRKT', 'P9811')] = 'BMPOOL PJOB BMSUITE/SBSA'
os51.job_status['810001/BENCHUSR/B981100001'] = '*OUTQ'
os51.job_status['810002/BENCHUSR/B981100002'] = '*OUTQ'
rc51, out51 = run_rexx(os51, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 2 *NONE 9811')
assert rc51 == 0 and 'PENDING_REMAINING=0' in out51, out51
assert ('BMSUITE', 'BMWRKT', 'P9811') not in os51.files
assert ('BMSUITE', 'BMWRKT', 'T9811') not in os51.files

# R18-4: Duplicate worker-1 index in P<tag> with count=2 rejected;
# missing EXPECT_COUNT/RUN_TAG on PRINT_WRK_ALL & CHECK_JOB_END rejected!
pl_dup1 = os.path.join(tmp, 'r18_plog_dup1.txt')
with open(pl_dup1, 'w') as f:
    f.write("PJOB=820001/BENCHUSR/B981200001\nPJOB=820002/BENCHUSR/B981200001\n")
m_dup1 = os.path.join(tmp, 'r18_own_dup1.txt')
with open(m_dup1, 'w') as f:
    f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\n"
            "OWN_GEN=2\nOWN_JOBQ=1\nOWN_CLS=1\nOWN_JOBD=1\nOWN_SBSD=1\n"
            "OWN_STARTED=0\nOWN_CHGD=0\nOWN_STARTING=0\nOWN_CHANGING=0\n"
            "OWN_PREV_KB=0\nOWN_PREV_ACT=0\nOWN_CRT_JOBQ=NONE\n"
            "OWN_CRT_CLS=NONE\nOWN_CRT_JOBD=NONE\nOWN_CRT_SBSD=NONE\n"
            "OWN_UNRESOLVED=NONE\nOWN_RTAG=9812\nOWN_CREATING=NONE\n"
            "OWN_PJOB_LOG_CNT=2\nOWN_END=1\n")
kv_dup1 = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                    'POOL_SBSLIB=BMSUITE', f'OWN_FILE={m_dup1}',
                    f'PJOB_LOG={pl_dup1}', 'PJOB_MBR=P9812',
                    f'MBRD0100_FILE={f_mbrd_p}'], expect_rc=1)
assert kv_dup1['OWN_VALID'] == 'NO'
run_pool(['ACTION=PRINT_WRK_ALL', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'PJOB_LOG={pl_inc}', 'PJOB_MBR=P9993',
          f'MBRD0100_FILE={f_mbrd_p}'], expect_rc=1)
run_pool(['ACTION=CHECK_JOB_END', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'PJOB_LOG={pl_inc}', 'PJOB_MBR=P9993',
          f'MBRD0100_FILE={f_mbrd_p}', f'JOBI0200_FILE={f_j2_ok}'],
         expect_rc=1)

# R18-5: JOBI0150_UNAVAILABLE failed worker reconciles cleanly!
os52 = MockOS400()
os52.jobi0150_err = 'CPF3C53'
rc52, out52 = run_rexx(os52, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9815')
assert rc52 == 8 and 'WORKERS_FAILED=1' in out52, out52
rc52r, out52r = run_rexx(os52, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9815')
assert rc52r == 0 and 'PENDING_REMAINING=0' in out52r, out52r
assert ('BMSUITE', 'BMWRKD', 'F981500001') not in os52.files
assert ('BMSUITE', 'BMWRKW', 'W981500001') not in os52.files
assert ('BMSUITE', 'BMWRKT', 'T9815') not in os52.files

# R18-6: Out-of-order COMPLETE manifest (with OWN_END=1) rejected!
p_ooo_c = os.path.join(tmp, 'r18_own_ooo_complete.txt')
with open(p_ooo_c, 'w') as f:
    f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_SBS=SBSA\nOWN_LIB=BMSUITE\n"
            "OWN_GEN=1\nOWN_JOBQ=0\nOWN_CLS=0\nOWN_JOBD=0\nOWN_SBSD=0\n"
            "OWN_STARTED=0\nOWN_CHGD=0\nOWN_STARTING=0\nOWN_CHANGING=0\n"
            "OWN_PREV_KB=0\nOWN_PREV_ACT=0\nOWN_CRT_JOBQ=NONE\n"
            "OWN_CRT_CLS=NONE\nOWN_CRT_JOBD=NONE\nOWN_CRT_SBSD=NONE\n"
            "OWN_UNRESOLVED=NONE\nOWN_RTAG=NONE\nOWN_CREATING=NONE\nOWN_END=1\n")
kv_oooc = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                    'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_ooo_c}'], expect_rc=1)
assert kv_oooc['OWN_VALID'] == 'NO'

# R18-7: WORKER_RUN fails immediately when BMWRKD is missing!
os53 = MockOS400()
os53.files[('BMSUITE', 'BMWRKW', None)] = os53.path_for('BMSUITE', 'BMWRKW')
os53.pf_text[('BMSUITE', 'BMWRKW')] = 'BMSUITE_PF:BMWRKW'
os53.files[('BMSUITE', 'BMWRKT', None)] = os53.path_for('BMSUITE', 'BMWRKT')
os53.pf_text[('BMSUITE', 'BMWRKT')] = 'BMSUITE_PF:BMWRKT'
rc53, out53 = run_rexx(os53, 'BMSUITE V3R2M0 WORKER_RUN SBSA 2048 1 BMWORK 9817 1')
assert rc53 == 8 and any('MISSING WORKER PF BMSUITE/BMWRKD' in l for l in out53), out53

# R18-9a & R18-9b: PREPARE rejects non-empty JOBQ and RTGE_MAXACT < ACTLVL_REQ!
os54 = MockOS400()
assert run_rexx(os54, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9820')[0] == 0
os54.queue_jobs[('BMSUITE', 'SBSA')] = ['900001/FOREIGN/STRAGGLER']
rc54a, out54a = run_rexx(os54, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9821')
assert rc54a == 8, out54a
os54.queue_jobs[('BMSUITE', 'SBSA')] = []
os54.sbs_entries[('BMSUITE', 'SBSA')]['rtge_maxact'] = '1'
rc54b, out54b = run_rexx(os54, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9822')
assert rc54b == 8, out54b

# --- Round 19 Regressions (Items 1-10) ---
# R19-1: WRITE_RTAG requires RTAG_MBR=T[0-9]{4} and matching MBRD0100 text!
rt_r19 = os.path.join(tmp, 'r19_rtag.txt')
f_mbrd_t = write_bin('r19_mbrd_t.bin', make_mbrd0100('BMPOOL RTAG BMSUITE/SBSA'))
run_pool(['ACTION=WRITE_RTAG', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'RTAG_FILE={rt_r19}',
          f'MBRD0100_FILE={f_mbrd_t}'], expect_rc=1)
run_pool(['ACTION=WRITE_RTAG', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'RTAG_FILE={rt_r19}', 'RTAG_MBR=T9830',
          f'MBRD0100_FILE={f_mbrd_t}'], expect_rc=0)

# R19-2 & R19-3: Omitted OWN_PJOB_LOG_CNT, mixed inline+log_cnt, and log_cnt with NONE rejected!
for tag_m, tail_m in [
    ('omit_cnt', 'OWN_UNRESOLVED=NONE\nOWN_RTAG=9830\nOWN_CREATING=NONE\nOWN_END=1\n'),
    ('mixed_pj', 'OWN_UNRESOLVED=NONE\nOWN_RTAG=9830\nOWN_CREATING=NONE\n'
                 'OWN_PJOB_LOG_CNT=1\nOWN_PJOB=830001/BENCHUSR/B983000001\nOWN_END=1\n'),
    ('cnt_none', 'OWN_UNRESOLVED=NONE\nOWN_RTAG=NONE\nOWN_CREATING=NONE\n'
                 'OWN_PJOB_LOG_CNT=1\nOWN_END=1\n'),
]:
    mp_r19 = os.path.join(tmp, f'r19_own_{tag_m}.txt')
    with open(mp_r19, 'w') as f:
        f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\n"
                "OWN_GEN=1\nOWN_JOBQ=0\nOWN_CLS=0\nOWN_JOBD=0\nOWN_SBSD=0\n"
                "OWN_STARTED=0\nOWN_CHGD=0\nOWN_STARTING=0\nOWN_CHANGING=0\n"
                "OWN_PREV_KB=0\nOWN_PREV_ACT=0\nOWN_CRT_JOBQ=NONE\n"
                "OWN_CRT_CLS=NONE\nOWN_CRT_JOBD=NONE\nOWN_CRT_SBSD=NONE\n"
                + tail_m)
    kv_m = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                     'POOL_SBSLIB=BMSUITE', f'OWN_FILE={mp_r19}'], expect_rc=1)
    assert kv_m['OWN_VALID'] == 'NO', (tag_m, kv_m)

# R19-4: JOBQ0100 rejects HELD empty queue and queue allocated to QBATCH/QSYS!
os55 = MockOS400()
assert run_rexx(os55, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9831')[0] == 0
os55.jobq_status[('BMSUITE', 'SBSA')] = 'HELD'
assert run_rexx(os55, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9832')[0] == 8
os55.jobq_status[('BMSUITE', 'SBSA')] = 'RELEASED'
os55.jobq_alloc[('BMSUITE', 'SBSA')] = ('QBATCH', 'QSYS')
assert run_rexx(os55, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9833')[0] == 8

# R19-5: Missing RTGE_MAXACT rejected as ROUTING_OR_QUEUE_UNVERIFIED!
kv_nma = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                   'OWNER_VERIFIED=YES', 'JOBQE_ATTACHED=YES', 'JOBQE_MAXACT=*NOMAX',
                   'RTGE_POOLID=2', 'RTGE_CLS=BMSUITE/SBSA',
                   'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_nma['SBS_REUSE_SAFE'] == 'NO'
assert kv_nma['SBS_REUSE_REASON'] == 'ROUTING_OR_QUEUE_UNVERIFIED'

# R19-7: Conflicting RTAG_MBR on PJOB action and PJOB_MBR on RTAG action rejected!
run_pool(['ACTION=CHECK_RTAG', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'RTAG_FILE={rt_r19}', 'RTAG_MBR=T9830',
          'PJOB_MBR=P9830', 'EXPECT_OWNER=YES'], expect_rc=1)
run_pool(['ACTION=CHECK_PLOG', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', 'PJOB_MBR=P9830', 'RTAG_MBR=T9830',
          f'MBRD0100_FILE={f_mbrd_p}'], expect_rc=1)

# R19-8: PRINT_WRK preserves worker's observed POOL_GRANT_KB, ACTLVL_GRANT, VERIFY_STATUS!
wf_clmp = os.path.join(tmp, 'r19_wrk_clamped.txt')
with open(wf_clmp, 'w') as f:
    f.write("BENCH_VER=1.0\nPOOL_SBS=SBSA\nPOOL_SBSLIB=BMSUITE\n"
            "WORKER_JOB=840001/BENCHUSR/B983500001\nWORKER_SYS_POOL_ID=3\n"
            "POOL_GRANT_KB=1024\nACTLVL_GRANT=2\nVERIFY_STATUS=CLAMPED\n"
            "ROUTING_STATUS=VERIFIED_PRIVATE_POOL\nBMPOOL_END=1\n")
kv_clmp = run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                    'POOL_SBSLIB=BMSUITE', 'WRK_IDX=1',
                    'EXPECT_JOB=840001/BENCHUSR/B983500001',
                    f'WRK_FILE={wf_clmp}'], expect_rc=0)
assert kv_clmp['WORKER_1_POOL_KB'] == '1024'
assert kv_clmp['WORKER_1_ACTLVL'] == '2'
assert kv_clmp['WORKER_1_VERIFY_STATUS'] == 'CLAMPED'

# R19-9: PRINT_WRK_ALL labels by validated worker index even when P<tag> is ordered 2, 1!
pl_rev = os.path.join(tmp, 'r19_plog_rev.txt')
with open(pl_rev, 'w') as f:
    f.write("PJOB=850002/BENCHUSR/B983600002\nPJOB=850001/BENCHUSR/B983600001\n")
for wi_r, qj_r in [(1, '850001/BENCHUSR/B983600001'), (2, '850002/BENCHUSR/B983600002')]:
    with open(os.path.join(tmp, f'r19_rev_W9836{wi_r:05d}.dat'), 'w') as f:
        f.write(f"BENCH_VER=1.0\nPOOL_SBS=SBSA\nPOOL_SBSLIB=BMSUITE\n"
                f"WORKER_JOB={qj_r}\nWORKER_SYS_POOL_ID=3\n"
                f"POOL_GRANT_KB=2048\nACTLVL_GRANT=2\nVERIFY_STATUS=VERIFIED\n"
                f"ROUTING_STATUS=VERIFIED_PRIVATE_POOL\nBMPOOL_END=1\n")
kv_rev = run_pool(['ACTION=PRINT_WRK_ALL', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', f'PJOB_LOG={pl_rev}', 'PJOB_MBR=P9836',
                   'EXPECT_COUNT=2', 'RUN_TAG=9836', f'MBRD0100_FILE={f_mbrd_p}',
                   f"WRK_FILE={os.path.join(tmp, 'r19_rev_')}"], expect_rc=0)
assert kv_rev['WORKER_2_JOB'] == '850002/BENCHUSR/B983600002', kv_rev
assert kv_rev['WORKER_1_JOB'] == '850001/BENCHUSR/B983600001', kv_rev

# R19-10: WORKER_RUN preserves failing VERIFY_WORKER rc before ADDPFM F marker!
os56 = MockOS400()
assert run_rexx(os56, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9837')[0] == 0
os56.files[('BMSUITE', 'BMWRKW', None)] = os56.path_for('BMSUITE', 'BMWRKW')
os56.pf_text[('BMSUITE', 'BMWRKW')] = 'BMSUITE_PF:BMWRKW'
os56.files[('BMSUITE', 'BMWRKD', None)] = os56.path_for('BMSUITE', 'BMWRKD')
os56.pf_text[('BMSUITE', 'BMWRKD')] = 'BMSUITE_PF:BMWRKD'
os56.files[('BMSUITE', 'BMWRKT', None)] = os56.path_for('BMSUITE', 'BMWRKT')
os56.pf_text[('BMSUITE', 'BMWRKT')] = 'BMSUITE_PF:BMWRKT'
t56 = os56.path_for('BMSUITE', 'BMWRKT', 'T9838')
with open(t56, 'w') as f:
    f.write("RTAG_MAGIC=BMSUITE_RTAG_V1\nRTAG_LIB=BMSUITE\nRTAG_SBS=SBSA\nRTAG_END=1\n")
os56.files[('BMSUITE', 'BMWRKT', 'T9838')] = t56
os56.mbr_text[('BMSUITE', 'BMWRKT', 'T9838')] = 'BMPOOL RTAG BMSUITE/SBSA'
os56.jobi0150_err = 'CPF3C53'
rc56, out56 = run_rexx(os56, 'BMSUITE V3R2M0 WORKER_RUN SBSA 2048 1 BMWORK 9838 1')
assert rc56 == 8 and any('WORKER ROUTING VERIFY FAILED MSGID=CEE9901' in l for l in out56), out56

# --- Round 20 Regressions (Items 1-8) ---
# R20-1: PRINT_WRK ALLOW_FAILED=YES accepts VERIFIED_PRIVATE_POOL + VERIFY_STATUS=FAILED!
wf_vfail = os.path.join(tmp, 'r20_wrk_vfail.txt')
with open(wf_vfail, 'w') as f:
    f.write("BENCH_VER=1.0\nPOOL_SBS=SBSA\nPOOL_SBSLIB=BMSUITE\n"
            "WORKER_JOB=860001/BENCHUSR/B984000001\nWORKER_SYS_POOL_ID=3\n"
            "POOL_GRANT_KB=2048\nACTLVL_GRANT=1\nVERIFY_STATUS=FAILED\n"
            "ROUTING_STATUS=VERIFIED_PRIVATE_POOL\nBMPOOL_END=1\n")
run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', 'WRK_IDX=1',
          'EXPECT_JOB=860001/BENCHUSR/B984000001',
          f'WRK_FILE={wf_vfail}'], expect_rc=1)
kv_vf = run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                  'POOL_SBSLIB=BMSUITE', 'WRK_IDX=1',
                  'EXPECT_JOB=860001/BENCHUSR/B984000001',
                  'ALLOW_FAILED=YES', f'WRK_FILE={wf_vfail}'], expect_rc=0)
assert kv_vf['WORKER_1_VERIFY_STATUS'] == 'FAILED'

# R20-2: Truncated invalid pending-job backups are NOT clean_truncated!
p_r20_2 = os.path.join(tmp, 'r20_2_pri.txt')
b_r20_2 = os.path.join(tmp, 'r20_2_bak.txt')
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r20_2}', f'OWN_BAK={b_r20_2}',
          'SET_RTAG=9841'], expect_rc=0)
hdr20 = ("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\n"
         "OWN_GEN=1\nOWN_JOBQ=0\nOWN_CLS=0\nOWN_JOBD=0\nOWN_SBSD=0\n"
         "OWN_STARTED=0\nOWN_CHGD=0\nOWN_STARTING=0\nOWN_CHANGING=0\n"
         "OWN_PREV_KB=0\nOWN_PREV_ACT=0\nOWN_CRT_JOBQ=NONE\nOWN_CRT_CLS=NONE\n"
         "OWN_CRT_JOBD=NONE\nOWN_CRT_SBSD=NONE\nOWN_UNRESOLVED=NONE\n"
         "OWN_RTAG=9841\nOWN_CREATING=NONE\n")
for bad_trunc in [
    hdr20 + "OWN_PJOB=860010/BENCHUSR/B984100001\n",
    hdr20 + "OWN_PJOB_LOG_CNT=1\nOWN_PJOB=860010/BENCHUSR/B984100001\n",
]:
    with open(b_r20_2, 'w') as f:
        f.write(bad_trunc)
    run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
              'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r20_2}', f'OWN_BAK={b_r20_2}',
              'SET_JOBQ=0'], expect_rc=1)

# R20-3: WRITE_RTAG rejects RTAG_MBR=P1234 and wrong member text without truncating!
rt_prot = os.path.join(tmp, 'r20_prot.txt')
with open(rt_prot, 'w') as f:
    f.write("PROTECTED_PJOB_DATA\n")
run_pool(['ACTION=WRITE_RTAG', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'RTAG_FILE={rt_prot}', 'RTAG_MBR=P1234',
          f'MBRD0100_FILE={f_mbrd_t}'], expect_rc=1)
f_mbrd_wrong = write_bin('r20_mbrd_wrong.bin', make_mbrd0100('FOREIGN MEMBER TEXT'))
run_pool(['ACTION=WRITE_RTAG', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'RTAG_FILE={rt_prot}', 'RTAG_MBR=T1234',
          f'MBRD0100_FILE={f_mbrd_wrong}'], expect_rc=1)
with open(rt_prot) as f:
    assert f.read() == "PROTECTED_PJOB_DATA\n"

# R20-4: SUBMIT_WORKER rejects bad P<tag> metadata preflight AND failed append keeps CPC1221!
cpc_r20 = os.path.join(tmp, 'r20_cpc.txt')
with open(cpc_r20, 'w') as f:
    f.write("860020/BENCHUSR/B984200001\n")
run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r20_2}', f'OWN_BAK={b_r20_2}',
          f'PJOB_LOG={rt_prot}', 'PJOB_MBR=P9842', f'MBRD0100_FILE={f_mbrd_wrong}',
          f'CPC1221_FILE={cpc_r20}', 'EXPECT_JOB=B984200001'], expect_rc=1)
with open(cpc_r20) as f:
    assert "860020/BENCHUSR/B984200001" in f.read()
bad_dir_plog = os.path.join(tmp, 'no_such_dir_r20', 'P9842.dat')
run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r20_2}', f'OWN_BAK={b_r20_2}',
          f'PJOB_LOG={bad_dir_plog}', 'PJOB_MBR=P9842', f'MBRD0100_FILE={f_mbrd_p}',
          f'CPC1221_FILE={cpc_r20}', 'EXPECT_JOB=B984200001'], expect_rc=1)
with open(cpc_r20) as f:
    assert "860020/BENCHUSR/B984200001" in f.read()

# R20-5: Clamped activity (QMAXACTLVL=16, ACTLVL_REQ=32) submits ALL 32 workers
# while pool is configured/verified at ACTLVL_GRANT=16!
os57 = MockOS400()
os57.sv_file = f_sv_v3r2  # QMAXACTLVL=16
rc57, out57 = run_rexx(os57, 'BMSUITE V3R2M0 RUN SBSA 2048 32 BMWORK 9845')
assert rc57 == 0, out57
assert 'ACTLVL_REQ=32' in out57 and 'ACTLVL_EFF_TARGET=16' in out57, out57
assert 'WORKERS_SUBMITTED=32' in out57 and 'WORKERS_VERIFIED=32' in out57, out57
assert 'WORKER_32_ACTLVL=16' in out57, out57

# R20-6: ensure_own_member cleans up newly created BMOWN(sbs) if BMOWNB is foreign!
os58 = MockOS400()
os58.files[('BMSUITE', 'BMOWNB', None)] = os58.path_for('BMSUITE', 'BMOWNB')
os58.pf_text[('BMSUITE', 'BMOWNB')] = 'FOREIGN BACKUP PF'
rc58, out58 = run_rexx(os58, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9846')
assert rc58 == 8 and ('BMSUITE', 'BMOWN', 'SBSA') not in os58.files
assert ('BMSUITE', 'BMOWNB', None) in os58.files

# R20-8: Nesting-aware REXX comment checker accepts balanced nested & rejects unclosed!
rc_nest_ok = os.path.join(tmp, 'r20_nest_ok.rex')
with open(rc_nest_ok, 'w') as f:
    f.write("/* outer /* inner */ outer */\nsay 'OK'\n")
assert "say 'OK'" in check_and_strip_rexx_comments(rc_nest_ok)
rc_nest_bad = os.path.join(tmp, 'r20_nest_bad.rex')
with open(rc_nest_bad, 'w') as f:
    f.write("/* outer /* inner */\nsay 'BAD'\n")
try:
    check_and_strip_rexx_comments(rc_nest_bad)
    raise AssertionError("expected unclosed nested comment to fail")
except AssertionError as _e:
    assert 'unclosed REXX comment' in str(_e)

# --- Round 21 Regressions (Items 1-6) ---
# R21-1: SUBMIT_WORKER unconditionally requires PJOB_LOG + matching PJOB_MBR!
run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r20_2}', f'OWN_BAK={b_r20_2}',
          f'CPC1221_FILE={cpc_r20}', 'EXPECT_JOB=B984200001'], expect_rc=1)
with open(cpc_r20) as f:
    assert "860020/BENCHUSR/B984200001" in f.read()

# R21-2: Truncated prefix with OWN_CHANGING=1 + OWN_PREV_ACT=0 is NOT clean_truncated!
with open(b_r20_2, 'w') as f:
    f.write("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\n"
            "OWN_GEN=1\nOWN_JOBQ=0\nOWN_CLS=0\nOWN_JOBD=0\nOWN_SBSD=1\n"
            "OWN_STARTED=0\nOWN_CHGD=0\nOWN_STARTING=0\nOWN_CHANGING=1\n"
            "OWN_PREV_KB=2048\nOWN_PREV_ACT=0\n")
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r20_2}', f'OWN_BAK={b_r20_2}',
          'SET_JOBQ=0'], expect_rc=1)

# R21-3: PRINT_WRK ALLOW_FAILED=YES accepts VERIFIED_PRIVATE_POOL + UNAVAILABLE + FAILED!
wf_uact = os.path.join(tmp, 'r21_wrk_uact.txt')
with open(wf_uact, 'w') as f:
    f.write("BENCH_VER=1.0\nPOOL_SBS=SBSA\nPOOL_SBSLIB=BMSUITE\n"
            "WORKER_JOB=870001/BENCHUSR/B985000001\nWORKER_SYS_POOL_ID=3\n"
            "POOL_GRANT_KB=2048\nACTLVL_GRANT=UNAVAILABLE\nVERIFY_STATUS=FAILED\n"
            "ROUTING_STATUS=VERIFIED_PRIVATE_POOL\nBMPOOL_END=1\n")
kv_ua = run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                  'POOL_SBSLIB=BMSUITE', 'WRK_IDX=1',
                  'EXPECT_JOB=870001/BENCHUSR/B985000001',
                  'ALLOW_FAILED=YES', f'WRK_FILE={wf_uact}'], expect_rc=0)
assert kv_ua['WORKER_1_ACTLVL'] == 'UNAVAILABLE'
assert kv_ua['WORKER_1_VERIFY_STATUS'] == 'FAILED'

# R21-4: PRINT_WRK rejects POOL_GRANT_KB=0 / ACTLVL_GRANT=0 with VERIFY_STATUS=VERIFIED!
wf_zero = os.path.join(tmp, 'r21_wrk_zero.txt')
with open(wf_zero, 'w') as f:
    f.write("BENCH_VER=1.0\nPOOL_SBS=SBSA\nPOOL_SBSLIB=BMSUITE\n"
            "WORKER_JOB=870002/BENCHUSR/B985100001\nWORKER_SYS_POOL_ID=3\n"
            "POOL_GRANT_KB=0\nACTLVL_GRANT=0\nVERIFY_STATUS=VERIFIED\n"
            "ROUTING_STATUS=VERIFIED_PRIVATE_POOL\nBMPOOL_END=1\n")
run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', 'WRK_IDX=1',
          'EXPECT_JOB=870002/BENCHUSR/B985100001',
          f'WRK_FILE={wf_zero}'], expect_rc=1)

# R21-5: Pre-PREPARE DSPSBSD failure retires newly created BMOWN/BMOWNB members!
os59 = MockOS400()
os59.objs[('BMSUITE', 'SBSA', '*SBSD')] = ('1261221000001', 'FOREIGN SBSD')
os59.fail_on['DSPSBSD'] = lambda c: 'CPF1602'
rc59, out59 = run_rexx(os59, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9852')
assert rc59 == 8
assert ('BMSUITE', 'BMOWN', 'SBSA') not in os59.files
assert ('BMSUITE', 'BMOWNB', 'SBSA') not in os59.files
assert ('BMSUITE', 'SBSA', '*SBSD') in os59.objs

# R21-6: ensure_own_member rollback reports retained BMOWN(sbs) if RMVM fails!
os60 = MockOS400()
os60.files[('BMSUITE', 'BMOWNB', None)] = os60.path_for('BMSUITE', 'BMOWNB')
os60.pf_text[('BMSUITE', 'BMOWNB')] = 'FOREIGN BACKUP PF'
os60.fail_on['RMVM'] = lambda c: 'CPF7310'
rc60, out60 = run_rexx(os60, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9853')
assert rc60 == 8 and any('RETAINED NEW MEMBER BMSUITE/BMOWN(SBSA)' in l for l in out60), out60

# --- Round 22 Regressions (Items 2-7) ---
# R22-2: OWN_PREV_KB=2147483648 rejected (both complete and truncated)!
for trunc_mode in (False, True):
    p_pkb = os.path.join(tmp, f'r22_pkb_{int(trunc_mode)}.txt')
    body_pkb = ("OWN_MAGIC=BMSUITE_POOL_OWN_V1\nOWN_LIB=BMSUITE\nOWN_SBS=SBSA\n"
                "OWN_GEN=1\nOWN_JOBQ=0\nOWN_CLS=0\nOWN_JOBD=0\nOWN_SBSD=1\n"
                "OWN_STARTED=0\nOWN_CHGD=1\nOWN_STARTING=0\nOWN_CHANGING=0\n"
                "OWN_PREV_KB=2147483648\nOWN_PREV_ACT=2\n")
    if not trunc_mode:
        body_pkb += ("OWN_CRT_JOBQ=NONE\nOWN_CRT_CLS=NONE\nOWN_CRT_JOBD=NONE\n"
                     "OWN_CRT_SBSD=NONE\nOWN_UNRESOLVED=NONE\nOWN_RTAG=NONE\n"
                     "OWN_CREATING=NONE\nOWN_PJOB_LOG_CNT=0\nOWN_END=1\n")
    with open(p_pkb, 'w') as f:
        f.write(body_pkb)
    if trunc_mode:
        run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                  'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r20_2}',
                  f'OWN_BAK={p_pkb}', 'SET_JOBQ=0'], expect_rc=1)
    else:
        kv_pkb = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                           'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_pkb}'],
                          expect_rc=1)
        assert kv_pkb['OWN_VALID'] == 'NO'

# R22-3: PRINT_WRK ALLOW_FAILED=YES rejects VERIFIED_PRIVATE_POOL + FAILED without grant lines!
wf_nogrant = os.path.join(tmp, 'r22_wrk_nogrant.txt')
with open(wf_nogrant, 'w') as f:
    f.write("BENCH_VER=1.0\nPOOL_SBS=SBSA\nPOOL_SBSLIB=BMSUITE\n"
            "WORKER_JOB=880001/BENCHUSR/B986000001\nWORKER_SYS_POOL_ID=3\n"
            "VERIFY_STATUS=FAILED\nROUTING_STATUS=VERIFIED_PRIVATE_POOL\n"
            "BMPOOL_END=1\n")
run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', 'WRK_IDX=1',
          'EXPECT_JOB=880001/BENCHUSR/B986000001',
          'ALLOW_FAILED=YES', f'WRK_FILE={wf_nogrant}'], expect_rc=1)

# R22-4: Unparseable numbered routing entry seq 10 before valid seq 9999 -> SBS_REUSE_SAFE=NO!
ent_mal = os.path.join(tmp, 'r22_ent_mal.txt')
with open(ent_mal, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
            "ROUTING ENTRIES\n"
            "  10    TRUNCATED_ROW\n"
            "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
kv_mal = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                   'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                   f'SBS_ENTRIES_FILE={ent_mal}', 'OWNER_VERIFIED=YES',
                   'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_mal['SBS_REUSE_SAFE'] == 'NO'
assert kv_mal['SBS_REUSE_REASON'] == 'RTGE_AMBIGUOUS_OR_SHADOWED'

# R22-5: VERIFY_WORKER rejects mismatched job name, priority != 50, and time slice != 2000!
f_j_badnm = write_bin('r22_j_badnm.bin', make_jobi0150(job='B000100002', runpty=50, slice_ms=2000, pool_id=3))
kv_bnm = run_pool(['ACTION=VERIFY_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', 'EXPECT_JOB=B000100001',
                   f'SSTS0300_FILE={f_s3_16mb}', f'SYSVAL_FILE={f_sv_nomax}',
                   f'JOBI0150_FILE={f_j_badnm}'], expect_rc=1)
assert kv_bnm['ROUTING_STATUS'] == 'WRONG_WORKER_JOB' and kv_bnm['VERIFY_STATUS'] == 'FAILED'
f_j_badpty = write_bin('r22_j_badpty.bin', make_jobi0150(job='B000100001', runpty=80, slice_ms=2000, pool_id=3))
kv_bpt = run_pool(['ACTION=VERIFY_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', 'EXPECT_JOB=B000100001',
                   f'SSTS0300_FILE={f_s3_16mb}', f'SYSVAL_FILE={f_sv_nomax}',
                   f'JOBI0150_FILE={f_j_badpty}'], expect_rc=1)
assert kv_bpt['ROUTING_STATUS'] == 'PRIORITY_MISMATCH' and kv_bpt['VERIFY_STATUS'] == 'FAILED'
f_j_badts = write_bin('r22_j_badts.bin', make_jobi0150(job='B000100001', runpty=50, slice_ms=500, pool_id=3))
kv_bts = run_pool(['ACTION=VERIFY_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', 'EXPECT_JOB=B000100001',
                   f'SSTS0300_FILE={f_s3_16mb}', f'SYSVAL_FILE={f_sv_nomax}',
                   f'JOBI0150_FILE={f_j_badts}'], expect_rc=1)
assert kv_bts['ROUTING_STATUS'] == 'TIMESLICE_MISMATCH' and kv_bts['VERIFY_STATUS'] == 'FAILED'

# R22-6: CHGPF failure after PREPARE retires newly created BMOWN/BMOWNB members!
os61 = MockOS400()
os61.fail_on['CHGPF'] = lambda c: 'CPF7304'
rc61, out61 = run_rexx(os61, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9861')
assert rc61 == 8
assert ('BMSUITE', 'BMOWN', 'SBSA') not in os61.files
assert ('BMSUITE', 'BMOWNB', 'SBSA') not in os61.files

# R22-7: DLCOBJ failure after CHGSBSD (forward AND restore) fails cleanly!
os62 = MockOS400()
assert run_rexx(os62, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9862')[0] == 0
os62.fail_on['DLCOBJ'] = lambda c: 'CPF1085' if '*SBSD' in c else None
rc62f, out62f = run_rexx(os62, 'BMSUITE V3R2M0 SETUP SBSA 3072 1 *NONE 9863')
assert rc62f == 8 and any('DLCOBJ SBSD FAILED AFTER CHGSBSD' in l for l in out62f), out62f
os63 = MockOS400()
assert run_rexx(os63, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9865')[0] == 0
dlc_sbsd_cnt = [0]
def fail_2nd_sbsd_dlc(c):
    if '*SBSD' in c:
        dlc_sbsd_cnt[0] += 1
        if dlc_sbsd_cnt[0] == 2:
            return 'CPF1085'
    return None
os63.fail_on['DLCOBJ'] = fail_2nd_sbsd_dlc
rc63r, out63r = run_rexx(os63, 'BMSUITE V3R2M0 RUN SBSA 3072 1 BMWORK 9866')
assert rc63r == 8 and any('DLCOBJ SBSD FAILED AFTER RESTORE' in l for l in out63r), out63r

# --- Round 23 Regressions (Items 1-5) ---
# R23-1: OWN_SAVE validates proposed invariants BEFORE touching BMOWN/BMOWNB!
p_r23 = os.path.join(tmp, 'r23_own_pri.txt')
b_r23 = os.path.join(tmp, 'r23_own_bak.txt')
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r23}', f'OWN_BAK={b_r23}',
          'SET_JOBQ=0'], expect_rc=0)
for bad_delta in (['SET_PREV_KB=2147483648'], ['SET_CHANGING=1']):
    kv_inv = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                       'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r23}',
                       f'OWN_BAK={b_r23}'] + bad_delta, expect_rc=1)
    assert kv_inv['OWN_SAVE_STATUS'] == 'INVALID_STATE_REJECTED'
    kv_rd = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                      'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r23}',
                      f'OWN_BAK={b_r23}'], expect_rc=0)
    assert kv_rd['OWN_VALID'] == 'YES' and kv_rd['OWN_GEN'] == '1'

# R23-2: Numbered spool rows with '=' and incomplete numbered JOBQE rows rejected!
ent_eq = os.path.join(tmp, 'r23_ent_eq.txt')
with open(ent_eq, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX\n"
            "ROUTING ENTRIES\n"
            "  10    TRUNCATED=ROW\n"
            "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
kv_eq = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_eq}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_eq['SBS_REUSE_SAFE'] == 'NO'
ent_jq2 = os.path.join(tmp, 'r23_ent_jq2.txt')
with open(ent_jq2, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n"
            "  10  BMPOOL  BMSUITE  *NOMAX\n"
            "  20  INCOMPLETE\n"
            "ROUTING ENTRIES\n"
            "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
kv_jq2 = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                   'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                   f'SBS_ENTRIES_FILE={ent_jq2}', 'OWNER_VERIFIED=YES',
                   'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_jq2['SBS_REUSE_SAFE'] == 'NO'

# R23-3: PRINT_WRK ALLOW_FAILED=YES requires explicit VERIFY_STATUS=FAILED!
wf_pm_ver = os.path.join(tmp, 'r23_pm_ver.txt')
with open(wf_pm_ver, 'w') as f:
    f.write("BENCH_VER=1.0\nPOOL_SBS=SBSA\nPOOL_SBSLIB=BMSUITE\n"
            "WORKER_JOB=890001/BENCHUSR/B987000001\nWORKER_SYS_POOL_ID=3\n"
            "VERIFY_STATUS=VERIFIED\nROUTING_STATUS=PRIORITY_MISMATCH\n"
            "BMPOOL_END=1\n")
run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', 'WRK_IDX=1',
          'EXPECT_JOB=890001/BENCHUSR/B987000001',
          'ALLOW_FAILED=YES', f'WRK_FILE={wf_pm_ver}'], expect_rc=1)
wf_ji_novs = os.path.join(tmp, 'r23_ji_novs.txt')
with open(wf_ji_novs, 'w') as f:
    f.write("BENCH_VER=1.0\nWORKER_NAME=B987000001\nWORKER_JOB=UNAVAILABLE\n"
            "ROUTING_STATUS=JOBI0150_UNAVAILABLE\nBMPOOL_END=1\n")
run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', 'WRK_IDX=1',
          'EXPECT_JOB=890001/BENCHUSR/B987000001',
          'ALLOW_FAILED=YES', f'WRK_FILE={wf_ji_novs}'], expect_rc=1)

# R23-4: Standalone VERIFY_WORKER passes EXPECT_JOB and rejects OTHERJOB!
os64 = MockOS400()
assert run_rexx(os64, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9871')[0] == 0
assert run_rexx(os64, 'BMSUITE V3R2M0 START SBSA 2048 1 *NONE 9872')[0] == 0
os64.cur_worker_qjob = '890010/BENCHUSR/OTHERJOB'
rc64, out64 = run_rexx(os64, 'BMSUITE V3R2M0 VERIFY_WORKER SBSA 2048 1 *NONE 9873 1')
assert rc64 == 8, out64

# R23-5: Failed restore CHGSBSD followed by successful DLCOBJ reports CHGSBSD MSGID!
os65 = MockOS400()
assert run_rexx(os65, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9874')[0] == 0
chg_cnt = [0]
def fail_2nd_chgsbsd(c):
    chg_cnt[0] += 1
    if chg_cnt[0] == 2:
        return 'CPF1619'
    return None
os65.fail_on['CHGSBSD'] = fail_2nd_chgsbsd
rc65, out65 = run_rexx(os65, 'BMSUITE V3R2M0 RUN SBSA 3072 1 BMWORK 9875')
assert rc65 == 8 and any('RESTORE CHGSBSD FAILED MSGID=CPF1619' in l for l in out65), out65

# --- Round 24 Regressions (Items 1-4) ---
# R24-1: CLEANUP clears OWN_CHGD/PREV in same OWN_SAVE as SET_SBSD=0 so retry
# after DLTSBSD + failed DLTJOBD finishes cleanly without restoring deleted SBSD!
os66 = MockOS400()
assert run_rexx(os66, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9880')[0] == 0
assert run_rexx(os66, 'BMSUITE V3R2M0 SETUP SBSA 3072 1 *NONE 9881')[0] == 0
os66.fail_on['DLTJOBD'] = lambda c: 'CPF2114'
assert run_rexx(os66, 'BMSUITE V3R2M0 CLEANUP SBSA 3072 1 *NONE 9882')[0] == 8
assert ('BMSUITE', 'SBSA', '*SBSD') not in os66.objs
os66.fail_on.pop('DLTJOBD', None)
assert run_rexx(os66, 'BMSUITE V3R2M0 CLEANUP SBSA 3072 1 *NONE 9883')[0] == 0
assert ('BMSUITE', 'SBSA', '*JOBD') not in os66.objs

# R24-2: SET_JOBQ=1 without capture fails closed without touching manifests;
# idempotent repeat SET_JOBQ=1 on already-owned JOBQ preserves OWN_CRT_JOBQ!
p_r24 = os.path.join(tmp, 'r24_own_pri.txt')
b_r24 = os.path.join(tmp, 'r24_own_bak.txt')
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r24}', f'OWN_BAK={b_r24}',
          'SET_JOBQ=0'], expect_rc=0)
kv_nc = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                  'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r24}', f'OWN_BAK={b_r24}',
                  'SET_JOBQ=1'], expect_rc=1)
assert kv_nc['OWN_SAVE_STATUS'] == 'INVALID_STATE_REJECTED'
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r24}', f'OWN_BAK={b_r24}',
          'SET_JOBQ=1', 'CAPTURE_OBJ=YES', 'OBJ_TYPE=*JOBQ',
          f'OBJD0200_FILE={f_sbsa_jobq}'], expect_rc=0)
# Idempotent repeat SET_JOBQ=1 without CAPTURE_OBJ preserves OWN_CRT_JOBQ!
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r24}', f'OWN_BAK={b_r24}',
          'SET_JOBQ=1'], expect_rc=0)
kv_vjq = run_pool(['ACTION=VERIFY_OBJ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', 'OBJ_TYPE=*JOBQ', f'OWN_FILE={p_r24}',
                   f'OWN_BAK={b_r24}', f'OBJD0200_FILE={f_sbsa_jobq}'],
                  expect_rc=0)
assert kv_vjq['OBJ_VERIFY_STATUS'] == 'MATCH'

# R24-3: Single-quoted CMPVAL 'QCMDB' on foreign seq 10 route -> SBS_REUSE_SAFE=NO!
ent_sq = os.path.join(tmp, 'r24_ent_sq.txt')
with open(ent_sq, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
            "ROUTING ENTRIES\n"
            "  10    OTHERPGM  OTHERLIB  'QCMDB'  1  2  BMPOOL  BMSUITE  *NOMAX\n"
            "  9999  QCMD      QSYS      *ANY        2  BMPOOL  BMSUITE  *NOMAX\n")
kv_sq = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_sq}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_sq['SBS_REUSE_SAFE'] == 'NO'
assert kv_sq['SBS_REUSE_REASON'] == 'RTGE_PROGRAM_DRIFT_REJECTED'

# R24-4: Tab-separated foreign JOBQE row and overlong spool row -> SBS_REUSE_SAFE=NO!
ent_tab = os.path.join(tmp, 'r24_ent_tab.txt')
with open(ent_tab, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n"
            "  10  BMPOOL  BMSUITE  *NOMAX\n"
            "  20\tFOREIGNQ\tOTHERLIB\t*NOMAX\n"
            "ROUTING ENTRIES\n"
            "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
kv_tab = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                   'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                   f'SBS_ENTRIES_FILE={ent_tab}', 'OWNER_VERIFIED=YES',
                   'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_tab['SBS_REUSE_SAFE'] == 'NO'
ent_long = os.path.join(tmp, 'r24_ent_long.txt')
with open(ent_long, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX\n"
            + ("X" * 300) + "\n"
            "ROUTING ENTRIES\n"
            "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
kv_lng = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                   'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                   f'SBS_ENTRIES_FILE={ent_long}', 'OWNER_VERIFIED=YES',
                   'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_lng['SBS_REUSE_SAFE'] == 'NO'
assert kv_lng['SBS_REUSE_REASON'] == 'SBS_ENTRIES_READ_ERROR'

# --- Round 25 Regressions (Items 1-6) ---
# R25-1: Case-sensitive CMPVAL ('qcmdb' does NOT match QCMDB, so foreign *ANY wins)!
ent_lc = os.path.join(tmp, 'r25_ent_lc.txt')
with open(ent_lc, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
            "ROUTING ENTRIES\n"
            "  10    QCMD      QSYS      'qcmdb'  1  2  BMPOOL  BMSUITE  *NOMAX\n"
            "  9999  OTHERPGM  OTHERLIB  *ANY        2  BMPOOL  BMSUITE  *NOMAX\n")
kv_lc = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_lc}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_lc['SBS_REUSE_SAFE'] == 'NO'
assert kv_lc['SBS_REUSE_REASON'] == 'RTGE_PROGRAM_DRIFT_REJECTED'

# R25-2: Numbered data row '20\tROUTING\tENTRIES\t*NOMAX' is NOT a section heading!
ent_rh = os.path.join(tmp, 'r25_ent_rh.txt')
with open(ent_rh, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n"
            "  10  BMPOOL  BMSUITE  *NOMAX\n"
            "  20\tROUTING\tENTRIES\t*NOMAX\n"
            "ROUTING ENTRIES\n"
            "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
kv_rh = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_rh}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_rh['SBS_REUSE_SAFE'] == 'NO'

# R25-3: Unrecognized data row '10? ...' in RTGE section rejected!
ent_q10 = os.path.join(tmp, 'r25_ent_q10.txt')
with open(ent_q10, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX\n"
            "ROUTING ENTRIES\n"
            "  10?   OTHERPGM  OTHERLIB  'QCMDB'  1  2  BMPOOL  BMSUITE  *NOMAX\n"
            "  9999  QCMD      QSYS      *ANY        2  BMPOOL  BMSUITE  *NOMAX\n")
kv_q10 = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                   'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                   f'SBS_ENTRIES_FILE={ent_q10}', 'OWNER_VERIFIED=YES',
                   'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_q10['SBS_REUSE_SAFE'] == 'NO'

# R25-4: JOBQE MAXACT=*NOMAX with MAXPTY5=0 rejected!
ent_p5 = os.path.join(tmp, 'r25_ent_p5.txt')
with open(ent_p5, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=0\n"
            "ROUTING ENTRIES\n"
            "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
kv_p5 = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_p5}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_p5['SBS_REUSE_SAFE'] == 'NO'
assert kv_p5['SBS_REUSE_REASON'] == 'JOBQE_MAXPTY5_BELOW_ACTLVL_REQ'

# R25-5: Non-13-digit OBJD0200 creation timestamp ('BAD_TIMESTAMP') rejected!
f_bad_ts = write_bin('r25_bad_ts.bin', make_objd0200(
    name='SBSA', lib='BMSUITE', otype='*JOBQ', crt_ts='BAD_TIMESTAMP',
    text='BMSUITE_OWN:BMSUITE/SBSA JOBQ'))
p_r25 = os.path.join(tmp, 'r25_own.txt')
kv_bts25 = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                     'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r25}', 'SET_JOBQ=1',
                     'CAPTURE_OBJ=YES', 'OBJ_TYPE=*JOBQ',
                     f'OBJD0200_FILE={f_bad_ts}'], expect_rc=1)
assert kv_bts25['OWN_SAVE_STATUS'] == 'CAPTURE_OBJ_FAILED'

# R25-6: RECONCILE retires validated failed W record when BOTH D and F are absent!
os67 = MockOS400()
assert run_rexx(os67, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9890')[0] == 0
os67.queue_held[('BMSUITE', 'SBSA')] = True
assert run_rexx(os67, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9891')[0] == 8
qj67 = list(os67.job_status.keys())[0]
os67.job_status[qj67] = '*OUTQ'
w67 = os67.path_for('BMSUITE', 'BMWRKW', 'W989100001')
with open(w67, 'w') as f:
    f.write(f"BENCH_VER=1.0\nPOOL_SBS=SBSA\nPOOL_SBSLIB=BMSUITE\n"
            f"WORKER_JOB={qj67}\nWORKER_SYS_POOL_ID=3\n"
            f"POOL_GRANT_KB=2048\nACTLVL_GRANT=1\nVERIFY_STATUS=FAILED\n"
            f"ROUTING_STATUS=PRIORITY_MISMATCH\nBMPOOL_END=1\n")
os67.files[('BMSUITE', 'BMWRKW', 'W989100001')] = w67
rc67, out67 = run_rexx(os67, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9892')
assert rc67 == 0 and 'PENDING_REMAINING=0' in out67, out67
assert 'WORKER_1_ROUTING=PRIORITY_MISMATCH' in out67, out67
assert ('BMSUITE', 'BMWRKW', 'W989100001') not in os67.files
assert ('BMSUITE', 'BMWRKT', 'T9891') not in os67.files

# --- Round 26 Regressions (Items 1-6) ---
# R26-1: Quoted '*any' is NOT wildcard *ANY, so foreign *ANY route wins!
ent_qa = os.path.join(tmp, 'r26_ent_qa.txt')
with open(ent_qa, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
            "ROUTING ENTRIES\n"
            "  10    QCMD      QSYS      '*any'  1  2  BMPOOL  BMSUITE  *NOMAX\n"
            "  9999  OTHERPGM  OTHERLIB  *ANY       2  BMPOOL  BMSUITE  *NOMAX\n")
kv_qa = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_qa}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_qa['SBS_REUSE_SAFE'] == 'NO'
assert kv_qa['SBS_REUSE_REASON'] == 'RTGE_PROGRAM_DRIFT_REJECTED'

# R26-2: Malformed '5722? ...' row in RTGE section rejected (not skipped as banner)!
ent_5722 = os.path.join(tmp, 'r26_ent_5722.txt')
with open(ent_5722, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
            "ROUTING ENTRIES\n"
            "  5722? OTHERPGM  OTHERLIB  'QCMDB'  1  2  BMPOOL  BMSUITE  *NOMAX\n"
            "  9999  QCMD      QSYS      *ANY        2  BMPOOL  BMSUITE  *NOMAX\n")
kv_5722 = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                    'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                    f'SBS_ENTRIES_FILE={ent_5722}', 'OWNER_VERIFIED=YES',
                    'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_5722['SBS_REUSE_SAFE'] == 'NO'

# R26-3: Omitted MAXPTY5 rejected as ROUTING_OR_QUEUE_UNVERIFIED; SBMJOB has JOBPTY(5)!
ent_nop5 = os.path.join(tmp, 'r26_ent_nop5.txt')
with open(ent_nop5, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX\n"
            "ROUTING ENTRIES\n"
            "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
kv_nop5 = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                    'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                    f'SBS_ENTRIES_FILE={ent_nop5}', 'OWNER_VERIFIED=YES',
                    'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_nop5['SBS_REUSE_SAFE'] == 'NO'
assert kv_nop5['SBS_REUSE_REASON'] == 'ROUTING_OR_QUEUE_UNVERIFIED'
with open('suite/c/BMPOOL.C') as _cf:
    assert 'RTGDTA(QCMDB) JOBPTY(5) HOLD(*NO)' in _cf.read()

# R26-4: Exact calendar date + leap-year check in is_valid_crt_ts!
for bad_d in ('1260231120000', '1250229120000'):
    fb_d = write_bin(f'r26_ts_{bad_d}.bin', make_objd0200(
        name='SBSA', lib='BMSUITE', otype='*JOBQ', crt_ts=bad_d,
        text='BMSUITE_OWN:BMSUITE/SBSA JOBQ'))
    kv_bd = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                      'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r25}', 'SET_JOBQ=1',
                      'CAPTURE_OBJ=YES', 'OBJ_TYPE=*JOBQ',
                      f'OBJD0200_FILE={fb_d}'], expect_rc=1)
    assert kv_bd['OWN_SAVE_STATUS'] == 'CAPTURE_OBJ_FAILED'
f_leap_ok = write_bin('r26_ts_leap.bin', make_objd0200(
    name='SBSA', lib='BMSUITE', otype='*JOBQ', crt_ts='1240229120000',
    text='BMSUITE_OWN:BMSUITE/SBSA JOBQ'))
p_r26_lp = os.path.join(tmp, 'r26_leap_own.txt')
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={p_r26_lp}', 'SET_JOBQ=1',
          'CAPTURE_OBJ=YES', 'OBJ_TYPE=*JOBQ', f'OBJD0200_FILE={f_leap_ok}'],
         expect_rc=0)

# R26-5: SETUP 2048/2 -> START 3072/4 -> STOP restores SBSD back to 2048/2!
os68 = MockOS400()
assert run_rexx(os68, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9895')[0] == 0
assert run_rexx(os68, 'BMSUITE V3R2M0 START SBSA 3072 4 *NONE 9896')[0] == 0
assert os68.sbs_state[('BMSUITE', 'SBSA')]['kb'] == 3072
assert os68.sbs_state[('BMSUITE', 'SBSA')]['act'] == 4
assert run_rexx(os68, 'BMSUITE V3R2M0 STOP SBSA 3072 4 *NONE 9897')[0] == 0
assert os68.sbs_state[('BMSUITE', 'SBSA')]['kb'] == 2048
assert os68.sbs_state[('BMSUITE', 'SBSA')]['act'] == 2
kv68 = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                 'POOL_SBSLIB=BMSUITE',
                 f"OWN_FILE={os68.path_for('BMSUITE', 'BMOWN', 'SBSA')}",
                 f"OWN_BAK={os68.path_for('BMSUITE', 'BMOWNB', 'SBSA')}"],
                expect_rc=0)
assert kv68['OWN_CHGD'] == '0' and kv68['OWN_STARTED'] == '0'

# R26-6: DLTF failure in read_once_bmpool propagates non-zero failure!
os69 = MockOS400()
os69.fail_on['DLTF'] = lambda c: 'CPF2125' if 'QTEMP/BMP' in c else None
rc69, out69 = run_rexx(os69, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9898')
assert rc69 == 8 and any('DLTF QTEMP/BMP9898 FAILED MSGID=CPF2125' in l for l in out69), out69

# --- Round 27 Regressions (Items 1-3) ---
# R27-1: read_once_bmpool runs _READ in child STRREXPRC so DLTF runs AFTER child exit!
assert any('STRREXPRC SRCMBR(BMPOOL)' in c and '_READ' in c for c in os68.cmd_log)
# R27-1b: Pre-existing caller queue item (even a spoofed BMREAD_OK) is untouched when
# _READ fails with diagnostic-only STRREXPRC rc=0, AND preserved on normal success!
os71 = MockOS400()
os71.fail_on['STRREXPRC'] = lambda c: 0 if '_READ' in c else None
caller_q = ['BMREAD_OK BMP9910 3', 'BENCH_VER=1.0', 'ACTION=PREPARE', 'BMPOOL_END=1']
rc71, out71 = run_rexx(os71, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9910', ext_queue=caller_q)
assert rc71 == 8, out71
assert caller_q == ['BMREAD_OK BMP9910 3', 'BENCH_VER=1.0', 'ACTION=PREPARE', 'BMPOOL_END=1'], caller_q
os71.fail_on.pop('STRREXPRC', None)
rc71b, out71b = run_rexx(os71, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9911', ext_queue=caller_q)
assert rc71b == 0, out71b
assert caller_q == ['BMREAD_OK BMP9910 3', 'BENCH_VER=1.0', 'ACTION=PREPARE', 'BMPOOL_END=1'], caller_q

# R28-2: Partial child push (2 lines, no header) on top of caller queue is drained
# cleanly while leaving caller's original queue entries untouched at the front!
def fail_partial_push(cmd):
    if '_READ' in cmd:
        caller_q.insert(0, 'PARTIAL_LINE_2')
        caller_q.insert(0, 'PARTIAL_LINE_1')
        return 'CPF7CFF'
    return None
os71.fail_on['STRREXPRC'] = fail_partial_push
rc71c, out71c = run_rexx(os71, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9912', ext_queue=caller_q)
assert rc71c == 8, out71c
assert caller_q == ['BMREAD_OK BMP9910 3', 'BENCH_VER=1.0', 'ACTION=PREPARE', 'BMPOOL_END=1'], caller_q
os71.fail_on.pop('STRREXPRC', None)

# R27-2 + R28-1 + R29-1:
# (a) SETUP 2048/2 -> START 3072/4 -> matching RUN 3072/4 succeeds cleanly and
#     preserves original 2048/2 baseline for STOP!
# (b) Transient restore failure during STOP rejects intervening START 4096/4
#     with UNRESTORED_POOL_CHANGE_PENDING, preserving baseline 2048/2 for retry STOP!
os70 = MockOS400()
assert run_rexx(os70, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9901')[0] == 0
assert run_rexx(os70, 'BMSUITE V3R2M0 START SBSA 3072 4 *NONE 9902')[0] == 0
rc70r, out70r = run_rexx(os70, 'BMSUITE V3R2M0 RUN SBSA 3072 4 BMWORK 9906')
assert rc70r == 0, out70r
os70.fail_on['CHGSBSD'] = lambda c: 'CPF1619'
rc70a, out70a = run_rexx(os70, 'BMSUITE V3R2M0 STOP SBSA 3072 4 *NONE 9903')
assert rc70a == 8 and os70.sbs_state[('BMSUITE', 'SBSA')]['status'] == '*INACTIVE'
# Clear transient CHGSBSD error -> intervening START at 4096/4 MUST be rejected
# with UNRESTORED_POOL_CHANGE_PENDING, preserving baseline 2048/2!
os70.fail_on.pop('CHGSBSD', None)
rc70m, out70m = run_rexx(os70, 'BMSUITE V3R2M0 START SBSA 4096 4 *NONE 9905')
assert rc70m == 8 and any('UNRESTORED_POOL_CHANGE_PENDING' in l for l in out70m), out70m
assert os70.sbs_state[('BMSUITE', 'SBSA')]['kb'] == 3072
# Retry STOP restores the true original 2048/2 and keeps SBSD!
rc70b, out70b = run_rexx(os70, 'BMSUITE V3R2M0 STOP SBSA 3072 4 *NONE 9904')
assert rc70b == 0, out70b
assert os70.sbs_state[('BMSUITE', 'SBSA')]['kb'] == 2048
assert os70.sbs_state[('BMSUITE', 'SBSA')]['act'] == 2
assert ('BMSUITE', 'SBSA', '*SBSD') in os70.objs

# R27-3 + R28-3 + R29-2: Strict token boundaries on IBM product banners, generic
# headings (POOLBROKEN), AND section headings (XJOB QUEUE ENTRIESBROKEN / XROUTING ENTRIESBROKEN)!
for tag_b, bad_ban in [
    ('v5r2brk', '5722SS1 V5R2BROKEN'),
    ('foros400', '5722SS1 FOREIGN OS/400'),
    ('poolbrk', 'POOLBROKEN'),
]:
    ent_b = os.path.join(tmp, f'r27_ent_{tag_b}.txt')
    with open(ent_b, 'w') as f:
        f.write("JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
                "ROUTING ENTRIES\n"
                f"  {bad_ban}\n"
                "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
    kv_b = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                     'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                     f'SBS_ENTRIES_FILE={ent_b}', 'OWNER_VERIFIED=YES',
                     'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
    assert kv_b['SBS_REUSE_SAFE'] == 'NO', (tag_b, kv_b)

for tag_s, hdr_j, hdr_r in [
    ('xjobq', 'XJOB QUEUE ENTRIESBROKEN', 'ROUTING ENTRIES'),
    ('xrtge', 'JOB QUEUE ENTRIES', 'XROUTING ENTRIESBROKEN'),
]:
    ent_s = os.path.join(tmp, f'r29_ent_{tag_s}.txt')
    with open(ent_s, 'w') as f:
        f.write(f"{hdr_j}\n  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
                f"{hdr_r}\n  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
    kv_s = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                     'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                     f'SBS_ENTRIES_FILE={ent_s}', 'OWNER_VERIFIED=YES',
                     'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
    assert kv_s['SBS_REUSE_SAFE'] == 'NO', (tag_s, kv_s)

# R29-3: DLTF QTEMP/BE<run_tag> failure after PREPARE fails SETUP without modifying SBSD!
os72 = MockOS400()
assert run_rexx(os72, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9920')[0] == 0
os72.fail_on['DLTF'] = lambda c: 'CPF2125' if 'QTEMP/BE9921' in c else None
rc72, out72 = run_rexx(os72, 'BMSUITE V3R2M0 SETUP SBSA 3072 4 *NONE 9921')
assert rc72 == 8 and any('DLTF QTEMP/BE9921 FAILED MSGID=CPF2125' in l for l in out72), out72
assert os72.sbs_state[('BMSUITE', 'SBSA')]['kb'] == 2048
assert os72.sbs_state[('BMSUITE', 'SBSA')]['act'] == 2

# --- Round 30 Regressions (Items 1, 2, 4) ---
# R30-1 + R31-4: Full multi-section DSPSBSD report with empty Autostart/Prestart
# succeeds, while non-empty Autostart or Prestart entries (e.g. QZDASOINIT) OR
# a malformed row inside Routing Entries BEFORE Communications Entries are rejected!
ent_multi = os.path.join(tmp, 'r30_ent_multi.txt')
with open(ent_multi, 'w') as f:
    f.write("OPERATIONAL ATTRIBUTES\n"
            "  Subsystem description . . :  SBSD   BMPOOL\n"
            "    Library . . . . . . . . :         BMSUITE\n"
            "POOL DEFINITIONS\n"
            "  1  *BASE\n"
            "  2  2048  2\n"
            "AUTOSTART JOB ENTRIES\n"
            "    Job                Job Description                   Library\n"
            "  No autostart job entries.\n"
            "WORK STATION NAME ENTRIES\n"
            "  No work station name entries.\n"
            "WORK STATION TYPE ENTRIES\n"
            "  No work station type entries.\n"
            "JOB QUEUE ENTRIES\n"
            "  10  BMPOOL  BMSUITE  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX\n"
            "ROUTING ENTRIES\n"
            "  9999  QCMD  QSYS  *ANY\n"
            "ROUTING ENTRY DETAIL\n"
            "  Routing entry sequence number . . :  SEQNBR   9999\n"
            "  Program . . . . . . . . . . . . . :  PGM      QCMD\n"
            "    Library . . . . . . . . . . . . :           QSYS\n"
            "  Class . . . . . . . . . . . . . . :  CLS      BMPOOL\n"
            "    Library . . . . . . . . . . . . :           BMSUITE\n"
            "  Maximum active routing steps  . . :  MAXACT   *NOMAX\n"
            "  Pool identifier . . . . . . . . . :  POOLID   2\n"
            "  Compare value . . . . . . . . . . :  CMPVAL   *ANY\n"
            "COMMUNICATIONS ENTRIES\n"
            "  Job  Default  Max\n"
            "  Device  Mode  Description  Library  User  Active\n"
            "  No communications entries.\n"
            "REMOTE LOCATION NAME ENTRIES\n"
            "  Remote  Job  Default  Max\n"
            "  Location  Mode  Description  Library  User  Active\n"
            "  No remote location name entries.\n"
            "PRESTART JOB ENTRIES\n"
            "    Program           Library             User Profile\n"
            "  No prestart job entries\n")
kv_m = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                 'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                 f'SBS_ENTRIES_FILE={ent_multi}', 'OWNER_VERIFIED=YES',
                 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=0)
assert kv_m['SBS_REUSE_SAFE'] == 'YES', kv_m

for tag_ap, extra_sec in [
    ('aje_nonempty', "AUTOSTART JOB ENTRIES\n  AUTO1  QBATCH  QGPL\n"),
    ('pje_nonempty', "PRESTART JOB ENTRIES\n  QZDASOINIT  QSYS  *YES  1  2\n"),
]:
    ent_ap = os.path.join(tmp, f'r31_ent_{tag_ap}.txt')
    with open(ent_ap, 'w') as f:
        f.write(extra_sec +
                "JOB QUEUE ENTRIES\n"
                "  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
                "ROUTING ENTRIES\n"
                "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
    kv_ap = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                      'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                      f'SBS_ENTRIES_FILE={ent_ap}', 'OWNER_VERIFIED=YES',
                      'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
    assert kv_ap['SBS_REUSE_SAFE'] == 'NO', (tag_ap, kv_ap)

# --- Round 31 Regressions (Real V3R2M0 AS400SYS Spool + QUIET=1 + R31-5..7) ---
# R31-1 + R31-2: Verbatim physical V3R2M0 DSPSBSD OUTPUT(*PRINT) two-part capture!
v3r2_spool_ok = """\
 5763SS1 V3R2M0  960517               Display Subsystem Description                             12/21/26 17:39:54        Page    1
 Subsystem description . . . . . . . . . . :   BMPOOL         Status . . . . :    Inactive
                            Operational Attributes
 Subsystem description  . . . . . . . . . . . . . :   SBSD         BMPOOL
   Library  . . . . . . . . . . . . . . . . . . . :                  BMSUITE
 Maximum jobs in subsystem  . . . . . . . . . . . :   MAXJOBS      *NOMAX
 5763SS1 V3R2M0  960517               Display Subsystem Description                             12/21/26 17:39:54        Page    2
 Subsystem description . . . . . . . . . . :   BMPOOL         Status . . . . :    Inactive
                                Pool Definitions
   Pool           Storage              Activity
    ID           Size (K)                Level
     1               *BASE
     2                2048                   2
 5763SS1 V3R2M0  960517               Display Subsystem Description                             12/21/26 17:39:54        Page    3
 Subsystem description . . . . . . . . . . :   BMPOOL         Status . . . . :    Inactive
                             Autostart Job Entries
     Job                Job Description                   Library
   No autostart job entries.
 5763SS1 V3R2M0  960517               Display Subsystem Description                             12/21/26 17:39:54        Page    4
 Subsystem description . . . . . . . . . . :   BMPOOL         Status . . . . :    Inactive
                                  Work Station Name Entries
   No work station name entries.
 5763SS1 V3R2M0  960517               Display Subsystem Description                             12/21/26 17:39:54        Page    5
 Subsystem description . . . . . . . . . . :   BMPOOL         Status . . . . :    Inactive
                                  Work Station Type Entries
   No work station type entries.
 5763SS1 V3R2M0  960517               Display Subsystem Description                             12/21/26 17:39:54        Page    6
 Subsystem description . . . . . . . . . . :   BMPOOL         Status . . . . :    Inactive
                                Job Queue Entries
   Seq      Job                                  Max        -------------------------Maximum by Priority--------------------------
   Nbr      Queue                Library        Active           1       2       3       4       5       6       7       8       9
    10      BMPOOL                BMSUITE       *NOMAX      *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX
 5763SS1 V3R2M0  960517               Display Subsystem Description                             12/21/26 17:39:54        Page    7
 Subsystem description . . . . . . . . . . :   BMPOOL         Status . . . . :    Inactive
                                 Routing Entries
              Seq                                                Compare                       Start
              Nbr          Program            Library             Value                         Pos
             9999         QCMD               QSYS            *ANY
 5763SS1 V3R2M0  960517               Display Subsystem Description                             12/21/26 17:39:54        Page    8
 Subsystem description . . . . . . . . . . :   BMPOOL         Status . . . . :    Inactive
                              Routing Entry Detail
 Routing entry sequence number  . . . . . . . . . . . . . :   SEQNBR       9999
 Program  . . . . . . . . . . . . . . . . . . . . . . . . :   PGM          QCMD
   Library  . . . . . . . . . . . . . . . . . . . . . . . :                  QSYS
 Class  . . . . . . . . . . . . . . . . . . . . . . . . . :   CLS          BMPOOL
   Library  . . . . . . . . . . . . . . . . . . . . . . . :                  BMSUITE
 Maximum active routing steps . . . . . . . . . . . . . . :   MAXACT       *NOMAX
 Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID       2
 Compare value  . . . . . . . . . . . . . . . . . . . . . :   CMPVAL       *ANY
 5763SS1 V3R2M0  960517               Display Subsystem Description                             12/21/26 17:39:54        Page    9
 Subsystem description . . . . . . . . . . :   BMPOOL         Status . . . . :    Inactive
                             Communications Entries
                                         Job                                     Default            Max
    Device          Mode             Description              Library             User             Active
   No communications entries.
 5763SS1 V3R2M0  960517               Display Subsystem Description                             12/21/26 17:39:54        Page   10
 Subsystem description . . . . . . . . . . :   BMPOOL         Status . . . . :    Inactive
                         Remote Location Name Entries
     Remote                              Job                                     Default             Max
    Location        Mode             Description              Library             User             Active
   No remote location name entries.
 5763SS1 V3R2M0  960517               Display Subsystem Description                             12/21/26 17:39:54        Page   11
 Subsystem description . . . . . . . . . . :   BMPOOL         Status . . . . :    Inactive
                    Prestart Job Entries
     Program           Library             User Profile
   No prestart job entries
                          * * * * *  E N D  O F  L I S T I N G  * * * * *
"""
ent_v3r2 = os.path.join(tmp, 'r31_v3r2_ok.txt')
with open(ent_v3r2, 'w') as f:
    f.write(v3r2_spool_ok)
kv_v3r2 = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                    'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                    f'SBS_ENTRIES_FILE={ent_v3r2}', 'OWNER_VERIFIED=YES',
                    'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=0)
assert kv_v3r2['SBS_REUSE_SAFE'] == 'YES', kv_v3r2

# Negative mutations of V3R2M0 Routing Entry Detail!
for tag_mut, mut_txt in [
    ('bad_poolid', v3r2_spool_ok.replace('POOLID       2', 'POOLID       1')),
    ('bad_cls', v3r2_spool_ok.replace('CLS          BMPOOL', 'CLS          QBATCH')),
    ('bad_maxact0', v3r2_spool_ok.replace('MAXACT       *NOMAX', 'MAXACT       0')),
    ('shadow_seq10', v3r2_spool_ok.replace(
        'Routing entry sequence number  . . . . . . . . . . . . . :   SEQNBR       9999',
        'Routing entry sequence number  . . . . . . . . . . . . . :   SEQNBR       10\n'
        ' Program  . . . . . . . . . . . . . . . . . . . . . . . . :   PGM          EVILPGM\n'
        '   Library  . . . . . . . . . . . . . . . . . . . . . . . :                  QGPL\n'
        ' Class  . . . . . . . . . . . . . . . . . . . . . . . . . :   CLS          BMPOOL\n'
        '   Library  . . . . . . . . . . . . . . . . . . . . . . . :                  BMSUITE\n'
        ' Maximum active routing steps . . . . . . . . . . . . . . :   MAXACT       *NOMAX\n'
        ' Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID       2\n'
        " Compare value  . . . . . . . . . . . . . . . . . . . . . :   CMPVAL       'QCMDB'\n"
        ' Starting position  . . . . . . . . . . . . . . . . . . . :   STARTPOS     1\n'
        ' Routing entry sequence number  . . . . . . . . . . . . . :   SEQNBR       9999')),
    ('missing_detail', v3r2_spool_ok.split('                              Routing Entry Detail')[0]),
]:
    ent_mut = os.path.join(tmp, f'r31_v3r2_{tag_mut}.txt')
    with open(ent_mut, 'w') as f:
        f.write(mut_txt)
    kv_mut = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                       'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                       f'SBS_ENTRIES_FILE={ent_mut}', 'OWNER_VERIFIED=YES',
                       'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
    assert kv_mut['SBS_REUSE_SAFE'] == 'NO', (tag_mut, kv_mut)

# R31-5: Page metadata ("Subsystem library: BMSUITE") preserves sec=1 across pages!
ent_pg = os.path.join(tmp, 'r31_page_meta.txt')
with open(ent_pg, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n"
            "  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
            "  5763SS1 V3R2M0 960517  Display Subsystem Description  Page 2\n"
            "  Subsystem library: BMSUITE\n"
            "  20  FOREIGNQ  OTHERLIB  *NOMAX  MAXPTY5=*NOMAX\n"
            "ROUTING ENTRIES\n"
            "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
kv_pg = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_pg}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_pg['SBS_REUSE_SAFE'] == 'NO', kv_pg

# R31-3: QUIET=1 suppresses stdout completely (both without and with OUT_FILE)!
p_q1 = subprocess.run([bmpool, 'ACTION=PLAN', 'RELEASE=V3R2M0', 'QUIET=1',
                       f'SSTS0300_FILE={f_s3_16mb}', f'SYSVAL_FILE={f_sv_v3r2}'],
                      capture_output=True, text=True)
assert p_q1.returncode == 0 and p_q1.stdout == '', (p_q1.returncode, p_q1.stdout)
q_outf = os.path.join(tmp, 'r31_quiet_out.txt')
p_q2 = subprocess.run([bmpool, 'ACTION=PLAN', 'RELEASE=V3R2M0', 'QUIET=1',
                       f'OUT_FILE={q_outf}',
                       f'SSTS0300_FILE={f_s3_16mb}', f'SYSVAL_FILE={f_sv_v3r2}'],
                      capture_output=True, text=True)
assert p_q2.returncode == 0 and p_q2.stdout == '', (p_q2.returncode, p_q2.stdout)
assert 'BMPOOL_END=1' in open(q_outf).read()

# R31-6: Incomplete-W recovery rejects contradictory identity (bad_rec / wrong WORKER_NAME),
# while retiring a partial misrouted worker (POOL_SBSLIB=QSYS) with matching MBRD0100!
f_mbrd_w31 = write_bin('r31_mbrd_w.bin', make_mbrd0100(text='BMPOOL WRKW BMSUITE/SBSA B993200001'))
w_bad = os.path.join(tmp, 'r31_w_bad.txt')
with open(w_bad, 'w') as f:
    f.write("BENCH_VER=1.0\nWORKER_NAME=WRONGJOB\nWORKER_JOB=123456/BENCH/B993200001\n")
run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
          'WRK_IDX=1', 'EXPECT_JOB=123456/BENCH/B993200001',
          f'WRK_FILE={w_bad}', 'WRK_MBR=W993200001', 'ALLOW_FAILED=YES',
          f'WRK_MBRD_FILE={f_mbrd_w31}'], expect_rc=1)
w_dup = os.path.join(tmp, 'r31_w_dup.txt')
with open(w_dup, 'w') as f:
    f.write("BENCH_VER=1.0\nWORKER_JOB=123456/BENCH/B993200001\n"
            "WORKER_JOB=999999/OTHER/B993200001\n")
run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
          'WRK_IDX=1', 'EXPECT_JOB=123456/BENCH/B993200001',
          f'WRK_FILE={w_dup}', 'WRK_MBR=W993200001', 'ALLOW_FAILED=YES',
          f'WRK_MBRD_FILE={f_mbrd_w31}'], expect_rc=1)
w_mis = os.path.join(tmp, 'r31_w_mis.txt')
with open(w_mis, 'w') as f:
    f.write("BENCH_VER=1.0\nWORKER_JOB=123456/BENCH/B993200001\n"
            "POOL_SBS=QBATCH\nPOOL_SBSLIB=QSYS\n")
kv_mis = run_pool(['ACTION=PRINT_WRK', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
                   'WRK_IDX=1', 'EXPECT_JOB=123456/BENCH/B993200001',
                   f'WRK_FILE={w_mis}', 'WRK_MBR=W993200001', 'ALLOW_FAILED=YES',
                   f'WRK_MBRD_FILE={f_mbrd_w31}'], expect_rc=0)
assert kv_mis['WORKER_1_ROUTING'] == 'INCOMPLETE_WORKER_RECORD', kv_mis
assert kv_mis['WORKER_1_SBSLIB'] == 'QSYS', kv_mis

# R31-7: DLTSBSD failure (CPF2107) followed by DLCOBJ rc=0 preserves MSGID=CPF2107!
os75 = MockOS400()
assert run_rexx(os75, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9950')[0] == 0
os75.fail_on['DLTSBSD'] = lambda c: 'CPF2107'
rc75, out75 = run_rexx(os75, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 2 *NONE 9951')
assert rc75 == 8 and any('DLTSBSD FAILED FOR BMSUITE/SBSA MSGID=CPF2107' in l for l in out75), out75

# --- Round 32 Regressions (V3R2M0 122-byte JOBQ0100 + AJE/PJE exact hdrs + RTGE 1:1 + trunc) ---
# R32-1: 122-byte V3R2M0 JOBQ0100 AND 132-byte extended JOBQ0100 across all states!
os_jq = MockOS400()
assert run_rexx(os_jq, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9960')[0] == 0
f_own_jq = os_jq.path_for('BMSUITE', 'BMOWN', 'SBSA')
f_bak_jq = os_jq.path_for('BMSUITE', 'BMOWNB', 'SBSA')
f_ent_jq = os.path.join(tmp, 'r32_ent_jq.txt')
with open(f_ent_jq, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n  10  SBSA  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
            "ROUTING ENTRIES\n  9999  QCMD  QSYS  *ANY  2  SBSA  BMSUITE  *NOMAX\n")
f_sbs_inact_jq = write_bin('r32_sbs_inact.bin', make_sbsi0100(status='*INACTIVE', pool2_size=2048, pool2_act=2))
f_sbs_act_jq = write_bin('r32_sbs_act.bin', make_sbsi0100(status='*ACTIVE', active_jobs=0, pool2_size=2048, pool2_act=2))
ts_sbs, tx_sbs = os_jq.objs[('BMSUITE', 'SBSA', '*SBSD')]
ts_jd, tx_jd = os_jq.objs[('BMSUITE', 'SBSA', '*JOBD')]
ts_jq, tx_jq = os_jq.objs[('BMSUITE', 'SBSA', '*JOBQ')]
ts_cl, tx_cl = os_jq.objs[('BMSUITE', 'SBSA', '*CLS')]
f_o_sbs = write_bin('r32_o_sbs.bin', make_objd0200(name='SBSA', lib='BMSUITE', otype='*SBSD', crt_ts=ts_sbs, text=tx_sbs))
f_o_jd = write_bin('r32_o_jd.bin', make_objd0200(name='SBSA', lib='BMSUITE', otype='*JOBD', crt_ts=ts_jd, text=tx_jd))
f_o_jq = write_bin('r32_o_jq.bin', make_objd0200(name='SBSA', lib='BMSUITE', otype='*JOBQ', crt_ts=ts_jq, text=tx_jq))
f_o_cl = write_bin('r32_o_cl.bin', make_objd0200(name='SBSA', lib='BMSUITE', otype='*CLS', crt_ts=ts_cl, text=tx_cl))
for jq_sz in (122, 132):
    for tag_jq, sbs_f, nj, st, sn, sl, exp_rc in [
        ('inact_clean', f_sbs_inact_jq, 0, 'RELEASED', '', '', 0),
        ('act_match', f_sbs_act_jq, 0, 'RELEASED', 'SBSA', 'BMSUITE', 0),
        ('act_foreign', f_sbs_act_jq, 0, 'RELEASED', 'OTHER', 'QGPL', 1),
        ('held', f_sbs_inact_jq, 0, 'HELD', '', '', 1),
        ('nonzero', f_sbs_inact_jq, 2, 'RELEASED', '', '', 1),
    ]:
        f_jq_b = write_bin(f'r32_jq_{jq_sz}_{tag_jq}.bin',
                           make_jobq0100(num_jobs=nj, status=st, sbs_name=sn, sbs_lib=sl, size=jq_sz))
        kv_jq = run_pool(['ACTION=PREPARE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                          'POOL_SBSLIB=BMSUITE', 'SBS_EXISTS=YES',
                          'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                          f'OWN_FILE={f_own_jq}', f'OWN_BAK={f_bak_jq}',
                          f'SSTS0300_FILE={f_s3_16mb}', f'SYSVAL_FILE={f_sv_v3r2}',
                          f'SBSI0100_FILE={sbs_f}', f'SBS_ENTRIES_FILE={f_ent_jq}',
                          f'JOBQ0100_FILE={f_jq_b}',
                          f'OBJD0200_FILE={f_o_sbs}', f'OBJD_JOBD_FILE={f_o_jd}',
                          f'OBJD_JOBQ_FILE={f_o_jq}', f'OBJD_CLS_FILE={f_o_cl}'],
                         expect_rc=exp_rc)
        assert kv_jq['SBS_REUSE_SAFE'] == ('YES' if exp_rc == 0 else 'NO'), (jq_sz, tag_jq, kv_jq)

# R32-2: Exact AJE/PJE column headers — banner-word job/program names MUST be rejected!
for tag_bw, sec_txt in [
    ('aje_class', "AUTOSTART JOB ENTRIES\n  CLASS  QBATCH  QGPL\n"),
    ('aje_page', "AUTOSTART JOB ENTRIES\n  PAGE  QBATCH  QGPL\n"),
    ('pje_page', "PRESTART JOB ENTRIES\n  PAGE  MYLIB  QUSER\n"),
    ('pje_program', "PRESTART JOB ENTRIES\n  PROGRAM  MYLIB  QUSER\n"),
]:
    ent_bw = os.path.join(tmp, f'r32_bw_{tag_bw}.txt')
    with open(ent_bw, 'w') as f:
        f.write(sec_txt +
                "JOB QUEUE ENTRIES\n  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
                "ROUTING ENTRIES\n  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n")
    kv_bw = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                      'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                      f'SBS_ENTRIES_FILE={ent_bw}', 'OWNER_VERIFIED=YES',
                      'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
    assert kv_bw['SBS_REUSE_SAFE'] == 'NO', (tag_bw, kv_bw)

# R32-3: Uncorrelated Routing Entries summary row (seq 10) missing from Routing Entry Detail!
ent_uncorr = os.path.join(tmp, 'r32_uncorr_rtge.txt')
with open(ent_uncorr, 'w') as f:
    f.write(v3r2_spool_ok.replace(
        "             9999         QCMD               QSYS            *ANY",
        "               10         OTHERPGM           MYLIB           'QCMDB'         1\n"
        "             9999         QCMD               QSYS            *ANY"))
kv_uc = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_uncorr}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_uc['SBS_REUSE_SAFE'] == 'NO', kv_uc

# R32-4: Full V3R2M0 DSPSBSD report truncated right before Prestart Job Entries MUST fail!
ent_trunc_pje = os.path.join(tmp, 'r32_trunc_pje.txt')
with open(ent_trunc_pje, 'w') as f:
    f.write(v3r2_spool_ok.split('                    Prestart Job Entries')[0])
kv_tp = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_trunc_pje}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_tp['SBS_REUSE_SAFE'] == 'NO', kv_tp

# --- Round 33 Regressions (Items 1-7) ---
# R33-1: Removing sole summary row 9999 while keeping its Routing Entry Detail MUST fail!
ent_nosum = os.path.join(tmp, 'r33_no_summary.txt')
with open(ent_nosum, 'w') as f:
    f.write(v3r2_spool_ok.replace(
        "             9999         QCMD               QSYS            *ANY\n", ""))
kv_ns = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_nosum}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_ns['SBS_REUSE_SAFE'] == 'NO', kv_ns

# R33-2: Non-empty Work Station Type Entries (*ALL AT(*SIGNON)) MUST fail!
ent_wst = os.path.join(tmp, 'r33_wst_nonempty.txt')
with open(ent_wst, 'w') as f:
    f.write(v3r2_spool_ok.replace(
        "   No work station type entries.", "   *ALL  AT(*SIGNON)"))
kv_wst = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                   'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                   f'SBS_ENTRIES_FILE={ent_wst}', 'OWNER_VERIFIED=YES',
                   'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_wst['SBS_REUSE_SAFE'] == 'NO', kv_wst

# R33-3: *INACTIVE SBSD + 122-byte JOBQ0100 having nonblank Subsystem_Name=SBSA MUST reject!
f_jq_inact_nb = write_bin('r33_jq_122_nb.bin',
                          make_jobq0100(num_jobs=0, status='RELEASED',
                                        sbs_name='SBSA', sbs_lib='', size=122))
kv_nb = run_pool(['ACTION=PREPARE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                  'POOL_SBSLIB=BMSUITE', 'SBS_EXISTS=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                  f'OWN_FILE={f_own_jq}', f'OWN_BAK={f_bak_jq}',
                  f'SSTS0300_FILE={f_s3_16mb}', f'SYSVAL_FILE={f_sv_v3r2}',
                  f'SBSI0100_FILE={f_sbs_inact_jq}', f'SBS_ENTRIES_FILE={f_ent_jq}',
                  f'JOBQ0100_FILE={f_jq_inact_nb}',
                  f'OBJD0200_FILE={f_o_sbs}', f'OBJD_JOBD_FILE={f_o_jd}',
                  f'OBJD_JOBQ_FILE={f_o_jq}', f'OBJD_CLS_FILE={f_o_cl}'],
                 expect_rc=1)
assert kv_nb['SBS_REUSE_SAFE'] == 'NO', kv_nb

# R33-4: Truncated extended JOBQ0100 (bytes_ret=122/131 with bytes_avail=132) MUST fail!
for bret in (122, 131):
    tbuf = bytearray(make_jobq0100(num_jobs=0, status='RELEASED', size=132))
    struct.pack_into('>II', tbuf, 0, bret, 132)
    f_jq_tr = write_bin(f'r33_jq_tr_{bret}.bin', bytes(tbuf))
    kv_tr = run_pool(['ACTION=PREPARE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                      'POOL_SBSLIB=BMSUITE', 'SBS_EXISTS=YES',
                      'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                      f'OWN_FILE={f_own_jq}', f'OWN_BAK={f_bak_jq}',
                      f'SSTS0300_FILE={f_s3_16mb}', f'SYSVAL_FILE={f_sv_v3r2}',
                      f'SBSI0100_FILE={f_sbs_inact_jq}', f'SBS_ENTRIES_FILE={f_ent_jq}',
                      f'JOBQ0100_FILE={f_jq_tr}',
                      f'OBJD0200_FILE={f_o_sbs}', f'OBJD_JOBD_FILE={f_o_jd}',
                      f'OBJD_JOBQ_FILE={f_o_jq}', f'OBJD_CLS_FILE={f_o_cl}'],
                     expect_rc=1)
    assert kv_tr['SBS_REUSE_SAFE'] == 'NO', (bret, kv_tr)

# R33-5: Strict page-metadata & footer matching (reject END OFJOBD QGPL, END OF QGPL,
# SUBSYSTEM LIBRARY QGPL, and page header naming OTHER)!
for tag_pm, mut_pm in [
    ('end_ofjobd', v3r2_spool_ok.replace(
        "   No autostart job entries.",
        "   No autostart job entries.\n   END OFJOBD QGPL")),
    ('end_of_qgpl', v3r2_spool_ok.replace(
        "   No prestart job entries",
        "   No prestart job entries\n   END OF QGPL")),
    ('sbs_lib_qgpl', v3r2_spool_ok.replace(
        "   No prestart job entries",
        "   SUBSYSTEM LIBRARY QGPL\n   No prestart job entries")),
    ('other_sbs_hdr', v3r2_spool_ok.replace(
        "Subsystem description . . . . . . . . . . :   BMPOOL         Status . . . . :    Inactive",
        "Subsystem description . . . . . . . . . . :   OTHER          Status . . . . :    Inactive",
        3)),
]:
    ent_pm = os.path.join(tmp, f'r33_pm_{tag_pm}.txt')
    with open(ent_pm, 'w') as f:
        f.write(mut_pm)
    kv_pm = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                      'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                      f'SBS_ENTRIES_FILE={ent_pm}', 'OWNER_VERIFIED=YES',
                      'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
    assert kv_pm['SBS_REUSE_SAFE'] == 'NO', (tag_pm, kv_pm)

# R33-6: Duplicate POOLID inside Routing Entry Detail (POOLID 1 then POOLID 2) MUST reject!
ent_dup_pid = os.path.join(tmp, 'r33_dup_poolid.txt')
with open(ent_dup_pid, 'w') as f:
    f.write(v3r2_spool_ok.replace(
        " Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID       2",
        " Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID       1\n"
        " Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID       2"))
kv_dp = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_dup_pid}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_dp['SBS_REUSE_SAFE'] == 'NO', kv_dp

# R33-7: 65 uniquely sequenced routes in dynamic summary correlation table MUST succeed!
sum_65 = []
det_65 = []
for ri in range(1, 65):
    seq_n = ri * 10
    sum_65.append(f"             {seq_n:4d}         QCMD               QSYS            'NOMATCH{ri:02d}'     1")
    det_65.append(
        f" Routing entry sequence number  . . . . . . . . . . . . . :   SEQNBR       {seq_n}\n"
        f" Program  . . . . . . . . . . . . . . . . . . . . . . . . :   PGM          QCMD\n"
        f"   Library  . . . . . . . . . . . . . . . . . . . . . . . :                  QSYS\n"
        f" Class  . . . . . . . . . . . . . . . . . . . . . . . . . :   CLS          BMPOOL\n"
        f"   Library  . . . . . . . . . . . . . . . . . . . . . . . :                  BMSUITE\n"
        f" Maximum active routing steps . . . . . . . . . . . . . . :   MAXACT       *NOMAX\n"
        f" Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID       2\n"
        f" Compare value  . . . . . . . . . . . . . . . . . . . . . :   CMPVAL       'NOMATCH{ri:02d}'\n"
        f" Starting position  . . . . . . . . . . . . . . . . . . . :   STARTPOS     1"
    )
ent_65 = os.path.join(tmp, 'r33_65_routes.txt')
with open(ent_65, 'w') as f:
    txt65 = v3r2_spool_ok.replace(
        "             9999         QCMD               QSYS            *ANY",
        "\n".join(sum_65) + "\n             9999         QCMD               QSYS            *ANY"
    ).replace(
        " Routing entry sequence number  . . . . . . . . . . . . . :   SEQNBR       9999",
        "\n".join(det_65) + "\n Routing entry sequence number  . . . . . . . . . . . . . :   SEQNBR       9999"
    )
    f.write(txt65)
kv_65 = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_65}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=0)
assert kv_65['SBS_REUSE_SAFE'] == 'YES', kv_65

# --- Round 34 Regressions (Items 1-5) ---
# R34-1: Populated Communications Entries or Remote Location Name Entries MUST fail!
for tag_cr, old_s, new_s in [
    ('cmn_nonempty', '   No communications entries.', '   *ALL  *ANY  QCMN  QSYS  *DFT  *NOMAX'),
    ('rmt_nonempty', '   No remote location name entries.', '   RMTLOC1  *ANY  QCMN  QSYS  *DFT  *NOMAX'),
]:
    ent_cr = os.path.join(tmp, f'r34_{tag_cr}.txt')
    with open(ent_cr, 'w') as f:
        f.write(v3r2_spool_ok.replace(old_s, new_s))
    kv_cr = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                      'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                      f'SBS_ENTRIES_FILE={ent_cr}', 'OWNER_VERIFIED=YES',
                      'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
    assert kv_cr['SBS_REUSE_SAFE'] == 'NO', (tag_cr, kv_cr)

# R34-2: Mismatched Library under Operational Attributes (BMSUITE -> QGPL) MUST fail!
ent_oplib = os.path.join(tmp, 'r34_op_badlib.txt')
with open(ent_oplib, 'w') as f:
    f.write(v3r2_spool_ok.replace(
        "   Library  . . . . . . . . . . . . . . . . . . . :                  BMSUITE",
        "   Library  . . . . . . . . . . . . . . . . . . . :                  QGPL", 1))
kv_ol = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_oplib}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_ol['SBS_REUSE_SAFE'] == 'NO', kv_ol

# R34-3: Literal subsystem named 'SBSD' works cleanly on page headers + Operational Attributes!
ent_sbsd_nm = os.path.join(tmp, 'r34_sbsd_named_sbsd.txt')
with open(ent_sbsd_nm, 'w') as f:
    f.write(v3r2_spool_ok.replace('BMPOOL', 'SBSD'))
kv_sn = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=SBSD',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_sbsd_nm}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=0)
assert kv_sn['SBS_REUSE_SAFE'] == 'YES', kv_sn

# R34-4: Legacy 7/8-col single-line routing row inside full IBM listing MUST fail!
ent_leg_full = os.path.join(tmp, 'r34_legacy_in_full.txt')
with open(ent_leg_full, 'w') as f:
    f.write(v3r2_spool_ok.replace(
        "             9999         QCMD               QSYS            *ANY",
        "             9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX"))
kv_lf = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_leg_full}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_lf['SBS_REUSE_SAFE'] == 'NO', kv_lf

# R34-5: Valueless duplicate POOLID line after valid POOLID 2 MUST fail!
ent_val_dup = os.path.join(tmp, 'r34_valueless_dup_pid.txt')
with open(ent_val_dup, 'w') as f:
    f.write(v3r2_spool_ok.replace(
        " Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID       2",
        " Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID       2\n"
        " Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID"))
kv_vd = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_val_dup}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_vd['SBS_REUSE_SAFE'] == 'NO', kv_vd

# --- Round 35 Regressions (Items 1-3) ---
# R35-1: Removing Page 1 (Operational Attributes) from full V3R2M0 listing MUST fail!
ent_no_op = os.path.join(tmp, 'r35_no_op_attr.txt')
with open(ent_no_op, 'w') as f:
    f.write(v3r2_spool_ok[v3r2_spool_ok.index('Page    2') - 110:])
kv_noop = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                    'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                    f'SBS_ENTRIES_FILE={ent_no_op}', 'OWNER_VERIFIED=YES',
                    'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_noop['SBS_REUSE_SAFE'] == 'NO', kv_noop

# R35-2: Legacy routing row prepended BEFORE full V3R2M0 listing MUST fail!
ent_pre_leg = os.path.join(tmp, 'r35_prepend_legacy.txt')
with open(ent_pre_leg, 'w') as f:
    f.write("ROUTING ENTRIES\n"
            "  5  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n" +
            v3r2_spool_ok.replace('POOLID       2', 'POOLID       1'))
kv_pl = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_pre_leg}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_pl['SBS_REUSE_SAFE'] == 'NO', kv_pl

# R35-3a: Library literally named 'CLS' throughout valid V3R2M0 listing MUST pass!
ent_lib_cls = os.path.join(tmp, 'r35_lib_named_cls.txt')
with open(ent_lib_cls, 'w') as f:
    f.write(v3r2_spool_ok.replace('BMSUITE', 'CLS'))
kv_lc = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=CLS', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_lib_cls}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=0)
assert kv_lc['SBS_REUSE_SAFE'] == 'YES', kv_lc

# R35-3b: Empty-RHS duplicate Pool identifier line after valid POOLID 2 MUST fail!
ent_emp_dup = os.path.join(tmp, 'r35_empty_rhs_dup_pid.txt')
with open(ent_emp_dup, 'w') as f:
    f.write(v3r2_spool_ok.replace(
        " Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID       2",
        " Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID       2\n"
        " Pool identifier  . . . . . . . . . . . . . . . . . . . . :"))
kv_ed = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_emp_dup}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_ed['SBS_REUSE_SAFE'] == 'NO', kv_ed

# --- Round 36 Regressions (Items 1-3) ---
# R36-1: Prepended synthetic KV (RTGE_*) with routing pages removed from full IBM spool MUST fail!
ent_kv_full = os.path.join(tmp, 'r36_kv_in_full.txt')
with open(ent_kv_full, 'w') as f:
    p_before = v3r2_spool_ok.split(' 5763SS1 V3R2M0  960517               Display Subsystem Description                             12/21/26 17:39:54        Page    7')[0]
    p_after = ' 5763SS1 V3R2M0  960517               Display Subsystem Description                             12/21/26 17:39:54        Page    9' + \
              v3r2_spool_ok.split(' 5763SS1 V3R2M0  960517               Display Subsystem Description                             12/21/26 17:39:54        Page    9')[1]
    f.write("RTGE_POOLID=2\nRTGE_CLS=BMSUITE/BMPOOL\nRTGE_MAXACT=*NOMAX\n" + p_before + p_after)
kv_kvf = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                   'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                   f'SBS_ENTRIES_FILE={ent_kv_full}', 'OWNER_VERIFIED=YES',
                   'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_kvf['SBS_REUSE_SAFE'] == 'NO', kv_kvf

# R36-2: Exact normalized labels & exact token counts in Routing Entry Detail!
for tag_lbl, old_l, new_l in [
    ('pool_hist',
     " Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID       2",
     " Pool identifier history  . . . . . . . . . . . . . . . . :   POOLID       2"),
    ('pool_extra_tok',
     " Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID       2",
     " Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID       2 1"),
]:
    ent_lbl = os.path.join(tmp, f'r36_{tag_lbl}.txt')
    with open(ent_lbl, 'w') as f:
        f.write(v3r2_spool_ok.replace(old_l, new_l))
    kv_lbl = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                       'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                       f'SBS_ENTRIES_FILE={ent_lbl}', 'OWNER_VERIFIED=YES',
                       'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
    assert kv_lbl['SBS_REUSE_SAFE'] == 'NO', (tag_lbl, kv_lbl)

# R36-3: Operational Attributes "Library description" is NOT exact "LIBRARY" -> MUST fail!
ent_libdesc = os.path.join(tmp, 'r36_op_libdesc.txt')
with open(ent_libdesc, 'w') as f:
    f.write(v3r2_spool_ok.replace(
        "   Library  . . . . . . . . . . . . . . . . . . . :                  BMSUITE",
        "   Library description  . . . . . . . . . . . . . :                  BMSUITE", 1))
kv_ld = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_libdesc}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_ld['SBS_REUSE_SAFE'] == 'NO', kv_ld

# --- Round 37 Regressions (Items 1-3) ---
# R37-1: Positional priority-5 = 0 followed by inline MAXPTY5=*NOMAX in full IBM spool MUST reject!
ent_p5_ov = os.path.join(tmp, 'r37_maxpty5_override.txt')
with open(ent_p5_ov, 'w') as f:
    f.write(v3r2_spool_ok.replace(
        "    10      BMPOOL                BMSUITE       *NOMAX      *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX",
        "    10      BMPOOL                BMSUITE       *NOMAX      *NOMAX  *NOMAX  *NOMAX  *NOMAX  0       *NOMAX  *NOMAX  *NOMAX  *NOMAX  MAXPTY5=*NOMAX"))
kv_p5o = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                   'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                   f'SBS_ENTRIES_FILE={ent_p5_ov}', 'OWNER_VERIFIED=YES',
                   'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_p5o['SBS_REUSE_SAFE'] == 'NO', kv_p5o

# R37-2: Standalone synthetic KV (RTGE_POOLID=1) inside Operational Attributes MUST reject!
ent_kv_op = os.path.join(tmp, 'r37_kv_in_op.txt')
with open(ent_kv_op, 'w') as f:
    f.write(v3r2_spool_ok.replace(
        "   Library  . . . . . . . . . . . . . . . . . . . :                  BMSUITE",
        "   Library  . . . . . . . . . . . . . . . . . . . :                  BMSUITE\n"
        " RTGE_POOLID=1", 1))
kv_kvo = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                   'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                   f'SBS_ENTRIES_FILE={ent_kv_op}', 'OWNER_VERIFIED=YES',
                   'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_kvo['SBS_REUSE_SAFE'] == 'NO', kv_kvo

# R37-3: Overlong (>31-byte) POOLID token (30 leading zeros + '20') MUST reject!
ent_tok_tr = os.path.join(tmp, 'r37_overlong_poolid.txt')
with open(ent_tok_tr, 'w') as f:
    f.write(v3r2_spool_ok.replace(
        " Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID       2",
        " Pool identifier  . . . . . . . . . . . . . . . . . . . . :   POOLID       00000000000000000000000000000020"))
kv_ttr = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                   'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                   f'SBS_ENTRIES_FILE={ent_tok_tr}', 'OWNER_VERIFIED=YES',
                   'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_ttr['SBS_REUSE_SAFE'] == 'NO', kv_ttr

# --- Round 38 Regressions (Items 1-3) ---
# R38-1a: 12-field JOBQE row (missing priority-1 shifting p6 into toks[8]) MUST reject!
ent_jq12 = os.path.join(tmp, 'r38_jobqe_12.txt')
with open(ent_jq12, 'w') as f:
    f.write(v3r2_spool_ok.replace(
        "    10      BMPOOL                BMSUITE       *NOMAX      *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX",
        "    10      BMPOOL                BMSUITE       *NOMAX      *NOMAX  *NOMAX  *NOMAX  0       *NOMAX  *NOMAX  *NOMAX  *NOMAX"))
kv_j12 = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                   'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                   f'SBS_ENTRIES_FILE={ent_jq12}', 'OWNER_VERIFIED=YES',
                   'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_j12['SBS_REUSE_SAFE'] == 'NO', kv_j12

# R38-1b + R39-3: Sole JOBQE row moved BEFORE first IBM banner (no duplicate!):
# 13-column version MUST succeed, while 14-column version MUST reject!
v3r2_no_jqrow = v3r2_spool_ok.replace(
    "    10      BMPOOL                BMSUITE       *NOMAX      *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX\n",
    "")
ent_jq13_pre = os.path.join(tmp, 'r39_jobqe_13_pre.txt')
with open(ent_jq13_pre, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n"
            "  10  BMPOOL  BMSUITE  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX\n" +
            v3r2_no_jqrow)
kv_j13 = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                   'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                   f'SBS_ENTRIES_FILE={ent_jq13_pre}', 'OWNER_VERIFIED=YES',
                   'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=0)
assert kv_j13['SBS_REUSE_SAFE'] == 'YES', kv_j13
ent_jq14 = os.path.join(tmp, 'r38_jobqe_14_pre.txt')
with open(ent_jq14, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n"
            "  10  BMPOOL  BMSUITE  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  EXTRA\n" +
            v3r2_no_jqrow)
kv_j14 = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                   'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                   f'SBS_ENTRIES_FILE={ent_jq14}', 'OWNER_VERIFIED=YES',
                   'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_j14['SBS_REUSE_SAFE'] == 'NO', kv_j14

# R38-2: Duplicate matching JOBQE rows (p5=0 then p5=*NOMAX) MUST reject!
ent_jqdup = os.path.join(tmp, 'r38_jobqe_dup.txt')
with open(ent_jqdup, 'w') as f:
    f.write(v3r2_spool_ok.replace(
        "    10      BMPOOL                BMSUITE       *NOMAX      *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX",
        "    10      BMPOOL                BMSUITE       *NOMAX      *NOMAX  *NOMAX  *NOMAX  *NOMAX  0       *NOMAX  *NOMAX  *NOMAX  *NOMAX\n"
        "    20      BMPOOL                BMSUITE       *NOMAX      *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX  *NOMAX"))
kv_jd = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_jqdup}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_jd['SBS_REUSE_SAFE'] == 'NO', kv_jd

# R38-3 + R39-2: Synthetic KV with colon in value AND spaces around '=' MUST reject!
for tag_kv, kv_ln in [
    ('colon_val', ' RTGE_POOLID=1:2'),
    ('spaced_eq', ' RTGE_POOLID = 1:2'),
]:
    ent_kv_col = os.path.join(tmp, f'r38_kv_{tag_kv}.txt')
    with open(ent_kv_col, 'w') as f:
        f.write(v3r2_spool_ok.replace(
            "   Library  . . . . . . . . . . . . . . . . . . . :                  BMSUITE",
            "   Library  . . . . . . . . . . . . . . . . . . . :                  BMSUITE\n"
            + kv_ln, 1))
    kv_kc = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                      'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                      f'SBS_ENTRIES_FILE={ent_kv_col}', 'OWNER_VERIFIED=YES',
                      'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
    assert kv_kc['SBS_REUSE_SAFE'] == 'NO', (tag_kv, kv_kc)

# R39-1 + R40-3 + R45: SUBMIT_WORKER owns OWN_UNRESOLVED persistence strictly
# in Stage 2 (right before SBMJOB). Stage 1 failures NEVER touch OWN_UNRESOLVED!
os76 = MockOS400()
assert run_rexx(os76, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9970')[0] == 0
assert run_rexx(os76, 'BMSUITE V3R2M0 START SBSA 2048 1 *NONE 9971')[0] == 0
f_own76 = os76.path_for('BMSUITE', 'BMOWN', 'SBSA')
f_bak76 = os76.path_for('BMSUITE', 'BMOWNB', 'SBSA')
# (a) Bad P<tag> MBRD0100 with OWN_UNRESOLVED=NONE -> PRE_SUBMIT_FAILED, manifest untouched!
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
          f'OWN_FILE={f_own76}', f'OWN_BAK={f_bak76}', 'SET_RTAG=9972',
          'SET_UNRESOLVED=NONE'], expect_rc=0)
f_bad_pmbrd = write_bin('r39_bad_pmbrd.bin', make_mbrd0100(text='FOREIGN PJOB TEXT'))
f_plog76 = os76.path_for('BMSUITE', 'BMWRKT', 'P9972')
open(f_plog76, 'w').close()
kv_pre = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=1',
                   'WORKER_PGM=BMWORK', 'WRK_IDX=1', 'RUN_TAG=9972',
                   'EXPECT_JOB=B997200001', f'PJOB_LOG={f_plog76}', 'PJOB_MBR=P9972',
                   f'MBRD0100_FILE={f_bad_pmbrd}',
                   f'OWN_FILE={f_own76}', f'OWN_BAK={f_bak76}'], expect_rc=1)
assert kv_pre['SUBMIT_STAGE'] == 'PRE_SUBMIT', kv_pre
assert kv_pre['SUBMIT_STATUS'] == 'PRE_SUBMIT_FAILED', kv_pre
assert 'UNRESOLVED_CLEARED' not in kv_pre, kv_pre
# (b) Incomplete args (missing WORKER_PGM/WRK_IDX) with OWN_UNRESOLVED=NONE ->
# PRE_SUBMIT_FAILED and leaves OWN_UNRESOLVED=NONE untouched (STOP/CLEANUP unblocked)!
f_ok_pmbrd = write_bin('r39_ok_pmbrd.bin', make_mbrd0100(text='BMPOOL PJOB BMSUITE/SBSA'))
kv_inc = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', 'RUN_TAG=9972', 'EXPECT_JOB=B997200001',
                   f'PJOB_LOG={f_plog76}', 'PJOB_MBR=P9972',
                   f'MBRD0100_FILE={f_ok_pmbrd}',
                   f'OWN_FILE={f_own76}', f'OWN_BAK={f_bak76}'], expect_rc=1)
assert kv_inc['SUBMIT_STAGE'] == 'PRE_SUBMIT', kv_inc
assert kv_inc['SUBMIT_STATUS'] == 'PRE_SUBMIT_FAILED', kv_inc
assert 'UNRESOLVED_CLEARED' not in kv_inc, kv_inc
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
          f'OWN_FILE={f_own76}', f'OWN_BAK={f_bak76}', 'SET_RTAG=NONE'], expect_rc=0)
assert run_rexx(os76, 'BMSUITE V3R2M0 STOP SBSA 2048 1 *NONE 9973')[0] == 0
assert run_rexx(os76, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 1 *NONE 9974')[0] == 0
# (c) Complete args + valid manifest (OWN_UNRESOLVED=NONE) + valid P<tag> + missing CPC1221
# -> Stage 2 persists OWN_UNRESOLVED=B997600001, then POST_SUBMIT failure RETAINS it!
os77 = MockOS400()
assert run_rexx(os77, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9975')[0] == 0
f_own77 = os77.path_for('BMSUITE', 'BMOWN', 'SBSA')
f_bak77 = os77.path_for('BMSUITE', 'BMOWNB', 'SBSA')
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
          f'OWN_FILE={f_own77}', f'OWN_BAK={f_bak77}', 'SET_RTAG=9976',
          'SET_UNRESOLVED=NONE'], expect_rc=0)
f_plog77 = os77.path_for('BMSUITE', 'BMWRKT', 'P9976')
open(f_plog77, 'w').close()
kv_post = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                    'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=1',
                    'WORKER_PGM=BMWORK', 'WRK_IDX=1', 'RUN_TAG=9976',
                    'EXPECT_JOB=B997600001', f'PJOB_LOG={f_plog77}', 'PJOB_MBR=P9976',
                    f'MBRD0100_FILE={f_ok_pmbrd}',
                    f'OWN_FILE={f_own77}', f'OWN_BAK={f_bak77}'], expect_rc=1)
assert kv_post['SUBMIT_STAGE'] == 'POST_SUBMIT', kv_post
kv_rd77 = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                    'POOL_SBSLIB=BMSUITE', f'OWN_FILE={f_own77}', f'OWN_BAK={f_bak77}'],
                   expect_rc=0)
assert kv_rd77['OWN_UNRESOLVED'] == 'B997600001', kv_rd77

# --- Round 40 Regressions (Items 1-2) ---
# R40-1: OVRPRTF HOLD(*YES) SPLFNAME(BE<tag>) -> DSPSBSD -> DLTOVR -> CPYSPLF -> DLTSPLF!
assert any('OVRPRTF FILE(QPRTSBSD) HOLD(*YES) SPLFNAME(BE9971)' in c for c in os76.cmd_log)
assert any('DLTOVR FILE(QPRTSBSD) LVL(*)' in c for c in os76.cmd_log)
assert any('DLTSPLF FILE(BE9971) SPLNBR(*LAST)' in c for c in os76.cmd_log)
assert not os76.spools_by_name.get('BE9971', [])

# R40-2 (R45): When worker-2 SUBMIT_WORKER fails after worker-1 succeeded (e.g.
# CPC1221 failure after Stage 2 persisted OWN_UNRESOLVED=B998200002), BMPOOL.REX
# preserves P<tag>/T<tag>/manifest with worker-1 + OWN_UNRESOLVED=B998200002 for RECONCILE!
os78 = MockOS400()
assert run_rexx(os78, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9980')[0] == 0
assert run_rexx(os78, 'BMSUITE V3R2M0 START SBSA 2048 2 *NONE 9981')[0] == 0
os78.queue_held[('BMSUITE', 'SBSA')] = True
os78.sbm_fail_at = 2
rc78, out78 = run_rexx(os78, 'BMSUITE V3R2M0 RUN SBSA 2048 2 BMWORK 9982')
assert rc78 == 8, out78
os78.sbm_fail_at = 0
kv_rd78 = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                    'POOL_SBSLIB=BMSUITE',
                    f"OWN_FILE={os78.path_for('BMSUITE', 'BMOWN', 'SBSA')}",
                    f"OWN_BAK={os78.path_for('BMSUITE', 'BMOWNB', 'SBSA')}",
                    f"PJOB_LOG={os78.path_for('BMSUITE', 'BMWRKT', 'P9982')}",
                    'PJOB_MBR=P9982',
                    f"MBRD0100_FILE={f_ok_pmbrd}"], expect_rc=0)
assert kv_rd78['OWN_UNRESOLVED'] == 'NONE', kv_rd78
assert kv_rd78['OWN_PJOB_COUNT'] == '1', kv_rd78
for qj_k in list(os78.job_status.keys()):
    os78.job_status[qj_k] = '*OUTQ'
os78.queue_jobs[('BMSUITE', 'SBSA')] = []
os78.queue_held[('BMSUITE', 'SBSA')] = False
assert run_rexx(os78, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 2 *NONE 9983')[0] == 0
assert run_rexx(os78, 'BMSUITE V3R2M0 STOP SBSA 2048 2 *NONE 9984')[0] == 0
assert run_rexx(os78, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 2 *NONE 9985')[0] == 0

# --- Round 41 Regressions (Items 1-5) ---
# R41-1..4 (R45): ACTION=SUBMIT_WORKER Stage 1 validation rejects missing OWN_FILE,
# mismatched EXPECT_JOB, ACTLVL_REQ=0/ABC, WRK_IDX=32768, missing RELEASE WITHOUT
# mutating OWN_UNRESOLVED=NONE!
os79 = MockOS400()
assert run_rexx(os79, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9990')[0] == 0
f_own79 = os79.path_for('BMSUITE', 'BMOWN', 'SBSA')
f_bak79 = os79.path_for('BMSUITE', 'BMOWNB', 'SBSA')
f_plog79 = os79.path_for('BMSUITE', 'BMWRKT', 'P9991')
open(f_plog79, 'w').close()
kv_no_own = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                      'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=1',
                      'WORKER_PGM=BMWORK', 'WRK_IDX=1', 'RUN_TAG=9991',
                      'EXPECT_JOB=B999100001', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                      f'MBRD0100_FILE={f_ok_pmbrd}'], expect_rc=1)
assert kv_no_own['SUBMIT_STAGE'] == 'PRE_SUBMIT', kv_no_own
assert kv_no_own['SUBMIT_STATUS'] == 'PRE_SUBMIT_FAILED', kv_no_own
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
          f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}', 'SET_RTAG=9991',
          'SET_UNRESOLVED=NONE'], expect_rc=0)
for tag_ps, extra_ps, exp_j in [
    ('bad_expjob', ['RELEASE=V3R2M0', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=1', 'WRK_IDX=1', 'RUN_TAG=9991'], 'B888800001'),
    ('actlvl_0',   ['RELEASE=V3R2M0', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=0', 'WRK_IDX=1', 'RUN_TAG=9991'], 'B999100001'),
    ('actlvl_abc', ['RELEASE=V3R2M0', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=ABC', 'WRK_IDX=1', 'RUN_TAG=9991'], 'B999100001'),
    ('widx_32768', ['RELEASE=V3R2M0', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=1', 'WRK_IDX=32768', 'RUN_TAG=9991'], 'B999132768'),
    ('no_release', ['POOL_REQ_KB=2048', 'ACTLVL_REQ=1', 'WRK_IDX=1', 'RUN_TAG=9991'], 'B999100001'),
]:
    kv_ps = run_pool(['ACTION=SUBMIT_WORKER', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
                      'WORKER_PGM=BMWORK', f'EXPECT_JOB={exp_j}',
                      f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                      f'MBRD0100_FILE={f_ok_pmbrd}',
                      f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'] + extra_ps,
                     expect_rc=1)
    assert kv_ps['SUBMIT_STAGE'] == 'PRE_SUBMIT', (tag_ps, kv_ps)
    assert kv_ps['SUBMIT_STATUS'] == 'PRE_SUBMIT_FAILED', (tag_ps, kv_ps)
    assert 'UNRESOLVED_CLEARED' not in kv_ps, (tag_ps, kv_ps)
    kv_ps_rd = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                         'POOL_SBSLIB=BMSUITE', f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'],
                        expect_rc=0)
    assert kv_ps_rd['OWN_UNRESOLVED'] == 'NONE', (tag_ps, kv_ps_rd)

# R41-5: Pre-existing BE0001 spool advances to BE0002; partial DSPSBSD failure deletes
# BE0002 without touching pre-existing BE0001!
os80 = MockOS400()
assert run_rexx(os80, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 0001')[0] == 0
os80.spools_by_name['BE0001'] = ['PRE_EXISTING_SPOOL\n']
def fail_dspsbsd_partial(cmd):
    sn = os80.prtf_ovr.get('QPRTSBSD', ('QPRTSBSD', False))[0]
    os80.spools_by_name.setdefault(sn, []).append('PARTIAL_SPOOL\n')
    return 'CPF1601'
os80.fail_on['DSPSBSD'] = fail_dspsbsd_partial
rc80, out80 = run_rexx(os80, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 0001')
assert rc80 == 8, out80
assert os80.spools_by_name.get('BE0001') == ['PRE_EXISTING_SPOOL\n']
assert not os80.spools_by_name.get('BE0002', [])

# --- Round 42-45 Regressions ---
# R45-1: Active OWN_UNRESOLVED=B999100001 (even with clean empty P<tag>, simulating
# post-SBMJOB/pre-CPC1221 crash!) blocks ALL retries (complete, missing WORKER_PGM,
# unsupported/overlong/256-char RELEASE, wrong RUN_TAG, foreign SBS) and NEVER clears it!
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
          f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}', 'SET_RTAG=9991',
          'SET_UNRESOLVED=B999100001'], expect_rc=0)
for tag_u, args_u, exp_st in [
    ('complete_retry', ['RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=1', 'WORKER_PGM=BMWORK', 'WRK_IDX=1', 'RUN_TAG=9991'], 'UNRESOLVED_PENDING'),
    ('missing_pgm',    ['RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=1', 'WRK_IDX=1', 'RUN_TAG=9991'], 'UNRESOLVED_PENDING'),
    ('bad_rel_v5r4',   ['RELEASE=V5R4M0', 'POOL_SBS=SBSA', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=1', 'WORKER_PGM=BMWORK', 'WRK_IDX=1', 'RUN_TAG=9991'], 'PRE_SUBMIT_FAILED'),
    ('bad_rel_over16', ['RELEASE=V3R2M0_OVERLONG_16PLUS', 'POOL_SBS=SBSA', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=1', 'WORKER_PGM=BMWORK', 'WRK_IDX=1', 'RUN_TAG=9991'], 'PRE_SUBMIT_FAILED'),
    ('bad_rel_260',    [f"RELEASE={'V'*260}", 'POOL_SBS=SBSA', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=1', 'WORKER_PGM=BMWORK', 'WRK_IDX=1', 'RUN_TAG=9991'], 'PRE_SUBMIT_FAILED'),
    ('wrong_rtag',     ['RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=1', 'WORKER_PGM=BMWORK', 'WRK_IDX=1', 'RUN_TAG=5678'], 'UNRESOLVED_PENDING'),
    ('foreign_sbs',    ['RELEASE=V3R2M0', 'POOL_SBS=SBSB', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=1', 'WORKER_PGM=BMWORK', 'WRK_IDX=1', 'RUN_TAG=9991'], 'PRE_SUBMIT_FAILED'),
]:
    kv_u = run_pool(['ACTION=SUBMIT_WORKER', 'POOL_SBSLIB=BMSUITE',
                     'EXPECT_JOB=B999100001', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                     f'MBRD0100_FILE={f_ok_pmbrd}',
                     f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'] + args_u,
                    expect_rc=1)
    assert kv_u['SUBMIT_STAGE'] == 'PRE_SUBMIT', (tag_u, kv_u)
    assert kv_u['SUBMIT_STATUS'] == exp_st, (tag_u, kv_u)
    assert 'UNRESOLVED_CLEARED' not in kv_u, (tag_u, kv_u)
    kv_u_rd = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                        'POOL_SBSLIB=BMSUITE', f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'],
                       expect_rc=0)
    assert kv_u_rd['OWN_UNRESOLVED'] == 'B999100001', (tag_u, kv_u_rd)

# R45-2: WRK_IDX != OWN_PJOB_LOG_CNT + 1 (e.g. cnt=0, WRK_IDX=2) -> rejected cleanly
# in Stage 1 with WRK_IDX_SEQUENCE_MISMATCH and OWN_UNRESOLVED stays NONE!
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
          f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}', 'SET_RTAG=9991',
          'SET_UNRESOLVED=NONE'], expect_rc=0)
kv_seq = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                   'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
                   'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                   f'MBRD0100_FILE={f_ok_pmbrd}',
                   f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=1)
assert kv_seq['SUBMIT_STAGE'] == 'PRE_SUBMIT', kv_seq
assert kv_seq['SUBMIT_STATUS'] == 'PRE_SUBMIT_FAILED', kv_seq
assert kv_seq['REJECT_REASON'] == 'WRK_IDX_SEQUENCE_MISMATCH', kv_seq
kv_seq_rd = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                      'POOL_SBSLIB=BMSUITE', f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'],
                     expect_rc=0)
assert kv_seq_rd['OWN_UNRESOLVED'] == 'NONE', kv_seq_rd

# R45-3 & R45-4: Full-EOF P<tag> validation (exact uppercase B prefix, no early return):
# - single valid EXPECT_JOB row -> ALREADY_LOGGED
# - duplicate EXPECT_JOB rows -> SUBMIT_LOG_CONFLICT (NOT ALREADY_LOGGED!)
# - EXPECT_JOB followed by malformed row -> SUBMIT_LOG_CONFLICT (NOT ALREADY_LOGGED!)
# - lowercase 'b999100001' -> SUBMIT_LOG_CONFLICT!
for tag_p, plog_txt, exp_pst in [
    ('single_already', 'PJOB=123456/BENCH/B999100001\n', 'ALREADY_LOGGED'),
    ('dup_expect',     'PJOB=123456/BENCH/B999100001\nPJOB=123457/BENCH/B999100001\n', 'SUBMIT_LOG_CONFLICT'),
    ('expect_then_bad','PJOB=123456/BENCH/B999100001\nGARBAGE_ROW\n', 'SUBMIT_LOG_CONFLICT'),
    ('lowercase_b',    'PJOB=123456/BENCH/b999100001\n', 'SUBMIT_LOG_CONFLICT'),
]:
    with open(f_plog79, 'w') as fp_d:
        fp_d.write(plog_txt)
    kv_pl = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                      'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=1',
                      'WORKER_PGM=BMWORK', 'WRK_IDX=1', 'RUN_TAG=9991',
                      'EXPECT_JOB=B999100001', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                      f'MBRD0100_FILE={f_ok_pmbrd}',
                      f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=1)
    assert kv_pl['SUBMIT_STAGE'] == 'PRE_SUBMIT', (tag_p, kv_pl)
    assert kv_pl['SUBMIT_STATUS'] == exp_pst, (tag_p, kv_pl)

# R45-5: Normal host SUBMIT_WORKER happy path: starts OWN_UNRESOLVED=NONE,
# OWN_PJOB_LOG_CNT=0 -> succeeds -> OWN_UNRESOLVED=NONE, OWN_PJOB_LOG_CNT=1!
open(f_plog79, 'w').close()
f_cpc_ok = os.path.join(tmp, 'r45_cpc_ok.txt')
with open(f_cpc_ok, 'w') as fp_k:
    fp_k.write('123456/BENCH/B999100001\n')
kv_ok1 = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                   'WORKER_PGM=BMWORK', 'WRK_IDX=1', 'RUN_TAG=9991',
                   'EXPECT_JOB=B999100001', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                   f'MBRD0100_FILE={f_ok_pmbrd}', f'CPC1221_FILE={f_cpc_ok}',
                   f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=0)
assert kv_ok1['CAPTURED_QJOB'] == '123456/BENCH/B999100001', kv_ok1
kv_ok1_rd = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                      'POOL_SBSLIB=BMSUITE', f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}',
                      f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                      f'MBRD0100_FILE={f_ok_pmbrd}'], expect_rc=0)
assert kv_ok1_rd['OWN_UNRESOLVED'] == 'NONE', kv_ok1_rd
assert kv_ok1_rd['OWN_PJOB_COUNT'] == '1', kv_ok1_rd

# R44-2: Corrupt P<tag> with duplicate worker 1 row when OWN_PJOB_LOG_CNT=1 submitting
# worker 2 -> MUST fail SUBMIT_LOG_CONFLICT and leave OWN_UNRESOLVED=NONE!
with open(f_plog79, 'w') as fp_c:
    fp_c.write('PJOB=123456/BENCH/B999100001\nPJOB=123457/BENCH/B999100001\n')
kv_dup1 = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                    'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                    'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
                    'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                    f'MBRD0100_FILE={f_ok_pmbrd}',
                    f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=1)
assert kv_dup1['SUBMIT_STAGE'] == 'PRE_SUBMIT', kv_dup1
assert kv_dup1['SUBMIT_STATUS'] == 'SUBMIT_LOG_CONFLICT', kv_dup1
assert 'UNRESOLVED_CLEARED' not in kv_dup1, kv_dup1

# R44-3: Conditional OWN_SAVE SET_UNRESOLVED=NONE rejects mismatched RTAG, mismatched
# UNRESOLVED, or already-logged P<tag>, and succeeds when all match cleanly!
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
          f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}',
          'SET_UNRESOLVED=B999100002'], expect_rc=0)
with open(f_plog79, 'w') as fp_c:
    fp_c.write('PJOB=123456/BENCH/B999100001\n')
# Mismatched RTAG -> rejected!
kv_c1 = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
                  f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}', 'SET_UNRESOLVED=NONE',
                  'RUN_TAG=8888', 'EXPECT_JOB=B999100002',
                  f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                  f'MBRD0100_FILE={f_ok_pmbrd}'], expect_rc=1)
assert kv_c1['OWN_SAVE_STATUS'] == 'CONDITIONAL_CLEAR_REJECTED', kv_c1
# Mismatched EXPECT_JOB -> rejected!
kv_c2 = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
                  f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}', 'SET_UNRESOLVED=NONE',
                  'RUN_TAG=9991', 'EXPECT_JOB=B999100003',
                  f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                  f'MBRD0100_FILE={f_ok_pmbrd}'], expect_rc=1)
assert kv_c2['OWN_SAVE_STATUS'] == 'CONDITIONAL_CLEAR_REJECTED', kv_c2
# Already-logged worker 2 in P<tag> -> rejected!
with open(f_plog79, 'w') as fp_c:
    fp_c.write('PJOB=123456/BENCH/B999100001\nPJOB=123457/BENCH/B999100002\n')
kv_c3 = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
                  f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}', 'SET_UNRESOLVED=NONE',
                  'RUN_TAG=9991', 'EXPECT_JOB=B999100002',
                  f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                  f'MBRD0100_FILE={f_ok_pmbrd}'], expect_rc=1)
assert kv_c3['OWN_SAVE_STATUS'] == 'CONDITIONAL_CLEAR_REJECTED', kv_c3
# Clean P<tag> (exact 1 row matching OWN_PJOB_LOG_CNT=1) + matching RTAG & EXPECT_JOB -> succeeds!
with open(f_plog79, 'w') as fp_c:
    fp_c.write('PJOB=123456/BENCH/B999100001\n')
kv_c4 = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
                  f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}', 'SET_UNRESOLVED=NONE',
                  'RUN_TAG=9991', 'EXPECT_JOB=B999100002',
                  f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                  f'MBRD0100_FILE={f_ok_pmbrd}'], expect_rc=0)
assert kv_c4['OWN_UNRESOLVED'] == 'NONE', kv_c4

# --- Round 46 & 47 Regressions ---
# R46-1 / R47-1: CPF1338 after Stage 2 guard write on worker 1 when internal clear
# FAILS (FAIL_CLEAR_OWN_WRITE=YES) MUST leave OWN_UNRESOLVED set, and BMPOOL.REX
# checks OWN_READ -> sets l_unres_sbm=1 and retains P<tag>/T<tag>/manifest!
os81 = MockOS400()
assert run_rexx(os81, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9995')[0] == 0
assert run_rexx(os81, 'BMSUITE V3R2M0 START SBSA 2048 1 *NONE 9996')[0] == 0
os81.sbm_fail_at = 1
os81.fail_clear_own_write = True
rc81, out81 = run_rexx(os81, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9997')
assert rc81 == 8, out81
os81.sbm_fail_at = 0
os81.fail_clear_own_write = False
assert ('BMSUITE', 'BMWRKT', 'P9997') in os81.files
assert ('BMSUITE', 'BMWRKT', 'T9997') in os81.files
kv_rd81 = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                    'POOL_SBSLIB=BMSUITE',
                    f"OWN_FILE={os81.path_for('BMSUITE', 'BMOWN', 'SBSA')}",
                    f"OWN_BAK={os81.path_for('BMSUITE', 'BMOWNB', 'SBSA')}",
                    f"PJOB_LOG={os81.path_for('BMSUITE', 'BMWRKT', 'P9997')}",
                    'PJOB_MBR=P9997', f'MBRD0100_FILE={f_ok_pmbrd}'], expect_rc=0)
assert kv_rd81['OWN_UNRESOLVED'] == 'B999700001', kv_rd81

# R47-1(b): Direct SUBMIT_WORKER with SUBMIT_ERR=CPF1338 persists guard then clears
# OWN_UNRESOLVED=NONE internally and emits SBMJOB_REJECTED_CPF1338 + UNRESOLVED_CLEARED=YES!
kv_cpf = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                   'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
                   'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                   f'MBRD0100_FILE={f_ok_pmbrd}', 'SUBMIT_ERR=CPF1338',
                   f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=1)
assert kv_cpf['SUBMIT_STAGE'] == 'POST_SUBMIT', kv_cpf
assert kv_cpf['SUBMIT_STATUS'] == 'SBMJOB_REJECTED_CPF1338', kv_cpf
assert kv_cpf['UNRESOLVED_CLEARED'] == 'YES', kv_cpf

# R47-2: SUBMIT_WORKER with caller-supplied CLEAR_PJOBS=YES on worker 2 is rejected
# in Stage 1 without mutating manifest or clearing worker 1!
kv_mut = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                   'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
                   'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                   f'MBRD0100_FILE={f_ok_pmbrd}', 'CLEAR_PJOBS=YES',
                   f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=1)
assert kv_mut['SUBMIT_STAGE'] == 'PRE_SUBMIT', kv_mut
assert kv_mut['SUBMIT_STATUS'] == 'PRE_SUBMIT_FAILED', kv_mut
kv_mut_rd = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                      'POOL_SBSLIB=BMSUITE', f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}',
                      f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                      f'MBRD0100_FILE={f_ok_pmbrd}'], expect_rc=0)
assert kv_mut_rd['OWN_PJOB_COUNT'] == '1', kv_mut_rd
assert kv_mut_rd['OWN_UNRESOLVED'] == 'NONE', kv_mut_rd

# R47-3: SUBMIT_WORKER with OWN_FILE or OWN_BAK aliasing P<tag> is rejected in Stage 1
# without modifying P<tag>!
p_snap = open(f_plog79).read()
for tag_al, own_a, bak_a in [('own_eq_p', f_plog79, f_bak79), ('bak_eq_p', f_own79, f_plog79)]:
    kv_pal = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                       'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                       'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
                       'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                       f'MBRD0100_FILE={f_ok_pmbrd}',
                       f'OWN_FILE={own_a}', f'OWN_BAK={bak_a}'], expect_rc=1)
    assert kv_pal['SUBMIT_STAGE'] == 'PRE_SUBMIT', (tag_al, kv_pal)
    assert kv_pal['SUBMIT_STATUS'] == 'PRE_SUBMIT_FAILED', (tag_al, kv_pal)
    assert open(f_plog79).read() == p_snap, tag_al

# R47-4: Conditional OWN_SAVE with OUT_FILE=<P1234> is rejected BEFORE fopen,
# leaving P<tag> intact and OWN_UNRESOLVED untouched!
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
          f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}',
          'SET_UNRESOLVED=B999100002'], expect_rc=0)
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
          f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}', 'SET_UNRESOLVED=NONE',
          'RUN_TAG=9991', 'EXPECT_JOB=B999100002',
          f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
          f'MBRD0100_FILE={f_ok_pmbrd}', f'OUT_FILE={f_plog79}'], expect_rc=1)
assert open(f_plog79).read() == p_snap
kv_r47_4 = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                     'POOL_SBSLIB=BMSUITE', f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}',
                     f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                     f'MBRD0100_FILE={f_ok_pmbrd}'],
                    expect_rc=0)
assert kv_r47_4['OWN_UNRESOLVED'] == 'B999100002', kv_r47_4
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
          f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}',
          'SET_UNRESOLVED=NONE'], expect_rc=0)

# R46-2: Lowercase EXPECT_JOB=b999100002 is NOT uppercased in parse_args; rejected
# in Stage 1 of SUBMIT_WORKER (OWN_UNRESOLVED stays NONE) and conditional OWN_SAVE!
kv_lc_sub = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                      'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                      'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
                      'EXPECT_JOB=b999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                      f'MBRD0100_FILE={f_ok_pmbrd}',
                      f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=1)
assert kv_lc_sub['SUBMIT_STAGE'] == 'PRE_SUBMIT', kv_lc_sub
assert kv_lc_sub['SUBMIT_STATUS'] == 'PRE_SUBMIT_FAILED', kv_lc_sub
kv_lc_rd = run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                     'POOL_SBSLIB=BMSUITE', f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}',
                     f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                     f'MBRD0100_FILE={f_ok_pmbrd}'], expect_rc=0)
assert kv_lc_rd['OWN_UNRESOLVED'] == 'NONE', kv_lc_rd
kv_lc_sav = run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                      'POOL_SBSLIB=BMSUITE', f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}',
                      'SET_UNRESOLVED=NONE', 'RUN_TAG=9991', 'EXPECT_JOB=b999100002',
                      f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                      f'MBRD0100_FILE={f_ok_pmbrd}'], expect_rc=1)
assert kv_lc_sav['OWN_SAVE_STATUS'] == 'CONDITIONAL_CLEAR_REJECTED', kv_lc_sav

# R46-3: Passing P<tag> as OUT_FILE on ACTION=SUBMIT_WORKER is rejected BEFORE fopen
# and leaves P<tag>'s existing recovery records 100% intact (not truncated)!
p_before = open(f_plog79).read()
assert p_before == 'PJOB=123456/BENCH/B999100001\n', p_before
run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
          'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
          'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
          f'MBRD0100_FILE={f_ok_pmbrd}', f'OUT_FILE={f_plog79}',
          f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=1)
assert open(f_plog79).read() == p_before

# --- Round 48 Regressions (Items 1-3) ---
# R48-1a: First-worker CPF1338 (successful C guard clear -> OWN_UNRESOLVED=NONE,
# count=0) after PREPARE already used BMP<tag>: recovery OWN_READ runs via BMR<tag>
# and rollback_owned cleanly retires P<tag>, T<tag>, and newly created resources!
os82 = MockOS400()
os82.sbm_fail_at = 1
rc82, out82 = run_rexx(os82, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9998')
assert rc82 == 8, out82
assert any('QTEMP/BMR9998' in c for c in os82.cmd_log), os82.cmd_log
assert ('BMSUITE', 'BMWRKT', 'P9998') not in os82.files
assert ('BMSUITE', 'BMWRKT', 'T9998') not in os82.files
assert ('BMSUITE', 'SBSA', '*SBSD') not in os82.objs

# R48-1b: First worker submitted + logged + backup committed (count=1, UNRESOLVED=NONE)
# + primary write fails -> l_w_sub=0, recovery OWN_READ recovers backup with count=1 <> 0,
# sets l_unres_sbm=1, and preserves P<tag>/T<tag>/manifest for RECONCILE!
os83 = MockOS400()
assert run_rexx(os83, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9986')[0] == 0
assert run_rexx(os83, 'BMSUITE V3R2M0 START SBSA 2048 1 *NONE 9987')[0] == 0
os83.queue_held[('BMSUITE', 'SBSA')] = True
os83.fail_post_submit_pri = True
rc83, out83 = run_rexx(os83, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9988')
assert rc83 == 8, out83
os83.fail_post_submit_pri = False
assert ('BMSUITE', 'BMWRKT', 'P9988') in os83.files
assert ('BMSUITE', 'BMWRKT', 'T9988') in os83.files
for qj_k in list(os83.job_status.keys()):
    os83.job_status[qj_k] = '*OUTQ'
os83.queue_jobs[('BMSUITE', 'SBSA')] = []
os83.queue_held[('BMSUITE', 'SBSA')] = False
assert run_rexx(os83, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9989')[0] == 0

# R49-1 + R50-1: 253-byte host OWN_FILE path (omitted OWN_BAK -> 257-byte .bak):
# (a) symlink OUT_FILE -> existing .bak rejected before fopen (.bak intact),
# (b) hardlink OUT_FILE -> existing .bak rejected via 264-byte stat alias check (.bak intact),
# (c) dangling symlink OUT_FILE -> absent .bak rejected before fopen (.bak NOT created)!
long_dir = os.path.join(tmp, 'r49_long')
os.makedirs(long_dir, exist_ok=True)
pad_n = 253 - len(long_dir) - 1 - 4
assert pad_n > 0
f_long_own = os.path.join(long_dir, ('x' * pad_n) + '.dat')
assert len(f_long_own) == 253
f_long_bak = f_long_own + '.bak'
with open(f_long_own, 'w') as fp_lo:
    fp_lo.write(open(f_own79).read())
bak_orig = open(f_bak79).read()
with open(f_long_bak, 'w') as fp_lb:
    fp_lb.write(bak_orig)
f_short_out = os.path.join(tmp, 'r49_out.lnk')
os.symlink(f_long_bak, f_short_out)
run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={f_long_own}',
          f'OUT_FILE={f_short_out}'], expect_rc=1)
assert open(f_long_bak).read() == bak_orig
f_hard_out = os.path.join(tmp, 'r50_out.hlnk')
os.link(f_long_bak, f_hard_out)
run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={f_long_own}',
          f'OUT_FILE={f_hard_out}'], expect_rc=1)
assert open(f_long_bak).read() == bak_orig
os.unlink(f_hard_out)
os.unlink(f_long_bak)
assert not os.path.exists(f_long_bak)
run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={f_long_own}',
          f'OUT_FILE={f_short_out}'], expect_rc=1)
assert not os.path.exists(f_long_bak)

# R51-1: Absent derived backup with alternate parent spelling (state/./own.bak vs
# state/own.bak) is rejected BEFORE fopen and absent .bak is NOT created!
st_dir = os.path.join(tmp, 'r51_state')
os.makedirs(st_dir, exist_ok=True)
f_st_own = os.path.join(st_dir, 'own')
f_st_bak = f_st_own + '.bak'
f_st_dot_bak = os.path.join(st_dir, '.', 'own.bak')
with open(f_st_own, 'w') as fp_so:
    fp_so.write(open(f_own79).read())
assert not os.path.exists(f_st_bak)
run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={f_st_own}',
          f'OUT_FILE={f_st_dot_bak}'], expect_rc=1)
assert not os.path.exists(f_st_bak)

# R52-1: Protected derived backup <own>.bak is a dangling symlink pointing to an
# absent OUT_FILE target -> rejected BEFORE fopen and target remains absent!
f_d_tgt = os.path.join(st_dir, 'dangling_out.txt')
assert not os.path.exists(f_d_tgt)
os.symlink(f_d_tgt, f_st_bak)
run_pool(['ACTION=OWN_READ', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'OWN_FILE={f_st_own}',
          f'OUT_FILE={f_d_tgt}'], expect_rc=1)
assert not os.path.exists(f_d_tgt)
os.unlink(f_st_bak)

# R53-1: APPEND_PJOB and SYNC_PJOB_LOG with symlink PJOB_LOG (no OUT_FILE) are
# rejected and leave the symlink target 100% untouched!
f_p_tgt = os.path.join(st_dir, 'p_sym_target.txt')
f_p_lnk = os.path.join(st_dir, 'p_sym_link.txt')
with open(f_p_tgt, 'w') as fp_pt:
    fp_pt.write('KEEP_ME_INTACT\n')
os.symlink(f_p_tgt, f_p_lnk)
run_pool(['ACTION=APPEND_PJOB', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'PJOB_LOG={f_p_lnk}', 'PJOB_MBR=P9991',
          f'MBRD0100_FILE={f_ok_pmbrd}',
          'ADD_PJOB=123456/BENCH/B999100002'], expect_rc=1)
assert open(f_p_tgt).read() == 'KEEP_ME_INTACT\n'
run_pool(['ACTION=SYNC_PJOB_LOG', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
          'POOL_SBSLIB=BMSUITE', f'PJOB_LOG={f_p_lnk}', 'PJOB_MBR=P9991',
          f'MBRD0100_FILE={f_ok_pmbrd}',
          'DEL_PJOB=123456/BENCH/B999100001'], expect_rc=1)
assert open(f_p_tgt).read() == 'KEEP_ME_INTACT\n'
os.unlink(f_p_lnk)

# R54-1: SUBMIT_WORKER with CPC1221_FILE as a symlink is rejected in Stage 1
# without changing manifest, P<tag>, or the symlink target!
f_cpc_tgt = os.path.join(st_dir, 'cpc_sym_tgt.txt')
f_cpc_lnk = os.path.join(st_dir, 'cpc_sym_lnk.txt')
with open(f_cpc_tgt, 'w') as fp_ct:
    fp_ct.write('223456/BENCH/B999100002\n')
os.symlink(f_cpc_tgt, f_cpc_lnk)
kv_csym = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                    'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                    'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
                    'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                    f'MBRD0100_FILE={f_ok_pmbrd}', f'CPC1221_FILE={f_cpc_lnk}',
                    f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=1)
assert kv_csym['SUBMIT_STAGE'] == 'PRE_SUBMIT', kv_csym
assert kv_csym['SUBMIT_STATUS'] == 'PRE_SUBMIT_FAILED', kv_csym
assert kv_csym['REJECT_REASON'] == 'INVALID_CPC1221_FIXTURE', kv_csym
assert open(f_cpc_tgt).read() == '223456/BENCH/B999100002\n'
assert open(f_plog79).read() == p_before
os.unlink(f_cpc_lnk)

# R55-1 + R56-1: Malformed CPC1221_FILE (65 entries, overlong line, embedded NUL)
# is rejected in Stage 1 BEFORE saving OWN_UNRESOLVED: OWN_FILE, OWN_BAK, P<tag>,
# and CPC1221_FILE remain byte-for-byte unchanged, and a corrected retry succeeds!
f_cpc_bad = os.path.join(st_dir, 'cpc_bad.txt')
own_snap_56 = open(f_own79, 'rb').read()
bak_snap_56 = open(f_bak79, 'rb').read()
cpc_65_bytes = (''.join(
    [f'{300000 + i}/BENCH/B9991{i:05d}\n' for i in range(1, 64)] +
    ['300064/BENCH/B999100002\n', '300065/BENCH/B999100065\n']
)).encode('ascii')
for tag_56, payload_56 in [
    ('overflow_65', cpc_65_bytes),
    ('overlong',    (b'300002/BENCH/' + b'X' * 70 + b'\n')),
    ('embed_nul',   b'300002/BENCH/B999100002\x00TRAILING\n'),
]:
    with open(f_cpc_bad, 'wb') as fp_b:
        fp_b.write(payload_56)
    kv_c56 = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                       'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                       'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
                       'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                       f'MBRD0100_FILE={f_ok_pmbrd}', f'CPC1221_FILE={f_cpc_bad}',
                       f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=1)
    assert kv_c56['SUBMIT_STAGE'] == 'PRE_SUBMIT', (tag_56, kv_c56)
    assert kv_c56['SUBMIT_STATUS'] == 'PRE_SUBMIT_FAILED', (tag_56, kv_c56)
    assert kv_c56['REJECT_REASON'] == 'INVALID_CPC1221_FIXTURE', (tag_56, kv_c56)
    assert open(f_own79, 'rb').read() == own_snap_56, tag_56
    assert open(f_bak79, 'rb').read() == bak_snap_56, tag_56
    assert open(f_plog79).read() == p_before, tag_56
    assert open(f_cpc_bad, 'rb').read() == payload_56, tag_56
# R57-1(a): SUBMIT_ERR=CPF1338 with malformed CPC1221_FILE still fails in Stage 1
# with both manifests byte-for-byte unchanged!
kv_c57a = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                    'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                    'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
                    'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                    f'MBRD0100_FILE={f_ok_pmbrd}', f'CPC1221_FILE={f_cpc_bad}',
                    'SUBMIT_ERR=CPF1338',
                    f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=1)
assert kv_c57a['SUBMIT_STAGE'] == 'PRE_SUBMIT', kv_c57a
assert kv_c57a['REJECT_REASON'] == 'INVALID_CPC1221_FIXTURE', kv_c57a
assert open(f_own79, 'rb').read() == own_snap_56
assert open(f_bak79, 'rb').read() == bak_snap_56
# R57-1(b): Missing explicit CPC1221_FILE fails in Stage 1 with manifests untouched!
f_cpc_miss = os.path.join(st_dir, 'cpc_missing_r57.txt')
assert not os.path.exists(f_cpc_miss)
kv_c57b = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                    'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                    'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
                    'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                    f'MBRD0100_FILE={f_ok_pmbrd}', f'CPC1221_FILE={f_cpc_miss}',
                    f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=1)
assert kv_c57b['SUBMIT_STAGE'] == 'PRE_SUBMIT', kv_c57b
assert kv_c57b['REJECT_REASON'] == 'INVALID_CPC1221_FIXTURE', kv_c57b
assert open(f_own79, 'rb').read() == own_snap_56
assert open(f_bak79, 'rb').read() == bak_snap_56
# R58-1: Empty or space-only CPC1221_FILE (with or without SUBMIT_ERR=CPF1338)
# fails in Stage 1 with INVALID_CPC1221_FIXTURE and manifests/P<tag> untouched!
for tag_58, cpc_arg_58, err_args_58 in [
    ('empty',     'CPC1221_FILE=',        []),
    ('spaces',    'CPC1221_FILE=   ',     []),
    ('tab',       'CPC1221_FILE=\t',      []),
    ('vtab',      'CPC1221_FILE=\x0b',    []),
    ('ff',        'CPC1221_FILE=\x0c',    []),
    ('empty_cpf', 'CPC1221_FILE=',        ['SUBMIT_ERR=CPF1338']),
    ('sp_cpf',    'CPC1221_FILE=   ',     ['SUBMIT_ERR=CPF1338']),
    ('tab_cpf',   'CPC1221_FILE=\t',      ['SUBMIT_ERR=CPF1338']),
    ('vtab_cpf',  'CPC1221_FILE=\x0b',    ['SUBMIT_ERR=CPF1338']),
    ('ff_cpf',    'CPC1221_FILE=\x0c',    ['SUBMIT_ERR=CPF1338']),
]:
    kv_c58 = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                       'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                       'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
                       'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                       f'MBRD0100_FILE={f_ok_pmbrd}', cpc_arg_58,
                       f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'] + err_args_58,
                      expect_rc=1)
    assert kv_c58['SUBMIT_STAGE'] == 'PRE_SUBMIT', (tag_58, kv_c58)
    assert kv_c58['SUBMIT_STATUS'] == 'PRE_SUBMIT_FAILED', (tag_58, kv_c58)
    assert kv_c58['REJECT_REASON'] == 'INVALID_CPC1221_FIXTURE', (tag_58, kv_c58)
    assert open(f_own79, 'rb').read() == own_snap_56, tag_58
    assert open(f_bak79, 'rb').read() == bak_snap_56, tag_58
    assert open(f_plog79).read() == p_before, tag_58
# R60-1(a): Repeated CPC1221_FILE= followed by valid CPC1221_FILE=<valid> is
# rejected via sticky cpc1221_file_invalid with manifests/P<tag> untouched!
with open(f_cpc_bad, 'w') as fp_v60:
    fp_v60.write('300002/BENCH/B999100002\n')
kv_rep60 = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                     'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                     'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
                     'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                     f'MBRD0100_FILE={f_ok_pmbrd}', 'CPC1221_FILE=',
                     f'CPC1221_FILE={f_cpc_bad}',
                     f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=1)
assert kv_rep60['SUBMIT_STAGE'] == 'PRE_SUBMIT', kv_rep60
assert kv_rep60['REJECT_REASON'] == 'INVALID_CPC1221_FIXTURE', kv_rep60
assert open(f_own79, 'rb').read() == own_snap_56
assert open(f_bak79, 'rb').read() == bak_snap_56
assert open(f_plog79).read() == p_before
# R60-1(b): FIFO passed as CPC1221_FILE is rejected non-blocking via lstat+S_ISREG!
f_cpc_fifo = os.path.join(st_dir, 'cpc_r60.fifo')
os.mkfifo(f_cpc_fifo)
try:
    kv_f60 = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                       'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                       'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
                       'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                       f'MBRD0100_FILE={f_ok_pmbrd}', f'CPC1221_FILE={f_cpc_fifo}',
                       f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=1)
    assert kv_f60['SUBMIT_STAGE'] == 'PRE_SUBMIT', kv_f60
    assert kv_f60['REJECT_REASON'] == 'INVALID_CPC1221_FIXTURE', kv_f60
    assert open(f_own79, 'rb').read() == own_snap_56
    assert open(f_bak79, 'rb').read() == bak_snap_56
    assert open(f_plog79).read() == p_before
finally:
    os.unlink(f_cpc_fifo)
# R61-1: RELEASE= or RELEASE=   followed by RELEASE=V3R2M0 is rejected via
# sticky release_set/release_invalid with manifests and P<tag> untouched!
for tag_61, rel1_61 in [('empty_rel', 'RELEASE='), ('space_rel', 'RELEASE=   ')]:
    kv_r61 = run_pool(['ACTION=SUBMIT_WORKER', rel1_61, 'RELEASE=V3R2M0',
                       'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
                       'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                       'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
                       'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                       f'MBRD0100_FILE={f_ok_pmbrd}', f'CPC1221_FILE={f_cpc_bad}',
                       f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=1)
    assert kv_r61['SUBMIT_STAGE'] == 'PRE_SUBMIT', (tag_61, kv_r61)
    assert kv_r61['SUBMIT_STATUS'] == 'PRE_SUBMIT_FAILED', (tag_61, kv_r61)
    assert kv_r61['REJECT_REASON'] == 'UNSUPPORTED_RELEASE', (tag_61, kv_r61)
    assert open(f_own79, 'rb').read() == own_snap_56, tag_61
    assert open(f_bak79, 'rb').read() == bak_snap_56, tag_61
    assert open(f_plog79).read() == p_before, tag_61
# Corrected retry succeeds cleanly right afterward!
with open(f_cpc_bad, 'w') as fp_ok2:
    fp_ok2.write('300002/BENCH/B999100002\n')
kv_ok2 = run_pool(['ACTION=SUBMIT_WORKER', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA',
                   'POOL_SBSLIB=BMSUITE', 'POOL_REQ_KB=2048', 'ACTLVL_REQ=2',
                   'WORKER_PGM=BMWORK', 'WRK_IDX=2', 'RUN_TAG=9991',
                   'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
                   f'MBRD0100_FILE={f_ok_pmbrd}', f'CPC1221_FILE={f_cpc_bad}',
                   f'OWN_FILE={f_own79}', f'OWN_BAK={f_bak79}'], expect_rc=0)
assert kv_ok2['CAPTURED_QJOB'] == '300002/BENCH/B999100002', kv_ok2
p_before = open(f_plog79).read()

# R48-3: Host OWN_SAVE with omitted OWN_BAK where derived <OWN_FILE>.bak symlinks to
# OWN_FILE or equals PJOB_LOG is rejected BEFORE writing!
f_sym_own = os.path.join(tmp, 'r48_sym_own.dat')
f_sym_bak = f_sym_own + '.bak'
with open(f_sym_own, 'w') as fp_s:
    fp_s.write(open(f_own79).read())
os.symlink(f_sym_own, f_sym_bak)
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
          f'OWN_FILE={f_sym_own}', 'SET_UNRESOLVED=B999100002'], expect_rc=1)
os.unlink(f_sym_bak)
os.symlink(f_plog79, f_sym_bak)
run_pool(['ACTION=OWN_SAVE', 'RELEASE=V3R2M0', 'POOL_SBS=SBSA', 'POOL_SBSLIB=BMSUITE',
          f'OWN_FILE={f_sym_own}', 'SET_UNRESOLVED=NONE', 'RUN_TAG=9991',
          'EXPECT_JOB=B999100002', f'PJOB_LOG={f_plog79}', 'PJOB_MBR=P9991',
          f'MBRD0100_FILE={f_ok_pmbrd}'], expect_rc=1)
assert open(f_plog79).read() == p_before

ent_mbad = os.path.join(tmp, 'r30_ent_mbad.txt')
with open(ent_mbad, 'w') as f:
    f.write("JOB QUEUE ENTRIES\n"
            "  10  BMPOOL  BMSUITE  *NOMAX  MAXPTY5=*NOMAX\n"
            "ROUTING ENTRIES\n"
            "  9999  QCMD  QSYS  *ANY  2  BMPOOL  BMSUITE  *NOMAX\n"
            "  GARBAGE_ROW_BEFORE_COMM\n"
            "COMMUNICATIONS ENTRIES\n"
            "  *ALL  *ANY  QCMN  QSYS\n")
kv_mb = run_pool(['ACTION=INSPECT_SBS', 'RELEASE=V3R2M0', 'POOL_SBS=BMPOOL',
                  'POOL_SBSLIB=BMSUITE', f'SBSI0100_FILE={f_sbs_ok}',
                  f'SBS_ENTRIES_FILE={ent_mbad}', 'OWNER_VERIFIED=YES',
                  'POOL_REQ_KB=2048', 'ACTLVL_REQ=2'], expect_rc=1)
assert kv_mb['SBS_REUSE_SAFE'] == 'NO', kv_mb

# R30-2: Incomplete W member (partial lines, no BMPOOL_END=1) with matching
# ADDPFM TEXT('BMPOOL WRKW ...') is recovered by RECONCILE as INCOMPLETE_WORKER_RECORD
# and retired along with pending job + BMWRKT, unblocking STOP/CLEANUP!
# Meanwhile a conflicting/foreign-text incomplete W member STILL fails closed!
os73 = MockOS400()
assert run_rexx(os73, 'BMSUITE V3R2M0 SETUP SBSA 2048 1 *NONE 9930')[0] == 0
assert run_rexx(os73, 'BMSUITE V3R2M0 START SBSA 2048 1 *NONE 9931')[0] == 0
os73.queue_held[('BMSUITE', 'SBSA')] = True
rc73r, out73r = run_rexx(os73, 'BMSUITE V3R2M0 RUN SBSA 2048 1 BMWORK 9932')
assert rc73r == 8, out73r
qj73 = next(iter(os73.job_status.keys()))
sjob73 = qj73.split('/')[-1]
w73 = os73.path_for('BMSUITE', 'BMWRKW', 'W993200001')
with open(w73, 'w') as f:
    f.write(f"BENCH_VER=1.0\nWORKER_JOB={qj73}\n")
os73.files[('BMSUITE', 'BMWRKW', 'W993200001')] = w73
os73.job_status[qj73] = '*OUTQ'
os73.queue_jobs[('BMSUITE', 'SBSA')] = []
os73.queue_held[('BMSUITE', 'SBSA')] = False
# First: foreign/missing member text MUST fail closed!
os73.mbr_text[('BMSUITE', 'BMWRKW', 'W993200001')] = 'FOREIGN TEXT'
rc73f, out73f = run_rexx(os73, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9933')
assert rc73f == 8 and ('BMSUITE', 'BMWRKW', 'W993200001') in os73.files, out73f
# Second: matching BMPOOL WRKW member text recovers cleanly and unblocks STOP/CLEANUP!
os73.mbr_text[('BMSUITE', 'BMWRKW', 'W993200001')] = f'BMPOOL WRKW BMSUITE/SBSA {sjob73}'
rc73ok, out73ok = run_rexx(os73, 'BMSUITE V3R2M0 RECONCILE SBSA 2048 1 *NONE 9934')
assert rc73ok == 0 and any('INCOMPLETE_WORKER_RECORD' in l for l in out73ok), out73ok
assert ('BMSUITE', 'BMWRKW', 'W993200001') not in os73.files
assert ('BMSUITE', 'BMWRKT', 'T9932') not in os73.files
assert run_rexx(os73, 'BMSUITE V3R2M0 STOP SBSA 2048 1 *NONE 9935')[0] == 0
assert run_rexx(os73, 'BMSUITE V3R2M0 CLEANUP SBSA 2048 1 *NONE 9936')[0] == 0

# R30-4: DSPSBSD failure + DLTF QTEMP/BE<run_tag> failure reports BOTH error codes
# and the retained QTEMP file name!
os74 = MockOS400()
assert run_rexx(os74, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9940')[0] == 0
os74.fail_on['DSPSBSD'] = lambda c: 'CPF1601'
os74.fail_on['DLTF'] = lambda c: 'CPF2125' if 'QTEMP/BE9941' in c else None
rc74, out74 = run_rexx(os74, 'BMSUITE V3R2M0 SETUP SBSA 2048 2 *NONE 9941')
assert rc74 == 8, out74
assert any('DSPSBSD FAILED MSGID=CPF1601' in l for l in out74), out74
assert any('DLTF QTEMP/BE9941 FAILED MSGID=CPF2125' in l for l in out74), out74

print("All BMPOOL C fixture + case-folding REXX/400 lifecycle tests passed")
PY

# 5. Verify BMPOOL aborts via signal on closed stdout (matching BMHELLO/BMDISC).
abort_rc=0
(ulimit -c 0 2>/dev/null || :; "$tmp/bmpool" ACTION=PLAN RELEASE=V3R2M0 >&-) \
    2>/dev/null || abort_rc=$?
if [ "$abort_rc" -le 128 ]; then
    echo "expected BMPOOL to abort via signal on closed stdout (got rc=$abort_rc)" >&2
    exit 1
fi

echo 'Portable suite private-pool tests passed (live OS/400 target execution separate)'
