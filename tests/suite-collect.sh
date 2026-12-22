#!/bin/sh
# Host-side C89 build, static REXX, and binary fixture tests for BMCOL.
# Live OS/400 target execution of BMCOL is qualified separately on target.
set -eu

tmp=$(mktemp -d)
trap 'chmod -R u+w "$tmp" 2>/dev/null || :; rm -rf "$tmp"' EXIT HUP INT TERM

for path in suite/c/BMCOL.H suite/c/BMCOL.C suite/rexx/BMCOL.REX \
            suite/rexx/BMBUILD.REX suite/README.md; do
    test -f "$path" || {
        echo "missing collector suite file: $path" >&2
        exit 1
    }
done

# 1. Strict ANSI C89 compilation (host + __OS400__ + MATRMD + IBM037 + embed).
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic-errors \
    -Wshadow -Wconversion -I suite/c \
    -o "$tmp/bmcol" suite/c/BMCOL.C
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic-errors \
    -Wno-unknown-pragmas -D__OS400__ -fsyntax-only suite/c/BMCOL.C
printf '#define _C2_MH_ESCAPE 0\n#define _CTLA_HANDLE 0\n' > "$tmp/except.h"
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic-errors \
    -Wno-unknown-pragmas -D__OS400__ -DBMCOL_ENABLE_MATRMD \
    -I tests/native-counters -I "$tmp" -fsyntax-only suite/c/BMCOL.C
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic-errors \
    -Wno-format -fexec-charset=IBM037 -I suite/c -fsyntax-only suite/c/BMCOL.C

cat > "$tmp/caller.c" <<'EOF'
#include <assert.h>
#include <string.h>
#include "BMCOL.H"
int main(void)
{
    struct bmcol_obs a;
    struct bmcol_obs b;
    struct bmcol_interval iv;

    assert(strcmp(BMCOL_IFACE_VER, "1.0") == 0);
    assert(strcmp(bmcol_phase_str(BMCOL_PHASE_TIMED_WORK), "TIMED_WORK") == 0);
    assert(strcmp(bmcol_scope_str(BMCOL_SCOPE_POOL), "POOL_SCOPED") == 0);
    assert(strcmp(bmcol_scope_str(BMCOL_SCOPE_SYSTEM_WIDE),
                  "SYSTEM_WIDE_ALL_JOBS") == 0);

    memset(&a, 0, sizeof(a));
    memset(&b, 0, sizeof(b));
    a.ts_start_valid = 1; a.ts_start_ms.lo = 1000UL;
    a.ts_end_valid = 1;   a.ts_end_ms.lo = 1000UL;
    b.ts_start_valid = 1; b.ts_start_ms.lo = 1000UL;
    b.ts_end_valid = 1;   b.ts_end_ms.lo = 1000UL;
    bmcol_compute_interval(BMCOL_PHASE_SETUP, &a, &b, &iv);
    assert(iv.interval_status == BMCOL_STAT_INVALID_INTERVAL);

    /* Bounds check: unit_count=33 (> BMCOL_MAX_DEV_UNITS) -> MALFORMED. */
    b.ts_start_ms.lo = 2000UL;
    b.ts_end_ms.lo = 2000UL;
    a.overhead_valid = 1; b.overhead_valid = 1;
    a.dev.status = BMCOL_STAT_OK;
    b.dev.status = BMCOL_STAT_OK;
    a.dev.unit_count = BMCOL_MAX_DEV_UNITS + 1U;
    b.dev.unit_count = BMCOL_MAX_DEV_UNITS + 1U;
    bmcol_compute_interval(BMCOL_PHASE_TIMED_WORK, &a, &b, &iv);
    assert(iv.dev_status == BMCOL_STAT_MALFORMED);
    assert(iv.dev_unit_count == 0U);
    return 0;
}
EOF
${CC:-cc} -std=c89 -Wall -Wextra -Werror -pedantic-errors -DBMCOL_NO_MAIN \
    -I suite/c -o "$tmp/caller" "$tmp/caller.c" -x c suite/c/BMCOL.C
"$tmp/caller"

if grep -Eq 'QSYSINC|long[[:space:]]+long|//|<stdint\.h>|<stdbool\.h>|<inttypes\.h>' \
        suite/c/BMCOL.C suite/c/BMCOL.H; then
    echo "BMCOL contains disallowed QSYSINC, C99 header, long long, or // comment" >&2
    exit 1
fi

# 2. Source width (<=100 cols, no tabs) and EBCDIC/CCSID-invariant REXX checks.
awk '
  /\t/ { print FILENAME ":" FNR ": tab in portable source"; bad=1 }
  length($0) > 100 {
    print FILENAME ":" FNR ": exceeds portable source width"; bad=1
  }
  END { exit bad }
' suite/c/BMCOL.H suite/c/BMCOL.C suite/rexx/BMCOL.REX suite/rexx/BMBUILD.REX

awk '
  /[][\\|$#@{}!^~`]/ {
    print FILENAME ":" FNR ": CCSID-variant character in REXX"; bad=1
  }
  /exit[[:space:]]+rc([^0-9A-Za-z_]|$)/ {
    print FILENAME ":" FNR ": non-numeric exit rc in REXX"; bad=1
  }
  END { exit bad }
' suite/rexx/BMCOL.REX suite/rexx/BMBUILD.REX

# 3. Static checks for BMCOL.REX, BMBUILD.REX, and suite/README.md docs.
grep -q 'lib = strip(lib)' suite/rexx/BMCOL.REX
grep -q 'mode = strip(mode)' suite/rexx/BMCOL.REX
grep -q 'phase = strip(phase)' suite/rexx/BMCOL.REX
grep -q 'state_file = strip(state_file)' suite/rexx/BMCOL.REX
grep -q 'extra = strip(extra)' suite/rexx/BMCOL.REX
grep -q "if extra <> '' then do" suite/rexx/BMCOL.REX
grep -q "digits = '0123456789'" suite/rexx/BMCOL.REX
grep -q 'verify(pool_id, digits)' suite/rexx/BMCOL.REX
grep -q "mode <> 'DESCRIBE' & mode <> 'BEGIN' & mode <> 'END'" suite/rexx/BMCOL.REX
grep -q 'STATE_FILE=' suite/rexx/BMCOL.REX
grep -q 'BEGIN_DONE_MS=' suite/rexx/BMCOL.REX
grep -q 'verify(begin_done, digits)' suite/rexx/BMCOL.REX
grep -q 'CHKOBJ OBJ(.lib./BMCOL) OBJTYPE(\*PGM)' suite/rexx/BMCOL.REX
grep -q 'CALL PGM(.lib./BMCOL) PARM(' suite/rexx/BMCOL.REX
grep -q 'COLLECTOR STATUS=FAILED' suite/rexx/BMCOL.REX
grep -q 'COLLECTOR STATUS=SUCCESS' suite/rexx/BMCOL.REX
grep -q 'DEFINE(BMCOL_ENABLE_MATRMD)' suite/rexx/BMBUILD.REX
grep -q 'ADDPFM FILE(BMSUITE/QCSRC) MBR(BMCOL) SRCTYPE(C)' suite/README.md
grep -q 'ADDPFM FILE(BMSUITE/QREXSRC) MBR(BMCOL) SRCTYPE(REXX)' suite/README.md
grep -q 'put suite/c/BMCOL.C BMSUITE/QCSRC.BMCOL' suite/README.md
grep -q 'put suite/rexx/BMCOL.REX /QSYS.LIB/BMSUITE.LIB/QREXSRC.FILE/BMCOL.MBR' suite/README.md
grep -q 'BMCOL_ENABLE_MATRMD\|MATRMD' suite/README.md
if grep -q 'datatype(' suite/rexx/BMCOL.REX; then
    echo "BMCOL.REX must use verify(..., digits) rather than signed datatype('W')" >&2
    exit 1
fi

awk '
  /CHKOBJ OBJ\(.*QCSRC\) OBJTYPE\(\*FILE\) MBR\(BMCOL\)/ {
    src_chk = NR; state = "src_chk"
  }
  /CHKOBJ OBJ\(.*BMCOL\) OBJTYPE\(\*PGM\)/ {
    if (!compile) {
      pre_chk = NR; state = "pre_chk"
    } else {
      post_chk = NR; state = "post_chk"
    }
  }
  /DLTPGM PGM\(.*BMCOL\)/ && state == "pre_chk" {
    dlt = NR; state = "dlt"
  }
  /rc <> .CPF9801./ && state == "dlt_done" {
    notfound_guard = NR; state = "notfound_guard"
  }
  /CRTBNDC PGM\(.*BMCOL\)/ {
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
  /BUILD OBJECT=.*\/BMCOL TYPE=\*PGM/ { obj_out = NR }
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
      print "BMBUILD.REX failed static BMCOL guard/order verification" > "/dev/stderr"
      exit 1
    }
  }
' suite/rexx/BMBUILD.REX

# 4. Binary fixture tests covering all 5 SUITE acceptance criteria + Round 3 fixes.
python3 - "$tmp/bmcol" "$tmp" <<'PY'
import os
import stat
import struct
import subprocess
import sys

bmcol = sys.argv[1]
tmp = sys.argv[2]

def pad(s, n):
    return s.encode('ascii').ljust(n, b' ')[:n]

def make_ssts0200(bytes_avail=68, bytes_ret=68, cpu_tenths=254,
                  sys_name="AS400SYS", elapsed="000100", actual_len=None):
    size = max(bytes_ret, 68) if actual_len is None else actual_len
    buf = bytearray(max(size, 68))
    struct.pack_into('>II', buf, 0, bytes_avail, bytes_ret)
    buf[16:24] = pad(sys_name, 8)
    buf[24:30] = elapsed.encode('ascii')[:6]
    struct.pack_into('>I', buf, 32, cpu_tenths & 0xFFFFFFFF)
    return bytes(buf[:size])

def make_pool(pool_id, size_kb, actlvl, pool_name, sbs="", sbslib="",
              paging="*FIXED", db_faults=0, db_pages=0,
              nondb_faults=0, nondb_pages=0, stride=84, size_long=0):
    e = bytearray(stride)
    struct.pack_into('>IIIIIIII', e, 0,
                     pool_id & 0xFFFFFFFF, size_kb & 0xFFFFFFFF, 0,
                     actlvl & 0xFFFFFFFF, db_faults & 0xFFFFFFFF,
                     db_pages & 0xFFFFFFFF, nondb_faults & 0xFFFFFFFF,
                     nondb_pages & 0xFFFFFFFF)
    e[44:54] = pad(pool_name, 10)
    e[54:64] = pad(sbs, 10)
    e[64:74] = pad(sbslib, 10)
    e[74:84] = pad(paging, 10)
    if stride >= 96:
        struct.pack_into('>Q', e, 88, size_long)
    return bytes(e)

def make_ssts0300(pools, sys_name="AS400SYS", elapsed="000100",
                  off_pools=44, stride=84, bytes_avail=None,
                  bytes_ret=None, num_pools_hdr=None, actual_len=None):
    total_len = off_pools + len(pools) * stride
    if bytes_avail is None:
        bytes_avail = total_len
    if bytes_ret is None:
        bytes_ret = total_len
    if num_pools_hdr is None:
        num_pools_hdr = len(pools)
    buf = bytearray(max(total_len, 44))
    struct.pack_into('>II', buf, 0, bytes_avail, bytes_ret)
    buf[16:24] = pad(sys_name, 8)
    buf[24:30] = elapsed.encode('ascii')[:6]
    struct.pack_into('>III', buf, 32, num_pools_hdr, off_pools, stride)
    for i, p in enumerate(pools):
        pos = off_pools + i * stride
        buf[pos:pos + len(p)] = p
    if actual_len is not None:
        return bytes(buf[:actual_len])
    return bytes(buf[:total_len])

# Official IBM i MATRMD Option 0x12 receiver layout:
# Header: 0..3 Bytes_Prov, 4..7 Bytes_Avail, 16..17 Num_ASP,
#   18..19 Num_Alloc, 20..21 Num_Unalloc, 22..23 Reserved (0),
#   44..47 Info_Offset (240), 48..49 Num_Mirror_Pairs,
#   78..79 Num_Additional_Multipath.
# Unit (208B): 0..3 Disk_Type, 4..7 Disk_Model, 8..9 Unit_Num,
#   22 Logical_Mirror_Status (0x80=mirrored, 0x40=protected, 0x20=reported),
#   70..79 IOP_Name, 122..131 Serial_Num, 132..141 Resource_Name,
#   144..147 Blocks_To, 148..151 Blocks_From,
#   152..155 Blocks_To_Req, 156..159 Blocks_From_Req,
#   184..198 Extended_Serial, 201 Mirror_Subunit.
def make_matrmd_unit(unit_num, disk_type, disk_model, iop_name, serial,
                     resource_name, rreq, wreq, rblk, wblk, mstat=0xE0,
                     ext_serial="", subunit=0x40):
    u = bytearray(208)
    u[0:4] = pad(disk_type, 4)
    u[4:8] = pad(disk_model, 4)
    struct.pack_into('>H', u, 8, unit_num)
    u[22] = mstat & 0xFF
    # Populate realistic non-zero capacity bytes at 24..39 to ensure decoder
    # does NOT read serial/address from capacity offsets!
    u[24:40] = b'\x00\x00\x00\x00\x00\x10\x00\x00' * 2
    # Populate constant non-zero bytes at 64..79 (flags/blocksize/IOP)
    struct.pack_into('>HH', u, 64, 0x1234, 0x0200)
    u[70:80] = pad(iop_name, 10)
    u[122:132] = pad(serial, 10)
    u[132:142] = pad(resource_name, 10)
    struct.pack_into('>IIII', u, 144,
                     rblk & 0xFFFFFFFF, wblk & 0xFFFFFFFF,
                     rreq & 0xFFFFFFFF, wreq & 0xFFFFFFFF)
    u[184:199] = pad(ext_serial, 15)
    u[201] = subunit & 0xFF
    return bytes(u)

def make_matrmd(units, n_asp=1, n_alloc=0, n_unalloc=0, n_mirror=0, n_add_mp=0,
                info_offset=240, bytes_prov=None, bytes_used=None,
                actual_len=None):
    total = info_offset + len(units) * 208
    if bytes_prov is None:
        bytes_prov = total
    if bytes_used is None:
        bytes_used = total
    buf = bytearray(max(total, 80))
    struct.pack_into('>II', buf, 0, bytes_prov, bytes_used)
    buf[8:16] = b'\x85\x12\x34\x56\x78\x9a\xbc\xde'
    # Byte 22..23 MUST remain 0 (reserved); mirror pairs at byte 48..49!
    struct.pack_into('>HHHH', buf, 16, n_asp, n_alloc, n_unalloc, 0)
    struct.pack_into('>I', buf, 44, info_offset)
    struct.pack_into('>H', buf, 48, n_mirror)
    struct.pack_into('>H', buf, 78, n_add_mp)
    for i, u in enumerate(units):
        pos = info_offset + i * 208
        buf[pos:pos + len(u)] = u
    if actual_len is not None:
        return bytes(buf[:actual_len])
    return bytes(buf[:total])

def write_bin(name, data):
    p = os.path.join(tmp, name)
    with open(p, 'wb') as f:
        f.write(data)
    return p

def run_col(args, expect_rc=0, cwd=None):
    res = subprocess.run([bmcol] + args, capture_output=True, text=True, cwd=cwd)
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

s3_rst_beg = write_bin('s3_rst_beg.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE', db_faults=0, nondb_faults=0),
    make_pool(2, 8192, 10, '*BASE', db_faults=0, nondb_faults=0),
    make_pool(3, 4096, 4, 'DBPOOL', sbs='DBPOOL', sbslib='BMSUITE',
              paging='*FIXED', db_faults=0, db_pages=0,
              nondb_faults=0, nondb_pages=0),
], elapsed="000000"))

s3_rst_end = write_bin('s3_rst_end.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE', db_faults=10, nondb_faults=20),
    make_pool(2, 8192, 10, '*BASE', db_faults=20, nondb_faults=30),
    make_pool(3, 4096, 4, 'DBPOOL', sbs='DBPOOL', sbslib='BMSUITE',
              paging='*FIXED', db_faults=125, db_pages=500,
              nondb_faults=25, nondb_pages=50),
], elapsed="000100"))

s2_rst_beg = write_bin('s2_rst_beg.bin', make_ssts0200(cpu_tenths=0, elapsed="000000"))
s2_rst_end = write_bin('s2_rst_end.bin', make_ssts0200(cpu_tenths=645, elapsed="000100"))

# Faithful 1072-byte AS400SYS V3R2 mirrored 4-unit receiver (byte 22=0, byte 48=2,
# byte 201 = EBCDIC 'A' 0xC1 / 'B' 0xC2 for mirrored subunits, 0x40 non-mirrored)
md_beg_bytes = make_matrmd([
    make_matrmd_unit(1, '6606', '050', 'CMB01', '10-0001A', 'DD001', 100, 50, 800, 400, subunit=0xC1),
    make_matrmd_unit(3, '6607', '050', 'CMB01', '10-0003A', 'DD003', 200, 80, 1600, 640, subunit=0xC1),
    make_matrmd_unit(1, '6606', '050', 'CMB01', '10-0001B', 'DD002', 110, 55, 880, 440, subunit=0xC2),
    make_matrmd_unit(3, '6607', '050', 'CMB01', '10-0003B', 'DD004', 210, 85, 1680, 680, subunit=0xC2),
], n_alloc=2, n_unalloc=0, n_mirror=2, n_add_mp=0)
assert len(md_beg_bytes) == 1072
md_beg = write_bin('md_beg.bin', md_beg_bytes)

# End receiver: ONLY bytes 144..159 change (bytes 64..79 identical!), swapped mirror
# order, plus 2 trailing multipath entries (byte 48=2, byte 78=2 -> 4 physical survive!).
md_end_bytes = make_matrmd([
    make_matrmd_unit(1, '6606', '050', 'CMB01', '10-0001B', 'DD002', 130, 59, 926, 469, subunit=0xC2),
    make_matrmd_unit(3, '6607', '050', 'CMB01', '10-0003B', 'DD004', 467, 85, 3729, 680, subunit=0xC2),
    make_matrmd_unit(1, '6606', '050', 'CMB01', '10-0001A', 'DD001', 100, 51, 800, 401, subunit=0xC1),
    make_matrmd_unit(3, '6607', '050', 'CMB01', '10-0003A', 'DD003', 205, 113, 1629, 2688, subunit=0xC1),
    # 2 trailing multipath entries MUST be skipped
    make_matrmd_unit(1, '6606', '050', 'CMB02', '10-0001A', 'DD001', 999, 999, 9999, 9999, subunit=0xC1),
    make_matrmd_unit(3, '6607', '050', 'CMB02', '10-0003A', 'DD003', 999, 999, 9999, 9999, subunit=0xC1),
], n_alloc=2, n_unalloc=0, n_mirror=2, n_add_mp=2)
md_end = write_bin('md_end.bin', md_end_bytes)

# --- Test 1: DESCRIBE + MATRMD_MI_EXCEPTION => DEGRADED ---
kv = run_col([
    'MODE=DESCRIBE',
    f'SSTS0300_BEGIN_FILE={s3_rst_beg}',
    f'SSTS0200_BEGIN_FILE={s2_rst_beg}',
    'MATRMD_RUNTIME_ERR=MCH3401',
], expect_rc=0)
assert kv['COL_DEV_REASON'] == 'MATRMD_MI_EXCEPTION'
assert kv['COLLECTOR_STATUS'] == 'DEGRADED'

# --- Test 2: Official IBM MATRMD 0x12 layout (byte 22=0, byte 48=2, counters 144..159) ---
kv = run_col([
    'MODE=OBSERVE', 'PHASE=TIMED_WORK',
    'POOL_SBS=DBPOOL', 'POOL_SBSLIB=BMSUITE',
    'BEGIN_START_MS=10000', 'BEGIN_END_MS=10012',
    'END_START_MS=70000', 'END_END_MS=70018',
    f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0300_END_FILE={s3_rst_end}',
    f'SSTS0200_BEGIN_FILE={s2_rst_beg}', f'SSTS0200_END_FILE={s2_rst_end}',
    f'MATRMD_BEGIN_FILE={md_beg}', f'MATRMD_END_FILE={md_end}',
], expect_rc=0)
assert kv['COLLECTOR_STATUS'] == 'OK'
assert kv['DEV_DELTA_STATUS'] == 'VALID'
assert kv['DEV_UNIT_COUNT'] == '4' and kv['DEV_MULTIPATH_SKIPPED'] == '2'
assert kv['DEV_READ_REQS'] == '282' and kv['DEV_WRITE_REQS'] == '38'
assert kv['DEV_READ_BLOCKS'] == '2124' and kv['DEV_WRITE_BLOCKS'] == '2078'

# --- Test 3: Mirror reported bit (byte 22, 0x20) clear even when 0x40 protected set! ---
md_unrep = write_bin('md_unrep.bin', make_matrmd([
    make_matrmd_unit(1, '6606', '050', 'CMB01', '10-0001A', 'DD001',
                     100, 50, 800, 400, mstat=0xC0, subunit=0xC1),
], n_alloc=1, n_unalloc=0, n_mirror=0))
kv = run_col([
    'MODE=OBSERVE', 'PHASE=TIMED_WORK',
    'POOL_SBS=DBPOOL', 'POOL_SBSLIB=BMSUITE',
    'BEGIN_MS=10000', 'END_MS=70000',
    f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0300_END_FILE={s3_rst_end}',
    f'SSTS0200_BEGIN_FILE={s2_rst_beg}', f'SSTS0200_END_FILE={s2_rst_end}',
    f'MATRMD_BEGIN_FILE={md_unrep}', f'MATRMD_END_FILE={md_unrep}',
], expect_rc=0)
assert kv['DEV_DELTA_STATUS'] == 'UNAVAILABLE'
assert kv['DEV_STATUS_REASON'] == 'CONFIGURED_UNIT_COUNTERS_UNDEFINED'
assert kv['DEV_READ_REQS'] == 'UNAVAILABLE'

# --- Test 4: Mixed-endpoint MI exception precedence (UNSUPPORTED + MI_EXCEPTION, both orders) ---
for extra_args in (
    ['MATRMD_UNSUPPORTED=1', 'MATRMD_END_RUNTIME_ERR=MCH3401'],
    ['MATRMD_UNSUPPORTED=1', 'MATRMD_BEGIN_RUNTIME_ERR=MCH3401'],
    [f'MATRMD_BEGIN_FILE={md_unrep}', 'MATRMD_END_RUNTIME_ERR=MCH3401'],
):
    kv = run_col([
        'MODE=OBSERVE', 'PHASE=TIMED_WORK',
        'POOL_SBS=DBPOOL', 'POOL_SBSLIB=BMSUITE',
        'BEGIN_MS=10000', 'END_MS=70000',
        f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0300_END_FILE={s3_rst_end}',
        f'SSTS0200_BEGIN_FILE={s2_rst_beg}', f'SSTS0200_END_FILE={s2_rst_end}',
    ] + extra_args, expect_rc=0)
    assert kv['DEV_STATUS_REASON'] == 'MATRMD_MI_EXCEPTION'
    assert kv['COLLECTOR_STATUS'] == 'DEGRADED'

# --- Test 5: Serial-only change, subunit-only change, ASP-overlap & undeclared payload ---
md_rep_ser = write_bin('md_rep_ser.bin', make_matrmd([
    make_matrmd_unit(1, '6606', '050', 'CMB01', '10-0001A', 'DD001', 100, 51, 800, 401, subunit=0xC1),
    make_matrmd_unit(3, '6607', '050', 'CMB01', '10-0003A', 'DD003', 205, 113, 1629, 2688, subunit=0xC1),
    make_matrmd_unit(1, '6606', '050', 'CMB01', '10-NEWSER', 'DD002', 130, 59, 926, 469, subunit=0xC2),
    make_matrmd_unit(3, '6607', '050', 'CMB01', '10-0003B', 'DD004', 467, 85, 3729, 680, subunit=0xC2),
], n_alloc=2, n_unalloc=0, n_mirror=2))
kv = run_col([
    'MODE=OBSERVE', 'PHASE=TIMED_WORK',
    'POOL_SBS=DBPOOL', 'POOL_SBSLIB=BMSUITE',
    'BEGIN_MS=10000', 'END_MS=70000',
    f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0300_END_FILE={s3_rst_end}',
    f'SSTS0200_BEGIN_FILE={s2_rst_beg}', f'SSTS0200_END_FILE={s2_rst_end}',
    f'MATRMD_BEGIN_FILE={md_beg}', f'MATRMD_END_FILE={md_rep_ser}',
], expect_rc=0)
assert kv['DEV_DELTA_STATUS'] == 'IDENTITY_CHANGED'
assert kv['DEV_READ_REQS'] == 'UNAVAILABLE'

# Only byte 201 (mirror subunit 0xC1 -> 0xC2) changes -> IDENTITY_CHANGED
md_sub_chg = write_bin('md_sub_chg.bin', make_matrmd([
    make_matrmd_unit(1, '6606', '050', 'CMB01', '10-0001A', 'DD001', 100, 51, 800, 401, subunit=0xC2),
    make_matrmd_unit(3, '6607', '050', 'CMB01', '10-0003A', 'DD003', 205, 113, 1629, 2688, subunit=0xC1),
    make_matrmd_unit(1, '6606', '050', 'CMB01', '10-0001B', 'DD002', 130, 59, 926, 469, subunit=0xC2),
    make_matrmd_unit(3, '6607', '050', 'CMB01', '10-0003B', 'DD004', 467, 85, 3729, 680, subunit=0xC2),
], n_alloc=2, n_unalloc=0, n_mirror=2))
kv = run_col([
    'MODE=OBSERVE', 'PHASE=TIMED_WORK',
    'POOL_SBS=DBPOOL', 'POOL_SBSLIB=BMSUITE',
    'BEGIN_MS=10000', 'END_MS=70000',
    f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0300_END_FILE={s3_rst_end}',
    f'SSTS0200_BEGIN_FILE={s2_rst_beg}', f'SSTS0200_END_FILE={s2_rst_end}',
    f'MATRMD_BEGIN_FILE={md_beg}', f'MATRMD_END_FILE={md_sub_chg}',
], expect_rc=0)
assert kv['DEV_DELTA_STATUS'] == 'IDENTITY_CHANGED'

# ASP region overlap (n_asp=1, info_offset=80 < 240) -> MALFORMED
md_asp_ovl = write_bin('md_asp_ovl.bin', make_matrmd([
    make_matrmd_unit(1, '6606', '050', 'CMB01', '10-0001A', 'DD001', 100, 50, 800, 400, mstat=0x00, subunit=0x40),
], n_asp=1, n_alloc=1, info_offset=80))
kv = run_col([
    'MODE=OBSERVE', 'PHASE=TIMED_WORK',
    'POOL_SBS=DBPOOL', 'POOL_SBSLIB=BMSUITE',
    'BEGIN_MS=10000', 'END_MS=70000',
    f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0300_END_FILE={s3_rst_end}',
    f'SSTS0200_BEGIN_FILE={s2_rst_beg}', f'SSTS0200_END_FILE={s2_rst_end}',
    f'MATRMD_BEGIN_FILE={md_asp_ovl}', f'MATRMD_END_FILE={md_asp_ovl}',
], expect_rc=0)
assert kv['DEV_DELTA_STATUS'] == 'MALFORMED'
assert kv['DEV_STATUS_REASON'] == 'MATRMD_OFFSET_OVERLAPS_ASP_REGION'

# Undeclared extra payload entry (1 alloc, 0 mp, 2 entries) and 0-group fallback rejected
for bad_name, bad_md in (
    ('md_extra', make_matrmd([
        make_matrmd_unit(1, '6606', '050', 'CMB01', '10-0001A', 'DD001', 100, 50, 800, 400, mstat=0x00),
        make_matrmd_unit(2, '6606', '050', 'CMB01', '10-0002A', 'DD002', 100, 50, 800, 400, mstat=0x00),
    ], n_alloc=1, n_unalloc=0, n_mirror=0, n_add_mp=0)),
    ('md_zero_grp', make_matrmd([
        make_matrmd_unit(1, '6606', '050', 'CMB01', '10-0001A', 'DD001', 100, 50, 800, 400, mstat=0x00),
    ], n_alloc=0, n_unalloc=0, n_mirror=0, n_add_mp=0)),
):
    fp = write_bin(f'{bad_name}.bin', bad_md)
    kv = run_col([
        'MODE=OBSERVE', 'PHASE=TIMED_WORK',
        'POOL_SBS=DBPOOL', 'POOL_SBSLIB=BMSUITE',
        'BEGIN_MS=10000', 'END_MS=70000',
        f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0300_END_FILE={s3_rst_end}',
        f'SSTS0200_BEGIN_FILE={s2_rst_beg}', f'SSTS0200_END_FILE={s2_rst_end}',
        f'MATRMD_BEGIN_FILE={fp}', f'MATRMD_END_FILE={fp}',
    ], expect_rc=0)
    assert kv['DEV_DELTA_STATUS'] == 'MALFORMED', f"{bad_name}: {kv['DEV_DELTA_STATUS']}"
    assert kv['DEV_STATUS_REASON'] == 'MATRMD_UNDECLARED_PAYLOAD_ENTRIES'

# --- Test 6: Pool ID reuse (same ID=3, different subsystem) suppresses SYS sum only ---
s3_id_reuse = write_bin('s3_id_reuse.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE', db_faults=10, nondb_faults=20),
    make_pool(2, 8192, 10, '*BASE', db_faults=20, nondb_faults=30),
    make_pool(3, 4096, 4, 'OTHERPOOL', sbs='OTHERSBS', sbslib='OTHERLIB',
              paging='*FIXED', db_faults=99, nondb_faults=99),
], elapsed="000100"))
kv = run_col([
    'MODE=OBSERVE', 'PHASE=TIMED_WORK',
    'BEGIN_MS=10000', 'END_MS=70000',
    f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0300_END_FILE={s3_id_reuse}',
    f'SSTS0200_BEGIN_FILE={s2_rst_beg}', f'SSTS0200_END_FILE={s2_rst_end}',
    'MATRMD_UNAVAIL=1',
], expect_rc=0)
assert kv['POOL_DELTA_STATUS'] == 'VALID' and kv['POOL_DB_FAULTS_SEC'] == '2.0'
assert kv['SYS_POOL_SUM_STATUS'] == 'IDENTITY_CHANGED'
assert kv['SYS_POOL_SUM_REASON'] == 'POOL_MEMBERSHIP_CHANGED'
assert kv['SYS_DB_FAULTS_SEC'] == 'UNAVAILABLE'
assert kv['COLLECTOR_STATUS'] == 'DEGRADED'

# --- Test 7: Native LIB/FILE (incl. $, #, ., self-colliding BMST/BMCL) + BEGIN_DONE_MS ---
os.mkdir(os.path.join(tmp, 'QTEMP'))
for nat_name in ('QTEMP/BMCOLST', 'QTEMP/BM$STATE', 'QTEMP/BM#STATE',
                 'QTEMP/BM.STATE', 'QTEMP/BMST000000', 'QTEMP/BMCL000000',
                 'QTEMP/bmst000000', 'QTEMP/bmcl000000'):
    kv_b = run_col([
        'MODE=BEGIN', 'PHASE=TIMED_WORK', f'STATE_FILE={nat_name}',
        'SIBLING_SEED=0',
        'POOL_SBS=DBPOOL', 'POOL_SBSLIB=BMSUITE',
        'BEGIN_START_MS=1000', 'BEGIN_END_MS=1005', 'BEGIN_PUBLISH_MS=1055',
        f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0200_BEGIN_FILE={s2_rst_beg}',
        f'MATRMD_BEGIN_FILE={md_beg}',
    ], expect_rc=0, cwd=tmp)
    assert kv_b['COLLECTOR_STATUS'] == 'OK' and kv_b['BEGIN_PUBLISHED_MS'] == '1055'
    kv_e = run_col([
        'MODE=END', 'PHASE=TIMED_WORK', f'STATE_FILE={nat_name}',
        'SIBLING_SEED=0',
        'BEGIN_DONE_MS=1055',
        'POOL_SBS=DBPOOL', 'POOL_SBSLIB=BMSUITE',
        'END_START_MS=61055', 'END_END_MS=61065',
        f'SSTS0300_END_FILE={s3_rst_end}', f'SSTS0200_END_FILE={s2_rst_end}',
        f'MATRMD_END_FILE={md_end}',
    ], expect_rc=0, cwd=tmp)
    assert kv_e['COLLECTOR_STATUS'] == 'OK'
    assert kv_e['PHASE_COLLECTION_OVERHEAD_MS'] == '65'
    assert kv_e['PHASE_NET_WORK_MS'] == '60000'
    assert not os.path.exists(os.path.join(tmp, nat_name))

# Prove mixed-case native self-collision guard actually skips candidate 000000
# on a case-sensitive host: occupy attempts 1..255 while leaving 000000 absent.
# Case-insensitive guard skips 000000 -> fails cleanly without creating it;
# reverting to strcmp would pick 000000 and falsely succeed.
cs_probe = os.path.join(tmp, 'cs_probe')
with open(cs_probe, 'wb') as f:
    f.write(b'P')
is_case_sensitive = not os.path.exists(os.path.join(tmp, 'CS_PROBE'))
os.unlink(cs_probe)

os.mkdir(os.path.join(tmp, 'QTEMP2'))
for att in range(1, 256):
    tag = (att * 997) % 1000000
    with open(os.path.join(tmp, 'QTEMP2', f'BMST{tag:06d}'), 'wb') as f:
        f.write(b'OCCUPIED')
kv_mc_b = run_col([
    'MODE=BEGIN', 'PHASE=TIMED_WORK', 'STATE_FILE=QTEMP2/bmst000000',
    'SIBLING_SEED=0',
    'BEGIN_START_MS=1000', 'BEGIN_END_MS=1005', 'BEGIN_PUBLISH_MS=1055',
    f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0200_BEGIN_FILE={s2_rst_beg}',
], expect_rc=1, cwd=tmp)
assert kv_mc_b['COLLECTOR_STATUS'] == 'FAILED'
assert not os.path.exists(os.path.join(tmp, 'QTEMP2', 'BMST000000'))
assert not os.path.exists(os.path.join(tmp, 'QTEMP2', 'bmst000000'))

os.mkdir(os.path.join(tmp, 'QTEMP3'))
kv_mc_cb = run_col([
    'MODE=BEGIN', 'PHASE=TIMED_WORK', 'STATE_FILE=QTEMP3/bmcl000000',
    'SIBLING_SEED=0',
    'BEGIN_START_MS=1000', 'BEGIN_END_MS=1005', 'BEGIN_PUBLISH_MS=1055',
    f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0200_BEGIN_FILE={s2_rst_beg}',
], expect_rc=0, cwd=tmp)
assert kv_mc_cb['COLLECTOR_STATUS'] == 'OK'
for att in range(1, 256):
    tag = (att * 997) % 1000000
    with open(os.path.join(tmp, 'QTEMP3', f'BMCL{tag:06d}'), 'wb') as f:
        f.write(b'OCCUPIED')
kv_mc_ce = run_col([
    'MODE=END', 'PHASE=TIMED_WORK', 'STATE_FILE=QTEMP3/bmcl000000',
    'SIBLING_SEED=0', 'BEGIN_DONE_MS=1055',
    'END_START_MS=61055', 'END_END_MS=61065',
    f'SSTS0300_END_FILE={s3_rst_end}', f'SSTS0200_END_FILE={s2_rst_end}',
], expect_rc=1, cwd=tmp)
assert kv_mc_ce['COLLECTOR_STATUS'] == 'FAILED'
if is_case_sensitive:
    assert not os.path.exists(os.path.join(tmp, 'QTEMP3', 'BMCL000000'))
assert os.path.exists(os.path.join(tmp, 'QTEMP3', 'bmcl000000'))

# >UINT32_MAX END duration clears 32-bit overhead_valid, but STATE_IO_DELAY_MS
# still advances the 64-bit END timestamp (4294968296 + 7 = 4294968303).
big_st = os.path.join(tmp, 'big_delay.state')
run_col([
    'MODE=BEGIN', 'PHASE=TIMED_WORK', f'STATE_FILE={big_st}',
    'POOL_SBS=DBPOOL', 'POOL_SBSLIB=BMSUITE',
    'BEGIN_START_MS=0', 'BEGIN_END_MS=0', 'BEGIN_PUBLISH_MS=0',
    f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0200_BEGIN_FILE={s2_rst_beg}',
], expect_rc=0)
kv_big = run_col([
    'MODE=END', 'PHASE=TIMED_WORK', f'STATE_FILE={big_st}',
    'POOL_SBS=DBPOOL', 'POOL_SBSLIB=BMSUITE',
    'BEGIN_DONE_MS=0',
    'END_START_MS=1000', 'END_END_MS=4294968296', 'STATE_IO_DELAY_MS=7',
    f'SSTS0300_END_FILE={s3_rst_end}', f'SSTS0200_END_FILE={s2_rst_end}',
], expect_rc=1)
assert kv_big['INTERVAL_STATUS'] == 'VALID'
assert kv_big['PHASE_ELAPSED_MS'] == '4294968303'
assert kv_big['PHASE_COLLECTION_OVERHEAD_MS'] == 'UNAVAILABLE'
assert kv_big['PHASE_NET_WORK_MS'] == 'UNAVAILABLE'

# Backwards clock during BEGIN (start=1005, end=1000) MUST be rejected before publishing!
bw_st = os.path.join(tmp, 'bw.state')
kv_bw = run_col([
    'MODE=BEGIN', 'PHASE=SETUP', f'STATE_FILE={bw_st}',
    'BEGIN_START_MS=1005', 'BEGIN_END_MS=1000',
    f'SSTS0300_BEGIN_FILE={s3_rst_beg}',
], expect_rc=1)
assert kv_bw['COLLECTOR_STATUS'] == 'FAILED' and not os.path.exists(bw_st)

# Omitted BEGIN_DONE_MS on host END withholds unmeasured net work (UNAVAILABLE)
omit_st = os.path.join(tmp, 'omit.state')
run_col([
    'MODE=BEGIN', 'PHASE=TIMED_WORK', f'STATE_FILE={omit_st}',
    'POOL_SBS=DBPOOL', 'POOL_SBSLIB=BMSUITE',
    'BEGIN_START_MS=1000', 'BEGIN_END_MS=1005', 'BEGIN_PUBLISH_MS=1055',
    f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0200_BEGIN_FILE={s2_rst_beg}',
], expect_rc=0)
kv_om = run_col([
    'MODE=END', 'PHASE=TIMED_WORK', f'STATE_FILE={omit_st}',
    'POOL_SBS=DBPOOL', 'POOL_SBSLIB=BMSUITE',
    'END_START_MS=61055', 'END_END_MS=61065',
    f'SSTS0300_END_FILE={s3_rst_end}', f'SSTS0200_END_FILE={s2_rst_end}',
], expect_rc=0)
assert kv_om['COLLECTOR_STATUS'] == 'OK'
assert kv_om['PHASE_COLLECTION_OVERHEAD_MS'] == 'UNAVAILABLE'
assert kv_om['PHASE_NET_WORK_MS'] == 'UNAVAILABLE'

# BEGIN_DONE_MS earlier than saved capture end (1001 < 1005) MUST be rejected!
bad_done_st = os.path.join(tmp, 'baddone.state')
run_col([
    'MODE=BEGIN', 'PHASE=SETUP', f'STATE_FILE={bad_done_st}',
    'BEGIN_START_MS=1000', 'BEGIN_END_MS=1005',
    f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0200_BEGIN_FILE={s2_rst_beg}',
], expect_rc=0)
kv_bad = run_col([
    'MODE=END', 'PHASE=SETUP', f'STATE_FILE={bad_done_st}',
    'BEGIN_DONE_MS=1001',
    'END_START_MS=61005', 'END_END_MS=61010',
    f'SSTS0300_END_FILE={s3_rst_end}', f'SSTS0200_END_FILE={s2_rst_end}',
], expect_rc=1)
assert kv_bad['INTERVAL_STATUS'] == 'INVALID_INTERVAL'

# Competing concurrent END calls via fcntl()+link()+unlink(): exactly ONE wins!
race_st = os.path.join(tmp, 'race.state')
run_col([
    'MODE=BEGIN', 'PHASE=SETUP', f'STATE_FILE={race_st}',
    'BEGIN_START_MS=1000', 'BEGIN_END_MS=1005',
    f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0200_BEGIN_FILE={s2_rst_beg}',
], expect_rc=0)
end_cmd = [
    bmcol, 'MODE=END', 'PHASE=SETUP', f'STATE_FILE={race_st}',
    'END_START_MS=61005', 'END_END_MS=61010',
    f'SSTS0300_END_FILE={s3_rst_end}', f'SSTS0200_END_FILE={s2_rst_end}',
]
p1 = subprocess.Popen(end_cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
p2 = subprocess.Popen(end_cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
assert sorted([p1.wait(), p2.wait()]) == [0, 1]

# Deterministic forced collisions on BOTH BMST.000000 and BMCL.000000 (write-only 0200)!
st_path = os.path.join(tmp, 'phase.state')
wo_stage = st_path + '.BMST.000000'
wo_claim = st_path + '.BMCL.000000'
with open(wo_stage, 'wb') as f:
    f.write(b'OCCUPIED STAGE SENTINEL\n')
with open(wo_claim, 'wb') as f:
    f.write(b'OCCUPIED CLAIM SENTINEL\n')
os.chmod(wo_stage, stat.S_IWUSR)
os.chmod(wo_claim, stat.S_IWUSR)
try:
    run_col([
        'MODE=BEGIN', 'PHASE=SETUP', f'STATE_FILE={st_path}',
        'SIBLING_SEED=0',
        'BEGIN_START_MS=1000', 'BEGIN_END_MS=1005',
        f'SSTS0300_BEGIN_FILE={s3_rst_beg}', f'SSTS0200_BEGIN_FILE={s2_rst_beg}',
    ], expect_rc=0)
    with open(st_path, 'ab') as f:
        f.write(b'\x00' * 64)
    kv = run_col([
        'MODE=END', 'PHASE=SETUP', f'STATE_FILE={st_path}',
        'SIBLING_SEED=0',
        'END_START_MS=61005', 'END_END_MS=61010',
        f'SSTS0300_END_FILE={s3_rst_end}', f'SSTS0200_END_FILE={s2_rst_end}',
    ], expect_rc=0)
    assert kv['COLLECTOR_STATUS'] == 'OK'
    os.chmod(wo_stage, stat.S_IRUSR | stat.S_IWUSR)
    os.chmod(wo_claim, stat.S_IRUSR | stat.S_IWUSR)
    with open(wo_stage, 'rb') as f:
        assert f.read() == b'OCCUPIED STAGE SENTINEL\n'
    with open(wo_claim, 'rb') as f:
        assert f.read() == b'OCCUPIED CLAIM SENTINEL\n'
finally:
    os.chmod(wo_stage, stat.S_IRUSR | stat.S_IWUSR)
    os.chmod(wo_claim, stat.S_IRUSR | stat.S_IWUSR)

# Failed BEGIN write (read-only directory) prints COLLECTOR_STATUS=FAILED and exits non-zero
ro_dir = os.path.join(tmp, 'ro_begin')
os.mkdir(ro_dir)
os.chmod(ro_dir, stat.S_IRUSR | stat.S_IXUSR)
try:
    kv = run_col([
        'MODE=BEGIN', 'PHASE=SETUP', f'STATE_FILE={os.path.join(ro_dir, "st.bin")}',
        'BEGIN_START_MS=1000', 'BEGIN_END_MS=1005',
        f'SSTS0300_BEGIN_FILE={s3_rst_beg}',
    ], expect_rc=1)
    assert kv['COLLECTOR_STATUS'] == 'FAILED'
finally:
    os.chmod(ro_dir, stat.S_IRWXU)

# --- Test 8: Non-reset quantization withheld + below-resolution overhead note ---
s3_q_beg = write_bin('s3_q_beg.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE', db_faults=10),
    make_pool(2, 8192, 10, '*BASE', db_faults=10),
], elapsed="100000"))
s3_q_end = write_bin('s3_q_end.bin', make_ssts0300([
    make_pool(1, 4096, 1, '*MACHINE', db_faults=10),
    make_pool(2, 8192, 10, '*BASE', db_faults=10),
], elapsed="100001"))
s2_q_beg = write_bin('s2_q_beg.bin', make_ssts0200(cpu_tenths=500, elapsed="100000"))
s2_q_end = write_bin('s2_q_end.bin', make_ssts0200(cpu_tenths=501, elapsed="100001"))
kv = run_col([
    'MODE=OBSERVE', 'PHASE=TIMED_WORK',
    'BEGIN_MS=1000', 'END_MS=2000', 'CLOCK_RES_MS=1000',
    f'SSTS0300_BEGIN_FILE={s3_q_beg}', f'SSTS0300_END_FILE={s3_q_end}',
    f'SSTS0200_BEGIN_FILE={s2_q_beg}', f'SSTS0200_END_FILE={s2_q_end}',
    'MATRMD_UNAVAIL=1',
], expect_rc=0)
assert kv['SYS_RATE_WINDOW'] == 'SINCE_RESET_ONLY'
assert kv['SYS_PHASE_RATE_REASON'] == 'NON_RESET_QUANTIZED'
assert kv['SYS_CPU_PCT'] == 'UNAVAILABLE' and kv['SYS_CPU_SINCE_RESET_PCT'] == '50.1'
assert kv['PHASE_COLLECTION_OVERHEAD_NOTE'] == 'BELOW_CLOCK_RESOLUTION'

print("All BMCOL Round 3 binary fixture and regression tests passed")
PY

# 5. Verify BMCOL aborts via signal on closed stdout (matching BMHELLO/BMDISC).
abort_rc=0
(ulimit -c 0 2>/dev/null || :; "$tmp/bmcol" MODE=DESCRIBE >&-) 2>/dev/null || abort_rc=$?
if [ "$abort_rc" -le 128 ]; then
    echo "expected BMCOL to abort via signal on closed stdout (got rc=$abort_rc)" >&2
    exit 1
fi

echo 'Portable suite measurement collector tests passed (live OS/400 target execution separate)'
