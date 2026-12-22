/* Portable C89 deterministic workload primitives for the AS/400 suite. */
#include "BMPRIM.H"

#include <ctype.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/*
 * Compile-time C89 representation assertions.
 * Any target violating 8-bit bytes or >=32-bit unsigned long fails to compile.
 */
typedef char bm_assert_char_bit[(CHAR_BIT == 8) ? 1 : -1];
typedef char bm_assert_uchar_max[(UCHAR_MAX == 255) ? 1 : -1];
typedef char bm_assert_ulong_bytes[(sizeof(unsigned long) >= 4) ? 1 : -1];
typedef char bm_assert_ulong_max[(ULONG_MAX >= 0xFFFFFFFFUL) ? 1 : -1];
typedef char bm_assert_size_t_bytes[(sizeof(size_t) >= 4) ? 1 : -1];

#define BM_MIX_PHI_32 0x9E3779B9UL
#define BM_MIX_GAM_32 0x85EBCA6BUL

static int bm_u32_fits(bm_u32 v)
{
    return (v <= BM_U32_MAX);
}

static int bm_u64_fits(bm_u64 v)
{
    return (v.hi <= BM_U32_MAX && v.lo <= BM_U32_MAX);
}

const char *bm_status_name(bm_status st)
{
    switch (st) {
    case BM_OK:
        return "OK";
    case BM_ERR_INVALID_ARG:
        return "INVALID_ARG";
    case BM_ERR_OVERFLOW:
        return "OVERFLOW";
    case BM_ERR_UNDERFLOW:
        return "UNDERFLOW";
    case BM_ERR_DIV_ZERO:
        return "DIV_ZERO";
    case BM_ERR_UNSUPPORTED_REP:
        return "UNSUPPORTED_REP";
    case BM_ERR_CORRUPT_RECORD:
        return "CORRUPT_RECORD";
    case BM_ERR_VERSION_MISMATCH:
        return "VERSION_MISMATCH";
    case BM_ERR_IDENTITY_MISMATCH:
        return "IDENTITY_MISMATCH";
    case BM_ERR_CHECKSUM_MISMATCH:
        return "CHECKSUM_MISMATCH";
    case BM_ERR_BUFFER_TOO_SMALL:
        return "BUFFER_TOO_SMALL";
    case BM_ERR_SELF_TEST_FAIL:
        return "SELF_TEST_FAIL";
    default:
        return "UNKNOWN";
    }
}

bm_endian bm_detect_endian_bytes(const unsigned char *bytes, size_t nbytes)
{
    size_t i;
    int is_big = 1;
    int is_little = 1;

    if (bytes == NULL || nbytes < 4) {
        return BM_ENDIAN_UNKNOWN;
    }
    for (i = 0; i < nbytes; i++) {
        unsigned char exp_big = 0x00U;
        unsigned char exp_little = 0x00U;

        if (i == nbytes - 4) {
            exp_big = 0x01U;
        } else if (i == nbytes - 3) {
            exp_big = 0x02U;
        } else if (i == nbytes - 2) {
            exp_big = 0x03U;
        } else if (i == nbytes - 1) {
            exp_big = 0x04U;
        }

        if (i == 0) {
            exp_little = 0x04U;
        } else if (i == 1) {
            exp_little = 0x03U;
        } else if (i == 2) {
            exp_little = 0x02U;
        } else if (i == 3) {
            exp_little = 0x01U;
        }

        if (bytes[i] != exp_big) {
            is_big = 0;
        }
        if (bytes[i] != exp_little) {
            is_little = 0;
        }
    }

    if (is_big && !is_little) {
        return BM_ENDIAN_BIG;
    }
    if (is_little && !is_big) {
        return BM_ENDIAN_LITTLE;
    }
    return BM_ENDIAN_UNKNOWN;
}

bm_status bm_validate_rep_params(unsigned long char_bits,
                                 unsigned long uchar_max,
                                 unsigned long ulong_bytes,
                                 unsigned long ulong_bits,
                                 unsigned long size_t_bytes,
                                 bm_u32 u32_mask_check,
                                 bm_u32 shift31_check)
{
    if (char_bits != 8UL) {
        return BM_ERR_UNSUPPORTED_REP;
    }
    if (uchar_max != 255UL) {
        return BM_ERR_UNSUPPORTED_REP;
    }
    if (ulong_bytes < 4UL || ulong_bits < 32UL) {
        return BM_ERR_UNSUPPORTED_REP;
    }
    if (ulong_bits != ulong_bytes * char_bits) {
        return BM_ERR_UNSUPPORTED_REP;
    }
    if (size_t_bytes < 4UL) {
        return BM_ERR_UNSUPPORTED_REP;
    }
    if ((u32_mask_check & BM_U32_MASK) != BM_U32_MASK) {
        return BM_ERR_UNSUPPORTED_REP;
    }
    if (shift31_check != 0x80000000UL) {
        return BM_ERR_UNSUPPORTED_REP;
    }
    return BM_OK;
}

bm_status bm_check_representation(bm_rep_info *out)
{
    unsigned long probe_bits = 0UL;
    unsigned long probe_val = ~0UL;
    unsigned long endian_probe = 0x01020304UL;
    const unsigned char *ep = (const unsigned char *)&endian_probe;
    bm_u32 mask_check;
    bm_u32 shift31_check;
    bm_endian detected;
    bm_status st;

    while (probe_val != 0UL) {
        probe_val >>= 1;
        probe_bits++;
    }

    mask_check = (~0UL) & BM_U32_MASK;
    shift31_check = (1UL << 31) & BM_U32_MASK;

    st = bm_validate_rep_params((unsigned long)CHAR_BIT,
                                (unsigned long)UCHAR_MAX,
                                (unsigned long)sizeof(unsigned long),
                                probe_bits,
                                (unsigned long)sizeof(size_t),
                                mask_check,
                                shift31_check);
    if (st != BM_OK) {
        return st;
    }

    detected = bm_detect_endian_bytes(ep, sizeof(unsigned long));
    if (detected == BM_ENDIAN_UNKNOWN) {
        return BM_ERR_UNSUPPORTED_REP;
    }

    if (out != NULL) {
        out->char_bits = (unsigned long)CHAR_BIT;
        out->uchar_max = (unsigned long)UCHAR_MAX;
        out->ulong_bytes = (unsigned long)sizeof(unsigned long);
        out->ulong_bits = probe_bits;
        out->size_t_bytes = (unsigned long)sizeof(size_t);
        out->endian = detected;
    }
    return BM_OK;
}

bm_status bm_u32_add(bm_u32 a, bm_u32 b, bm_u32 *out)
{
    if (out == NULL) {
        return BM_ERR_INVALID_ARG;
    }
    if (!bm_u32_fits(a) || !bm_u32_fits(b)) {
        *out = 0UL;
        return BM_ERR_OVERFLOW;
    }
    if (b > (BM_U32_MAX - a)) {
        *out = 0UL;
        return BM_ERR_OVERFLOW;
    }
    *out = (a + b) & BM_U32_MASK;
    return BM_OK;
}

bm_status bm_u32_sub(bm_u32 a, bm_u32 b, bm_u32 *out)
{
    if (out == NULL) {
        return BM_ERR_INVALID_ARG;
    }
    if (!bm_u32_fits(a) || !bm_u32_fits(b)) {
        *out = 0UL;
        return BM_ERR_OVERFLOW;
    }
    if (a < b) {
        *out = 0UL;
        return BM_ERR_UNDERFLOW;
    }
    *out = (a - b) & BM_U32_MASK;
    return BM_OK;
}

bm_status bm_u32_mul(bm_u32 a, bm_u32 b, bm_u32 *out)
{
    if (out == NULL) {
        return BM_ERR_INVALID_ARG;
    }
    if (!bm_u32_fits(a) || !bm_u32_fits(b)) {
        *out = 0UL;
        return BM_ERR_OVERFLOW;
    }
    if (a != 0UL && b > (BM_U32_MAX / a)) {
        *out = 0UL;
        return BM_ERR_OVERFLOW;
    }
    *out = (a * b) & BM_U32_MASK;
    return BM_OK;
}

bm_u64 bm_u64_zero(void)
{
    bm_u64 v;
    v.hi = 0UL;
    v.lo = 0UL;
    return v;
}

bm_u64 bm_u64_max(void)
{
    bm_u64 v;
    v.hi = BM_U32_MAX;
    v.lo = BM_U32_MAX;
    return v;
}

bm_u64 bm_u64_make(bm_u32 hi, bm_u32 lo)
{
    bm_u64 v;
    v.hi = hi & BM_U32_MASK;
    v.lo = lo & BM_U32_MASK;
    return v;
}

bm_u64 bm_u64_from_u32(bm_u32 lo)
{
    bm_u64 v;
    v.hi = 0UL;
    v.lo = lo & BM_U32_MASK;
    return v;
}

int bm_u64_is_zero(bm_u64 v)
{
    return ((v.hi & BM_U32_MASK) == 0UL && (v.lo & BM_U32_MASK) == 0UL);
}

int bm_u64_cmp(bm_u64 a, bm_u64 b)
{
    bm_u32 ah = a.hi & BM_U32_MASK;
    bm_u32 bh = b.hi & BM_U32_MASK;
    bm_u32 al = a.lo & BM_U32_MASK;
    bm_u32 bl = b.lo & BM_U32_MASK;

    if (ah < bh) {
        return -1;
    }
    if (ah > bh) {
        return 1;
    }
    if (al < bl) {
        return -1;
    }
    if (al > bl) {
        return 1;
    }
    return 0;
}

bm_status bm_u64_add(bm_u64 a, bm_u64 b, bm_u64 *out)
{
    bm_u32 carry;
    bm_u32 rhi;

    if (out == NULL) {
        return BM_ERR_INVALID_ARG;
    }
    if (!bm_u64_fits(a) || !bm_u64_fits(b)) {
        *out = bm_u64_zero();
        return BM_ERR_OVERFLOW;
    }
    carry = (b.lo > (BM_U32_MAX - a.lo)) ? 1UL : 0UL;
    if (b.hi > (BM_U32_MAX - a.hi)) {
        *out = bm_u64_zero();
        return BM_ERR_OVERFLOW;
    }
    rhi = (a.hi + b.hi) & BM_U32_MASK;
    if (carry != 0UL) {
        if (rhi == BM_U32_MAX) {
            *out = bm_u64_zero();
            return BM_ERR_OVERFLOW;
        }
        rhi = (rhi + 1UL) & BM_U32_MASK;
    }
    out->hi = rhi;
    out->lo = (a.lo + b.lo) & BM_U32_MASK;
    return BM_OK;
}

bm_status bm_u64_add_u32(bm_u64 a, bm_u32 b, bm_u64 *out)
{
    if (out == NULL) {
        return BM_ERR_INVALID_ARG;
    }
    if (!bm_u64_fits(a) || !bm_u32_fits(b)) {
        *out = bm_u64_zero();
        return BM_ERR_OVERFLOW;
    }
    return bm_u64_add(a, bm_u64_from_u32(b), out);
}

bm_status bm_u64_sub(bm_u64 a, bm_u64 b, bm_u64 *out)
{
    bm_u32 borrow;
    bm_u32 rhi;

    if (out == NULL) {
        return BM_ERR_INVALID_ARG;
    }
    if (!bm_u64_fits(a) || !bm_u64_fits(b)) {
        *out = bm_u64_zero();
        return BM_ERR_OVERFLOW;
    }
    if (bm_u64_cmp(a, b) < 0) {
        *out = bm_u64_zero();
        return BM_ERR_UNDERFLOW;
    }
    borrow = (a.lo < b.lo) ? 1UL : 0UL;
    rhi = (a.hi - b.hi - borrow) & BM_U32_MASK;
    out->hi = rhi;
    out->lo = (a.lo - b.lo) & BM_U32_MASK;
    return BM_OK;
}

/*
 * Exact 64x64 -> 128-bit schoolbook multiplication using 16-bit limbs.
 * Maximum intermediate value is 0xFFFF + (0xFFFF * 0xFFFF) + 0xFFFF = 0xFFFFFFFF,
 * which fits cleanly in 32-bit unsigned long without overflow.
 */
static void bm_u64_mul_raw(bm_u64 a, bm_u64 b, bm_u64 *lo_out, int *ovf_out)
{
    unsigned long al[4];
    unsigned long bl[4];
    unsigned long p[8];
    int i;
    int j;

    al[0] = a.lo & 0xFFFFUL;
    al[1] = (a.lo >> 16) & 0xFFFFUL;
    al[2] = a.hi & 0xFFFFUL;
    al[3] = (a.hi >> 16) & 0xFFFFUL;

    bl[0] = b.lo & 0xFFFFUL;
    bl[1] = (b.lo >> 16) & 0xFFFFUL;
    bl[2] = b.hi & 0xFFFFUL;
    bl[3] = (b.hi >> 16) & 0xFFFFUL;

    for (i = 0; i < 8; i++) {
        p[i] = 0UL;
    }

    for (i = 0; i < 4; i++) {
        unsigned long carry = 0UL;
        for (j = 0; j < 4; j++) {
            unsigned long cur = p[i + j] + (al[i] * bl[j]) + carry;
            p[i + j] = cur & 0xFFFFUL;
            carry = (cur >> 16) & 0xFFFFUL;
        }
        p[i + 4] = (p[i + 4] + carry) & 0xFFFFUL;
    }

    lo_out->lo = ((p[1] << 16) | p[0]) & BM_U32_MASK;
    lo_out->hi = ((p[3] << 16) | p[2]) & BM_U32_MASK;
    if (ovf_out != NULL) {
        *ovf_out = ((p[4] | p[5] | p[6] | p[7]) != 0UL) ? 1 : 0;
    }
}

bm_status bm_u64_mul(bm_u64 a, bm_u64 b, bm_u64 *out)
{
    bm_u64 prod;
    int ovf = 0;

    if (out == NULL) {
        return BM_ERR_INVALID_ARG;
    }
    if (!bm_u64_fits(a) || !bm_u64_fits(b)) {
        *out = bm_u64_zero();
        return BM_ERR_OVERFLOW;
    }
    bm_u64_mul_raw(a, b, &prod, &ovf);
    if (ovf) {
        *out = bm_u64_zero();
        return BM_ERR_OVERFLOW;
    }
    *out = prod;
    return BM_OK;
}

bm_status bm_u64_mul_u32(bm_u64 a, bm_u32 b, bm_u64 *out)
{
    if (out == NULL) {
        return BM_ERR_INVALID_ARG;
    }
    if (!bm_u64_fits(a) || !bm_u32_fits(b)) {
        *out = bm_u64_zero();
        return BM_ERR_OVERFLOW;
    }
    return bm_u64_mul(a, bm_u64_from_u32(b), out);
}

bm_status bm_u64_divmod(bm_u64 num, bm_u64 den, bm_u64 *quot, bm_u64 *rem)
{
    bm_u64 q = bm_u64_zero();
    bm_u64 r = bm_u64_zero();
    int bit;

    if (!bm_u64_fits(num) || !bm_u64_fits(den)) {
        if (quot != NULL) {
            *quot = bm_u64_zero();
        }
        if (rem != NULL) {
            *rem = bm_u64_zero();
        }
        return BM_ERR_OVERFLOW;
    }
    if (bm_u64_is_zero(den)) {
        if (quot != NULL) {
            *quot = bm_u64_zero();
        }
        if (rem != NULL) {
            *rem = bm_u64_zero();
        }
        return BM_ERR_DIV_ZERO;
    }

    for (bit = 63; bit >= 0; bit--) {
        bm_u32 nbit;
        bm_u32 rcarry = (r.lo >> 31) & 1UL;

        if (bit >= 32) {
            nbit = (num.hi >> (bit - 32)) & 1UL;
        } else {
            nbit = (num.lo >> bit) & 1UL;
        }

        r.hi = ((r.hi << 1) | rcarry) & BM_U32_MASK;
        r.lo = ((r.lo << 1) | nbit) & BM_U32_MASK;

        if (bm_u64_cmp(r, den) >= 0) {
            (void)bm_u64_sub(r, den, &r);
            if (bit >= 32) {
                q.hi = (q.hi | (1UL << (bit - 32))) & BM_U32_MASK;
            } else {
                q.lo = (q.lo | (1UL << bit)) & BM_U32_MASK;
            }
        }
    }

    if (quot != NULL) {
        *quot = q;
    }
    if (rem != NULL) {
        *rem = r;
    }
    return BM_OK;
}

bm_status bm_u64_scale_div(bm_u64 val, bm_u64 mul_factor,
                           bm_u64 div_factor, bm_u64 *out)
{
    bm_u64 prod;
    bm_status st;

    if (out == NULL) {
        return BM_ERR_INVALID_ARG;
    }
    if (!bm_u64_fits(val) || !bm_u64_fits(mul_factor) ||
        !bm_u64_fits(div_factor)) {
        *out = bm_u64_zero();
        return BM_ERR_OVERFLOW;
    }
    if (bm_u64_is_zero(div_factor)) {
        *out = bm_u64_zero();
        return BM_ERR_DIV_ZERO;
    }
    st = bm_u64_mul(val, mul_factor, &prod);
    if (st != BM_OK) {
        *out = bm_u64_zero();
        return st;
    }
    return bm_u64_divmod(prod, div_factor, out, NULL);
}

static unsigned long bm_u64_div10_inplace(bm_u64 *v)
{
    unsigned long w[4];
    unsigned long q[4];
    unsigned long rem = 0UL;
    int i;

    w[0] = (v->hi >> 16) & 0xFFFFUL;
    w[1] = v->hi & 0xFFFFUL;
    w[2] = (v->lo >> 16) & 0xFFFFUL;
    w[3] = v->lo & 0xFFFFUL;

    for (i = 0; i < 4; i++) {
        unsigned long cur = (rem << 16) | w[i];
        q[i] = cur / 10UL;
        rem = cur % 10UL;
    }

    v->hi = ((q[0] << 16) | q[1]) & BM_U32_MASK;
    v->lo = ((q[2] << 16) | q[3]) & BM_U32_MASK;
    return rem;
}

bm_status bm_u64_to_dec(bm_u64 v, char *out, size_t out_sz)
{
    char rev[24];
    size_t n = 0;
    size_t i;

    if (out == NULL) {
        return BM_ERR_INVALID_ARG;
    }
    if (!bm_u64_fits(v)) {
        if (out_sz > 0) {
            out[0] = '\0';
        }
        return BM_ERR_OVERFLOW;
    }
    if (out_sz < 2) {
        if (out_sz == 1) {
            out[0] = '\0';
        }
        return BM_ERR_BUFFER_TOO_SMALL;
    }
    if (bm_u64_is_zero(v)) {
        out[0] = '0';
        out[1] = '\0';
        return BM_OK;
    }
    while (!bm_u64_is_zero(v) && n < sizeof(rev)) {
        rev[n++] = (char)('0' + (int)bm_u64_div10_inplace(&v));
    }
    if (n + 1 > out_sz) {
        out[0] = '\0';
        return BM_ERR_BUFFER_TOO_SMALL;
    }
    for (i = 0; i < n; i++) {
        out[i] = rev[n - 1 - i];
    }
    out[n] = '\0';
    return BM_OK;
}

bm_status bm_u64_to_hex(bm_u64 v, char *out, size_t out_sz)
{
    static const char hex[] = "0123456789ABCDEF";
    int i;

    if (out == NULL) {
        return BM_ERR_INVALID_ARG;
    }
    if (!bm_u64_fits(v)) {
        if (out_sz > 0) {
            out[0] = '\0';
        }
        return BM_ERR_OVERFLOW;
    }
    if (out_sz < 17) {
        if (out_sz > 0) {
            out[0] = '\0';
        }
        return BM_ERR_BUFFER_TOO_SMALL;
    }
    for (i = 0; i < 8; i++) {
        out[i] = hex[(v.hi >> ((7 - i) * 4)) & 0xFUL];
        out[8 + i] = hex[(v.lo >> ((7 - i) * 4)) & 0xFUL];
    }
    out[16] = '\0';
    return BM_OK;
}

bm_status bm_u64_parse_dec(const char *s, bm_u64 *out)
{
    bm_u64 acc = bm_u64_zero();
    size_t i = 0;
    bm_status st;

    if (s == NULL || out == NULL || s[0] == '\0') {
        return BM_ERR_INVALID_ARG;
    }
    while (s[i] != '\0') {
        unsigned char c = (unsigned char)s[i];
        bm_u32 digit;

        if (!isdigit(c)) {
            *out = bm_u64_zero();
            return BM_ERR_INVALID_ARG;
        }
        digit = (bm_u32)(c - (unsigned char)'0');
        st = bm_u64_mul_u32(acc, 10UL, &acc);
        if (st != BM_OK) {
            *out = bm_u64_zero();
            return st;
        }
        st = bm_u64_add_u32(acc, digit, &acc);
        if (st != BM_OK) {
            *out = bm_u64_zero();
            return st;
        }
        i++;
    }
    *out = acc;
    return BM_OK;
}

void bm_put_be32(unsigned char *buf, bm_u32 v)
{
    buf[0] = (unsigned char)((v >> 24) & 0xFFUL);
    buf[1] = (unsigned char)((v >> 16) & 0xFFUL);
    buf[2] = (unsigned char)((v >> 8) & 0xFFUL);
    buf[3] = (unsigned char)(v & 0xFFUL);
}

bm_u32 bm_get_be32(const unsigned char *buf)
{
    return (((bm_u32)buf[0] << 24) |
            ((bm_u32)buf[1] << 16) |
            ((bm_u32)buf[2] << 8) |
            ((bm_u32)buf[3])) & BM_U32_MASK;
}

void bm_put_be64(unsigned char *buf, bm_u64 v)
{
    bm_put_be32(buf, v.hi);
    bm_put_be32(buf + 4, v.lo);
}

bm_u64 bm_get_be64(const unsigned char *buf)
{
    bm_u64 v;
    v.hi = bm_get_be32(buf);
    v.lo = bm_get_be32(buf + 4);
    return v;
}

void bm_lcg_init(bm_lcg *rng, bm_u64 seed)
{
    if (rng == NULL) {
        return;
    }
    rng->initial_seed = bm_u64_make(seed.hi, seed.lo);
    rng->state = rng->initial_seed;
    rng->steps = bm_u64_zero();
    rng->step_overflow = 0;
}

void bm_lcg_init_u32(bm_lcg *rng, bm_u32 seed_lo)
{
    bm_lcg_init(rng, bm_u64_from_u32(seed_lo));
}

static bm_u64 bm_u64_add_mod64(bm_u64 a, bm_u64 b)
{
    bm_u32 alo = a.lo & BM_U32_MASK;
    bm_u32 blo = b.lo & BM_U32_MASK;
    bm_u32 carry = (blo > (BM_U32_MAX - alo)) ? 1UL : 0UL;
    bm_u64 res;

    res.lo = (alo + blo) & BM_U32_MASK;
    res.hi = ((a.hi & BM_U32_MASK) + (b.hi & BM_U32_MASK) + carry) &
             BM_U32_MASK;
    return res;
}

bm_u32 bm_lcg_next(bm_lcg *rng)
{
    bm_u64 mult = bm_u64_make(BM_LCG_MULT_HI, BM_LCG_MULT_LO);
    bm_u64 inc = bm_u64_make(BM_LCG_INC_HI, BM_LCG_INC_LO);
    bm_u64 prod;
    bm_u64 next_steps;

    bm_u64_mul_raw(rng->state, mult, &prod, NULL);
    rng->state = bm_u64_add_mod64(prod, inc);
    if (bm_u64_add_u32(rng->steps, 1UL, &next_steps) == BM_OK) {
        rng->steps = next_steps;
    } else {
        rng->step_overflow = 1;
    }
    return rng->state.hi & BM_U32_MASK;
}

bm_u64 bm_lcg_derive_seed(bm_u64 base_seed, bm_u32 worker_id,
                          bm_u32 stream_id)
{
    bm_lcg tmp;
    bm_u64 mixed;
    int i;

    mixed.hi = (base_seed.hi ^ ((worker_id * BM_MIX_PHI_32) & BM_U32_MASK)) &
               BM_U32_MASK;
    mixed.lo = (base_seed.lo ^ ((stream_id * BM_MIX_GAM_32) & BM_U32_MASK)) &
               BM_U32_MASK;
    bm_lcg_init(&tmp, mixed);
    for (i = 0; i < 4; i++) {
        (void)bm_lcg_next(&tmp);
    }
    return tmp.state;
}

bm_status bm_lcg_next_bounded_u32(bm_lcg *rng, bm_u32 count, bm_u32 *out)
{
    bm_u32 min_accept;
    bm_u32 val;

    if (rng == NULL || out == NULL || count == 0UL || !bm_u32_fits(count)) {
        return BM_ERR_INVALID_ARG;
    }
    if (count == 1UL) {
        (void)bm_lcg_next(rng);
        *out = 0UL;
        return BM_OK;
    }
    /*
     * Exact rejection threshold: min_accept = (2^32 - count) mod count.
     * The accepted range [min_accept, 2^32 - 1] has length divisible by count,
     * and min_accept == 0 whenever count is a power of two.
     */
    min_accept = ((BM_U32_MAX - count) + 1UL) % count;
    do {
        val = bm_lcg_next(rng);
    } while (val < min_accept);

    *out = val % count;
    return BM_OK;
}

bm_status bm_lcg_next_key_1based(bm_lcg *rng, bm_u32 key_count, bm_u32 *out)
{
    bm_u32 idx = 0UL;
    bm_status st;

    if (rng == NULL || out == NULL || key_count == 0UL ||
        !bm_u32_fits(key_count)) {
        return BM_ERR_INVALID_ARG;
    }
    st = bm_lcg_next_bounded_u32(rng, key_count, &idx);
    if (st != BM_OK) {
        return st;
    }
    *out = (idx + 1UL) & BM_U32_MASK;
    return BM_OK;
}

bm_status bm_lcg_next_range_u32(bm_lcg *rng, bm_u32 min_val, bm_u32 max_val,
                                bm_u32 *out)
{
    bm_u32 span;
    bm_u32 off = 0UL;
    bm_status st;

    if (rng == NULL || out == NULL ||
        !bm_u32_fits(min_val) || !bm_u32_fits(max_val) ||
        min_val > max_val) {
        return BM_ERR_INVALID_ARG;
    }
    if (min_val == 0UL && max_val == BM_U32_MAX) {
        *out = bm_lcg_next(rng);
        return BM_OK;
    }
    span = ((max_val - min_val) + 1UL) & BM_U32_MASK;
    st = bm_lcg_next_bounded_u32(rng, span, &off);
    if (st != BM_OK) {
        return st;
    }
    *out = (min_val + off) & BM_U32_MASK;
    return BM_OK;
}

bm_status bm_scratch_key_make(bm_u32 base_records, bm_u32 worker_id,
                              bm_u32 slots_per_worker, bm_u32 slot_idx,
                              bm_u32 *out_key)
{
    bm_u32 woff;
    bm_u32 soff;
    bm_u32 off1;
    bm_status st;

    if (out_key == NULL) {
        return BM_ERR_INVALID_ARG;
    }
    if (!bm_u32_fits(base_records) || !bm_u32_fits(worker_id) ||
        !bm_u32_fits(slots_per_worker) || !bm_u32_fits(slot_idx)) {
        *out_key = 0UL;
        return BM_ERR_OVERFLOW;
    }
    if (worker_id == 0UL || slots_per_worker == 0UL ||
        slot_idx >= slots_per_worker) {
        *out_key = 0UL;
        return BM_ERR_INVALID_ARG;
    }
    st = bm_u32_mul(worker_id - 1UL, slots_per_worker, &woff);
    if (st != BM_OK) {
        *out_key = 0UL;
        return st;
    }
    st = bm_u32_add(woff, slot_idx, &soff);
    if (st != BM_OK) {
        *out_key = 0UL;
        return st;
    }
    st = bm_u32_add(soff, 1UL, &off1);
    if (st != BM_OK) {
        *out_key = 0UL;
        return st;
    }
    return bm_u32_add(base_records, off1, out_key);
}

bm_u32 bm_crc32_init(void)
{
    return 0xFFFFFFFFUL;
}

bm_status bm_crc32_update(bm_u32 *crc, const unsigned char *data, size_t len)
{
    size_t i;
    int bit;
    bm_u32 c;

    if (crc == NULL || !bm_u32_fits(*crc)) {
        return BM_ERR_INVALID_ARG;
    }
    if (data == NULL && len > 0) {
        return BM_ERR_INVALID_ARG;
    }
    c = *crc;
    for (i = 0; i < len; i++) {
        c ^= (bm_u32)data[i];
        for (bit = 0; bit < 8; bit++) {
            if ((c & 1UL) != 0UL) {
                c = ((c >> 1) ^ 0xEDB88320UL) & BM_U32_MASK;
            } else {
                c = (c >> 1) & BM_U32_MASK;
            }
        }
    }
    *crc = c;
    return BM_OK;
}

bm_u32 bm_crc32_final(bm_u32 crc)
{
    return (crc ^ 0xFFFFFFFFUL) & BM_U32_MASK;
}

static void bm_record_payload_rng(const bm_record_id *spec, bm_lcg *prng)
{
    bm_u64 pseed;

    pseed.hi = (spec->record_id ^
                ((spec->generation * BM_MIX_PHI_32) & BM_U32_MASK)) &
               BM_U32_MASK;
    pseed.lo = (spec->seed_lo ^
                ((spec->worker_id * BM_MIX_GAM_32) & BM_U32_MASK)) &
               BM_U32_MASK;
    bm_lcg_init(prng, pseed);
}

bm_status bm_record_encode(const bm_record_id *spec, unsigned char *buf,
                           size_t buf_len, bm_u32 *out_checksum)
{
    bm_u32 plen;
    bm_u32 pos = 0UL;
    bm_lcg prng;
    bm_u32 crc;
    bm_status st;

    if (spec == NULL || buf == NULL) {
        return BM_ERR_INVALID_ARG;
    }
    if (spec->version != BM_RECORD_VERSION) {
        return BM_ERR_VERSION_MISMATCH;
    }
    if (!bm_u32_fits(spec->record_id) ||
        !bm_u32_fits(spec->generation) ||
        !bm_u32_fits(spec->seed_lo) ||
        !bm_u32_fits(spec->worker_id) ||
        !bm_u32_fits(spec->payload_len)) {
        return BM_ERR_INVALID_ARG;
    }
    plen = spec->payload_len;
    if (spec->record_id == 0UL || plen > BM_RECORD_MAX_PAYLOAD) {
        return BM_ERR_INVALID_ARG;
    }
    /* Compare header and payload lengths without narrowing 65536 to size_t. */
    if (buf_len < (size_t)BM_RECORD_HDR_LEN ||
        (buf_len - (size_t)BM_RECORD_HDR_LEN) < (size_t)plen) {
        return BM_ERR_BUFFER_TOO_SMALL;
    }

    bm_put_be32(buf + 0, BM_RECORD_MAGIC);
    bm_put_be32(buf + 4, BM_RECORD_VERSION);
    bm_put_be32(buf + 8, spec->record_id);
    bm_put_be32(buf + 12, spec->generation);
    bm_put_be32(buf + 16, spec->seed_lo);
    bm_put_be32(buf + 20, spec->worker_id);
    bm_put_be32(buf + 24, plen);

    bm_record_payload_rng(spec, &prng);
    while (pos < plen) {
        bm_u32 w = bm_lcg_next(&prng);
        unsigned char wb[4];
        bm_u32 k;

        bm_put_be32(wb, w);
        for (k = 0UL; k < 4UL && pos < plen; k++) {
            buf[BM_RECORD_HDR_LEN + pos] = wb[k];
            pos++;
        }
    }

    crc = bm_crc32_init();
    st = bm_crc32_update(&crc, buf, 28);
    if (st != BM_OK) {
        return st;
    }
    st = bm_crc32_update(&crc, buf + BM_RECORD_HDR_LEN, (size_t)plen);
    if (st != BM_OK) {
        return st;
    }
    crc = bm_crc32_final(crc);
    bm_put_be32(buf + 28, crc);

    if (out_checksum != NULL) {
        *out_checksum = crc;
    }
    return BM_OK;
}

bm_status bm_record_verify(const unsigned char *buf, size_t buf_len,
                           const bm_record_id *expected,
                           bm_record_id *out_parsed)
{
    bm_record_id parsed;
    bm_u32 magic;
    bm_u32 calc_crc;
    bm_u32 pos = 0UL;
    bm_lcg prng;
    bm_status st;

    if (buf == NULL) {
        return BM_ERR_INVALID_ARG;
    }
    if (buf_len < (size_t)BM_RECORD_HDR_LEN) {
        return BM_ERR_CORRUPT_RECORD;
    }

    magic = bm_get_be32(buf + 0);
    parsed.version = bm_get_be32(buf + 4);
    parsed.record_id = bm_get_be32(buf + 8);
    parsed.generation = bm_get_be32(buf + 12);
    parsed.seed_lo = bm_get_be32(buf + 16);
    parsed.worker_id = bm_get_be32(buf + 20);
    parsed.payload_len = bm_get_be32(buf + 24);
    parsed.checksum = bm_get_be32(buf + 28);

    if (magic != BM_RECORD_MAGIC) {
        return BM_ERR_CORRUPT_RECORD;
    }
    if (parsed.version != BM_RECORD_VERSION) {
        return BM_ERR_VERSION_MISMATCH;
    }
    if (parsed.record_id == 0UL || parsed.payload_len > BM_RECORD_MAX_PAYLOAD) {
        return BM_ERR_CORRUPT_RECORD;
    }
    /* Compare without narrowing BM_RECORD_HDR_LEN + payload_len to size_t. */
    if ((buf_len - (size_t)BM_RECORD_HDR_LEN) < (size_t)parsed.payload_len) {
        return BM_ERR_CORRUPT_RECORD;
    }

    calc_crc = bm_crc32_init();
    st = bm_crc32_update(&calc_crc, buf, 28);
    if (st != BM_OK) {
        return st;
    }
    st = bm_crc32_update(&calc_crc, buf + BM_RECORD_HDR_LEN,
                         (size_t)parsed.payload_len);
    if (st != BM_OK) {
        return st;
    }
    calc_crc = bm_crc32_final(calc_crc);
    if (calc_crc != parsed.checksum) {
        return BM_ERR_CHECKSUM_MISMATCH;
    }

    bm_record_payload_rng(&parsed, &prng);
    while (pos < parsed.payload_len) {
        bm_u32 w = bm_lcg_next(&prng);
        unsigned char wb[4];
        bm_u32 k;

        bm_put_be32(wb, w);
        for (k = 0UL; k < 4UL && pos < parsed.payload_len; k++) {
            if (buf[BM_RECORD_HDR_LEN + pos] != wb[k]) {
                return BM_ERR_CORRUPT_RECORD;
            }
            pos++;
        }
    }

    if (expected != NULL) {
        if (expected->version != parsed.version) {
            return BM_ERR_VERSION_MISMATCH;
        }
        if (expected->record_id != parsed.record_id ||
            expected->generation != parsed.generation ||
            expected->seed_lo != parsed.seed_lo ||
            expected->worker_id != parsed.worker_id ||
            expected->payload_len != parsed.payload_len) {
            return BM_ERR_IDENTITY_MISMATCH;
        }
    }

    if (out_parsed != NULL) {
        *out_parsed = parsed;
    }
    return BM_OK;
}

static int selftest_lcg_vector(bm_u32 seed_lo,
                               bm_u32 v1, bm_u32 v2, bm_u32 v3,
                               bm_u32 v4, bm_u32 v1000)
{
    bm_lcg rng;
    bm_u32 last = 0UL;
    int i;

    bm_lcg_init_u32(&rng, seed_lo);
    if (bm_lcg_next(&rng) != v1) {
        return 0;
    }
    if (bm_lcg_next(&rng) != v2) {
        return 0;
    }
    if (bm_lcg_next(&rng) != v3) {
        return 0;
    }
    if (bm_lcg_next(&rng) != v4) {
        return 0;
    }
    for (i = 5; i <= 1000; i++) {
        last = bm_lcg_next(&rng);
    }
    if (last != v1000) {
        return 0;
    }
    if (rng.steps.hi != 0UL || rng.steps.lo != 1000UL || rng.step_overflow) {
        return 0;
    }
    return 1;
}

static int selftest_vectors(void)
{
    if (!selftest_lcg_vector(0UL,
                             0x14057B7EUL, 0x1A08EE11UL,
                             0x9AF67822UL, 0x66B61AE9UL,
                             0x0C861315UL)) {
        return 0;
    }
    if (!selftest_lcg_vector(1UL,
                             0x6C576FACUL, 0x826886B3UL,
                             0xA5FAE199UL, 0x620355CDUL,
                             0xF517FF66UL)) {
        return 0;
    }
    if (!selftest_lcg_vector(0x12345678UL,
                             0xCB0D39C4UL, 0x892351F2UL,
                             0x09A5A9A9UL, 0x1B37F974UL,
                             0xC9B397A1UL)) {
        return 0;
    }
    if (!selftest_lcg_vector(0xDEADBEEFUL,
                             0xA6C875F0UL, 0x21665162UL,
                             0x95B91286UL, 0x7A4E746DUL,
                             0x7654D084UL)) {
        return 0;
    }
    return 1;
}

static int selftest_arith(void)
{
    bm_u32 r32 = 0UL;
    bm_u64 a;
    bm_u64 b;
    bm_u64 q;
    bm_u64 r;
    char dec[32];

    if (bm_u32_add(BM_U32_MAX, 1UL, &r32) != BM_ERR_OVERFLOW) {
        return 0;
    }
    if (bm_u32_sub(0UL, 1UL, &r32) != BM_ERR_UNDERFLOW) {
        return 0;
    }
    if (bm_u32_mul(0x10000UL, 0x10000UL, &r32) != BM_ERR_OVERFLOW) {
        return 0;
    }
    if (bm_u64_add(bm_u64_max(), bm_u64_from_u32(1UL), &q) != BM_ERR_OVERFLOW) {
        return 0;
    }
    if (bm_u64_sub(bm_u64_zero(), bm_u64_from_u32(1UL), &q) !=
        BM_ERR_UNDERFLOW) {
        return 0;
    }
    a = bm_u64_make(0x00000001UL, 0x00000000UL);
    b = bm_u64_make(0x00000001UL, 0x00000000UL);
    if (bm_u64_mul(a, b, &q) != BM_ERR_OVERFLOW) {
        return 0;
    }
    a = bm_u64_from_u32(1000000000UL);
    b = bm_u64_from_u32(1000000000UL);
    if (bm_u64_mul(a, b, &q) != BM_OK) {
        return 0;
    }
    if (bm_u64_to_dec(q, dec, sizeof(dec)) != BM_OK ||
        strcmp(dec, "1000000000000000000") != 0) {
        return 0;
    }
    if (bm_u64_divmod(q, bm_u64_zero(), &a, &r) != BM_ERR_DIV_ZERO) {
        return 0;
    }
    if (bm_u64_divmod(q, bm_u64_from_u32(1000000000UL), &a, &r) != BM_OK ||
        a.hi != 0UL || a.lo != 1000000000UL || !bm_u64_is_zero(r)) {
        return 0;
    }
    if (bm_u64_parse_dec("18446744073709551615", &a) != BM_OK ||
        bm_u64_cmp(a, bm_u64_max()) != 0) {
        return 0;
    }
    if (bm_u64_parse_dec("18446744073709551616", &a) != BM_ERR_OVERFLOW) {
        return 0;
    }
    return 1;
}

static int selftest_bounded(void)
{
    static const bm_u32 exp100[4] = { 48UL, 7UL, 93UL, 41UL };
    bm_lcg rng;
    bm_u32 val = 0UL;
    bm_u32 skey = 0UL;
    int i;

    bm_lcg_init_u32(&rng, 1UL);
    if (bm_lcg_next_bounded_u32(&rng, 0UL, &val) != BM_ERR_INVALID_ARG) {
        return 0;
    }
    for (i = 0; i < 4; i++) {
        if (bm_lcg_next_bounded_u32(&rng, 100UL, &val) != BM_OK ||
            val != exp100[i]) {
            return 0;
        }
    }
    /* Exercise rejection sampling: seed=1, bound=2147483649 skips 1st draw. */
    bm_lcg_init_u32(&rng, 1UL);
    if (bm_lcg_next_bounded_u32(&rng, 2147483649UL, &val) != BM_OK ||
        val != 40404658UL || rng.steps.hi != 0UL || rng.steps.lo != 2UL) {
        return 0;
    }
    if (bm_lcg_next_key_1based(&rng, 1UL, &val) != BM_OK || val != 1UL) {
        return 0;
    }
    if (bm_scratch_key_make(1000UL, 2UL, 10UL, 3UL, &skey) != BM_OK ||
        skey != 1014UL) {
        return 0;
    }
    if (bm_scratch_key_make(BM_U32_MAX, 1UL, 1UL, 0UL, &skey) !=
        BM_ERR_OVERFLOW) {
        return 0;
    }
    return 1;
}

static int selftest_record(void)
{
    bm_record_id spec;
    bm_record_id parsed;
    unsigned char buf[BM_RECORD_HDR_LEN + 64];
    bm_u32 crc = 0UL;

    spec.version = BM_RECORD_VERSION;
    spec.record_id = 42UL;
    spec.generation = 3UL;
    spec.seed_lo = 0x12345678UL;
    spec.worker_id = 7UL;
    spec.payload_len = 64UL;
    spec.checksum = 0UL;

    if (bm_record_encode(&spec, buf, sizeof(buf), &crc) != BM_OK) {
        return 0;
    }
    if (crc != 0xFC432062UL) {
        return 0;
    }
    if (buf[BM_RECORD_HDR_LEN + 0] != 0x25U ||
        buf[BM_RECORD_HDR_LEN + 1] != 0xB5U ||
        buf[BM_RECORD_HDR_LEN + 2] != 0xAFU ||
        buf[BM_RECORD_HDR_LEN + 3] != 0x39U) {
        return 0;
    }
    if (bm_record_verify(buf, sizeof(buf), &spec, &parsed) != BM_OK) {
        return 0;
    }
    if (parsed.checksum != 0xFC432062UL) {
        return 0;
    }

    /* Corrupt one payload byte and verify checksum failure. */
    buf[BM_RECORD_HDR_LEN + 10] ^= 0x01U;
    if (bm_record_verify(buf, sizeof(buf), &spec, NULL) !=
        BM_ERR_CHECKSUM_MISMATCH) {
        return 0;
    }
    buf[BM_RECORD_HDR_LEN + 10] ^= 0x01U;

    /* Wrong expected record_id must fail with IDENTITY_MISMATCH. */
    spec.record_id = 43UL;
    if (bm_record_verify(buf, sizeof(buf), &spec, NULL) !=
        BM_ERR_IDENTITY_MISMATCH) {
        return 0;
    }
    return 1;
}

bm_status bm_prim_selftest(bm_selftest_result *out)
{
    bm_selftest_result res;
    bm_rep_info rep;

    memset(&res, 0, sizeof(res));
    res.rep_ok = (bm_check_representation(&rep) == BM_OK) ? 1 : 0;
    if (res.rep_ok) {
        res.vectors_ok = selftest_vectors();
        res.arith_ok = selftest_arith();
        res.bounded_ok = selftest_bounded();
        res.record_ok = selftest_record();
    }

    if (res.rep_ok && res.vectors_ok && res.arith_ok &&
        res.bounded_ok && res.record_ok) {
        res.overall = BM_OK;
    } else if (!res.rep_ok) {
        res.overall = BM_ERR_UNSUPPORTED_REP;
    } else {
        res.overall = BM_ERR_SELF_TEST_FAIL;
    }

    if (out != NULL) {
        *out = res;
    }
    return res.overall;
}

#ifndef BMPRIM_NO_MAIN

static int fail_exit(void)
{
    (void)fflush(stdout);
    (void)fflush(stderr);
#ifdef __OS400__
    abort();
#endif
    return EXIT_FAILURE;
}

static int str_starts_with(const char *s, const char *prefix)
{
    size_t i = 0;
    while (prefix[i] != '\0') {
        if (s[i] != prefix[i]) {
            return 0;
        }
        i++;
    }
    return 1;
}

static int trim_copy_checked(const char *src, char *dst, size_t dst_sz)
{
    size_t start = 0;
    size_t end;
    size_t n;

    if (dst_sz == 0) {
        return 0;
    }
    while (src[start] == ' ') {
        start++;
    }
    end = strlen(src);
    while (end > start && src[end - 1] == ' ') {
        end--;
    }
    n = end - start;
    if (n >= dst_sz) {
        dst[0] = '\0';
        return 0;
    }
    memcpy(dst, src + start, n);
    dst[n] = '\0';
    return 1;
}

static const char *endian_name(bm_endian e)
{
    if (e == BM_ENDIAN_BIG) {
        return "BIG";
    }
    if (e == BM_ENDIAN_LITTLE) {
        return "LITTLE";
    }
    return "UNKNOWN";
}

int main(int argc, char **argv)
{
    bm_rep_info rep;
    bm_selftest_result st_res;
    bm_status st;
    int has_mode_selftest = 0;
    int has_seed = 0;
    int has_count = 0;
    int has_bound = 0;
    bm_u64 seq_seed = bm_u64_from_u32(BM_LCG_DEFAULT_SEED_LO);
    bm_u32 seq_count = 0UL;
    bm_u32 seq_bound = 0UL;
    int i;

    for (i = 1; i < argc; i++) {
        char arg[128];
        if (!trim_copy_checked(argv[i], arg, sizeof(arg))) {
            fprintf(stderr, "BMPRIM ERROR: ARGUMENT TOO LONG\n");
            return fail_exit();
        }
        if (arg[0] == '\0') {
            continue;
        }
        if (strcmp(arg, "MODE=SELFTEST") == 0) {
            if (has_mode_selftest) {
                fprintf(stderr, "BMPRIM ERROR: DUPLICATE MODE\n");
                return fail_exit();
            }
            has_mode_selftest = 1;
        } else if (str_starts_with(arg, "SEED=")) {
            if (has_seed || bm_u64_parse_dec(arg + 5, &seq_seed) != BM_OK) {
                fprintf(stderr, "BMPRIM ERROR: INVALID SEED\n");
                return fail_exit();
            }
            has_seed = 1;
        } else if (str_starts_with(arg, "COUNT=")) {
            bm_u64 cnt;
            if (has_count || bm_u64_parse_dec(arg + 6, &cnt) != BM_OK ||
                cnt.hi != 0UL || cnt.lo == 0UL || cnt.lo > 10000UL) {
                fprintf(stderr, "BMPRIM ERROR: INVALID COUNT\n");
                return fail_exit();
            }
            seq_count = cnt.lo;
            has_count = 1;
        } else if (str_starts_with(arg, "BOUND=")) {
            bm_u64 bnd;
            if (has_bound || bm_u64_parse_dec(arg + 6, &bnd) != BM_OK ||
                bnd.hi != 0UL || bnd.lo == 0UL) {
                fprintf(stderr, "BMPRIM ERROR: INVALID BOUND\n");
                return fail_exit();
            }
            seq_bound = bnd.lo;
            has_bound = 1;
        } else {
            fprintf(stderr, "BMPRIM ERROR: UNKNOWN ARG\n");
            return fail_exit();
        }
    }

    if (has_mode_selftest && (has_seed || has_count || has_bound)) {
        fprintf(stderr, "BMPRIM ERROR: CONFLICTING OPTIONS\n");
        return fail_exit();
    }
    if ((has_seed || has_bound) && !has_count) {
        fprintf(stderr, "BMPRIM ERROR: COUNT REQUIRED FOR SEQUENCE\n");
        return fail_exit();
    }

    st = bm_check_representation(&rep);
    if (st != BM_OK) {
        printf("BENCH_VER=1.0\n");
        printf("REP_CHECK=FAIL\n");
        printf("PRIM_STATUS=%s\n", bm_status_name(st));
        if (fflush(stdout) == EOF || ferror(stdout)) {
            abort();
        }
        return fail_exit();
    }

    st = bm_prim_selftest(&st_res);

    printf("BENCH_VER=1.0\n");
    printf("PRIM_VER=%lu\n", BM_PRIM_VERSION);
    printf("LCG_ALG=KNUTH_MMIX_64_HI32\n");
    printf("LCG_MULT_HEX=5851F42D4C957F2D\n");
    printf("LCG_INC_HEX=14057B7EF767814F\n");
    printf("LCG_MOD=2POW64\n");
    printf("RECORD_VERSION=%lu\n", BM_RECORD_VERSION);
    printf("RECORD_HDR_LEN=%lu\n", BM_RECORD_HDR_LEN);
    printf("REP_CHAR_BIT=%lu\n", rep.char_bits);
    printf("REP_ULONG_BYTES=%lu\n", rep.ulong_bytes);
    printf("REP_SIZE_T_BYTES=%lu\n", rep.size_t_bytes);
    printf("REP_ENDIAN=%s\n", endian_name(rep.endian));
    printf("REP_CHECK=%s\n", st_res.rep_ok ? "OK" : "FAIL");
    printf("SELFTEST_VECTORS=%s\n", st_res.vectors_ok ? "PASS" : "FAIL");
    printf("SELFTEST_ARITH=%s\n", st_res.arith_ok ? "PASS" : "FAIL");
    printf("SELFTEST_BOUNDED=%s\n", st_res.bounded_ok ? "PASS" : "FAIL");
    printf("SELFTEST_RECORD=%s\n", st_res.record_ok ? "PASS" : "FAIL");
    printf("PRIM_STATUS=%s\n", bm_status_name(st));

    if (st == BM_OK && has_count) {
        bm_lcg rng;
        bm_u32 k;
        char seed_dec[24];

        (void)bm_u64_to_dec(seq_seed, seed_dec, sizeof(seed_dec));
        printf("SEQ_SEED=%s\n", seed_dec);
        printf("SEQ_COUNT=%lu\n", seq_count);
        bm_lcg_init(&rng, seq_seed);
        if (seq_bound > 0UL) {
            printf("SEQ_BOUND=%lu\n", seq_bound);
            for (k = 0UL; k < seq_count; k++) {
                bm_u32 bval = 0UL;
                if (bm_lcg_next_bounded_u32(&rng, seq_bound, &bval) != BM_OK) {
                    return fail_exit();
                }
                printf("SEQ_%lu=%lu\n", k, bval);
            }
        } else {
            for (k = 0UL; k < seq_count; k++) {
                bm_u32 val = bm_lcg_next(&rng);
                printf("SEQ_%lu=%08lX\n", k, val);
            }
        }
    }

    if (fflush(stdout) == EOF || ferror(stdout)) {
        abort();
    }
    if (st != BM_OK) {
        return fail_exit();
    }
    return 0;
}

#endif /* BMPRIM_NO_MAIN */
