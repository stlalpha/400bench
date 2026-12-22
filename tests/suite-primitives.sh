#!/bin/sh
# Host-side C89 build, static REXX, vector, and unit tests for BMPRIM.
# Live OS/400 target execution of BMPRIM is qualified separately on target.
set -eu

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

for path in suite/c/BMPRIM.H suite/c/BMPRIM.C suite/rexx/BMBUILD.REX suite/README.md; do
    test -f "$path" || {
        echo "missing primitives suite file: $path" >&2
        exit 1
    }
done

# 1. Strict ANSI C89 compilation (host -O0/-O2 + __OS400__ syntax check).
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic -Wshadow -O2 \
    -Isuite/c -o "$tmp/bmprim_o2" suite/c/BMPRIM.C
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic -Wshadow -O0 \
    -Isuite/c -o "$tmp/bmprim_o0" suite/c/BMPRIM.C
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic \
    -Wno-unknown-pragmas -D__OS400__ -Isuite/c -fsyntax-only suite/c/BMPRIM.C

if grep -Eq 'QSYSINC|long[[:space:]]+long|//|<stdint\.h>|<stdbool\.h>|<inttypes\.h>|(^|[^A-Za-z0-9_])s?rand[[:space:]]*\(' \
    suite/c/BMPRIM.H suite/c/BMPRIM.C; then
    echo "BMPRIM contains disallowed QSYSINC, C99 construct, // comment, or libc rand()" >&2
    exit 1
fi

# 2. Source width (<=100 cols, no tabs) and EBCDIC/CCSID-invariant REXX checks.
awk '
  /\t/ { print FILENAME ":" FNR ": tab in portable source"; bad=1 }
  length($0) > 100 {
    print FILENAME ":" FNR ": exceeds portable source width"; bad=1
  }
  END { exit bad }
' suite/c/BMPRIM.H suite/c/BMPRIM.C suite/rexx/BMBUILD.REX

awk '
  /[][\\|$#@{}!^~`]/ {
    print FILENAME ":" FNR ": CCSID-variant character in REXX"; bad=1
  }
  /exit[[:space:]]+rc([^0-9A-Za-z_]|$)/ {
    print FILENAME ":" FNR ": non-numeric exit rc in REXX"; bad=1
  }
  END { exit bad }
' suite/rexx/BMBUILD.REX

# 3. Verify BMBUILD.REX preflights ALL source members before any delete/build,
# deletes stale BMPRIM *PGM before deleting BMPRIM *MODULE, builds reusable
# BMPRIM *MODULE and standalone BMPRIM *PGM, and uses OPTIMIZE(20) on V5R2M0.
grep -Fq "when release = 'V5R2M0' then opts = 'OUTPUT(*PRINT) OPTIMIZE(20)'" \
    suite/rexx/BMBUILD.REX
grep -Fq 'V5R2M0|' suite/config/compiler-options.txt
grep -Fq 'OUTPUT(*PRINT) OPTIMIZE(20)' suite/config/compiler-options.txt

awk '
  /CHKOBJ OBJ\(.*QCSRC\) OBJTYPE\(\*FILE\) MBR\(BMHELLO\)/ { hello_src = NR }
  /CHKOBJ OBJ\(.*QCSRC\) OBJTYPE\(\*FILE\) MBR\(BMDISC\)/  { disc_src = NR }
  /CHKOBJ OBJ\(.*H\) OBJTYPE\(\*FILE\) MBR\(BMPRIM\)/      { hdr_chk = NR; state = "hdr_chk" }
  /CHKOBJ OBJ\(.*QCSRC\) OBJTYPE\(\*FILE\) MBR\(BMPRIM\)/  { src_chk = NR; state = "src_chk" }
  /DLTPGM|DLTMOD/ { if (!first_del) first_del = NR }
  /CHKOBJ OBJ\(.*BMPRIM\) OBJTYPE\(\*PGM\)/ {
    if (!pgm_compile) { pgm_pre = NR; state = "pgm_pre" }
    else { pgm_post = NR; state = "pgm_post" }
  }
  /DLTPGM PGM\(.*BMPRIM\)/ && state == "pgm_pre" {
    pgm_dlt = NR; state = "pgm_dlt"
  }
  /CHKOBJ OBJ\(.*BMPRIM\) OBJTYPE\(\*MODULE\)/ {
    if (!mod_compile) { mod_pre = NR; state = "mod_pre" }
    else { mod_post = NR; state = "mod_post" }
  }
  /DLTMOD MODULE\(.*BMPRIM\)/ && state == "mod_pre" {
    mod_dlt = NR; state = "mod_dlt"
  }
  /rc <> .CPF9801./ {
    if (state == "pgm_dlt_done") { pgm_nf = NR; state = "pgm_nf" }
    else if (state == "mod_dlt_done") { mod_nf = NR; state = "mod_nf" }
  }
  /CRTCMOD MODULE\(.*BMPRIM\)/ { mod_compile = NR; state = "mod_compile" }
  /DEFINE\(BMPRIM_NO_MAIN\)/ && state == "mod_compile" { mod_define = NR }
  /CRTBNDC PGM\(.*BMPRIM\)/ { pgm_compile = NR; state = "pgm_compile" }
  /address command cmd/ {
    if (state == "mod_compile") { mod_exec = NR; state = "mod_exec" }
    else if (state == "pgm_compile") { pgm_exec = NR; state = "pgm_exec" }
  }
  /if rc <> 0 then do/ {
    if (state == "hdr_chk") { hdr_guard = NR; state = "hdr_guard" }
    else if (state == "src_chk") { src_guard = NR; state = "src_guard" }
    else if (state == "pgm_dlt") { pgm_dlt_g = NR; state = "pgm_dlt_g" }
    else if (state == "mod_dlt") { mod_dlt_g = NR; state = "mod_dlt_g" }
    else if (state == "mod_exec") { mod_c_g = NR; state = "mod_c_g" }
    else if (state == "mod_post") { mod_p_g = NR; state = "mod_p_g" }
    else if (state == "pgm_exec") { pgm_c_g = NR; state = "pgm_c_g" }
    else if (state == "pgm_post") { pgm_p_g = NR; state = "pgm_p_g" }
  }
  /BUILD STATUS=FAILED/ {
    if (state == "hdr_guard") hdr_fail = NR
    else if (state == "src_guard") src_fail = NR
    else if (state == "pgm_dlt_g") pgm_dlt_f = NR
    else if (state == "pgm_nf") pgm_nf_f = NR
    else if (state == "mod_dlt_g") mod_dlt_f = NR
    else if (state == "mod_nf") mod_nf_f = NR
    else if (state == "mod_c_g") mod_c_f = NR
    else if (state == "mod_p_g") mod_p_f = NR
    else if (state == "pgm_c_g") pgm_c_f = NR
    else if (state == "pgm_p_g") pgm_p_f = NR
  }
  /exit 8/ {
    if (state == "hdr_guard" && hdr_fail) { hdr_exit = NR; state = "hdr_done" }
    else if (state == "src_guard" && src_fail) { src_exit = NR; state = "src_done" }
    else if (state == "pgm_dlt_g" && pgm_dlt_f) { pgm_dlt_e = NR; state = "pgm_dlt_done" }
    else if (state == "pgm_nf" && pgm_nf_f) { pgm_nf_e = NR; state = "pgm_pre_done" }
    else if (state == "mod_dlt_g" && mod_dlt_f) { mod_dlt_e = NR; state = "mod_dlt_done" }
    else if (state == "mod_nf" && mod_nf_f) { mod_nf_e = NR; state = "mod_pre_done" }
    else if (state == "mod_c_g" && mod_c_f) { mod_c_e = NR; state = "mod_c_done" }
    else if (state == "mod_p_g" && mod_p_f) { mod_p_e = NR; state = "mod_p_done" }
    else if (state == "pgm_c_g" && pgm_c_f) { pgm_c_e = NR; state = "pgm_c_done" }
    else if (state == "pgm_p_g" && pgm_p_f) { pgm_p_e = NR; state = "pgm_p_done" }
  }
  /BUILD OBJECT=.*\/BMPRIM TYPE=\*MODULE/ { mod_out = NR }
  /BUILD OBJECT=.*\/BMPRIM TYPE=\*PGM/ { pgm_out = NR }
  /BUILD STATUS=SUCCESS/ { success = NR }
  END {
    ok = (hello_src && disc_src &&
          hdr_chk && hdr_guard && hdr_fail && hdr_exit &&
          src_chk && src_guard && src_fail && src_exit &&
          first_del &&
          hello_src < first_del && disc_src < first_del &&
          hdr_exit < first_del && src_exit < first_del) &&
         (pgm_pre && pgm_dlt && pgm_dlt_e && pgm_nf_e &&
          mod_pre && mod_dlt && mod_dlt_e && mod_nf_e &&
          mod_compile && mod_define && mod_exec && mod_c_e &&
          mod_post && mod_p_e && mod_out &&
          pgm_compile && pgm_exec && pgm_c_e &&
          pgm_post && pgm_p_e && pgm_out && success) &&
         (pgm_nf_e < mod_pre && mod_nf_e < mod_compile &&
          mod_p_e < mod_out && mod_out < pgm_compile &&
          pgm_p_e < pgm_out && pgm_out < success)
    if (!ok) {
      print "BMBUILD.REX failed static preflight/BMPRIM module+pgm verification" > "/dev/stderr"
      exit 1
    }
  }
' suite/rexx/BMBUILD.REX

# Verify README lists all seven SEU source-to-member mappings.
for mapping in \
    'suite/c/BMHELLO.C` -> `BMSUITE/QCSRC(BMHELLO)' \
    'suite/c/BMDISC.C` -> `BMSUITE/QCSRC(BMDISC)' \
    'suite/c/BMPRIM.C` -> `BMSUITE/QCSRC(BMPRIM)' \
    'suite/c/BMPRIM.H` -> `BMSUITE/H(BMPRIM)' \
    'suite/rexx/BMBUILD.REX` -> `BMSUITE/QREXSRC(BMBUILD)' \
    'suite/rexx/BMRUN.REX` -> `BMSUITE/QREXSRC(BMRUN)' \
    'suite/rexx/BMDISC.REX` -> `BMSUITE/QREXSRC(BMDISC)'; do
    grep -Fq "$mapping" suite/README.md || {
        echo "missing SEU mapping in suite/README.md: $mapping" >&2
        exit 1
    }
done

# 4. Compare standalone CLI output across optimization levels (and clang if present).
"$tmp/bmprim_o2" SEED=305419896 COUNT=16 > "$tmp/out_o2.txt"
"$tmp/bmprim_o0" SEED=305419896 COUNT=16 > "$tmp/out_o0.txt"
cmp "$tmp/out_o2.txt" "$tmp/out_o0.txt"

if command -v clang >/dev/null 2>&1; then
    clang -x c -std=c89 -Wall -Wextra -Werror -pedantic -Wshadow -O2 \
        -Isuite/c -o "$tmp/bmprim_clang" suite/c/BMPRIM.C
    "$tmp/bmprim_clang" SEED=305419896 COUNT=16 > "$tmp/out_clang.txt"
    cmp "$tmp/out_o2.txt" "$tmp/out_clang.txt"
fi

# 5. Cross-check CLI self-test, sequence vectors, rejection, and arg validation.
python3 - "$tmp/bmprim_o2" <<'PY'
import subprocess
import sys

bmprim = sys.argv[1]
A = 0x5851F42D4C957F2D
C = 0x14057B7EF767814F
M = (1 << 64) - 1

def run_kv(args, expect_rc=0):
    res = subprocess.run([bmprim] + args, capture_output=True, text=True)
    if res.returncode != expect_rc:
        raise AssertionError(f"rc={res.returncode} != {expect_rc} for {args}\n{res.stderr}")
    kv = {}
    for line in res.stdout.splitlines():
        assert '=' in line, f"non-KV line: {line!r}"
        k, v = line.split('=', 1)
        kv[k] = v
    return kv

kv = run_kv([])
assert kv['BENCH_VER'] == '1.0'
assert kv['PRIM_VER'] == '1'
assert kv['LCG_ALG'] == 'KNUTH_MMIX_64_HI32'
assert kv['LCG_MULT_HEX'] == '5851F42D4C957F2D'
assert kv['LCG_INC_HEX'] == '14057B7EF767814F'
assert kv['LCG_MOD'] == '2POW64'
assert kv['REP_CHAR_BIT'] == '8'
assert int(kv['REP_SIZE_T_BYTES']) >= 4
assert kv['REP_CHECK'] == 'OK'
assert kv['SELFTEST_VECTORS'] == 'PASS'
assert kv['SELFTEST_ARITH'] == 'PASS'
assert kv['SELFTEST_BOUNDED'] == 'PASS'
assert kv['SELFTEST_RECORD'] == 'PASS'
assert kv['PRIM_STATUS'] == 'OK'

# Verify 32 raw LCG outputs for a 64-bit seed (> 2^32).
seed = (0x01234567 << 32) | 0x89ABCDEF
kv = run_kv([f'SEED={seed}', 'COUNT=32'])
s = seed
for i in range(32):
    s = (s * A + C) & M
    expected_hex = f'{(s >> 32) & 0xFFFFFFFF:08X}'
    assert kv[f'SEQ_{i}'] == expected_hex, f'step {i}: {kv[f"SEQ_{i}"]} != {expected_hex}'

# Verify 24 bounded-key outputs for seed=42, bound=32767.
kv = run_kv(['SEED=42', 'COUNT=24', 'BOUND=32767'])
s = 42
min_acc = ((0xFFFFFFFF - 32767) + 1) % 32767
for i in range(24):
    while True:
        s = (s * A + C) & M
        v = (s >> 32) & 0xFFFFFFFF
        if v >= min_acc:
            exp = v % 32767
            break
    assert kv[f'SEQ_{i}'] == str(exp), f'bounded {i}: {kv[f"SEQ_{i}"]} != {exp}'

# Verify bounded rejection path: seed=1, bound=2147483649 skips 1st draw (0x6C576FAC)
# and yields 0x026886B2 = 40404658 from the 2nd draw (0x826886B3).
kv = run_kv(['SEED=1', 'COUNT=1', 'BOUND=2147483649'])
assert kv['SEQ_0'] == '40404658', f'rejection vector failed: got {kv["SEQ_0"]}'

# Invalid, overlong, incomplete, duplicate, and conflicting CLI args must fail.
long_seed = 'SEED=' + ('0' * 124) + '1'
long_count = 'COUNT=' + ('0' * 122) + '19'
for bad_args in (
    ['SEED=-1'],
    ['SEED=+5'],
    ['COUNT=0'],
    ['BOUND=0'],
    ['BOGUS=1'],
    ['SEED=42'],
    ['BOUND=16'],
    ['MODE=SELFTEST', 'COUNT=1'],
    ['COUNT=1', 'MODE=SELFTEST'],
    ['SEED=1', 'SEED=2', 'COUNT=1'],
    ['COUNT=1', 'COUNT=2'],
    [long_seed, 'COUNT=1'],
    [long_count],
):
    res = subprocess.run([bmprim] + bad_args, capture_output=True, text=True)
    assert res.returncode != 0, f'expected failure for {bad_args}'

print('BMPRIM CLI and Python cross-check passed')
PY

# 6. Reusable module compilation (-DBMPRIM_NO_MAIN -c) linked with a separate
# C89 worker/test harness (mirrors OS/400 CRTCMOD + CRTPGM binding).
cat > "$tmp/test_prim_lib.c" <<'EOF'
#include "BMPRIM.H"
#include <limits.h>
#include <stdio.h>
#include <string.h>

static int fail_at(int line, const char *msg)
{
    fprintf(stderr, "FAIL line %d: %s\n", line, msg);
    return 1;
}

#define CHECK(cond) do { if (!(cond)) return fail_at(__LINE__, #cond); } while (0)

int main(void)
{
    bm_rep_info rep;
    bm_selftest_result st_res;
    bm_u32 r32 = 0UL;
    bm_u64 a, b, c, q, r;
    bm_lcg rng1, rng2;
    bm_u64 s1, s2, s3;
    bm_record_id spec, parsed;
    unsigned char buf[BM_RECORD_HDR_LEN + 520];
    unsigned char mixed4[4] = { 0x04U, 0x02U, 0x03U, 0x01U };
    unsigned char bad8[8] = { 0x04U, 0x03U, 0x02U, 0x01U, 0x00U, 0x00U, 0x00U, 0xFFU };
    unsigned char be4[4] = { 0x01U, 0x02U, 0x03U, 0x04U };
    unsigned char le4[4] = { 0x04U, 0x03U, 0x02U, 0x01U };
    bm_u32 crc = 0UL;
    bm_u32 forged_crc = 0UL;
    char dec[32];
    char hex[32];
    int i;

    /* 1. Representation validation (accept valid, reject unsupported/mixed). */
    CHECK(bm_check_representation(&rep) == BM_OK);
    CHECK(rep.char_bits == 8UL);
    CHECK(rep.uchar_max == 255UL);
    CHECK(rep.ulong_bytes >= 4UL);
    CHECK(rep.size_t_bytes >= 4UL);
    CHECK(rep.endian == BM_ENDIAN_BIG || rep.endian == BM_ENDIAN_LITTLE);

    CHECK(bm_detect_endian_bytes(be4, 4) == BM_ENDIAN_BIG);
    CHECK(bm_detect_endian_bytes(le4, 4) == BM_ENDIAN_LITTLE);
    CHECK(bm_detect_endian_bytes(mixed4, 4) == BM_ENDIAN_UNKNOWN);
    CHECK(bm_detect_endian_bytes(bad8, 8) == BM_ENDIAN_UNKNOWN);

    CHECK(bm_validate_rep_params(9UL, 255UL, 4UL, 36UL, 4UL, 0xFFFFFFFFUL, 0x80000000UL)
          == BM_ERR_UNSUPPORTED_REP);
    CHECK(bm_validate_rep_params(8UL, 127UL, 4UL, 32UL, 4UL, 0xFFFFFFFFUL, 0x80000000UL)
          == BM_ERR_UNSUPPORTED_REP);
    CHECK(bm_validate_rep_params(8UL, 255UL, 2UL, 16UL, 4UL, 0xFFFFFFFFUL, 0x80000000UL)
          == BM_ERR_UNSUPPORTED_REP);
    CHECK(bm_validate_rep_params(8UL, 255UL, 4UL, 31UL, 4UL, 0xFFFFFFFFUL, 0x80000000UL)
          == BM_ERR_UNSUPPORTED_REP);
    /* Reject 16-bit size_t representation. */
    CHECK(bm_validate_rep_params(8UL, 255UL, 4UL, 32UL, 2UL, 0xFFFFFFFFUL, 0x80000000UL)
          == BM_ERR_UNSUPPORTED_REP);
    CHECK(bm_validate_rep_params(8UL, 255UL, 4UL, 32UL, 4UL, 0x7FFFFFFFUL, 0x80000000UL)
          == BM_ERR_UNSUPPORTED_REP);
    CHECK(bm_validate_rep_params(8UL, 255UL, 4UL, 32UL, 4UL, 0xFFFFFFFFUL, 0x00000000UL)
          == BM_ERR_UNSUPPORTED_REP);

    /* 2. Built-in self-test. */
    CHECK(bm_prim_selftest(&st_res) == BM_OK);
    CHECK(st_res.rep_ok && st_res.vectors_ok && st_res.arith_ok &&
          st_res.bounded_ok && st_res.record_ok);

    /* 3. Checked 32-bit arithmetic. */
    CHECK(bm_u32_add(0xFFFFFFFEUL, 1UL, &r32) == BM_OK && r32 == 0xFFFFFFFFUL);
    CHECK(bm_u32_add(0xFFFFFFFFUL, 1UL, &r32) == BM_ERR_OVERFLOW);
    CHECK(bm_u32_sub(5UL, 5UL, &r32) == BM_OK && r32 == 0UL);
    CHECK(bm_u32_sub(4UL, 5UL, &r32) == BM_ERR_UNDERFLOW);
    CHECK(bm_u32_mul(65535UL, 65535UL, &r32) == BM_OK && r32 == 4294836225UL);
    CHECK(bm_u32_mul(65536UL, 65536UL, &r32) == BM_ERR_OVERFLOW);
    CHECK(bm_u32_add(1UL, 1UL, NULL) == BM_ERR_INVALID_ARG);

    /* 4. Checked 64-bit arithmetic (large iteration/byte/op counts). */
    a = bm_u64_make(0UL, 0xFFFFFFFFUL);
    CHECK(bm_u64_add_u32(a, 1UL, &c) == BM_OK && c.hi == 1UL && c.lo == 0UL);
    CHECK(bm_u64_add(bm_u64_max(), bm_u64_from_u32(1UL), &c) == BM_ERR_OVERFLOW);
    CHECK(bm_u64_sub(c, bm_u64_from_u32(1UL), &c) == BM_ERR_UNDERFLOW);

    /* 4 GiB * 4096 = 16 TiB (exact 64-bit byte counter). */
    a = bm_u64_make(1UL, 0UL);
    CHECK(bm_u64_mul_u32(a, 4096UL, &c) == BM_OK && c.hi == 4096UL && c.lo == 0UL);
    CHECK(bm_u64_mul(bm_u64_max(), bm_u64_from_u32(2UL), &c) == BM_ERR_OVERFLOW);

    /* Division, remainder, and scale_div. */
    a = bm_u64_make(0x00000001UL, 0x00000007UL);
    b = bm_u64_from_u32(10UL);
    CHECK(bm_u64_divmod(a, b, &q, &r) == BM_OK);
    CHECK(bm_u64_mul(q, b, &c) == BM_OK);
    CHECK(bm_u64_add(c, r, &c) == BM_OK);
    CHECK(bm_u64_cmp(c, a) == 0);
    CHECK(bm_u64_divmod(a, bm_u64_zero(), &q, &r) == BM_ERR_DIV_ZERO);

    CHECK(bm_u64_scale_div(bm_u64_from_u32(1000000UL),
                           bm_u64_from_u32(4096UL),
                           bm_u64_from_u32(1024UL), &c) == BM_OK);
    CHECK(c.hi == 0UL && c.lo == 4000000UL);
    CHECK(bm_u64_scale_div(bm_u64_max(), bm_u64_from_u32(2UL),
                           bm_u64_from_u32(1UL), &c) == BM_ERR_OVERFLOW);
    CHECK(bm_u64_scale_div(bm_u64_from_u32(1UL), bm_u64_from_u32(1UL),
                           bm_u64_zero(), &c) == BM_ERR_DIV_ZERO);

    /* Formatting and strict parsing. */
    CHECK(bm_u64_to_hex(bm_u64_make(0x01234567UL, 0x89ABCDEFUL),
                        hex, sizeof(hex)) == BM_OK);
    CHECK(strcmp(hex, "0123456789ABCDEF") == 0);
    CHECK(bm_u64_to_dec(bm_u64_max(), dec, sizeof(dec)) == BM_OK);
    CHECK(strcmp(dec, "18446744073709551615") == 0);
    CHECK(bm_u64_to_dec(bm_u64_max(), dec, 5) == BM_ERR_BUFFER_TOO_SMALL);
    CHECK(bm_u64_parse_dec("+1", &a) == BM_ERR_INVALID_ARG);
    CHECK(bm_u64_parse_dec("-1", &a) == BM_ERR_INVALID_ARG);
    CHECK(bm_u64_parse_dec("12a", &a) == BM_ERR_INVALID_ARG);
    CHECK(bm_u64_parse_dec("", &a) == BM_ERR_INVALID_ARG);

    /* 5. Derived worker seeds, bounded-key rejection, and scratch keys. */
    s1 = bm_lcg_derive_seed(bm_u64_from_u32(1UL), 1UL, 0UL);
    s2 = bm_lcg_derive_seed(bm_u64_from_u32(1UL), 2UL, 0UL);
    s3 = bm_lcg_derive_seed(bm_u64_from_u32(1UL), 1UL, 1UL);
    CHECK(bm_u64_cmp(s1, s2) != 0 && bm_u64_cmp(s1, s3) != 0 &&
          bm_u64_cmp(s2, s3) != 0);
    bm_lcg_init(&rng1, s1);
    bm_lcg_init(&rng2, s1);
    for (i = 0; i < 16; i++) {
        CHECK(bm_lcg_next(&rng1) == bm_lcg_next(&rng2));
    }

    /* Rejection test: seed=1, bound=2147483649 skips 1st draw, yields 40404658 in 2 steps. */
    bm_lcg_init_u32(&rng1, 1UL);
    CHECK(bm_lcg_next_bounded_u32(&rng1, 2147483649UL, &r32) == BM_OK);
    CHECK(r32 == 40404658UL && rng1.steps.hi == 0UL && rng1.steps.lo == 2UL);

    CHECK(bm_lcg_next_bounded_u32(&rng1, 0UL, &r32) == BM_ERR_INVALID_ARG);
    CHECK(bm_lcg_next_bounded_u32(&rng1, 1UL, &r32) == BM_OK && r32 == 0UL);
    CHECK(bm_lcg_next_key_1based(&rng1, 0UL, &r32) == BM_ERR_INVALID_ARG);
    CHECK(bm_lcg_next_key_1based(&rng1, 10UL, &r32) == BM_OK &&
          r32 >= 1UL && r32 <= 10UL);
    CHECK(bm_lcg_next_range_u32(&rng1, 10UL, 9UL, &r32) == BM_ERR_INVALID_ARG);
    CHECK(bm_lcg_next_range_u32(&rng1, 0UL, BM_U32_MAX, &r32) == BM_OK);
    CHECK(bm_lcg_next_range_u32(&rng1, 50UL, 50UL, &r32) == BM_OK && r32 == 50UL);

    /* Scratch keys are disjoint per worker and > base_records. */
    CHECK(bm_scratch_key_make(1000UL, 0UL, 4UL, 0UL, &r32) == BM_ERR_INVALID_ARG);
    CHECK(bm_scratch_key_make(1000UL, 1UL, 4UL, 4UL, &r32) == BM_ERR_INVALID_ARG);
    CHECK(bm_scratch_key_make(1000UL, 1UL, 4UL, 0UL, &r32) == BM_OK && r32 == 1001UL);
    CHECK(bm_scratch_key_make(1000UL, 1UL, 4UL, 3UL, &r32) == BM_OK && r32 == 1004UL);
    CHECK(bm_scratch_key_make(1000UL, 2UL, 4UL, 0UL, &r32) == BM_OK && r32 == 1005UL);
    CHECK(bm_scratch_key_make(BM_U32_MAX - 2UL, 2UL, 4UL, 0UL, &r32) == BM_ERR_OVERFLOW);

    /* Checked CRC-32 rejects NULL data with len > 0, allows len == 0. */
    crc = bm_crc32_init();
    CHECK(bm_crc32_update(&crc, NULL, 0) == BM_OK);
    CHECK(bm_crc32_update(&crc, NULL, 10) == BM_ERR_INVALID_ARG);
    CHECK(bm_crc32_update(NULL, buf, 1) == BM_ERR_INVALID_ARG);

    /* 6. Record encode/verify: lengths, versions, corruption, forged CRC. */
    spec.version = BM_RECORD_VERSION;
    spec.record_id = 77UL;
    spec.generation = 9UL;
    spec.seed_lo = 0xCAFEBABEUL;
    spec.worker_id = 3UL;
    spec.payload_len = 513UL;
    spec.checksum = 0UL;

    CHECK(bm_record_encode(&spec, buf, BM_RECORD_HDR_LEN + 512UL, &crc)
          == BM_ERR_BUFFER_TOO_SMALL);
    CHECK(bm_record_encode(&spec, buf, sizeof(buf), &crc) == BM_OK);
    CHECK(bm_record_verify(buf, BM_RECORD_HDR_LEN + 513UL, &spec, &parsed) == BM_OK);
    CHECK(parsed.record_id == 77UL && parsed.generation == 9UL &&
          parsed.checksum == crc);

    /* Truncated record rejected. */
    CHECK(bm_record_verify(buf, BM_RECORD_HDR_LEN + 512UL, &spec, NULL)
          == BM_ERR_CORRUPT_RECORD);

    /* Wrong version rejected with VERSION_MISMATCH. */
    bm_put_be32(buf + 4, 2UL);
    CHECK(bm_record_verify(buf, BM_RECORD_HDR_LEN + 513UL, &spec, NULL)
          == BM_ERR_VERSION_MISMATCH);
    bm_put_be32(buf + 4, BM_RECORD_VERSION);

    /* Tampered payload with recomputed (forged) CRC still caught by pattern check. */
    buf[BM_RECORD_HDR_LEN + 100] ^= 0x5AU;
    forged_crc = bm_crc32_init();
    CHECK(bm_crc32_update(&forged_crc, buf, 28) == BM_OK);
    CHECK(bm_crc32_update(&forged_crc, buf + BM_RECORD_HDR_LEN, 513) == BM_OK);
    forged_crc = bm_crc32_final(forged_crc);
    bm_put_be32(buf + 28, forged_crc);
    CHECK(bm_record_verify(buf, BM_RECORD_HDR_LEN + 513UL, &spec, NULL)
          == BM_ERR_CORRUPT_RECORD);

    /* Zero-length payload record is valid. */
    spec.payload_len = 0UL;
    CHECK(bm_record_encode(&spec, buf, BM_RECORD_HDR_LEN, &crc) == BM_OK);
    CHECK(bm_record_verify(buf, BM_RECORD_HDR_LEN, &spec, &parsed) == BM_OK);
    CHECK(parsed.payload_len == 0UL && parsed.checksum == crc);

    /* 7. LP64 regression tests: reject >32-bit operands instead of masking. */
#if ULONG_MAX > 0xFFFFFFFFUL
    {
        bm_u32 big32 = (bm_u32)1UL << 32;
        bm_record_id bad_spec = spec;
        bm_u64 bad_u64;

        CHECK(bm_scratch_key_make(big32, 1UL, 1UL, 0UL, &r32) == BM_ERR_OVERFLOW);
        CHECK(bm_scratch_key_make(10UL, big32, 1UL, 0UL, &r32) == BM_ERR_OVERFLOW);
        CHECK(bm_u32_add(big32, 1UL, &r32) == BM_ERR_OVERFLOW);
        CHECK(bm_u32_sub(big32, 1UL, &r32) == BM_ERR_OVERFLOW);
        CHECK(bm_u32_mul(big32, 1UL, &r32) == BM_ERR_OVERFLOW);
        CHECK(bm_u64_add_u32(bm_u64_zero(), big32, &c) == BM_ERR_OVERFLOW);
        CHECK(bm_u64_mul_u32(bm_u64_from_u32(1UL), big32, &c) == BM_ERR_OVERFLOW);
        bad_u64.hi = big32;
        bad_u64.lo = 0UL;
        CHECK(bm_u64_add(bad_u64, bm_u64_zero(), &c) == BM_ERR_OVERFLOW);
        CHECK(bm_lcg_next_bounded_u32(&rng1, big32, &r32) == BM_ERR_INVALID_ARG);

        bad_spec.version = big32 + 1UL;
        CHECK(bm_record_encode(&bad_spec, buf, sizeof(buf), &crc)
              == BM_ERR_VERSION_MISMATCH);
        bad_spec.version = BM_RECORD_VERSION;
        bad_spec.payload_len = big32;
        CHECK(bm_record_encode(&bad_spec, buf, sizeof(buf), &crc)
              == BM_ERR_INVALID_ARG);
        bad_spec.payload_len = 0UL;
        bad_spec.record_id = big32 + 77UL;
        CHECK(bm_record_verify(buf, BM_RECORD_HDR_LEN, &bad_spec, NULL)
              == BM_ERR_IDENTITY_MISMATCH);
    }
#endif

    printf("All BMPRIM C89 library unit tests passed\n");
    return 0;
}
EOF

${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic -Wshadow -O2 \
    -DBMPRIM_NO_MAIN -Isuite/c -c -o "$tmp/bmprim.o" suite/c/BMPRIM.C
${CC:-cc} -std=c89 -Wall -Wextra -Werror -pedantic -Wshadow -O2 \
    -Isuite/c -o "$tmp/test_prim_lib" "$tmp/bmprim.o" "$tmp/test_prim_lib.c"
"$tmp/test_prim_lib"

# 7. Verify BMPRIM aborts via signal on closed stdout (matching BMHELLO/BMDISC).
abort_rc=0
(ulimit -c 0 2>/dev/null || :; "$tmp/bmprim_o2" >&-) 2>/dev/null || abort_rc=$?
if [ "$abort_rc" -le 128 ]; then
    echo "expected BMPRIM to abort via signal on closed stdout (got rc=$abort_rc)" >&2
    exit 1
fi

echo 'Portable suite primitives tests passed (live OS/400 target execution separate)'
