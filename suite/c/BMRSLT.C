/* Portable C89 structured result persistence, validation, and export. */
#if !defined(__OS400__) && (defined(__unix__) || defined(__APPLE__))
#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200112L
#endif
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#define BM_HAS_POSIX 1
#else
#define BM_HAS_POSIX 0
#endif

#include "BMRSLT.H"

#include <ctype.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>

#define BM_LINE_BUF 1024
#define BM_MAX_NATIVE_LINE 512
#define BM_REC_BUF_INIT 8192
#define BM_FNV_OFFSET 2166136261UL
#define BM_FNV_PRIME 16777619UL

#define BM_REQ_SCHEMA   0x01U
#define BM_REQ_RUNVER   0x02U
#define BM_REQ_WORKLOAD 0x04U
#define BM_REQ_RUNID    0x08U
#define BM_REQ_STATUS   0x10U
#define BM_REQ_ALL      0x1FU

#ifdef __OS400__
#ifdef __EXTENDED__
#include <recio.h>
#include <xxfdbk.h>
#endif
#pragma linkage(QCMDEXC, OS)
void QCMDEXC(const char *cmd, const unsigned char *len_packed_15_5);
#define BM_DEFAULT_INPUT_MODE "LIVE_OS400"
#else
#define BM_DEFAULT_INPUT_MODE "HOST_CLI"
#endif

static int fail_exit(void)
{
    (void)fflush(stdout);
    (void)fflush(stderr);
#ifdef __OS400__
    abort();
#endif
    return EXIT_FAILURE;
}

static void set_err(char *err, size_t err_sz, const char *msg)
{
    size_t n;
    if (err == NULL || err_sz == 0) {
        return;
    }
    n = strlen(msg);
    if (n >= err_sz) {
        n = err_sz - 1;
    }
    memcpy(err, msg, n);
    err[n] = '\0';
}

/* Exact copy that fails closed if src would be truncated. */
static int copy_str_exact(char *dst, size_t dst_sz, const char *src)
{
    size_t n;
    if (dst == NULL || dst_sz == 0 || src == NULL) {
        return 0;
    }
    n = strlen(src);
    if (n >= dst_sz) {
        return 0;
    }
    memcpy(dst, src, n + 1);
    return 1;
}

static void trim_inplace(char *s)
{
    size_t len;
    size_t start = 0;

    if (s == NULL) {
        return;
    }
    len = strlen(s);
    while (len > 0 && (s[len - 1] == '\n' || s[len - 1] == '\r' ||
                       s[len - 1] == ' ' || s[len - 1] == '\t')) {
        s[--len] = '\0';
    }
    while (s[start] == ' ' || s[start] == '\t') {
        start++;
    }
    if (start > 0) {
        memmove(s, s + start, len - start + 1);
    }
}

static int has_outer_space(const char *s)
{
    size_t len;
    if (s == NULL || s[0] == '\0') {
        return 0;
    }
    len = strlen(s);
    return (s[0] == ' ' || s[0] == '\t' ||
            s[len - 1] == ' ' || s[len - 1] == '\t');
}

/*
 * Map EBCDIC/ASCII execution-charset CCSID-invariant characters to their
 * canonical ISO-646 / ASCII byte values. Returns -1 for any disallowed or
 * CCSID-variant character (such as []\|$#@{}!^~` or control bytes).
 */
static int char_to_ascii_inv(char c)
{
    switch (c) {
    case ' ': return 0x20;
    case '"': return 0x22;
    case '%': return 0x25;
    case '&': return 0x26;
    case '\'': return 0x27;
    case '(': return 0x28;
    case ')': return 0x29;
    case '*': return 0x2A;
    case '+': return 0x2B;
    case ',': return 0x2C;
    case '-': return 0x2D;
    case '.': return 0x2E;
    case '/': return 0x2F;
    case '0': return 0x30;
    case '1': return 0x31;
    case '2': return 0x32;
    case '3': return 0x33;
    case '4': return 0x34;
    case '5': return 0x35;
    case '6': return 0x36;
    case '7': return 0x37;
    case '8': return 0x38;
    case '9': return 0x39;
    case ':': return 0x3A;
    case ';': return 0x3B;
    case '<': return 0x3C;
    case '=': return 0x3D;
    case '>': return 0x3E;
    case '?': return 0x3F;
    case 'A': return 0x41;
    case 'B': return 0x42;
    case 'C': return 0x43;
    case 'D': return 0x44;
    case 'E': return 0x45;
    case 'F': return 0x46;
    case 'G': return 0x47;
    case 'H': return 0x48;
    case 'I': return 0x49;
    case 'J': return 0x4A;
    case 'K': return 0x4B;
    case 'L': return 0x4C;
    case 'M': return 0x4D;
    case 'N': return 0x4E;
    case 'O': return 0x4F;
    case 'P': return 0x50;
    case 'Q': return 0x51;
    case 'R': return 0x52;
    case 'S': return 0x53;
    case 'T': return 0x54;
    case 'U': return 0x55;
    case 'V': return 0x56;
    case 'W': return 0x57;
    case 'X': return 0x58;
    case 'Y': return 0x59;
    case 'Z': return 0x5A;
    case '_': return 0x5F;
    case 'a': return 0x61;
    case 'b': return 0x62;
    case 'c': return 0x63;
    case 'd': return 0x64;
    case 'e': return 0x65;
    case 'f': return 0x66;
    case 'g': return 0x67;
    case 'h': return 0x68;
    case 'i': return 0x69;
    case 'j': return 0x6A;
    case 'k': return 0x6B;
    case 'l': return 0x6C;
    case 'm': return 0x6D;
    case 'n': return 0x6E;
    case 'o': return 0x6F;
    case 'p': return 0x70;
    case 'q': return 0x71;
    case 'r': return 0x72;
    case 's': return 0x73;
    case 't': return 0x74;
    case 'u': return 0x75;
    case 'v': return 0x76;
    case 'w': return 0x77;
    case 'x': return 0x78;
    case 'y': return 0x79;
    case 'z': return 0x7A;
    default: return -1;
    }
}

static int is_dec_digit(char c)
{
    int a = char_to_ascii_inv(c);
    return (a >= 0x30 && a <= 0x39);
}

static unsigned long dec_digit_val(char c)
{
    return (unsigned long)(char_to_ascii_inv(c) - 0x30);
}

static int has_bad_chars(const char *s, int forbid_comma)
{
    size_t i;
    if (s == NULL) {
        return 1;
    }
    for (i = 0; s[i] != '\0'; i++) {
        if (char_to_ascii_inv(s[i]) < 0) {
            return 1;
        }
        if (forbid_comma && s[i] == ',') {
            return 1;
        }
    }
    return 0;
}

#if defined(__OS400__) || defined(BM_TEST_INTERNAL)
static int is_os400_ident(const char *s)
{
    size_t i;
    size_t len;
    if (s == NULL || s[0] == '\0') {
        return 0;
    }
    len = strlen(s);
    if (len > 10) {
        return 0;
    }
    for (i = 0; i < len; i++) {
        char c = s[i];
        int a = char_to_ascii_inv(c);
        int ok = ((a >= 0x41 && a <= 0x5A) ||
                  (a >= 0x30 && a <= 0x39) ||
                  a == 0x5F || a == 0x2E ||
                  c == '$' || c == '#' || c == '@' ||
                  (i == 0 && a == 0x2A));
        if (!ok) {
            return 0;
        }
    }
    return 1;
}

static char to_upper_inv(char c)
{
    static const char up[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
    int a = char_to_ascii_inv(c);
    if (a >= 0x61 && a <= 0x7A) {
        return up[a - 0x61];
    }
    return c;
}

/* Parse native LIB/FILE(MBR), LIB/FILE, FILE(MBR), or FILE into upper parts. */
static int parse_os400_native_id(const char *path, char lib[12],
                                 char file[12], char mbr[12])
{
    char tmp[64];
    char *slash;
    char *lp;
    char *rp;
    size_t i;

    if (path == NULL || path[0] == '\0' || strlen(path) >= sizeof(tmp)) {
        return 0;
    }
    strcpy(tmp, path);
    trim_inplace(tmp);
    for (i = 0; tmp[i] != '\0'; i++) {
        tmp[i] = to_upper_inv(tmp[i]);
    }
    if (tmp[0] == '/' || tmp[0] == '.') {
        return 0;
    }
    (void)copy_str_exact(lib, 12, "*LIBL");
    (void)copy_str_exact(mbr, 12, "*FIRST");

    lp = strchr(tmp, '(');
    if (lp != NULL) {
        rp = strchr(lp + 1, ')');
        if (rp == NULL || rp[1] != '\0') {
            return 0;
        }
        *lp = '\0';
        *rp = '\0';
        if (!copy_str_exact(mbr, 12, lp + 1) || !is_os400_ident(mbr)) {
            return 0;
        }
    }
    slash = strchr(tmp, '/');
    if (slash != NULL) {
        if (strchr(slash + 1, '/') != NULL) {
            return 0;
        }
        *slash = '\0';
        if (!copy_str_exact(lib, 12, tmp) || !is_os400_ident(lib)) {
            return 0;
        }
        if (!copy_str_exact(file, 12, slash + 1) || !is_os400_ident(file)) {
            return 0;
        }
    } else {
        if (!copy_str_exact(file, 12, tmp) || !is_os400_ident(file)) {
            return 0;
        }
    }
    return 1;
}

/*
 * Conservative OS/400 native alias check: if either native path cannot be
 * parsed, fail CLOSED (return 1). If both parse and share the same file with
 * either using *LIBL or *FIRST, they may resolve to the same physical member.
 */
static int os400_native_paths_may_alias(const char *a, const char *b)
{
    char la[12], fa[12], ma[12];
    char lb[12], fb[12], mb[12];
    int lib_match;
    int mbr_match;

    if (!parse_os400_native_id(a, la, fa, ma) ||
        !parse_os400_native_id(b, lb, fb, mb)) {
        return 1;
    }
    if (strcmp(fa, fb) != 0) {
        return 0;
    }
    lib_match = (strcmp(la, lb) == 0 || la[0] == '*' || lb[0] == '*');
    mbr_match = (strcmp(ma, mb) == 0 || ma[0] == '*' || mb[0] == '*');
    return (lib_match && mbr_match);
}
#endif

static void strip_dot_slash(const char *in, char *out, size_t out_sz)
{
    while (in[0] == '.' && in[1] == '/') {
        in += 2;
        while (*in == '/') {
            in++;
        }
    }
    (void)copy_str_exact(out, out_sz, in);
}

static int paths_refer_to_same_file(const char *a, const char *b)
{
    char na[256];
    char nb[256];

    if (a == NULL || b == NULL || a[0] == '\0' || b[0] == '\0') {
        return 0;
    }
    if (strcmp(a, b) == 0) {
        return 1;
    }
    na[0] = '\0';
    nb[0] = '\0';
    strip_dot_slash(a, na, sizeof(na));
    strip_dot_slash(b, nb, sizeof(nb));
    if (na[0] != '\0' && strcmp(na, nb) == 0) {
        return 1;
    }
#ifdef __OS400__
    if (os400_native_paths_may_alias(a, b)) {
        return 1;
    }
#endif
#if BM_HAS_POSIX
    {
        struct stat sa;
        struct stat sb;
        if (stat(a, &sa) == 0 && stat(b, &sb) == 0) {
            if (sa.st_dev == sb.st_dev && sa.st_ino == sb.st_ino) {
                return 1;
            }
        }
    }
#endif
    return 0;
}

/* ---------- Portable C89 64-bit unsigned integer arithmetic ---------- */

bm_u64_t bm_u64_zero(void)
{
    bm_u64_t v;
    v.hi = 0UL;
    v.lo = 0UL;
    return v;
}

bm_u64_t bm_u64_from_u32(unsigned long x)
{
    bm_u64_t v;
    v.hi = 0UL;
    v.lo = x & BM_U32_MASK;
    return v;
}

int bm_u64_is_zero(bm_u64_t v)
{
    return ((v.hi & BM_U32_MASK) == 0UL && (v.lo & BM_U32_MASK) == 0UL);
}

int bm_u64_cmp(bm_u64_t a, bm_u64_t b)
{
    unsigned long ah = a.hi & BM_U32_MASK;
    unsigned long bh = b.hi & BM_U32_MASK;
    unsigned long al = a.lo & BM_U32_MASK;
    unsigned long bl = b.lo & BM_U32_MASK;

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

static void bm_u64_add_u32(bm_u64_t *acc, unsigned long x, int *ovf)
{
    unsigned long alo = acc->lo & BM_U32_MASK;
    unsigned long ahi = acc->hi & BM_U32_MASK;
    unsigned long xv = x & BM_U32_MASK;
    unsigned long carry = (xv > (BM_U32_MASK - alo)) ? 1UL : 0UL;

    acc->lo = (alo + xv) & BM_U32_MASK;
    if (carry != 0UL) {
        if (ahi == BM_U32_MASK) {
            *ovf = 1;
        }
        acc->hi = (ahi + 1UL) & BM_U32_MASK;
    }
}

static unsigned long bm_u64_div10(bm_u64_t *v)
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

static int bm_u64_mul10_add(bm_u64_t *v, unsigned long digit)
{
    bm_u64_t a;
    bm_u64_t b;
    unsigned long carry;
    int ovf = 0;

    if ((v->hi & 0xE0000000UL) != 0UL) {
        return 0;
    }
    a.hi = ((v->hi << 3) | ((v->lo >> 29) & 0x7UL)) & BM_U32_MASK;
    a.lo = (v->lo << 3) & BM_U32_MASK;

    b.hi = ((v->hi << 1) | ((v->lo >> 31) & 0x1UL)) & BM_U32_MASK;
    b.lo = (v->lo << 1) & BM_U32_MASK;

    carry = (b.lo > (BM_U32_MASK - a.lo)) ? 1UL : 0UL;
    v->lo = (a.lo + b.lo) & BM_U32_MASK;
    if (b.hi > (BM_U32_MASK - a.hi)) {
        return 0;
    }
    v->hi = (a.hi + b.hi) & BM_U32_MASK;
    if (carry != 0UL) {
        if (v->hi == BM_U32_MASK) {
            return 0;
        }
        v->hi = (v->hi + 1UL) & BM_U32_MASK;
    }
    bm_u64_add_u32(v, digit, &ovf);
    return ovf ? 0 : 1;
}

int bm_u64_parse_dec(const char *s, bm_u64_t *out)
{
    bm_u64_t acc = bm_u64_zero();
    size_t i = 0;

    if (s == NULL || s[0] == '\0') {
        return 0;
    }
    while (s[i] != '\0') {
        if (!is_dec_digit(s[i])) {
            return 0;
        }
        if (!bm_u64_mul10_add(&acc, dec_digit_val(s[i]))) {
            return 0;
        }
        i++;
    }
    *out = acc;
    return 1;
}

void bm_u64_to_dec(bm_u64_t v, char *out, size_t out_sz)
{
    static const char digs[] = "0123456789";
    char rev[24];
    size_t n = 0;
    size_t i;

    if (out_sz < 2) {
        if (out_sz == 1) {
            out[0] = '\0';
        }
        return;
    }
    if (bm_u64_is_zero(v)) {
        out[0] = '0';
        out[1] = '\0';
        return;
    }
    while (!bm_u64_is_zero(v) && n < sizeof(rev)) {
        rev[n++] = digs[bm_u64_div10(&v)];
    }
    if (n >= out_sz) {
        n = out_sz - 1;
    }
    for (i = 0; i < n; i++) {
        out[i] = rev[n - 1 - i];
    }
    out[n] = '\0';
}

/* ---------- Tagged value helpers ---------- */

const char *bm_val_state_str(enum bm_val_state st)
{
    switch (st) {
    case BM_VAL_PRESENT:
        return "PRESENT";
    case BM_VAL_UNSUPPORTED:
        return "UNSUPPORTED";
    case BM_VAL_INVALID:
        return "INVALID";
    default:
        return "MISSING";
    }
}

static int parse_sentinel_state(const char *s, enum bm_val_state *st)
{
    if (strcmp(s, "MISSING") == 0) {
        *st = BM_VAL_MISSING;
        return 1;
    }
    if (strcmp(s, "UNSUPPORTED") == 0) {
        *st = BM_VAL_UNSUPPORTED;
        return 1;
    }
    if (strcmp(s, "INVALID") == 0) {
        *st = BM_VAL_INVALID;
        return 1;
    }
    return 0;
}

void bm_u64_field_set(bm_u64_field_t *f, bm_u64_t v)
{
    f->state = BM_VAL_PRESENT;
    f->val = v;
}

void bm_u64_field_set_state(bm_u64_field_t *f, enum bm_val_state st)
{
    f->state = st;
    f->val = bm_u64_zero();
}

void bm_dec_field_set(bm_dec_field_t *f, bm_u64_t scaled, unsigned int scale)
{
    f->state = BM_VAL_PRESENT;
    f->scaled = scaled;
    f->scale = scale;
}

void bm_dec_field_set_state(bm_dec_field_t *f, enum bm_val_state st,
                            unsigned int scale)
{
    f->state = st;
    f->scaled = bm_u64_zero();
    f->scale = scale;
}

int bm_str_field_set(bm_str_field_t *f, const char *s)
{
    enum bm_val_state dummy;
    if (s == NULL || s[0] == '\0' || has_outer_space(s) ||
        has_bad_chars(s, 0)) {
        return 0;
    }
    if (parse_sentinel_state(s, &dummy)) {
        return 0;
    }
    if (!copy_str_exact(f->val, sizeof(f->val), s)) {
        return 0;
    }
    f->state = BM_VAL_PRESENT;
    return 1;
}

void bm_str_field_set_state(bm_str_field_t *f, enum bm_val_state st)
{
    f->state = st;
    f->val[0] = '\0';
}

static int parse_u64_field(const char *s, bm_u64_field_t *f)
{
    enum bm_val_state st;
    bm_u64_t v;

    if (s == NULL || s[0] == '\0') {
        return 0;
    }
    if (parse_sentinel_state(s, &st)) {
        bm_u64_field_set_state(f, st);
        return 1;
    }
    if (!bm_u64_parse_dec(s, &v)) {
        return 0;
    }
    bm_u64_field_set(f, v);
    return 1;
}

static void format_u64_field(const bm_u64_field_t *f, char *out, size_t sz)
{
    if (f->state != BM_VAL_PRESENT) {
        (void)copy_str_exact(out, sz, bm_val_state_str(f->state));
        return;
    }
    bm_u64_to_dec(f->val, out, sz);
}

static int parse_dec_field(const char *s, unsigned int scale,
                           bm_dec_field_t *f)
{
    enum bm_val_state st;
    bm_u64_t acc = bm_u64_zero();
    size_t i = 0;
    int seen_dot = 0;
    int seen_digit = 0;
    unsigned int frac_digits = 0;

    if (s == NULL || s[0] == '\0') {
        return 0;
    }
    if (parse_sentinel_state(s, &st)) {
        bm_dec_field_set_state(f, st, scale);
        return 1;
    }
    while (s[i] != '\0') {
        if (s[i] == '.') {
            if (seen_dot) {
                return 0;
            }
            seen_dot = 1;
        } else if (is_dec_digit(s[i])) {
            seen_digit = 1;
            if (seen_dot) {
                if (frac_digits >= scale) {
                    return 0;
                }
                frac_digits++;
            }
            if (!bm_u64_mul10_add(&acc, dec_digit_val(s[i]))) {
                return 0;
            }
        } else {
            return 0;
        }
        i++;
    }
    if (!seen_digit) {
        return 0;
    }
    while (frac_digits < scale) {
        if (!bm_u64_mul10_add(&acc, 0UL)) {
            return 0;
        }
        frac_digits++;
    }
    bm_dec_field_set(f, acc, scale);
    return 1;
}

static void format_dec_field(const bm_dec_field_t *f, char *out, size_t sz)
{
    char digits[32];
    size_t len;
    unsigned int scale = f->scale;
    size_t pos = 0;
    size_t i;

    if (f->state != BM_VAL_PRESENT) {
        (void)copy_str_exact(out, sz, bm_val_state_str(f->state));
        return;
    }
    bm_u64_to_dec(f->scaled, digits, sizeof(digits));
    if (scale == 0U) {
        (void)copy_str_exact(out, sz, digits);
        return;
    }
    len = strlen(digits);
    if (len <= (size_t)scale) {
        size_t zeros = (size_t)scale - len;
        if (pos + 2 < sz) {
            out[pos++] = '0';
            out[pos++] = '.';
        }
        for (i = 0; i < zeros && pos + 1 < sz; i++) {
            out[pos++] = '0';
        }
        for (i = 0; i < len && pos + 1 < sz; i++) {
            out[pos++] = digits[i];
        }
        out[pos] = '\0';
    } else {
        size_t int_len = len - (size_t)scale;
        for (i = 0; i < int_len && pos + 1 < sz; i++) {
            out[pos++] = digits[i];
        }
        if (pos + 1 < sz) {
            out[pos++] = '.';
        }
        for (i = int_len; i < len && pos + 1 < sz; i++) {
            out[pos++] = digits[i];
        }
        out[pos] = '\0';
    }
}

static int parse_str_field(const char *s, bm_str_field_t *f)
{
    enum bm_val_state st;
    if (s == NULL || s[0] == '\0' || has_outer_space(s) ||
        has_bad_chars(s, 0)) {
        return 0;
    }
    if (parse_sentinel_state(s, &st)) {
        bm_str_field_set_state(f, st);
        return 1;
    }
    if (!copy_str_exact(f->val, sizeof(f->val), s)) {
        return 0;
    }
    f->state = BM_VAL_PRESENT;
    return 1;
}

static int parse_lstr_field(const char *s, bm_lstr_field_t *f)
{
    enum bm_val_state st;
    if (s == NULL || s[0] == '\0' || has_outer_space(s) ||
        has_bad_chars(s, 0)) {
        return 0;
    }
    if (parse_sentinel_state(s, &st)) {
        f->state = st;
        f->val[0] = '\0';
        return 1;
    }
    if (!copy_str_exact(f->val, sizeof(f->val), s)) {
        return 0;
    }
    f->state = BM_VAL_PRESENT;
    return 1;
}

static const char *str_field_wire(const bm_str_field_t *f)
{
    if (f->state != BM_VAL_PRESENT) {
        return bm_val_state_str(f->state);
    }
    return f->val;
}

static const char *lstr_field_wire(const bm_lstr_field_t *f)
{
    if (f->state != BM_VAL_PRESENT) {
        return bm_val_state_str(f->state);
    }
    return f->val;
}

/* ---------- Init & validation ---------- */

void bm_phase_init(bm_phase_result_t *ph)
{
    memset(ph, 0, sizeof(*ph));
    ph->raw_rate.scale = 3U;
    ph->secondary_rate.scale = 3U;
    ph->cpu_pct.scale = 1U;
    ph->ci95_pct.scale = 2U;
    ph->rse_pct.scale = 2U;
    (void)copy_str_exact(ph->raw_rate_unit, sizeof(ph->raw_rate_unit),
                         "ops/s");
    (void)copy_str_exact(ph->secondary_rate_unit,
                         sizeof(ph->secondary_rate_unit), "NONE");
    (void)copy_str_exact(ph->phase_status, sizeof(ph->phase_status), "OK");
}

void bm_result_init(bm_result_t *res)
{
    memset(res, 0, sizeof(*res));
    (void)copy_str_exact(res->schema_version, sizeof(res->schema_version),
                         BM_SCHEMA_VERSION);
    (void)copy_str_exact(res->run_version, sizeof(res->run_version),
                         BM_DEFAULT_RUN_VERSION);
    (void)copy_str_exact(res->workload_version, sizeof(res->workload_version),
                         BM_DEFAULT_WORKLOAD_VERSION);
    (void)copy_str_exact(res->terminal_status, sizeof(res->terminal_status),
                         "COMPLETED");
    res->proc_cap.scale = 2U;
    res->dataset_mult.scale = 2U;
    (void)bm_str_field_set(&res->input_mode, BM_DEFAULT_INPUT_MODE);
}

static int parse_schema_major(const char *ver, unsigned long *major_out)
{
    const char *dot;
    char mbuf[16];
    bm_u64_t v;
    bm_u64_t mv;
    size_t len;

    if (ver == NULL || ver[0] == '\0') {
        return 0;
    }
    dot = strchr(ver, '.');
    if (dot == NULL || dot == ver || dot[1] == '\0') {
        return 0;
    }
    len = (size_t)(dot - ver);
    if (len >= sizeof(mbuf)) {
        return 0;
    }
    memcpy(mbuf, ver, len);
    mbuf[len] = '\0';
    if (!bm_u64_parse_dec(mbuf, &v) || v.hi != 0UL) {
        return 0;
    }
    if (!bm_u64_parse_dec(dot + 1, &mv)) {
        return 0;
    }
    *major_out = v.lo;
    return 1;
}

static int valid_terminal_status(const char *s)
{
    return (strcmp(s, "COMPLETED") == 0 ||
            strcmp(s, "DEGRADED") == 0 ||
            strcmp(s, "OVERRUN") == 0 ||
            strcmp(s, "ABORTED") == 0 ||
            strcmp(s, "FAILED") == 0);
}

static int valid_str_field(const bm_str_field_t *f)
{
    if (f->state != BM_VAL_PRESENT) {
        return 1;
    }
    return (f->val[0] != '\0' && !has_outer_space(f->val) &&
            !has_bad_chars(f->val, 0));
}

static int valid_lstr_field(const bm_lstr_field_t *f)
{
    if (f->state != BM_VAL_PRESENT) {
        return 1;
    }
    return (f->val[0] != '\0' && !has_outer_space(f->val) &&
            !has_bad_chars(f->val, 0));
}

int bm_result_validate(const bm_result_t *res, char *err, size_t err_sz)
{
    unsigned long maj = 0UL;
    size_t i;

    if (res == NULL) {
        set_err(err, err_sz, "NULL_RESULT");
        return 0;
    }
    if (!parse_schema_major(res->schema_version, &maj)) {
        set_err(err, err_sz, "INVALID_SCHEMA_VERSION");
        return 0;
    }
    if (maj != BM_SCHEMA_MAJOR) {
        set_err(err, err_sz, "UNSUPPORTED_SCHEMA_MAJOR");
        return 0;
    }
    if (res->run_version[0] == '\0' || has_outer_space(res->run_version) ||
        has_bad_chars(res->run_version, 1)) {
        set_err(err, err_sz, "INVALID_RUN_VERSION");
        return 0;
    }
    if (res->workload_version[0] == '\0' ||
        has_outer_space(res->workload_version) ||
        has_bad_chars(res->workload_version, 1)) {
        set_err(err, err_sz, "INVALID_WORKLOAD_VERSION");
        return 0;
    }
    if (res->run_id[0] == '\0' || has_outer_space(res->run_id) ||
        has_bad_chars(res->run_id, 1)) {
        set_err(err, err_sz, "INVALID_RUN_ID");
        return 0;
    }
    if (!valid_terminal_status(res->terminal_status)) {
        set_err(err, err_sz, "INVALID_TERMINAL_STATUS");
        return 0;
    }
    if (res->proc_cap.scale != 2U || res->dataset_mult.scale != 2U) {
        set_err(err, err_sz, "INVALID_DECIMAL_SCALE");
        return 0;
    }
    if (!valid_str_field(&res->run_timestamp_utc) ||
        !valid_str_field(&res->input_mode) ||
        !valid_str_field(&res->migrated_from) ||
        !valid_str_field(&res->discovery_status) ||
        !valid_str_field(&res->os_release) ||
        !valid_str_field(&res->arch) ||
        !valid_str_field(&res->model) ||
        !valid_str_field(&res->sys_name) ||
        !valid_str_field(&res->prcfeat) ||
        !valid_str_field(&res->threads_src) ||
        !valid_str_field(&res->main_stg_src) ||
        !valid_str_field(&res->main_stg_exact) ||
        !valid_str_field(&res->compiler_name) ||
        !valid_lstr_field(&res->compiler_opts) ||
        !valid_str_field(&res->build_profile) ||
        !valid_str_field(&res->rng_algo) ||
        !valid_str_field(&res->qpfradj) ||
        !valid_str_field(&res->qmaxactlvl) ||
        !valid_str_field(&res->qbaspool_exact) ||
        !valid_str_field(&res->pool_name) ||
        !valid_str_field(&res->pool_sbs) ||
        !valid_str_field(&res->pool_sbslib) ||
        !valid_str_field(&res->pool_paging) ||
        !valid_str_field(&res->pool_grant_exact) ||
        !valid_str_field(&res->pool_match_status) ||
        !valid_str_field(&res->pool_effective_match) ||
        !valid_str_field(&res->priming_mode) ||
        !valid_str_field(&res->durability_mode) ||
        !valid_str_field(&res->concurrency_mode) ||
        !valid_str_field(&res->sweep_spec) ||
        !valid_str_field(&res->terminal_reason)) {
        set_err(err, err_sz, "INVALID_STRING_FIELD");
        return 0;
    }
    if (res->phase_count > BM_MAX_PHASES) {
        set_err(err, err_sz, "TOO_MANY_PHASES");
        return 0;
    }
    for (i = 0; i < res->phase_count; i++) {
        const bm_phase_result_t *ph = &res->phases[i];
        if (ph->phase_name[0] == '\0' || has_outer_space(ph->phase_name) ||
            has_bad_chars(ph->phase_name, 1) ||
            ph->phase_kind[0] == '\0' || has_outer_space(ph->phase_kind) ||
            has_bad_chars(ph->phase_kind, 1) ||
            ph->workload_ver[0] == '\0' ||
            has_outer_space(ph->workload_ver) ||
            has_bad_chars(ph->workload_ver, 1) ||
            ph->raw_rate_unit[0] == '\0' ||
            has_outer_space(ph->raw_rate_unit) ||
            has_bad_chars(ph->raw_rate_unit, 1) ||
            ph->secondary_rate_unit[0] == '\0' ||
            has_outer_space(ph->secondary_rate_unit) ||
            has_bad_chars(ph->secondary_rate_unit, 1) ||
            ph->phase_status[0] == '\0' ||
            has_outer_space(ph->phase_status) ||
            has_bad_chars(ph->phase_status, 1)) {
            set_err(err, err_sz, "INVALID_PHASE_METADATA");
            return 0;
        }
        if (ph->raw_rate.scale != 3U || ph->secondary_rate.scale != 3U ||
            ph->cpu_pct.scale != 1U || ph->ci95_pct.scale != 2U ||
            ph->rse_pct.scale != 2U) {
            set_err(err, err_sz, "INVALID_DECIMAL_SCALE");
            return 0;
        }
    }
    return 1;
}

/* ---------- Canonical ASCII FNV-1a checksum & buffered writer ---------- */

static unsigned long fnv_update_byte(unsigned long h, unsigned long b)
{
    h ^= (b & 0xFFUL);
    return (h * BM_FNV_PRIME) & BM_U32_MASK;
}

static unsigned long fnv_update_line_ascii(unsigned long h, const char *s)
{
    size_t i;
    for (i = 0; s[i] != '\0'; i++) {
        int ab = char_to_ascii_inv(s[i]);
        unsigned long b = (ab >= 0) ? (unsigned long)ab : 0x3FUL;
        h = fnv_update_byte(h, b);
    }
    /* Always include canonical LF (0x0A) so lost newlines alter checksum. */
    return fnv_update_byte(h, 0x0AUL);
}

struct bm_mem_buf {
    char *data;
    size_t len;
    size_t cap;
};

static int mem_buf_init(struct bm_mem_buf *b)
{
    b->data = (char *)malloc(BM_REC_BUF_INIT);
    if (b->data == NULL) {
        b->len = 0;
        b->cap = 0;
        return 0;
    }
    b->len = 0;
    b->cap = BM_REC_BUF_INIT;
    return 1;
}

static void mem_buf_free(struct bm_mem_buf *b)
{
    free(b->data);
    b->data = NULL;
    b->len = 0;
    b->cap = 0;
}

static int mem_buf_append(struct bm_mem_buf *b, const char *s, size_t n)
{
    if (b->len + n + 1 > b->cap) {
        size_t ncap = b->cap * 2;
        char *nd;
        while (ncap < b->len + n + 1) {
            ncap *= 2;
        }
        nd = (char *)realloc(b->data, ncap);
        if (nd == NULL) {
            return 0;
        }
        b->data = nd;
        b->cap = ncap;
    }
    memcpy(b->data + b->len, s, n);
    b->len += n;
    b->data[b->len] = '\0';
    return 1;
}

#ifdef __OS400__
static size_t buf_max_line_len(const struct bm_mem_buf *b)
{
    size_t max_l = 0;
    size_t cur_l = 0;
    size_t i;

    for (i = 0; i < b->len; i++) {
        if (b->data[i] == '\n') {
            if (cur_l > max_l) {
                max_l = cur_l;
            }
            cur_l = 0;
        } else {
            cur_l++;
        }
    }
    if (cur_l > max_l) {
        max_l = cur_l;
    }
    return max_l;
}
#endif

#ifdef __OS400__
static int os400_query_member_rcdlen(const char *path, size_t *rcdlen_out)
{
#ifdef __EXTENDED__
    _RFILE *rfp;
    _XXOPFB_T *opfb;

    rfp = _Ropen(path, "rr");
    if (rfp == NULL) {
        return 0;
    }
    opfb = _Ropnfbk(rfp);
    if (opfb != NULL && opfb->pgm_record_len > 0) {
        *rcdlen_out = (size_t)opfb->pgm_record_len;
        (void)_Rclose(rfp);
        return 1;
    }
    (void)_Rclose(rfp);
#else
    (void)path;
    (void)rcdlen_out;
#endif
    return 0;
}
#endif

static int buf_emit_line(struct bm_mem_buf *b, unsigned long *hash,
                         const char *line)
{
    size_t n = strlen(line);
    if (n > BM_MAX_NATIVE_LINE) {
        return 0;
    }
    if (hash != NULL) {
        *hash = fnv_update_line_ascii(*hash, line);
    }
    return (mem_buf_append(b, line, n) && mem_buf_append(b, "\n", 1));
}

static void u32_to_hex8(unsigned long v, char out[9])
{
    static const char hex[] = "0123456789ABCDEF";
    int i;
    for (i = 7; i >= 0; i--) {
        out[i] = hex[v & 0x0FUL];
        v >>= 4;
    }
    out[8] = '\0';
}

static int buf_emit_kv_str(struct bm_mem_buf *b, unsigned long *hash,
                           const char *k, const char *v)
{
    char line[BM_LINE_BUF];
    size_t kl = strlen(k);
    size_t vl = strlen(v);

    if (kl + vl + 2 >= sizeof(line)) {
        return 0;
    }
    memcpy(line, k, kl);
    line[kl] = '=';
    memcpy(line + kl + 1, v, vl);
    line[kl + 1 + vl] = '\0';
    return buf_emit_line(b, hash, line);
}

static int buf_emit_kv_u64(struct bm_mem_buf *b, unsigned long *hash,
                           const char *k, const bm_u64_field_t *f)
{
    char vbuf[32];
    format_u64_field(f, vbuf, sizeof(vbuf));
    return buf_emit_kv_str(b, hash, k, vbuf);
}

static int buf_emit_kv_dec(struct bm_mem_buf *b, unsigned long *hash,
                           const char *k, const bm_dec_field_t *f)
{
    char vbuf[40];
    format_dec_field(f, vbuf, sizeof(vbuf));
    return buf_emit_kv_str(b, hash, k, vbuf);
}

static int buf_emit_phase_row(struct bm_mem_buf *b, unsigned long *hash,
                              size_t idx, const bm_phase_result_t *ph)
{
    char line[BM_LINE_BUF];
    char b_n[32], b_areq[32], b_agrt[32];
    char b_set[32], b_wrk[32], b_ver[32], b_ovh[32];
    char b_wc[32], b_fc[32], b_rc[32], b_lt[32];
    char b_rr[40], b_sr[40], b_cpu[40];
    char b_sc[32], b_si[32], b_ci[40], b_rse[40];

    format_u64_field(&ph->workers_n, b_n, sizeof(b_n));
    format_u64_field(&ph->actlvl_req, b_areq, sizeof(b_areq));
    format_u64_field(&ph->actlvl_grant, b_agrt, sizeof(b_agrt));
    format_u64_field(&ph->setup_ms, b_set, sizeof(b_set));
    format_u64_field(&ph->timed_work_ms, b_wrk, sizeof(b_wrk));
    format_u64_field(&ph->verify_ms, b_ver, sizeof(b_ver));
    format_u64_field(&ph->overhead_ms, b_ovh, sizeof(b_ovh));
    format_u64_field(&ph->work_count, b_wc, sizeof(b_wc));
    format_u64_field(&ph->failure_count, b_fc, sizeof(b_fc));
    format_u64_field(&ph->retry_count, b_rc, sizeof(b_rc));
    format_u64_field(&ph->lock_timeouts, b_lt, sizeof(b_lt));
    format_dec_field(&ph->raw_rate, b_rr, sizeof(b_rr));
    format_dec_field(&ph->secondary_rate, b_sr, sizeof(b_sr));
    format_dec_field(&ph->cpu_pct, b_cpu, sizeof(b_cpu));
    format_u64_field(&ph->sample_count, b_sc, sizeof(b_sc));
    format_u64_field(&ph->sample_interval_ms, b_si, sizeof(b_si));
    format_dec_field(&ph->ci95_pct, b_ci, sizeof(b_ci));
    format_dec_field(&ph->rse_pct, b_rse, sizeof(b_rse));

    sprintf(line,
            "PHASE_ROW=%lu,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,"
            "%s,%s,%s,%s,%s,%s,%s,%s,%s,%s",
            (unsigned long)idx, ph->phase_name, ph->phase_kind,
            ph->workload_ver, b_n, b_areq, b_agrt, b_set, b_wrk, b_ver,
            b_ovh, b_wc, b_fc, b_rc, b_lt, b_rr, ph->raw_rate_unit, b_sr,
            ph->secondary_rate_unit, b_cpu, b_sc, b_si, b_ci, b_rse,
            ph->phase_status);
    return buf_emit_line(b, hash, line);
}

static int serialize_kv_buf(struct bm_mem_buf *b, const bm_result_t *res)
{
    unsigned long hash = BM_FNV_OFFSET;
    char cbuf[32];
    size_t i;

    if (!buf_emit_line(b, NULL, "BEGIN_RUN")) {
        return 0;
    }
    if (!buf_emit_kv_str(b, &hash, "SCHEMA_VERSION", res->schema_version) ||
        !buf_emit_kv_str(b, &hash, "RUN_VERSION", res->run_version) ||
        !buf_emit_kv_str(b, &hash, "WORKLOAD_VERSION",
                         res->workload_version) ||
        !buf_emit_kv_str(b, &hash, "RUN_ID", res->run_id) ||
        !buf_emit_kv_str(b, &hash, "RUN_TIMESTAMP_UTC",
                         str_field_wire(&res->run_timestamp_utc)) ||
        !buf_emit_kv_str(b, &hash, "INPUT_MODE",
                         str_field_wire(&res->input_mode)) ||
        !buf_emit_kv_str(b, &hash, "MIGRATED_FROM",
                         str_field_wire(&res->migrated_from)) ||
        !buf_emit_kv_u64(b, &hash, "LEGACY_OMITTED_ROWS",
                         &res->legacy_omitted_rows) ||
        !buf_emit_kv_str(b, &hash, "DISCOVERY_STATUS",
                         str_field_wire(&res->discovery_status)) ||
        !buf_emit_kv_str(b, &hash, "OS_RELEASE",
                         str_field_wire(&res->os_release)) ||
        !buf_emit_kv_str(b, &hash, "ARCH", str_field_wire(&res->arch)) ||
        !buf_emit_kv_str(b, &hash, "MODEL", str_field_wire(&res->model)) ||
        !buf_emit_kv_str(b, &hash, "SYS_NAME",
                         str_field_wire(&res->sys_name)) ||
        !buf_emit_kv_str(b, &hash, "PRCFEAT", str_field_wire(&res->prcfeat)) ||
        !buf_emit_kv_u64(b, &hash, "THREADS", &res->threads) ||
        !buf_emit_kv_str(b, &hash, "THREADS_SRC",
                         str_field_wire(&res->threads_src)) ||
        !buf_emit_kv_dec(b, &hash, "PROC_CAP", &res->proc_cap) ||
        !buf_emit_kv_u64(b, &hash, "MAIN_STG_KB", &res->main_stg_kb) ||
        !buf_emit_kv_str(b, &hash, "MAIN_STG_SRC",
                         str_field_wire(&res->main_stg_src)) ||
        !buf_emit_kv_str(b, &hash, "MAIN_STG_EXACT",
                         str_field_wire(&res->main_stg_exact)) ||
        !buf_emit_kv_str(b, &hash, "COMPILER_NAME",
                         str_field_wire(&res->compiler_name)) ||
        !buf_emit_kv_str(b, &hash, "COMPILER_OPTS",
                         lstr_field_wire(&res->compiler_opts)) ||
        !buf_emit_kv_str(b, &hash, "BUILD_PROFILE",
                         str_field_wire(&res->build_profile)) ||
        !buf_emit_kv_u64(b, &hash, "RNG_SEED", &res->rng_seed) ||
        !buf_emit_kv_str(b, &hash, "RNG_ALGO",
                         str_field_wire(&res->rng_algo)) ||
        !buf_emit_kv_str(b, &hash, "QPFRADJ", str_field_wire(&res->qpfradj)) ||
        !buf_emit_kv_str(b, &hash, "QMAXACTLVL",
                         str_field_wire(&res->qmaxactlvl)) ||
        !buf_emit_kv_u64(b, &hash, "QBASPOOL_KB", &res->qbaspool_kb) ||
        !buf_emit_kv_str(b, &hash, "QBASPOOL_EXACT",
                         str_field_wire(&res->qbaspool_exact)) ||
        !buf_emit_kv_u64(b, &hash, "POOL_ID", &res->pool_id) ||
        !buf_emit_kv_str(b, &hash, "POOL_NAME",
                         str_field_wire(&res->pool_name)) ||
        !buf_emit_kv_str(b, &hash, "POOL_SBS",
                         str_field_wire(&res->pool_sbs)) ||
        !buf_emit_kv_str(b, &hash, "POOL_SBSLIB",
                         str_field_wire(&res->pool_sbslib)) ||
        !buf_emit_kv_str(b, &hash, "POOL_PAGING",
                         str_field_wire(&res->pool_paging)) ||
        !buf_emit_kv_u64(b, &hash, "POOL_REQ_KB", &res->pool_req_kb) ||
        !buf_emit_kv_u64(b, &hash, "POOL_GRANT_KB", &res->pool_grant_kb) ||
        !buf_emit_kv_str(b, &hash, "POOL_GRANT_EXACT",
                         str_field_wire(&res->pool_grant_exact)) ||
        !buf_emit_kv_u64(b, &hash, "ACTLVL_REQ", &res->actlvl_req) ||
        !buf_emit_kv_u64(b, &hash, "ACTLVL_GRANT", &res->actlvl_grant) ||
        !buf_emit_kv_str(b, &hash, "POOL_MATCH_STATUS",
                         str_field_wire(&res->pool_match_status)) ||
        !buf_emit_kv_str(b, &hash, "POOL_EFFECTIVE_MATCH",
                         str_field_wire(&res->pool_effective_match)) ||
        !buf_emit_kv_dec(b, &hash, "DATASET_MULT", &res->dataset_mult) ||
        !buf_emit_kv_u64(b, &hash, "DATASET_KB", &res->dataset_kb) ||
        !buf_emit_kv_u64(b, &hash, "INDEX_KB", &res->index_kb) ||
        !buf_emit_kv_u64(b, &hash, "TOTAL_STORAGE_KB",
                         &res->total_storage_kb) ||
        !buf_emit_kv_u64(b, &hash, "RECORD_COUNT", &res->record_count) ||
        !buf_emit_kv_u64(b, &hash, "RECORD_BYTES", &res->record_bytes) ||
        !buf_emit_kv_u64(b, &hash, "KEY_BYTES", &res->key_bytes) ||
        !buf_emit_kv_u64(b, &hash, "INDEX_COUNT", &res->index_count) ||
        !buf_emit_kv_str(b, &hash, "PRIMING_MODE",
                         str_field_wire(&res->priming_mode)) ||
        !buf_emit_kv_u64(b, &hash, "PRIMING_WARMUP_SEC",
                         &res->priming_warmup_sec) ||
        !buf_emit_kv_str(b, &hash, "DURABILITY_MODE",
                         str_field_wire(&res->durability_mode)) ||
        !buf_emit_kv_u64(b, &hash, "WAITRCD_SEC", &res->waitrcd_sec) ||
        !buf_emit_kv_str(b, &hash, "CONCURRENCY_MODE",
                         str_field_wire(&res->concurrency_mode)) ||
        !buf_emit_kv_str(b, &hash, "SWEEP_SPEC",
                         str_field_wire(&res->sweep_spec)) ||
        !buf_emit_kv_u64(b, &hash, "WALL_BUDGET_SEC",
                         &res->wall_budget_sec) ||
        !buf_emit_kv_u64(b, &hash, "CLEANUP_RESERVE_SEC",
                         &res->cleanup_reserve_sec) ||
        !buf_emit_kv_u64(b, &hash, "SETUP_DURATION_MS",
                         &res->setup_duration_ms) ||
        !buf_emit_kv_u64(b, &hash, "TIMED_WORK_DURATION_MS",
                         &res->timed_work_duration_ms) ||
        !buf_emit_kv_u64(b, &hash, "VERIFICATION_DURATION_MS",
                         &res->verification_duration_ms) ||
        !buf_emit_kv_u64(b, &hash, "COLLECTION_OVERHEAD_MS",
                         &res->collection_overhead_ms) ||
        !buf_emit_kv_u64(b, &hash, "TOTAL_WALL_DURATION_MS",
                         &res->total_wall_duration_ms) ||
        !buf_emit_kv_u64(b, &hash, "TOTAL_WORK_COUNT",
                         &res->total_work_count) ||
        !buf_emit_kv_u64(b, &hash, "TOTAL_FAILURE_COUNT",
                         &res->total_failure_count) ||
        !buf_emit_kv_u64(b, &hash, "TOTAL_RETRY_COUNT",
                         &res->total_retry_count) ||
        !buf_emit_kv_str(b, &hash, "TERMINAL_STATUS",
                         res->terminal_status) ||
        !buf_emit_kv_str(b, &hash, "TERMINAL_REASON",
                         str_field_wire(&res->terminal_reason))) {
        return 0;
    }

    bm_u64_to_dec(bm_u64_from_u32((unsigned long)res->phase_count),
                  cbuf, sizeof(cbuf));
    if (!buf_emit_kv_str(b, &hash, "PHASE_COUNT", cbuf)) {
        return 0;
    }
    for (i = 0; i < res->phase_count; i++) {
        if (!buf_emit_phase_row(b, &hash, i, &res->phases[i])) {
            return 0;
        }
    }

    u32_to_hex8(hash & BM_U32_MASK, cbuf);
    if (!buf_emit_kv_str(b, NULL, "RECORD_CHECKSUM", cbuf) ||
        !buf_emit_line(b, NULL, "END_RUN")) {
        return 0;
    }
    return 1;
}

int bm_result_write_kv(FILE *fp, const bm_result_t *res)
{
    struct bm_mem_buf b;
    int ok;

    if (!mem_buf_init(&b)) {
        return 0;
    }
    ok = serialize_kv_buf(&b, res);
    if (ok && b.len > 0) {
        if (fwrite(b.data, 1, b.len, fp) != b.len) {
            ok = 0;
        }
    }
    mem_buf_free(&b);
    return ok;
}

/* ---------- Parsing canonical KV & PHASE_ROW ---------- */

static int split_csv_fields(char *line, char **cols, int max_cols)
{
    int count = 0;
    char *p = line;

    while (count < max_cols) {
        char *comma = strchr(p, ',');
        cols[count++] = p;
        if (comma == NULL) {
            break;
        }
        *comma = '\0';
        p = comma + 1;
    }
    return count;
}

static int parse_phase_row(const char *val, bm_result_t *res)
{
    char copy[BM_LINE_BUF];
    char *c[26];
    int n;
    bm_u64_t idx_v;
    bm_phase_result_t *ph;

    if (res->phase_count >= BM_MAX_PHASES) {
        return 0;
    }
    if (!copy_str_exact(copy, sizeof(copy), val)) {
        return 0;
    }
    n = split_csv_fields(copy, c, 26);
    if (n != 25) {
        return 0;
    }
    if (!bm_u64_parse_dec(c[0], &idx_v) || idx_v.hi != 0UL ||
        idx_v.lo != (unsigned long)res->phase_count) {
        return 0;
    }

    ph = &res->phases[res->phase_count];
    bm_phase_init(ph);
    if (!copy_str_exact(ph->phase_name, sizeof(ph->phase_name), c[1]) ||
        !copy_str_exact(ph->phase_kind, sizeof(ph->phase_kind), c[2]) ||
        !copy_str_exact(ph->workload_ver, sizeof(ph->workload_ver), c[3]) ||
        !copy_str_exact(ph->raw_rate_unit, sizeof(ph->raw_rate_unit), c[16]) ||
        !copy_str_exact(ph->secondary_rate_unit,
                        sizeof(ph->secondary_rate_unit), c[18]) ||
        !copy_str_exact(ph->phase_status, sizeof(ph->phase_status), c[24])) {
        return 0;
    }

    if (!parse_u64_field(c[4], &ph->workers_n) ||
        !parse_u64_field(c[5], &ph->actlvl_req) ||
        !parse_u64_field(c[6], &ph->actlvl_grant) ||
        !parse_u64_field(c[7], &ph->setup_ms) ||
        !parse_u64_field(c[8], &ph->timed_work_ms) ||
        !parse_u64_field(c[9], &ph->verify_ms) ||
        !parse_u64_field(c[10], &ph->overhead_ms) ||
        !parse_u64_field(c[11], &ph->work_count) ||
        !parse_u64_field(c[12], &ph->failure_count) ||
        !parse_u64_field(c[13], &ph->retry_count) ||
        !parse_u64_field(c[14], &ph->lock_timeouts) ||
        !parse_dec_field(c[15], 3U, &ph->raw_rate) ||
        !parse_dec_field(c[17], 3U, &ph->secondary_rate) ||
        !parse_dec_field(c[19], 1U, &ph->cpu_pct) ||
        !parse_u64_field(c[20], &ph->sample_count) ||
        !parse_u64_field(c[21], &ph->sample_interval_ms) ||
        !parse_dec_field(c[22], 2U, &ph->ci95_pct) ||
        !parse_dec_field(c[23], 2U, &ph->rse_pct)) {
        return 0;
    }

    res->phase_count++;
    return 1;
}

static int apply_kv_pair(bm_result_t *r, const char *k, const char *v,
                         unsigned int *req_mask,
                         int *has_pcount, unsigned long *expected_pcount)
{
    if (strcmp(k, "SCHEMA_VERSION") == 0) {
        if (!copy_str_exact(r->schema_version, sizeof(r->schema_version), v)) {
            return 0;
        }
        if (req_mask != NULL) {
            *req_mask |= BM_REQ_SCHEMA;
        }
        return 1;
    }
    if (strcmp(k, "RUN_VERSION") == 0 || strcmp(k, "BENCH_VER") == 0) {
        if (!copy_str_exact(r->run_version, sizeof(r->run_version), v)) {
            return 0;
        }
        if (req_mask != NULL) {
            *req_mask |= BM_REQ_RUNVER;
        }
        return 1;
    }
    if (strcmp(k, "WORKLOAD_VERSION") == 0) {
        if (!copy_str_exact(r->workload_version,
                            sizeof(r->workload_version), v)) {
            return 0;
        }
        if (req_mask != NULL) {
            *req_mask |= BM_REQ_WORKLOAD;
        }
        return 1;
    }
    if (strcmp(k, "RUN_ID") == 0) {
        if (!copy_str_exact(r->run_id, sizeof(r->run_id), v)) {
            return 0;
        }
        if (req_mask != NULL) {
            *req_mask |= BM_REQ_RUNID;
        }
        return 1;
    }
    if (strcmp(k, "RUN_TIMESTAMP_UTC") == 0) {
        return parse_str_field(v, &r->run_timestamp_utc);
    }
    if (strcmp(k, "INPUT_MODE") == 0) {
        return parse_str_field(v, &r->input_mode);
    }
    if (strcmp(k, "MIGRATED_FROM") == 0) {
        return parse_str_field(v, &r->migrated_from);
    }
    if (strcmp(k, "LEGACY_OMITTED_ROWS") == 0) {
        return parse_u64_field(v, &r->legacy_omitted_rows);
    }
    if (strcmp(k, "DISCOVERY_STATUS") == 0) {
        return parse_str_field(v, &r->discovery_status);
    }
    if (strcmp(k, "OS_RELEASE") == 0) {
        return parse_str_field(v, &r->os_release);
    }
    if (strcmp(k, "ARCH") == 0) {
        return parse_str_field(v, &r->arch);
    }
    if (strcmp(k, "MODEL") == 0) {
        return parse_str_field(v, &r->model);
    }
    if (strcmp(k, "SYS_NAME") == 0) {
        return parse_str_field(v, &r->sys_name);
    }
    if (strcmp(k, "PRCFEAT") == 0) {
        return parse_str_field(v, &r->prcfeat);
    }
    if (strcmp(k, "THREADS") == 0) {
        return parse_u64_field(v, &r->threads);
    }
    if (strcmp(k, "THREADS_SRC") == 0) {
        return parse_str_field(v, &r->threads_src);
    }
    if (strcmp(k, "PROC_CAP") == 0) {
        return parse_dec_field(v, 2U, &r->proc_cap);
    }
    if (strcmp(k, "MAIN_STG_KB") == 0) {
        return parse_u64_field(v, &r->main_stg_kb);
    }
    if (strcmp(k, "MAIN_STG_SRC") == 0) {
        return parse_str_field(v, &r->main_stg_src);
    }
    if (strcmp(k, "MAIN_STG_EXACT") == 0) {
        return parse_str_field(v, &r->main_stg_exact);
    }
    if (strcmp(k, "COMPILER_NAME") == 0) {
        return parse_str_field(v, &r->compiler_name);
    }
    if (strcmp(k, "COMPILER_OPTS") == 0) {
        return parse_lstr_field(v, &r->compiler_opts);
    }
    if (strcmp(k, "BUILD_PROFILE") == 0) {
        return parse_str_field(v, &r->build_profile);
    }
    if (strcmp(k, "RNG_SEED") == 0) {
        return parse_u64_field(v, &r->rng_seed);
    }
    if (strcmp(k, "RNG_ALGO") == 0) {
        return parse_str_field(v, &r->rng_algo);
    }
    if (strcmp(k, "QPFRADJ") == 0) {
        return parse_str_field(v, &r->qpfradj);
    }
    if (strcmp(k, "QMAXACTLVL") == 0) {
        return parse_str_field(v, &r->qmaxactlvl);
    }
    if (strcmp(k, "QBASPOOL_KB") == 0 || strcmp(k, "QBASPOOL") == 0) {
        return parse_u64_field(v, &r->qbaspool_kb);
    }
    if (strcmp(k, "QBASPOOL_EXACT") == 0) {
        return parse_str_field(v, &r->qbaspool_exact);
    }
    if (strcmp(k, "POOL_ID") == 0) {
        return parse_u64_field(v, &r->pool_id);
    }
    if (strcmp(k, "POOL_NAME") == 0) {
        return parse_str_field(v, &r->pool_name);
    }
    if (strcmp(k, "POOL_SBS") == 0) {
        return parse_str_field(v, &r->pool_sbs);
    }
    if (strcmp(k, "POOL_SBSLIB") == 0) {
        return parse_str_field(v, &r->pool_sbslib);
    }
    if (strcmp(k, "POOL_PAGING") == 0) {
        return parse_str_field(v, &r->pool_paging);
    }
    if (strcmp(k, "POOL_REQ_KB") == 0) {
        return parse_u64_field(v, &r->pool_req_kb);
    }
    if (strcmp(k, "POOL_GRANT_KB") == 0) {
        return parse_u64_field(v, &r->pool_grant_kb);
    }
    if (strcmp(k, "POOL_GRANT_EXACT") == 0) {
        return parse_str_field(v, &r->pool_grant_exact);
    }
    if (strcmp(k, "ACTLVL_REQ") == 0) {
        return parse_u64_field(v, &r->actlvl_req);
    }
    if (strcmp(k, "ACTLVL_GRANT") == 0) {
        return parse_u64_field(v, &r->actlvl_grant);
    }
    if (strcmp(k, "POOL_MATCH_STATUS") == 0) {
        return parse_str_field(v, &r->pool_match_status);
    }
    if (strcmp(k, "POOL_EFFECTIVE_MATCH") == 0) {
        return parse_str_field(v, &r->pool_effective_match);
    }
    if (strcmp(k, "DATASET_MULT") == 0) {
        return parse_dec_field(v, 2U, &r->dataset_mult);
    }
    if (strcmp(k, "DATASET_KB") == 0) {
        return parse_u64_field(v, &r->dataset_kb);
    }
    if (strcmp(k, "INDEX_KB") == 0) {
        return parse_u64_field(v, &r->index_kb);
    }
    if (strcmp(k, "TOTAL_STORAGE_KB") == 0) {
        return parse_u64_field(v, &r->total_storage_kb);
    }
    if (strcmp(k, "RECORD_COUNT") == 0) {
        return parse_u64_field(v, &r->record_count);
    }
    if (strcmp(k, "RECORD_BYTES") == 0) {
        return parse_u64_field(v, &r->record_bytes);
    }
    if (strcmp(k, "KEY_BYTES") == 0) {
        return parse_u64_field(v, &r->key_bytes);
    }
    if (strcmp(k, "INDEX_COUNT") == 0) {
        return parse_u64_field(v, &r->index_count);
    }
    if (strcmp(k, "PRIMING_MODE") == 0) {
        return parse_str_field(v, &r->priming_mode);
    }
    if (strcmp(k, "PRIMING_WARMUP_SEC") == 0) {
        return parse_u64_field(v, &r->priming_warmup_sec);
    }
    if (strcmp(k, "DURABILITY_MODE") == 0) {
        return parse_str_field(v, &r->durability_mode);
    }
    if (strcmp(k, "WAITRCD_SEC") == 0) {
        return parse_u64_field(v, &r->waitrcd_sec);
    }
    if (strcmp(k, "CONCURRENCY_MODE") == 0) {
        return parse_str_field(v, &r->concurrency_mode);
    }
    if (strcmp(k, "SWEEP_SPEC") == 0) {
        return parse_str_field(v, &r->sweep_spec);
    }
    if (strcmp(k, "WALL_BUDGET_SEC") == 0) {
        return parse_u64_field(v, &r->wall_budget_sec);
    }
    if (strcmp(k, "CLEANUP_RESERVE_SEC") == 0) {
        return parse_u64_field(v, &r->cleanup_reserve_sec);
    }
    if (strcmp(k, "SETUP_DURATION_MS") == 0) {
        return parse_u64_field(v, &r->setup_duration_ms);
    }
    if (strcmp(k, "TIMED_WORK_DURATION_MS") == 0) {
        return parse_u64_field(v, &r->timed_work_duration_ms);
    }
    if (strcmp(k, "VERIFICATION_DURATION_MS") == 0) {
        return parse_u64_field(v, &r->verification_duration_ms);
    }
    if (strcmp(k, "COLLECTION_OVERHEAD_MS") == 0) {
        return parse_u64_field(v, &r->collection_overhead_ms);
    }
    if (strcmp(k, "TOTAL_WALL_DURATION_MS") == 0) {
        return parse_u64_field(v, &r->total_wall_duration_ms);
    }
    if (strcmp(k, "TOTAL_WORK_COUNT") == 0) {
        return parse_u64_field(v, &r->total_work_count);
    }
    if (strcmp(k, "TOTAL_FAILURE_COUNT") == 0) {
        return parse_u64_field(v, &r->total_failure_count);
    }
    if (strcmp(k, "TOTAL_RETRY_COUNT") == 0) {
        return parse_u64_field(v, &r->total_retry_count);
    }
    if (strcmp(k, "TERMINAL_STATUS") == 0) {
        if (!copy_str_exact(r->terminal_status,
                            sizeof(r->terminal_status), v)) {
            return 0;
        }
        if (req_mask != NULL) {
            *req_mask |= BM_REQ_STATUS;
        }
        return 1;
    }
    if (strcmp(k, "TERMINAL_REASON") == 0) {
        return parse_str_field(v, &r->terminal_reason);
    }
    if (strcmp(k, "PHASE_COUNT") == 0) {
        bm_u64_t pc;
        if (!bm_u64_parse_dec(v, &pc) || pc.hi != 0UL) {
            return 0;
        }
        if (has_pcount != NULL && expected_pcount != NULL) {
            *has_pcount = 1;
            *expected_pcount = pc.lo;
        }
        return 1;
    }
    if (strcmp(k, "PHASE_ROW") == 0) {
        return parse_phase_row(v, r);
    }
    return 0;
}

static int parse_hex_u32(const char *s, unsigned long *out)
{
    unsigned long acc = 0UL;
    size_t i;

    if (s == NULL || strlen(s) != 8) {
        return 0;
    }
    for (i = 0; i < 8; i++) {
        int a = char_to_ascii_inv(s[i]);
        unsigned long d;
        if (a >= 0x30 && a <= 0x39) {
            d = (unsigned long)(a - 0x30);
        } else if (a >= 0x41 && a <= 0x46) {
            d = (unsigned long)(a - 0x41 + 10);
        } else if (a >= 0x61 && a <= 0x66) {
            d = (unsigned long)(a - 0x61 + 10);
        } else {
            return 0;
        }
        acc = ((acc << 4) | d) & BM_U32_MASK;
    }
    *out = acc;
    return 1;
}

/* ---------- Store scanning, locking, and atomic append ---------- */

/*
 * Byte-accurate line reader that detects embedded NULs, overlong lines
 * (> buf_sz - 1), and exact LF termination without fgets() chunk splitting.
 */
static int read_store_line(FILE *fp, char *buf, size_t buf_sz,
                           int *has_nl, int *has_nul, int *overflow)
{
    size_t len = 0;
    int ch;

    *has_nl = 0;
    *has_nul = 0;
    *overflow = 0;
    while ((ch = fgetc(fp)) != EOF) {
        if (ch == '\0') {
            *has_nul = 1;
            buf[0] = '\0';
            return 1;
        }
        if (ch == '\n') {
            *has_nl = 1;
            buf[len] = '\0';
            return 1;
        }
        if (len + 1 >= buf_sz) {
            *overflow = 1;
            buf[0] = '\0';
            return 1;
        }
        buf[len++] = (char)ch;
    }
    if (len == 0) {
        buf[0] = '\0';
        return 0;
    }
    buf[len] = '\0';
    return 1;
}

static int scan_store_fp(FILE *fp, const char *new_run_id,
                         char *err, size_t err_sz)
{
    char line[BM_LINE_BUF];
    int in_run = 0;
    int saw_any_line = 0;
    int last_ended_nl = 1;
    int has_nl = 0;
    int has_nul = 0;
    int overflow = 0;
    bm_result_t cur;
    unsigned long hash = BM_FNV_OFFSET;
    int has_checksum = 0;
    unsigned long stored_checksum = 0UL;
    unsigned int req_mask = 0U;
    int has_pcount = 0;
    unsigned long exp_pcount = 0UL;

    while (read_store_line(fp, line, sizeof(line),
                           &has_nl, &has_nul, &overflow)) {
        if (has_nul || overflow) {
            set_err(err, err_sz, "CORRUPT_STORE_TAIL");
            return 0;
        }
        trim_inplace(line);
        if (line[0] == '\0') {
            if (!has_nl) {
                set_err(err, err_sz, "CORRUPT_STORE_TAIL");
                return 0;
            }
            continue;
        }
        saw_any_line = 1;
        last_ended_nl = has_nl;
        if (strcmp(line, "BEGIN_RUN") == 0) {
            if (in_run) {
                set_err(err, err_sz, "CORRUPT_STORE_TAIL");
                return 0;
            }
            in_run = 1;
            bm_result_init(&cur);
            hash = BM_FNV_OFFSET;
            has_checksum = 0;
            stored_checksum = 0UL;
            req_mask = 0U;
            has_pcount = 0;
            exp_pcount = 0UL;
            continue;
        }
        if (!in_run) {
            set_err(err, err_sz, "CORRUPT_STORE_TAIL");
            return 0;
        }
        if (strcmp(line, "END_RUN") == 0) {
            in_run = 0;
            if (!has_nl || !has_checksum ||
                stored_checksum != (hash & BM_U32_MASK) ||
                req_mask != BM_REQ_ALL ||
                (has_pcount && cur.phase_count != (size_t)exp_pcount) ||
                !bm_result_validate(&cur, err, err_sz)) {
                set_err(err, err_sz, "CORRUPT_STORE_TAIL");
                return 0;
            }
            if (new_run_id != NULL && strcmp(cur.run_id, new_run_id) == 0) {
                set_err(err, err_sz, "DUPLICATE_RUN_ID");
                return 0;
            }
            continue;
        }
        {
            char *eq = strchr(line, '=');
            if (eq == NULL) {
                set_err(err, err_sz, "CORRUPT_STORE_TAIL");
                return 0;
            }
            if (strncmp(line, "RECORD_CHECKSUM=", 16) == 0) {
                if (!parse_hex_u32(eq + 1, &stored_checksum)) {
                    set_err(err, err_sz, "CORRUPT_STORE_TAIL");
                    return 0;
                }
                has_checksum = 1;
                continue;
            }
            hash = fnv_update_line_ascii(hash, line);
            *eq = '\0';
            if (!apply_kv_pair(&cur, line, eq + 1, &req_mask,
                               &has_pcount, &exp_pcount)) {
                set_err(err, err_sz, "CORRUPT_STORE_TAIL");
                return 0;
            }
        }
    }
    if (ferror(fp)) {
        set_err(err, err_sz, "READ_STORE_FAILED");
        return 0;
    }
    if (in_run || (saw_any_line && !last_ended_nl)) {
        set_err(err, err_sz, "CORRUPT_STORE_TAIL");
        return 0;
    }
    return 1;
}

#ifdef __OS400__
static void encode_packed_15_5(size_t n, unsigned char out[8])
{
    unsigned char d[15];
    size_t i;
    memset(d, 0, sizeof(d));
    for (i = 0; i < 10 && n > 0; i++) {
        d[9 - i] = (unsigned char)(n % 10U);
        n /= 10U;
    }
    for (i = 0; i < 7; i++) {
        out[i] = (unsigned char)((d[i * 2] << 4) | d[i * 2 + 1]);
    }
    out[7] = (unsigned char)((d[14] << 4) | 0x0FU);
}

static int os400_lock_store(const char *path, char cmd_dlc[128])
{
    char lib[12], file[12], mbr[12];
    char cmd_alc[128];
    unsigned char bcd[8];

    if (!parse_os400_native_id(path, lib, file, mbr)) {
        return 0;
    }
    sprintf(cmd_alc, "ALCOBJ OBJ((%s/%s *FILE *EXCL %s)) WAIT(30)",
            lib, file, mbr);
    sprintf(cmd_dlc, "DLCOBJ OBJ((%s/%s *FILE *EXCL %s))", lib, file, mbr);
    encode_packed_15_5(strlen(cmd_alc), bcd);
    QCMDEXC(cmd_alc, bcd);
    return 1;
}

static void os400_unlock_store(const char *cmd_dlc)
{
    unsigned char bcd[8];
    if (cmd_dlc != NULL && cmd_dlc[0] != '\0') {
        encode_packed_15_5(strlen(cmd_dlc), bcd);
        QCMDEXC(cmd_dlc, bcd);
    }
}
#endif

int bm_result_append_file(const char *path, const bm_result_t *res,
                          char *err, size_t err_sz)
{
    struct bm_mem_buf b;

    if (!bm_result_validate(res, err, err_sz)) {
        return 0;
    }
    if (!mem_buf_init(&b)) {
        set_err(err, err_sz, "OUT_OF_MEMORY");
        return 0;
    }
    if (!serialize_kv_buf(&b, res)) {
        mem_buf_free(&b);
        set_err(err, err_sz, "SERIALIZE_FAILED");
        return 0;
    }

#if BM_HAS_POSIX
    {
        int fd;
        FILE *fp;
        struct flock fl;

        fd = open(path, O_RDWR | O_CREAT, 0666);
        if (fd < 0) {
            mem_buf_free(&b);
            set_err(err, err_sz, "OPEN_STORE_FAILED");
            return 0;
        }
        memset(&fl, 0, sizeof(fl));
        fl.l_type = F_WRLCK;
        fl.l_whence = SEEK_SET;
        fl.l_start = 0;
        fl.l_len = 0;
        while (fcntl(fd, F_SETLKW, &fl) < 0) {
            if (errno != EINTR) {
                (void)close(fd);
                mem_buf_free(&b);
                set_err(err, err_sz, "LOCK_STORE_FAILED");
                return 0;
            }
        }
        /* Keep a single descriptor open through scan+write so F_SETLKW holds. */
        fp = fdopen(fd, "r+");
        if (fp == NULL) {
            (void)close(fd);
            mem_buf_free(&b);
            set_err(err, err_sz, "READ_STORE_FAILED");
            return 0;
        }
        rewind(fp);
        if (!scan_store_fp(fp, res->run_id, err, err_sz)) {
            (void)fclose(fp);
            mem_buf_free(&b);
            return 0;
        }
        if (fseek(fp, 0L, SEEK_END) != 0 ||
            fwrite(b.data, 1, b.len, fp) != b.len ||
            fflush(fp) == EOF || ferror(fp)) {
            (void)fclose(fp);
            mem_buf_free(&b);
            set_err(err, err_sz, "WRITE_STORE_FAILED");
            return 0;
        }
        while (fsync(fileno(fp)) < 0) {
            if (errno == EINTR) {
                continue;
            }
            if (errno == EINVAL || errno == EROFS) {
                break;
            }
            (void)fclose(fp);
            mem_buf_free(&b);
            set_err(err, err_sz, "SYNC_STORE_FAILED");
            return 0;
        }
        if (fclose(fp) == EOF) {
            mem_buf_free(&b);
            set_err(err, err_sz, "CLOSE_STORE_FAILED");
            return 0;
        }
        mem_buf_free(&b);
        return 1;
    }
#else
    {
        FILE *rfp;
        FILE *fp;
#ifdef __OS400__
        char cmd_dlc[128];
        size_t actual_rcdlen = 0;
        size_t max_line = buf_max_line_len(&b);

        if (!os400_lock_store(path, cmd_dlc)) {
            mem_buf_free(&b);
            set_err(err, err_sz, "LOCK_STORE_FAILED");
            return 0;
        }
        if (!os400_query_member_rcdlen(path, &actual_rcdlen)) {
            os400_unlock_store(cmd_dlc);
            mem_buf_free(&b);
            set_err(err, err_sz, "RCDLEN_LOOKUP_FAILED");
            return 0;
        }
        if (actual_rcdlen < max_line) {
            os400_unlock_store(cmd_dlc);
            mem_buf_free(&b);
            set_err(err, err_sz, "RCDLEN_TOO_SMALL");
            return 0;
        }
#endif
        errno = 0;
        rfp = fopen(path, "r");
        if (rfp != NULL) {
            int ok = scan_store_fp(rfp, res->run_id, err, err_sz);
            (void)fclose(rfp);
            if (!ok) {
#ifdef __OS400__
                os400_unlock_store(cmd_dlc);
#endif
                mem_buf_free(&b);
                return 0;
            }
        } else if (errno != ENOENT) {
#ifdef __OS400__
            os400_unlock_store(cmd_dlc);
#endif
            mem_buf_free(&b);
            set_err(err, err_sz, "READ_STORE_FAILED");
            return 0;
        }
        fp = fopen(path, "a");
        if (fp == NULL) {
#ifdef __OS400__
            os400_unlock_store(cmd_dlc);
#endif
            mem_buf_free(&b);
            set_err(err, err_sz, "OPEN_STORE_FAILED");
            return 0;
        }
        if (fwrite(b.data, 1, b.len, fp) != b.len ||
            fflush(fp) == EOF || ferror(fp)) {
            (void)fclose(fp);
#ifdef __OS400__
            os400_unlock_store(cmd_dlc);
#endif
            mem_buf_free(&b);
            set_err(err, err_sz, "WRITE_STORE_FAILED");
            return 0;
        }
        if (fclose(fp) == EOF) {
#ifdef __OS400__
            os400_unlock_store(cmd_dlc);
#endif
            mem_buf_free(&b);
            set_err(err, err_sz, "CLOSE_STORE_FAILED");
            return 0;
        }
#ifdef __OS400__
        os400_unlock_store(cmd_dlc);
#endif
        mem_buf_free(&b);
        return 1;
    }
#endif
}

int bm_result_load_file(const char *path, const char *run_id,
                        size_t target_idx, bm_result_t *out,
                        char *err, size_t err_sz)
{
    FILE *fp;
    char line[BM_LINE_BUF];
    int in_run = 0;
    size_t seen_runs = 0;
    bm_result_t cur;
    unsigned long hash = BM_FNV_OFFSET;
    int has_checksum = 0;
    unsigned long stored_checksum = 0UL;
    unsigned int req_mask = 0U;
    int has_pcount = 0;
    unsigned long exp_pcount = 0UL;
    int has_nl = 0;
    int has_nul = 0;
    int overflow = 0;

    fp = fopen(path, "r");
    if (fp == NULL) {
        set_err(err, err_sz, "OPEN_STORE_FAILED");
        return 0;
    }

    while (read_store_line(fp, line, sizeof(line),
                           &has_nl, &has_nul, &overflow)) {
        if (has_nul || overflow) {
            (void)fclose(fp);
            set_err(err, err_sz, "MALFORMED_KV_LINE");
            return 0;
        }
        trim_inplace(line);
        if (line[0] == '\0') {
            continue;
        }
        if (strcmp(line, "BEGIN_RUN") == 0) {
            if (in_run) {
                (void)fclose(fp);
                set_err(err, err_sz, "NESTED_BEGIN_RUN");
                return 0;
            }
            in_run = 1;
            bm_result_init(&cur);
            hash = BM_FNV_OFFSET;
            has_checksum = 0;
            stored_checksum = 0UL;
            req_mask = 0U;
            has_pcount = 0;
            exp_pcount = 0UL;
            continue;
        }
        if (!in_run) {
            (void)fclose(fp);
            set_err(err, err_sz, "DATA_OUTSIDE_RUN");
            return 0;
        }
        if (strcmp(line, "END_RUN") == 0) {
            int matched = 0;
            in_run = 0;
            if (!has_nl) {
                (void)fclose(fp);
                set_err(err, err_sz, "TRUNCATED_RUN_RECORD");
                return 0;
            }
            if (!has_checksum || stored_checksum != (hash & BM_U32_MASK)) {
                (void)fclose(fp);
                set_err(err, err_sz, "CHECKSUM_MISMATCH");
                return 0;
            }
            if (req_mask != BM_REQ_ALL) {
                (void)fclose(fp);
                set_err(err, err_sz, "MISSING_REQUIRED_FIELD");
                return 0;
            }
            if (has_pcount && cur.phase_count != (size_t)exp_pcount) {
                (void)fclose(fp);
                set_err(err, err_sz, "PHASE_COUNT_MISMATCH");
                return 0;
            }
            if (!bm_result_validate(&cur, err, err_sz)) {
                (void)fclose(fp);
                return 0;
            }
            if (run_id != NULL && run_id[0] != '\0') {
                if (strcmp(cur.run_id, run_id) == 0) {
                    matched = 1;
                }
            } else if (seen_runs == target_idx) {
                matched = 1;
            }
            seen_runs++;
            if (matched) {
                *out = cur;
                (void)fclose(fp);
                return 1;
            }
            continue;
        }
        {
            char *eq = strchr(line, '=');
            if (eq == NULL) {
                (void)fclose(fp);
                set_err(err, err_sz, "MALFORMED_KV_LINE");
                return 0;
            }
            if (strncmp(line, "RECORD_CHECKSUM=", 16) == 0) {
                if (!parse_hex_u32(eq + 1, &stored_checksum)) {
                    (void)fclose(fp);
                    set_err(err, err_sz, "MALFORMED_CHECKSUM");
                    return 0;
                }
                has_checksum = 1;
                continue;
            }
            hash = fnv_update_line_ascii(hash, line);
            *eq = '\0';
            if (!apply_kv_pair(&cur, line, eq + 1, &req_mask,
                               &has_pcount, &exp_pcount)) {
                (void)fclose(fp);
                set_err(err, err_sz, "INVALID_FIELD_VALUE");
                return 0;
            }
        }
    }

    if (ferror(fp)) {
        (void)fclose(fp);
        set_err(err, err_sz, "READ_STORE_FAILED");
        return 0;
    }
    (void)fclose(fp);
    if (in_run) {
        set_err(err, err_sz, "TRUNCATED_RUN_RECORD");
        return 0;
    }
    set_err(err, err_sz, "RUN_NOT_FOUND");
    return 0;
}

/* Parse either framed (BEGIN_RUN..RECORD_CHECKSUM..END_RUN) or unframed KV. */
static int parse_input_kv_file(const char *path, bm_result_t *out,
                               char *err, size_t err_sz)
{
    FILE *fp;
    char line[BM_LINE_BUF];
    int mode_decided = 0;
    int framed = 0;
    int ended = 0;
    unsigned long hash = BM_FNV_OFFSET;
    int has_checksum = 0;
    unsigned long stored_checksum = 0UL;
    unsigned int req_mask = 0U;
    int has_pcount = 0;
    unsigned long exp_pcount = 0UL;
    int has_nl = 0;
    int has_nul = 0;
    int overflow = 0;

    fp = fopen(path, "r");
    if (fp == NULL) {
        set_err(err, err_sz, "OPEN_INPUT_FAILED");
        return 0;
    }
    while (read_store_line(fp, line, sizeof(line),
                           &has_nl, &has_nul, &overflow)) {
        char *eq;
        if (has_nul || overflow) {
            (void)fclose(fp);
            set_err(err, err_sz, "MALFORMED_INPUT_LINE");
            return 0;
        }
        trim_inplace(line);
        if (line[0] == '\0' || (!framed && line[0] == '#')) {
            continue;
        }
        if (!mode_decided) {
            mode_decided = 1;
            if (strcmp(line, "BEGIN_RUN") == 0) {
                framed = 1;
                continue;
            }
        }
        if (framed) {
            if (ended) {
                (void)fclose(fp);
                set_err(err, err_sz, "TRAILING_DATA_AFTER_END_RUN");
                return 0;
            }
            if (strcmp(line, "BEGIN_RUN") == 0) {
                (void)fclose(fp);
                set_err(err, err_sz, "NESTED_BEGIN_RUN");
                return 0;
            }
            if (strcmp(line, "END_RUN") == 0) {
                if (!has_nl) {
                    (void)fclose(fp);
                    set_err(err, err_sz, "TRUNCATED_RUN_RECORD");
                    return 0;
                }
                ended = 1;
                continue;
            }
            if (strncmp(line, "RECORD_CHECKSUM=", 16) == 0) {
                if (!parse_hex_u32(line + 16, &stored_checksum)) {
                    (void)fclose(fp);
                    set_err(err, err_sz, "MALFORMED_CHECKSUM");
                    return 0;
                }
                has_checksum = 1;
                continue;
            }
            hash = fnv_update_line_ascii(hash, line);
        } else {
            if (strcmp(line, "BEGIN_RUN") == 0 ||
                strcmp(line, "END_RUN") == 0 ||
                strncmp(line, "RECORD_CHECKSUM=", 16) == 0) {
                (void)fclose(fp);
                set_err(err, err_sz, "UNEXPECTED_FRAME_MARKER");
                return 0;
            }
        }
        eq = strchr(line, '=');
        if (eq == NULL) {
            (void)fclose(fp);
            set_err(err, err_sz, "MALFORMED_INPUT_LINE");
            return 0;
        }
        *eq = '\0';
        if (!apply_kv_pair(out, line, eq + 1, &req_mask,
                           &has_pcount, &exp_pcount)) {
            (void)fclose(fp);
            set_err(err, err_sz, "INVALID_INPUT_FIELD");
            return 0;
        }
    }
    if (ferror(fp)) {
        (void)fclose(fp);
        set_err(err, err_sz, "READ_INPUT_FAILED");
        return 0;
    }
    (void)fclose(fp);
    if (!mode_decided) {
        set_err(err, err_sz, "EMPTY_INPUT");
        return 0;
    }
    if (framed) {
        if (!ended) {
            set_err(err, err_sz, "TRUNCATED_RUN_RECORD");
            return 0;
        }
        if (!has_checksum || stored_checksum != (hash & BM_U32_MASK)) {
            set_err(err, err_sz, "CHECKSUM_MISMATCH");
            return 0;
        }
    }
    if (req_mask != BM_REQ_ALL) {
        set_err(err, err_sz, "MISSING_REQUIRED_FIELD");
        return 0;
    }
    if (has_pcount && out->phase_count != (size_t)exp_pcount) {
        set_err(err, err_sz, "PHASE_COUNT_MISMATCH");
        return 0;
    }
    return bm_result_validate(out, err, err_sz);
}

/* ---------- Lossless BMDISC output ingestion ---------- */

static int disc_sentinel_state(const char *v, enum bm_val_state *st)
{
    if (strcmp(v, "UNAVAILABLE") == 0) {
        *st = BM_VAL_UNSUPPORTED;
        return 1;
    }
    if (strcmp(v, "UNSPECIFIED") == 0 || strcmp(v, "MISSING") == 0) {
        *st = BM_VAL_MISSING;
        return 1;
    }
    if (strcmp(v, "AMBIGUOUS") == 0 || strcmp(v, "OVERFLOW") == 0 ||
        strcmp(v, "MALFORMED") == 0 || strcmp(v, "INVALID") == 0 ||
        strcmp(v, "FAILED") == 0) {
        *st = BM_VAL_INVALID;
        return 1;
    }
    return 0;
}

static int ingest_disc_str(const char *v, bm_str_field_t *f)
{
    enum bm_val_state st;
    if (disc_sentinel_state(v, &st)) {
        bm_str_field_set_state(f, st);
        return 1;
    }
    return parse_str_field(v, f);
}

static int ingest_disc_u64(const char *v, bm_u64_field_t *f)
{
    enum bm_val_state st;
    if (disc_sentinel_state(v, &st)) {
        bm_u64_field_set_state(f, st);
        return 1;
    }
    return parse_u64_field(v, f);
}

static int ingest_disc_dec(const char *v, unsigned int scale,
                           bm_dec_field_t *f)
{
    enum bm_val_state st;
    if (disc_sentinel_state(v, &st)) {
        bm_dec_field_set_state(f, st, scale);
        return 1;
    }
    return parse_dec_field(v, scale, f);
}

int bm_result_ingest_disc(const char *disc_path, bm_result_t *r,
                          char *err, size_t err_sz)
{
    FILE *fp;
    char line[BM_LINE_BUF];
    int saw_disc_status = 0;
    int saw_core_fact = 0;
    int arch_unavail = 0;

    fp = fopen(disc_path, "r");
    if (fp == NULL) {
        set_err(err, err_sz, "OPEN_DISC_FAILED");
        return 0;
    }
    while (fgets(line, (int)sizeof(line), fp) != NULL) {
        char *eq;
        const char *k;
        const char *v;
        int ok = 1;

        trim_inplace(line);
        if (line[0] == '\0') {
            continue;
        }
        eq = strchr(line, '=');
        if (eq == NULL) {
            (void)fclose(fp);
            set_err(err, err_sz, "MALFORMED_DISC_LINE");
            return 0;
        }
        *eq = '\0';
        k = line;
        v = eq + 1;

        if (strcmp(k, "DISCOVERY_STATUS") == 0) {
            saw_disc_status = 1;
            ok = parse_str_field(v, &r->discovery_status);
        } else if (strcmp(k, "INPUT_MODE") == 0) {
            ok = parse_str_field(v, &r->input_mode);
        } else if (strcmp(k, "OS_RELEASE") == 0) {
            saw_core_fact = 1;
            ok = ingest_disc_str(v, &r->os_release);
        } else if (strcmp(k, "ARCH") == 0) {
            ok = ingest_disc_str(v, &r->arch);
        } else if (strcmp(k, "ARCH_AVAIL") == 0) {
            if (strcmp(v, "UNAVAILABLE") == 0) {
                arch_unavail = 1;
            }
        } else if (strcmp(k, "MODEL") == 0) {
            ok = ingest_disc_str(v, &r->model);
        } else if (strcmp(k, "SYS_NAME") == 0) {
            ok = ingest_disc_str(v, &r->sys_name);
        } else if (strcmp(k, "PRCFEAT") == 0) {
            ok = ingest_disc_str(v, &r->prcfeat);
        } else if (strcmp(k, "THREADS") == 0) {
            ok = ingest_disc_u64(v, &r->threads);
        } else if (strcmp(k, "THREADS_SRC") == 0) {
            ok = ingest_disc_str(v, &r->threads_src);
        } else if (strcmp(k, "PROC_CAP") == 0) {
            ok = ingest_disc_dec(v, 2U, &r->proc_cap);
        } else if (strcmp(k, "MAIN_STG_KB") == 0) {
            saw_core_fact = 1;
            ok = ingest_disc_u64(v, &r->main_stg_kb);
        } else if (strcmp(k, "MAIN_STG_SRC") == 0) {
            ok = ingest_disc_str(v, &r->main_stg_src);
        } else if (strcmp(k, "MAIN_STG_EXACT") == 0) {
            ok = ingest_disc_str(v, &r->main_stg_exact);
        } else if (strcmp(k, "QPFRADJ") == 0) {
            ok = ingest_disc_str(v, &r->qpfradj);
        } else if (strcmp(k, "QMAXACTLVL") == 0) {
            ok = ingest_disc_str(v, &r->qmaxactlvl);
        } else if (strcmp(k, "QBASPOOL") == 0 ||
                   strcmp(k, "QBASPOOL_KB") == 0) {
            ok = ingest_disc_u64(v, &r->qbaspool_kb);
        } else if (strcmp(k, "QBASPOOL_EXACT") == 0) {
            ok = ingest_disc_str(v, &r->qbaspool_exact);
        } else if (strcmp(k, "POOL_ID") == 0) {
            ok = ingest_disc_u64(v, &r->pool_id);
        } else if (strcmp(k, "POOL_NAME") == 0) {
            ok = ingest_disc_str(v, &r->pool_name);
        } else if (strcmp(k, "POOL_SBS") == 0) {
            ok = ingest_disc_str(v, &r->pool_sbs);
        } else if (strcmp(k, "POOL_SBSLIB") == 0) {
            ok = ingest_disc_str(v, &r->pool_sbslib);
        } else if (strcmp(k, "POOL_PAGING") == 0) {
            ok = ingest_disc_str(v, &r->pool_paging);
        } else if (strcmp(k, "POOL_REQ_KB") == 0) {
            ok = ingest_disc_u64(v, &r->pool_req_kb);
        } else if (strcmp(k, "POOL_GRANT_KB") == 0) {
            ok = ingest_disc_u64(v, &r->pool_grant_kb);
        } else if (strcmp(k, "POOL_GRANT_EXACT") == 0) {
            ok = ingest_disc_str(v, &r->pool_grant_exact);
        } else if (strcmp(k, "ACTLVL_REQ") == 0) {
            ok = ingest_disc_u64(v, &r->actlvl_req);
        } else if (strcmp(k, "ACTLVL_GRANT") == 0) {
            ok = ingest_disc_u64(v, &r->actlvl_grant);
        } else if (strcmp(k, "POOL_MATCH_STATUS") == 0) {
            ok = ingest_disc_str(v, &r->pool_match_status);
        } else if (strcmp(k, "POOL_EFFECTIVE_MATCH") == 0) {
            ok = ingest_disc_str(v, &r->pool_effective_match);
        } else if (strcmp(k, "MAIN_STG_AVAIL") == 0 &&
                   strcmp(v, "OVERFLOW") == 0) {
            bm_u64_field_set_state(&r->main_stg_kb, BM_VAL_INVALID);
        }
        if (!ok) {
            (void)fclose(fp);
            set_err(err, err_sz, "INVALID_DISC_FIELD");
            return 0;
        }
    }
    if (ferror(fp)) {
        (void)fclose(fp);
        set_err(err, err_sz, "READ_DISC_FAILED");
        return 0;
    }
    (void)fclose(fp);
    if (arch_unavail) {
        bm_str_field_set_state(&r->arch, BM_VAL_UNSUPPORTED);
    }
    if (!saw_disc_status || !saw_core_fact) {
        set_err(err, err_sz, "INCOMPLETE_DISC_FILE");
        return 0;
    }
    return 1;
}

/* ---------- Machine-readable UTF-8/ASCII JSON export ---------- */

struct json_writer {
    FILE *fp;
    size_t bytes_written;
};

static int json_put_byte(struct json_writer *jw, unsigned char b)
{
    if (fputc((int)b, jw->fp) == EOF) {
        return 0;
    }
    jw->bytes_written++;
    return 1;
}

static int json_put_ascii_lit(struct json_writer *jw, const char *s)
{
    size_t i;
    for (i = 0; s[i] != '\0'; i++) {
        char c = s[i];
        int a = char_to_ascii_inv(c);
        if (a >= 0) {
            if (!json_put_byte(jw, (unsigned char)a)) {
                return 0;
            }
        } else if (c == '{') {
            if (!json_put_byte(jw, 0x7BU)) {
                return 0;
            }
        } else if (c == '}') {
            if (!json_put_byte(jw, 0x7DU)) {
                return 0;
            }
        } else if (c == '[') {
            if (!json_put_byte(jw, 0x5BU)) {
                return 0;
            }
        } else if (c == ']') {
            if (!json_put_byte(jw, 0x5DU)) {
                return 0;
            }
        } else if (c == '\\') {
            if (!json_put_byte(jw, 0x5CU)) {
                return 0;
            }
        } else if (c == '\n') {
            if (!json_put_byte(jw, 0x0AU)) {
                return 0;
            }
        } else {
            return 0;
        }
    }
    return 1;
}

static int json_escape(struct json_writer *jw, const char *s)
{
    size_t i;
    if (!json_put_byte(jw, 0x22U)) {
        return 0;
    }
    for (i = 0; s[i] != '\0'; i++) {
        int a = char_to_ascii_inv(s[i]);
        if (a == 0x22) {
            if (!json_put_byte(jw, 0x5CU) || !json_put_byte(jw, 0x22U)) {
                return 0;
            }
        } else if (a >= 0) {
            if (!json_put_byte(jw, (unsigned char)a)) {
                return 0;
            }
        } else {
            return 0;
        }
    }
    return json_put_byte(jw, 0x22U);
}

static int json_tag_str(struct json_writer *jw, const char *indent,
                        const char *k, const bm_str_field_t *f, int comma)
{
    if (!json_put_ascii_lit(jw, indent) || !json_escape(jw, k) ||
        !json_put_ascii_lit(jw, ":{\"state\":") ||
        !json_escape(jw, bm_val_state_str(f->state)) ||
        !json_put_ascii_lit(jw, ",\"value\":")) {
        return 0;
    }
    if (f->state == BM_VAL_PRESENT) {
        if (!json_escape(jw, f->val)) {
            return 0;
        }
    } else if (!json_put_ascii_lit(jw, "null")) {
        return 0;
    }
    return json_put_ascii_lit(jw, comma ? "},\n" : "}\n");
}

static int json_tag_lstr(struct json_writer *jw, const char *indent,
                         const char *k, const bm_lstr_field_t *f, int comma)
{
    if (!json_put_ascii_lit(jw, indent) || !json_escape(jw, k) ||
        !json_put_ascii_lit(jw, ":{\"state\":") ||
        !json_escape(jw, bm_val_state_str(f->state)) ||
        !json_put_ascii_lit(jw, ",\"value\":")) {
        return 0;
    }
    if (f->state == BM_VAL_PRESENT) {
        if (!json_escape(jw, f->val)) {
            return 0;
        }
    } else if (!json_put_ascii_lit(jw, "null")) {
        return 0;
    }
    return json_put_ascii_lit(jw, comma ? "},\n" : "}\n");
}

static int json_tag_u64(struct json_writer *jw, const char *indent,
                        const char *k, const bm_u64_field_t *f, int comma)
{
    char buf[32];
    if (!json_put_ascii_lit(jw, indent) || !json_escape(jw, k) ||
        !json_put_ascii_lit(jw, ":{\"state\":") ||
        !json_escape(jw, bm_val_state_str(f->state)) ||
        !json_put_ascii_lit(jw, ",\"value\":")) {
        return 0;
    }
    if (f->state == BM_VAL_PRESENT) {
        bm_u64_to_dec(f->val, buf, sizeof(buf));
        if (!json_escape(jw, buf)) {
            return 0;
        }
    } else if (!json_put_ascii_lit(jw, "null")) {
        return 0;
    }
    return json_put_ascii_lit(jw, comma ? "},\n" : "}\n");
}

static int json_tag_dec(struct json_writer *jw, const char *indent,
                        const char *k, const bm_dec_field_t *f, int comma)
{
    char buf[40];
    if (!json_put_ascii_lit(jw, indent) || !json_escape(jw, k) ||
        !json_put_ascii_lit(jw, ":{\"state\":") ||
        !json_escape(jw, bm_val_state_str(f->state)) ||
        !json_put_ascii_lit(jw, ",\"value\":")) {
        return 0;
    }
    if (f->state == BM_VAL_PRESENT) {
        format_dec_field(f, buf, sizeof(buf));
        if (!json_escape(jw, buf)) {
            return 0;
        }
    } else if (!json_put_ascii_lit(jw, "null")) {
        return 0;
    }
    return json_put_ascii_lit(jw, comma ? "},\n" : "}\n");
}

static int json_plain_str(struct json_writer *jw, const char *indent,
                          const char *k, const char *v, int comma)
{
    if (!json_put_ascii_lit(jw, indent) || !json_escape(jw, k) ||
        !json_put_ascii_lit(jw, ":") || !json_escape(jw, v)) {
        return 0;
    }
    return json_put_ascii_lit(jw, comma ? ",\n" : "\n");
}

static int export_json_padded(FILE *fp, const bm_result_t *r,
                              size_t pad_rcdlen)
{
    struct json_writer jw;
    size_t i;

    jw.fp = fp;
    jw.bytes_written = 0;

    if (!json_put_ascii_lit(&jw, "{\n")) {
        return 0;
    }
    if (!json_plain_str(&jw, "  ", "export_format_version",
                        BM_EXPORT_JSON_VERSION, 1) ||
        !json_plain_str(&jw, "  ", "schema_version", r->schema_version, 1) ||
        !json_plain_str(&jw, "  ", "run_version", r->run_version, 1) ||
        !json_plain_str(&jw, "  ", "workload_version",
                        r->workload_version, 1) ||
        !json_plain_str(&jw, "  ", "run_id", r->run_id, 1) ||
        !json_tag_str(&jw, "  ", "run_timestamp_utc",
                      &r->run_timestamp_utc, 1) ||
        !json_tag_str(&jw, "  ", "input_mode", &r->input_mode, 1) ||
        !json_tag_str(&jw, "  ", "migrated_from", &r->migrated_from, 1) ||
        !json_tag_u64(&jw, "  ", "legacy_omitted_rows",
                      &r->legacy_omitted_rows, 1) ||
        !json_plain_str(&jw, "  ", "terminal_status",
                        r->terminal_status, 1) ||
        !json_tag_str(&jw, "  ", "terminal_reason", &r->terminal_reason, 1)) {
        return 0;
    }

    if (!json_put_ascii_lit(&jw, "  \"system\":{\n") ||
        !json_tag_str(&jw, "    ", "discovery_status",
                      &r->discovery_status, 1) ||
        !json_tag_str(&jw, "    ", "os_release", &r->os_release, 1) ||
        !json_tag_str(&jw, "    ", "arch", &r->arch, 1) ||
        !json_tag_str(&jw, "    ", "model", &r->model, 1) ||
        !json_tag_str(&jw, "    ", "sys_name", &r->sys_name, 1) ||
        !json_tag_str(&jw, "    ", "prcfeat", &r->prcfeat, 1) ||
        !json_tag_u64(&jw, "    ", "threads", &r->threads, 1) ||
        !json_tag_str(&jw, "    ", "threads_src", &r->threads_src, 1) ||
        !json_tag_dec(&jw, "    ", "proc_cap", &r->proc_cap, 1) ||
        !json_tag_u64(&jw, "    ", "main_stg_kb", &r->main_stg_kb, 1) ||
        !json_tag_str(&jw, "    ", "main_stg_src", &r->main_stg_src, 1) ||
        !json_tag_str(&jw, "    ", "main_stg_exact", &r->main_stg_exact, 0) ||
        !json_put_ascii_lit(&jw, "  },\n")) {
        return 0;
    }

    if (!json_put_ascii_lit(&jw, "  \"build\":{\n") ||
        !json_tag_str(&jw, "    ", "compiler_name", &r->compiler_name, 1) ||
        !json_tag_lstr(&jw, "    ", "compiler_opts", &r->compiler_opts, 1) ||
        !json_tag_str(&jw, "    ", "build_profile", &r->build_profile, 1) ||
        !json_tag_u64(&jw, "    ", "rng_seed", &r->rng_seed, 1) ||
        !json_tag_str(&jw, "    ", "rng_algo", &r->rng_algo, 0) ||
        !json_put_ascii_lit(&jw, "  },\n")) {
        return 0;
    }

    if (!json_put_ascii_lit(&jw, "  \"environment\":{\n") ||
        !json_tag_str(&jw, "    ", "qpfradj", &r->qpfradj, 1) ||
        !json_tag_str(&jw, "    ", "qmaxactlvl", &r->qmaxactlvl, 1) ||
        !json_tag_u64(&jw, "    ", "qbaspool_kb", &r->qbaspool_kb, 1) ||
        !json_tag_str(&jw, "    ", "qbaspool_exact", &r->qbaspool_exact, 1) ||
        !json_tag_u64(&jw, "    ", "pool_id", &r->pool_id, 1) ||
        !json_tag_str(&jw, "    ", "pool_name", &r->pool_name, 1) ||
        !json_tag_str(&jw, "    ", "pool_sbs", &r->pool_sbs, 1) ||
        !json_tag_str(&jw, "    ", "pool_sbslib", &r->pool_sbslib, 1) ||
        !json_tag_str(&jw, "    ", "pool_paging", &r->pool_paging, 1) ||
        !json_tag_u64(&jw, "    ", "pool_req_kb", &r->pool_req_kb, 1) ||
        !json_tag_u64(&jw, "    ", "pool_grant_kb", &r->pool_grant_kb, 1) ||
        !json_tag_str(&jw, "    ", "pool_grant_exact",
                      &r->pool_grant_exact, 1) ||
        !json_tag_u64(&jw, "    ", "actlvl_req", &r->actlvl_req, 1) ||
        !json_tag_u64(&jw, "    ", "actlvl_grant", &r->actlvl_grant, 1) ||
        !json_tag_str(&jw, "    ", "pool_match_status",
                      &r->pool_match_status, 1) ||
        !json_tag_str(&jw, "    ", "pool_effective_match",
                      &r->pool_effective_match, 0) ||
        !json_put_ascii_lit(&jw, "  },\n")) {
        return 0;
    }

    if (!json_put_ascii_lit(&jw, "  \"dataset\":{\n") ||
        !json_tag_dec(&jw, "    ", "dataset_mult", &r->dataset_mult, 1) ||
        !json_tag_u64(&jw, "    ", "dataset_kb", &r->dataset_kb, 1) ||
        !json_tag_u64(&jw, "    ", "index_kb", &r->index_kb, 1) ||
        !json_tag_u64(&jw, "    ", "total_storage_kb",
                      &r->total_storage_kb, 1) ||
        !json_tag_u64(&jw, "    ", "record_count", &r->record_count, 1) ||
        !json_tag_u64(&jw, "    ", "record_bytes", &r->record_bytes, 1) ||
        !json_tag_u64(&jw, "    ", "key_bytes", &r->key_bytes, 1) ||
        !json_tag_u64(&jw, "    ", "index_count", &r->index_count, 0) ||
        !json_put_ascii_lit(&jw, "  },\n")) {
        return 0;
    }

    if (!json_put_ascii_lit(&jw, "  \"settings\":{\n") ||
        !json_tag_str(&jw, "    ", "priming_mode", &r->priming_mode, 1) ||
        !json_tag_u64(&jw, "    ", "priming_warmup_sec",
                      &r->priming_warmup_sec, 1) ||
        !json_tag_str(&jw, "    ", "durability_mode",
                      &r->durability_mode, 1) ||
        !json_tag_u64(&jw, "    ", "waitrcd_sec", &r->waitrcd_sec, 1) ||
        !json_tag_str(&jw, "    ", "concurrency_mode",
                      &r->concurrency_mode, 1) ||
        !json_tag_str(&jw, "    ", "sweep_spec", &r->sweep_spec, 1) ||
        !json_tag_u64(&jw, "    ", "wall_budget_sec",
                      &r->wall_budget_sec, 1) ||
        !json_tag_u64(&jw, "    ", "cleanup_reserve_sec",
                      &r->cleanup_reserve_sec, 0) ||
        !json_put_ascii_lit(&jw, "  },\n")) {
        return 0;
    }

    if (!json_put_ascii_lit(&jw, "  \"durations_ms\":{\n") ||
        !json_tag_u64(&jw, "    ", "setup", &r->setup_duration_ms, 1) ||
        !json_tag_u64(&jw, "    ", "timed_work",
                      &r->timed_work_duration_ms, 1) ||
        !json_tag_u64(&jw, "    ", "verification",
                      &r->verification_duration_ms, 1) ||
        !json_tag_u64(&jw, "    ", "collection_overhead",
                      &r->collection_overhead_ms, 1) ||
        !json_tag_u64(&jw, "    ", "total_wall",
                      &r->total_wall_duration_ms, 0) ||
        !json_put_ascii_lit(&jw, "  },\n")) {
        return 0;
    }

    if (!json_put_ascii_lit(&jw, "  \"totals\":{\n") ||
        !json_tag_u64(&jw, "    ", "work_count", &r->total_work_count, 1) ||
        !json_tag_u64(&jw, "    ", "failure_count",
                      &r->total_failure_count, 1) ||
        !json_tag_u64(&jw, "    ", "retry_count", &r->total_retry_count, 0) ||
        !json_put_ascii_lit(&jw, "  },\n")) {
        return 0;
    }

    if (!json_put_ascii_lit(&jw, "  \"phases\":[\n")) {
        return 0;
    }
    for (i = 0; i < r->phase_count; i++) {
        const bm_phase_result_t *ph = &r->phases[i];
        int more = (i + 1 < r->phase_count) ? 1 : 0;
        if (!json_put_ascii_lit(&jw, "    {\n") ||
            !json_plain_str(&jw, "      ", "phase_name", ph->phase_name, 1) ||
            !json_plain_str(&jw, "      ", "phase_kind", ph->phase_kind, 1) ||
            !json_plain_str(&jw, "      ", "workload_ver",
                            ph->workload_ver, 1) ||
            !json_tag_u64(&jw, "      ", "workers_n", &ph->workers_n, 1) ||
            !json_tag_u64(&jw, "      ", "actlvl_req", &ph->actlvl_req, 1) ||
            !json_tag_u64(&jw, "      ", "actlvl_grant",
                          &ph->actlvl_grant, 1) ||
            !json_tag_u64(&jw, "      ", "setup_ms", &ph->setup_ms, 1) ||
            !json_tag_u64(&jw, "      ", "timed_work_ms",
                          &ph->timed_work_ms, 1) ||
            !json_tag_u64(&jw, "      ", "verify_ms", &ph->verify_ms, 1) ||
            !json_tag_u64(&jw, "      ", "overhead_ms", &ph->overhead_ms, 1) ||
            !json_tag_u64(&jw, "      ", "work_count", &ph->work_count, 1) ||
            !json_tag_u64(&jw, "      ", "failure_count",
                          &ph->failure_count, 1) ||
            !json_tag_u64(&jw, "      ", "retry_count", &ph->retry_count, 1) ||
            !json_tag_u64(&jw, "      ", "lock_timeouts",
                          &ph->lock_timeouts, 1) ||
            !json_tag_dec(&jw, "      ", "raw_rate", &ph->raw_rate, 1) ||
            !json_plain_str(&jw, "      ", "raw_rate_unit",
                            ph->raw_rate_unit, 1) ||
            !json_tag_dec(&jw, "      ", "secondary_rate",
                          &ph->secondary_rate, 1) ||
            !json_plain_str(&jw, "      ", "secondary_rate_unit",
                            ph->secondary_rate_unit, 1) ||
            !json_tag_dec(&jw, "      ", "cpu_pct", &ph->cpu_pct, 1) ||
            !json_tag_u64(&jw, "      ", "sample_count",
                          &ph->sample_count, 1) ||
            !json_tag_u64(&jw, "      ", "sample_interval_ms",
                          &ph->sample_interval_ms, 1) ||
            !json_tag_dec(&jw, "      ", "ci95_pct", &ph->ci95_pct, 1) ||
            !json_tag_dec(&jw, "      ", "rse_pct", &ph->rse_pct, 1) ||
            !json_plain_str(&jw, "      ", "phase_status",
                            ph->phase_status, 0) ||
            !json_put_ascii_lit(&jw, more ? "    },\n" : "    }\n")) {
            return 0;
        }
    }
    if (!json_put_ascii_lit(&jw, "  ]\n}\n")) {
        return 0;
    }
    if (pad_rcdlen > 0) {
        /* Pad final fixed-length native record with legal JSON whitespace. */
        while ((jw.bytes_written % pad_rcdlen) != 0) {
            if (!json_put_byte(&jw, 0x20U)) {
                return 0;
            }
        }
    }
    return 1;
}

int bm_result_export_json(FILE *fp, const bm_result_t *r)
{
    return export_json_padded(fp, r, 0);
}

/* ---------- Machine-readable CSV export ---------- */

static int csv_buf_cell(struct bm_mem_buf *mb, const char *s, int sep)
{
    int quote = 0;
    size_t i;

    if (sep && !mem_buf_append(mb, ",", 1)) {
        return 0;
    }
    for (i = 0; s[i] != '\0'; i++) {
        if (s[i] == ',' || s[i] == '"' || s[i] == '\n' || s[i] == '\r') {
            quote = 1;
            break;
        }
    }
    if (!quote) {
        return mem_buf_append(mb, s, strlen(s));
    }
    if (!mem_buf_append(mb, "\"", 1)) {
        return 0;
    }
    for (i = 0; s[i] != '\0'; i++) {
        if (s[i] == '"') {
            if (!mem_buf_append(mb, "\"\"", 2)) {
                return 0;
            }
        } else if (!mem_buf_append(mb, &s[i], 1)) {
            return 0;
        }
    }
    return mem_buf_append(mb, "\"", 1);
}

static int csv_buf_row(struct bm_mem_buf *mb, const bm_result_t *r,
                       const bm_phase_result_t *ph)
{
    char b[40];
    bm_phase_result_t empty;
    const char *ph_wver;

    if (!csv_buf_cell(mb, BM_EXPORT_CSV_VERSION, 0) ||
        !csv_buf_cell(mb, r->schema_version, 1) ||
        !csv_buf_cell(mb, r->run_version, 1) ||
        !csv_buf_cell(mb, r->workload_version, 1) ||
        !csv_buf_cell(mb, r->run_id, 1) ||
        !csv_buf_cell(mb, str_field_wire(&r->os_release), 1) ||
        !csv_buf_cell(mb, str_field_wire(&r->arch), 1) ||
        !csv_buf_cell(mb, str_field_wire(&r->model), 1)) {
        return 0;
    }
    format_u64_field(&r->threads, b, sizeof(b));
    if (!csv_buf_cell(mb, b, 1)) {
        return 0;
    }
    format_u64_field(&r->main_stg_kb, b, sizeof(b));
    if (!csv_buf_cell(mb, b, 1) ||
        !csv_buf_cell(mb, str_field_wire(&r->qpfradj), 1)) {
        return 0;
    }
    format_u64_field(&r->pool_req_kb, b, sizeof(b));
    if (!csv_buf_cell(mb, b, 1)) {
        return 0;
    }
    format_u64_field(&r->pool_grant_kb, b, sizeof(b));
    if (!csv_buf_cell(mb, b, 1)) {
        return 0;
    }
    format_u64_field(&r->dataset_kb, b, sizeof(b));
    if (!csv_buf_cell(mb, b, 1)) {
        return 0;
    }
    format_u64_field(&r->index_kb, b, sizeof(b));
    if (!csv_buf_cell(mb, b, 1) ||
        !csv_buf_cell(mb, str_field_wire(&r->priming_mode), 1) ||
        !csv_buf_cell(mb, str_field_wire(&r->durability_mode), 1) ||
        !csv_buf_cell(mb, str_field_wire(&r->concurrency_mode), 1)) {
        return 0;
    }
    format_u64_field(&r->rng_seed, b, sizeof(b));
    if (!csv_buf_cell(mb, b, 1) ||
        !csv_buf_cell(mb, r->terminal_status, 1)) {
        return 0;
    }
    if (ph == NULL) {
        bm_phase_init(&empty);
        (void)copy_str_exact(empty.phase_name, sizeof(empty.phase_name),
                             "RUN_SUMMARY");
        (void)copy_str_exact(empty.phase_kind, sizeof(empty.phase_kind),
                             "SUMMARY");
        empty.work_count = r->total_work_count;
        empty.failure_count = r->total_failure_count;
        empty.retry_count = r->total_retry_count;
        (void)copy_str_exact(empty.phase_status, sizeof(empty.phase_status),
                             r->terminal_status);
        ph = &empty;
        ph_wver = r->workload_version;
    } else {
        ph_wver = ph->workload_ver;
    }

    if (!csv_buf_cell(mb, ph->phase_name, 1) ||
        !csv_buf_cell(mb, ph->phase_kind, 1) ||
        !csv_buf_cell(mb, ph_wver, 1)) {
        return 0;
    }
    format_u64_field(&ph->workers_n, b, sizeof(b));
    if (!csv_buf_cell(mb, b, 1)) {
        return 0;
    }
    format_u64_field(&ph->work_count, b, sizeof(b));
    if (!csv_buf_cell(mb, b, 1)) {
        return 0;
    }
    format_u64_field(&ph->failure_count, b, sizeof(b));
    if (!csv_buf_cell(mb, b, 1)) {
        return 0;
    }
    format_u64_field(&ph->retry_count, b, sizeof(b));
    if (!csv_buf_cell(mb, b, 1)) {
        return 0;
    }
    format_u64_field(&ph->lock_timeouts, b, sizeof(b));
    if (!csv_buf_cell(mb, b, 1)) {
        return 0;
    }
    format_dec_field(&ph->raw_rate, b, sizeof(b));
    if (!csv_buf_cell(mb, b, 1) ||
        !csv_buf_cell(mb, ph->raw_rate_unit, 1)) {
        return 0;
    }
    format_u64_field(&ph->sample_count, b, sizeof(b));
    if (!csv_buf_cell(mb, b, 1)) {
        return 0;
    }
    format_dec_field(&ph->ci95_pct, b, sizeof(b));
    if (!csv_buf_cell(mb, b, 1) ||
        !csv_buf_cell(mb, ph->phase_status, 1)) {
        return 0;
    }
    return mem_buf_append(mb, "\n", 1);
}

static int serialize_csv_buf(struct bm_mem_buf *mb, const bm_result_t *res,
                             int with_header)
{
    size_t i;

    if (with_header) {
        static const char hdr[] =
            "export_csv_version,schema_version,run_version,"
            "workload_version,run_id,os_release,arch,model,"
            "threads,main_stg_kb,qpfradj,pool_req_kb,pool_grant_kb,"
            "dataset_kb,index_kb,priming_mode,durability_mode,"
            "concurrency_mode,rng_seed,terminal_status,"
            "phase_name,phase_kind,phase_workload_ver,workers_n,"
            "work_count,failure_count,retry_count,lock_timeouts,"
            "raw_rate,raw_rate_unit,sample_count,ci95_pct,"
            "phase_status\n";
        if (!mem_buf_append(mb, hdr, sizeof(hdr) - 1)) {
            return 0;
        }
    }
    if (res->phase_count == 0) {
        return csv_buf_row(mb, res, NULL);
    }
    for (i = 0; i < res->phase_count; i++) {
        if (!csv_buf_row(mb, res, &res->phases[i])) {
            return 0;
        }
    }
    return 1;
}

int bm_result_export_csv(FILE *fp, const bm_result_t *res, int with_header)
{
    struct bm_mem_buf mb;
    int ok;

    if (!mem_buf_init(&mb)) {
        return 0;
    }
    ok = serialize_csv_buf(&mb, res, with_header);
    if (ok && mb.len > 0) {
        if (fwrite(mb.data, 1, mb.len, fp) != mb.len) {
            ok = 0;
        }
    }
    mem_buf_free(&mb);
    return ok;
}

/* ---------- Cross-run comparison compatibility guard ---------- */

int bm_result_check_compat(const bm_result_t *a, const bm_result_t *b,
                           char *reason, size_t reason_sz)
{
    unsigned long maj_a = 0UL;
    unsigned long maj_b = 0UL;
    size_t i;
    size_t j;

    if (!parse_schema_major(a->schema_version, &maj_a) ||
        !parse_schema_major(b->schema_version, &maj_b)) {
        set_err(reason, reason_sz, "INVALID_SCHEMA_VERSION");
        return 0;
    }
    if (maj_a != maj_b) {
        set_err(reason, reason_sz, "SCHEMA_MAJOR_MISMATCH");
        return 0;
    }
    if (strcmp(a->workload_version, b->workload_version) != 0) {
        set_err(reason, reason_sz, "WORKLOAD_VERSION_MISMATCH");
        return 0;
    }
    for (i = 0; i < a->phase_count; i++) {
        for (j = 0; j < b->phase_count; j++) {
            if (strcmp(a->phases[i].phase_name,
                       b->phases[j].phase_name) == 0) {
                if (strcmp(a->phases[i].workload_ver,
                           b->phases[j].workload_ver) != 0) {
                    set_err(reason, reason_sz, "PHASE_WORKLOAD_VER_MISMATCH");
                    return 0;
                }
                if (strcmp(a->phases[i].raw_rate_unit,
                           b->phases[j].raw_rate_unit) != 0) {
                    set_err(reason, reason_sz, "PHASE_UNIT_MISMATCH");
                    return 0;
                }
            }
        }
    }
    set_err(reason, reason_sz, "OK");
    return 1;
}

/* ---------- Non-destructive legacy BRESULT migration ---------- */

static void parse_legacy_u64(const char *s, bm_u64_field_t *f)
{
    bm_u64_t v;
    if (s == NULL || s[0] == '\0') {
        bm_u64_field_set_state(f, BM_VAL_MISSING);
        return;
    }
    if (!bm_u64_parse_dec(s, &v)) {
        bm_u64_field_set_state(f, BM_VAL_INVALID);
        return;
    }
    bm_u64_field_set(f, v);
}

static void parse_legacy_dec(const char *s, unsigned int scale,
                             bm_dec_field_t *f)
{
    if (s == NULL || s[0] == '\0') {
        bm_dec_field_set_state(f, BM_VAL_MISSING, scale);
        return;
    }
    if (!parse_dec_field(s, scale, f)) {
        bm_dec_field_set_state(f, BM_VAL_INVALID, scale);
    }
}

static void parse_legacy_tenths_to_scale3(const char *s, bm_dec_field_t *f)
{
    bm_u64_t v;
    if (s == NULL || s[0] == '\0') {
        bm_dec_field_set_state(f, BM_VAL_MISSING, 3U);
        return;
    }
    if (!bm_u64_parse_dec(s, &v) ||
        !bm_u64_mul10_add(&v, 0UL) || !bm_u64_mul10_add(&v, 0UL)) {
        bm_dec_field_set_state(f, BM_VAL_INVALID, 3U);
        return;
    }
    bm_dec_field_set(f, v, 3U);
}

static void parse_legacy_hhmmss_ms(const char *s, bm_u64_field_t *f)
{
    unsigned long hh;
    unsigned long mm;
    unsigned long ss;
    unsigned long total_ms;

    if (s == NULL || s[0] == '\0') {
        bm_u64_field_set_state(f, BM_VAL_MISSING);
        return;
    }
    if (strlen(s) != 6 ||
        !is_dec_digit(s[0]) || !is_dec_digit(s[1]) ||
        !is_dec_digit(s[2]) || !is_dec_digit(s[3]) ||
        !is_dec_digit(s[4]) || !is_dec_digit(s[5])) {
        bm_u64_field_set_state(f, BM_VAL_INVALID);
        return;
    }
    hh = dec_digit_val(s[0]) * 10UL + dec_digit_val(s[1]);
    mm = dec_digit_val(s[2]) * 10UL + dec_digit_val(s[3]);
    ss = dec_digit_val(s[4]) * 10UL + dec_digit_val(s[5]);
    if (mm >= 60UL || ss >= 60UL) {
        bm_u64_field_set_state(f, BM_VAL_INVALID);
        return;
    }
    total_ms = ((hh * 3600UL) + (mm * 60UL) + ss) * 1000UL;
    bm_u64_field_set(f, bm_u64_from_u32(total_ms));
}

static void extract_token_after(const char *s, const char *prefix,
                                char *tok, size_t tok_sz)
{
    const char *p = strstr(s, prefix);
    size_t i = 0;

    tok[0] = '\0';
    if (p == NULL) {
        return;
    }
    p += strlen(prefix);
    while (*p == ' ') {
        p++;
    }
    while (p[i] != '\0' && p[i] != ' ' && p[i] != ';' && i + 1 < tok_sz) {
        tok[i] = p[i];
        i++;
    }
    tok[i] = '\0';
}

static void parse_legacy_secs_to_ms(const char *s, bm_u64_field_t *f)
{
    bm_u64_t ms = bm_u64_zero();
    size_t i = 0;
    int seen_dot = 0;
    int seen_dig = 0;
    int frac = 0;

    if (s == NULL || s[0] == '\0') {
        bm_u64_field_set_state(f, BM_VAL_MISSING);
        return;
    }
    while (s[i] != '\0') {
        if (s[i] == '.') {
            if (seen_dot) {
                bm_u64_field_set_state(f, BM_VAL_INVALID);
                return;
            }
            seen_dot = 1;
        } else if (is_dec_digit(s[i])) {
            seen_dig = 1;
            if (!seen_dot) {
                if (!bm_u64_mul10_add(&ms, dec_digit_val(s[i]))) {
                    bm_u64_field_set_state(f, BM_VAL_INVALID);
                    return;
                }
            } else if (frac < 3) {
                if (!bm_u64_mul10_add(&ms, dec_digit_val(s[i]))) {
                    bm_u64_field_set_state(f, BM_VAL_INVALID);
                    return;
                }
                frac++;
            }
        } else {
            bm_u64_field_set_state(f, BM_VAL_INVALID);
            return;
        }
        i++;
    }
    if (!seen_dig) {
        bm_u64_field_set_state(f, BM_VAL_INVALID);
        return;
    }
    while (frac < 3) {
        if (!bm_u64_mul10_add(&ms, 0UL)) {
            bm_u64_field_set_state(f, BM_VAL_INVALID);
            return;
        }
        frac++;
    }
    bm_u64_field_set(f, ms);
}

static int legacy_row_run_id(char **cols, int n, const char **id_out)
{
    if (n < 2) {
        return 0;
    }
    if (strcmp(cols[0], "pool") == 0 ||
        strcmp(cols[0], "poolstats") == 0 ||
        strcmp(cols[0], "dhrystone") == 0 ||
        strcmp(cols[0], "diskcount") == 0) {
        *id_out = cols[1];
        return (cols[1][0] != '\0');
    }
    *id_out = cols[0];
    return (cols[0][0] != '\0');
}

int bm_result_migrate_legacy(const char *legacy_path, const char *run_id,
                             bm_result_t *out, char *err, size_t err_sz)
{
    FILE *fp;
    char line[BM_LINE_BUF];
    char selected_run[BM_STR_MAX];
    int found_any = 0;
    int saw_verified = 0;
    int saw_failed = 0;
    int dhry_idx = -1;
    unsigned long omitted_rows = 0UL;

    fp = fopen(legacy_path, "r");
    if (fp == NULL) {
        set_err(err, err_sz, "OPEN_LEGACY_FAILED");
        return 0;
    }

    selected_run[0] = '\0';
    if (run_id != NULL && run_id[0] != '\0') {
        if (!copy_str_exact(selected_run, sizeof(selected_run), run_id)) {
            (void)fclose(fp);
            set_err(err, err_sz, "INVALID_RUN_ID");
            return 0;
        }
    }

    bm_result_init(out);
    (void)copy_str_exact(out->run_version, sizeof(out->run_version),
                         "LEGACY_V3R2");
    (void)copy_str_exact(out->workload_version, sizeof(out->workload_version),
                         BM_LEGACY_WORKLOAD_VERSION);
    (void)bm_str_field_set(&out->migrated_from, "LEGACY_BRESULT");
    bm_dec_field_set_state(&out->proc_cap, BM_VAL_UNSUPPORTED, 2U);
    bm_u64_field_set_state(&out->rng_seed, BM_VAL_UNSUPPORTED);
    bm_u64_field_set_state(&out->index_kb, BM_VAL_UNSUPPORTED);
    bm_u64_field_set_state(&out->verification_duration_ms, BM_VAL_UNSUPPORTED);
    bm_u64_field_set_state(&out->collection_overhead_ms, BM_VAL_UNSUPPORTED);

    while (fgets(line, (int)sizeof(line), fp) != NULL) {
        char *cols[12];
        const char *row_id = NULL;
        int n;
        int ci;

        trim_inplace(line);
        if (line[0] == '\0') {
            continue;
        }
        if (strncmp(line, "run,phase,", 10) == 0 ||
            strncmp(line, "pool,run,", 9) == 0 ||
            strncmp(line, "poolstats,run,", 14) == 0) {
            continue;
        }
        n = split_csv_fields(line, cols, 12);
        for (ci = 0; ci < n; ci++) {
            trim_inplace(cols[ci]);
        }
        if (!legacy_row_run_id(cols, n, &row_id)) {
            continue;
        }
        if (run_id == NULL || run_id[0] == '\0') {
            if (selected_run[0] == '\0') {
                if (!copy_str_exact(selected_run, sizeof(selected_run),
                                    row_id)) {
                    (void)fclose(fp);
                    set_err(err, err_sz, "INVALID_RUN_ID");
                    return 0;
                }
            } else if (strcmp(selected_run, row_id) != 0) {
                (void)fclose(fp);
                set_err(err, err_sz, "AMBIGUOUS_LEGACY_RUN_ID");
                return 0;
            }
        } else if (strcmp(selected_run, row_id) != 0) {
            continue;
        }

        if (strcmp(cols[0], "pool") == 0 && n >= 10) {
            parse_legacy_u64(cols[2], &out->pool_req_kb);
            parse_legacy_u64(cols[3], &out->pool_grant_kb);
            parse_legacy_u64(cols[4], &out->pool_id);
            parse_legacy_u64(cols[5], &out->actlvl_grant);
            if (cols[8][0] == '\0') {
                bm_str_field_set_state(&out->pool_paging, BM_VAL_MISSING);
            } else if (!parse_str_field(cols[8], &out->pool_paging)) {
                bm_str_field_set_state(&out->pool_paging, BM_VAL_INVALID);
            }
            parse_legacy_u64(cols[9], &out->dataset_kb);
            found_any = 1;
            continue;
        }
        if (strcmp(cols[0], "poolstats") == 0 && n >= 8) {
            bm_phase_result_t *ph;
            bm_phase_result_t *pg;
            if (out->phase_count + 2 > BM_MAX_PHASES) {
                (void)fclose(fp);
                set_err(err, err_sz, "TOO_MANY_LEGACY_PHASES");
                return 0;
            }
            ph = &out->phases[out->phase_count];
            bm_phase_init(ph);
            if (strlen(cols[2]) + 17 >= sizeof(ph->phase_name)) {
                (void)fclose(fp);
                set_err(err, err_sz, "INVALID_LEGACY_PHASE");
                return 0;
            }
            sprintf(ph->phase_name, "POOLSTATS_%s", cols[2]);
            (void)copy_str_exact(ph->phase_kind, sizeof(ph->phase_kind),
                                 "LEGACY_POOLSTATS");
            (void)copy_str_exact(ph->workload_ver, sizeof(ph->workload_ver),
                                 BM_LEGACY_WORKLOAD_VERSION);
            parse_legacy_hhmmss_ms(cols[3], &ph->timed_work_ms);
            parse_legacy_tenths_to_scale3(cols[4], &ph->raw_rate);
            (void)copy_str_exact(ph->raw_rate_unit, sizeof(ph->raw_rate_unit),
                                 "faults/s");
            parse_legacy_tenths_to_scale3(cols[6], &ph->secondary_rate);
            (void)copy_str_exact(ph->secondary_rate_unit,
                                 sizeof(ph->secondary_rate_unit),
                                 "nondb_faults/s");
            bm_dec_field_set_state(&ph->ci95_pct, BM_VAL_UNSUPPORTED, 2U);
            bm_dec_field_set_state(&ph->rse_pct, BM_VAL_UNSUPPORTED, 2U);
            bm_u64_field_set_state(&ph->sample_count, BM_VAL_UNSUPPORTED);
            out->phase_count++;

            pg = &out->phases[out->phase_count];
            bm_phase_init(pg);
            sprintf(pg->phase_name, "POOLSTATS_%s_PAGES", cols[2]);
            (void)copy_str_exact(pg->phase_kind, sizeof(pg->phase_kind),
                                 "LEGACY_POOLPAGES");
            (void)copy_str_exact(pg->workload_ver, sizeof(pg->workload_ver),
                                 BM_LEGACY_WORKLOAD_VERSION);
            parse_legacy_hhmmss_ms(cols[3], &pg->timed_work_ms);
            parse_legacy_tenths_to_scale3(cols[5], &pg->raw_rate);
            (void)copy_str_exact(pg->raw_rate_unit, sizeof(pg->raw_rate_unit),
                                 "db_pages/s");
            parse_legacy_tenths_to_scale3(cols[7], &pg->secondary_rate);
            (void)copy_str_exact(pg->secondary_rate_unit,
                                 sizeof(pg->secondary_rate_unit),
                                 "nondb_pages/s");
            bm_dec_field_set_state(&pg->ci95_pct, BM_VAL_UNSUPPORTED, 2U);
            bm_dec_field_set_state(&pg->rse_pct, BM_VAL_UNSUPPORTED, 2U);
            bm_u64_field_set_state(&pg->sample_count, BM_VAL_UNSUPPORTED);
            out->phase_count++;
            found_any = 1;
            continue;
        }
        if (strcmp(cols[0], "dhrystone") == 0 && n >= 3) {
            bm_phase_result_t *ph;
            char tok[40];

            if (dhry_idx < 0) {
                if (out->phase_count >= BM_MAX_PHASES) {
                    (void)fclose(fp);
                    set_err(err, err_sz, "TOO_MANY_LEGACY_PHASES");
                    return 0;
                }
                dhry_idx = (int)out->phase_count;
                ph = &out->phases[out->phase_count];
                bm_phase_init(ph);
                (void)copy_str_exact(ph->phase_name, sizeof(ph->phase_name),
                                     "LEGACY_DHRYSTONE");
                (void)copy_str_exact(ph->phase_kind, sizeof(ph->phase_kind),
                                     "LEGACY_CPU");
                (void)copy_str_exact(ph->workload_ver,
                                     sizeof(ph->workload_ver),
                                     BM_LEGACY_WORKLOAD_VERSION);
                (void)copy_str_exact(ph->raw_rate_unit,
                                     sizeof(ph->raw_rate_unit),
                                     "dhrystones/s");
                (void)copy_str_exact(ph->secondary_rate_unit,
                                     sizeof(ph->secondary_rate_unit),
                                     "DMIPS");
                bm_dec_field_set_state(&ph->ci95_pct, BM_VAL_UNSUPPORTED, 2U);
                bm_dec_field_set_state(&ph->rse_pct, BM_VAL_UNSUPPORTED, 2U);
                bm_u64_field_set_state(&ph->sample_count, BM_VAL_UNSUPPORTED);
                out->phase_count++;
            } else {
                ph = &out->phases[dhry_idx];
            }
            if (strstr(cols[2], "Dhrystone 2.1:") != NULL) {
                if (strstr(cols[2], "score withheld") != NULL ||
                    (n >= 4 && strstr(cols[3], "score withheld") != NULL)) {
                    bm_dec_field_set_state(&ph->raw_rate,
                                           BM_VAL_UNSUPPORTED, 3U);
                    bm_dec_field_set_state(&ph->secondary_rate,
                                           BM_VAL_UNSUPPORTED, 3U);
                    (void)copy_str_exact(ph->phase_status,
                                         sizeof(ph->phase_status),
                                         "DEGRADED");
                } else {
                    extract_token_after(cols[2], "Dhrystone 2.1:", tok,
                                        sizeof(tok));
                    parse_legacy_dec(tok, 3U, &ph->raw_rate);
                    extract_token_after(cols[2], ";", tok, sizeof(tok));
                    if (tok[0] != '\0') {
                        parse_legacy_dec(tok, 3U, &ph->secondary_rate);
                    }
                }
            } else if (strstr(cols[2], "Iterations:") != NULL) {
                extract_token_after(cols[2], "Iterations:", tok, sizeof(tok));
                parse_legacy_u64(tok, &ph->work_count);
                extract_token_after(cols[2], "CPU seconds:", tok,
                                    sizeof(tok));
                parse_legacy_secs_to_ms(tok, &ph->timed_work_ms);
                if (strstr(cols[2], "validation FAIL") != NULL) {
                    (void)copy_str_exact(ph->phase_status,
                                         sizeof(ph->phase_status), "FAILED");
                }
            } else if (is_dec_digit(cols[2][0])) {
                size_t ti = 0;
                while (cols[2][ti] != '\0' && cols[2][ti] != ' ' &&
                       ti + 1 < sizeof(tok)) {
                    tok[ti] = cols[2][ti];
                    ti++;
                }
                tok[ti] = '\0';
                parse_legacy_dec(tok, 3U, &ph->raw_rate);
            }
            found_any = 1;
            continue;
        }
        if (strcmp(cols[0], "diskcount") == 0) {
            omitted_rows++;
            found_any = 1;
            continue;
        }
        if (strcmp(cols[1], "FAILED") == 0) {
            saw_failed = 1;
            found_any = 1;
            continue;
        }
        if (strcmp(cols[1], "VERIFIED") == 0) {
            saw_verified = 1;
            if (n >= 4) {
                parse_legacy_u64(cols[2], &out->record_count);
                parse_legacy_u64(cols[3], &out->record_bytes);
            }
            found_any = 1;
            continue;
        }
        if (n >= 8) {
            bm_phase_result_t *ph;
            if (out->phase_count >= BM_MAX_PHASES) {
                (void)fclose(fp);
                set_err(err, err_sz, "TOO_MANY_LEGACY_PHASES");
                return 0;
            }
            ph = &out->phases[out->phase_count];
            bm_phase_init(ph);
            if (!copy_str_exact(ph->phase_name, sizeof(ph->phase_name),
                                cols[1])) {
                (void)fclose(fp);
                set_err(err, err_sz, "INVALID_LEGACY_PHASE");
                return 0;
            }
            (void)copy_str_exact(ph->phase_kind, sizeof(ph->phase_kind),
                                 "LEGACY_IO");
            (void)copy_str_exact(ph->workload_ver, sizeof(ph->workload_ver),
                                 BM_LEGACY_WORKLOAD_VERSION);
            parse_legacy_u64(cols[2], &ph->work_count);
            if (cols[3][0] != '\0' && strcmp(cols[3], "0000") != 0 &&
                strcmp(cols[3], "0") != 0) {
                parse_legacy_u64(cols[3], &out->record_bytes);
            }
            parse_legacy_u64(cols[4], &ph->timed_work_ms);
            parse_legacy_dec(cols[5], 3U, &ph->raw_rate);
            (void)copy_str_exact(ph->raw_rate_unit, sizeof(ph->raw_rate_unit),
                                 "ops/s");
            parse_legacy_dec(cols[6], 3U, &ph->secondary_rate);
            (void)copy_str_exact(ph->secondary_rate_unit,
                                 sizeof(ph->secondary_rate_unit), "MiB/s");
            bm_dec_field_set_state(&ph->ci95_pct, BM_VAL_UNSUPPORTED, 2U);
            bm_dec_field_set_state(&ph->rse_pct, BM_VAL_UNSUPPORTED, 2U);
            bm_u64_field_set_state(&ph->sample_count, BM_VAL_UNSUPPORTED);
            if (cols[7][0] == '\0') {
                bm_str_field_set_state(&out->durability_mode, BM_VAL_MISSING);
            } else if (!parse_str_field(cols[7], &out->durability_mode)) {
                bm_str_field_set_state(&out->durability_mode, BM_VAL_INVALID);
            }
            if (n >= 9) {
                if (cols[8][0] == '\0') {
                    bm_str_field_set_state(&out->priming_mode, BM_VAL_MISSING);
                } else if (!parse_str_field(cols[8], &out->priming_mode)) {
                    bm_str_field_set_state(&out->priming_mode, BM_VAL_INVALID);
                }
            } else {
                bm_str_field_set_state(&out->priming_mode, BM_VAL_UNSUPPORTED);
            }
            out->phase_count++;
            found_any = 1;
        }
    }

    if (ferror(fp)) {
        (void)fclose(fp);
        set_err(err, err_sz, "READ_LEGACY_FAILED");
        return 0;
    }
    (void)fclose(fp);
    if (!found_any || selected_run[0] == '\0') {
        set_err(err, err_sz, "NO_LEGACY_ROWS_FOUND");
        return 0;
    }
    (void)copy_str_exact(out->run_id, sizeof(out->run_id), selected_run);
    bm_u64_field_set(&out->legacy_omitted_rows, bm_u64_from_u32(omitted_rows));
    if (saw_failed) {
        (void)copy_str_exact(out->terminal_status,
                             sizeof(out->terminal_status), "FAILED");
        (void)bm_str_field_set(&out->terminal_reason, "LEGACY_FAILED_MARKER");
    } else if (saw_verified) {
        (void)copy_str_exact(out->terminal_status,
                             sizeof(out->terminal_status), "COMPLETED");
        (void)bm_str_field_set(&out->terminal_reason, "LEGACY_VERIFIED");
    } else {
        (void)copy_str_exact(out->terminal_status,
                             sizeof(out->terminal_status), "ABORTED");
        (void)bm_str_field_set(&out->terminal_reason,
                               "MISSING_VERIFIED_MARKER");
    }
    return bm_result_validate(out, err, err_sz);
}

/* ---------- CLI entrypoint ---------- */

struct cli_opts {
    char mode[24];
    char store[256];
    char store_a[256];
    char store_b[256];
    char input[256];
    char disc_file[256];
    char out_path[256];
    char legacy_file[256];
    char run_id[BM_STR_MAX];
    char run_id_a[BM_STR_MAX];
    char run_id_b[BM_STR_MAX];
    size_t idx;
    size_t idx_a;
    size_t idx_b;
    int no_header;
};

static int parse_cli_args(int argc, char **argv, struct cli_opts *o)
{
    int i;
    memset(o, 0, sizeof(*o));

    for (i = 1; i < argc; i++) {
        const char *arg = argv[i];
        const char *eq = strchr(arg, '=');
        const char *val;
        bm_u64_t uv;

        if (eq == NULL || eq == arg) {
            return 0;
        }
        val = eq + 1;
        if (strncmp(arg, "MODE=", 5) == 0) {
            if (!copy_str_exact(o->mode, sizeof(o->mode), val)) {
                return 0;
            }
        } else if (strncmp(arg, "STORE=", 6) == 0) {
            if (!copy_str_exact(o->store, sizeof(o->store), val)) {
                return 0;
            }
        } else if (strncmp(arg, "STORE_A=", 8) == 0) {
            if (!copy_str_exact(o->store_a, sizeof(o->store_a), val)) {
                return 0;
            }
        } else if (strncmp(arg, "STORE_B=", 8) == 0) {
            if (!copy_str_exact(o->store_b, sizeof(o->store_b), val)) {
                return 0;
            }
        } else if (strncmp(arg, "INPUT=", 6) == 0) {
            if (!copy_str_exact(o->input, sizeof(o->input), val)) {
                return 0;
            }
        } else if (strncmp(arg, "DISC_FILE=", 10) == 0) {
            if (!copy_str_exact(o->disc_file, sizeof(o->disc_file), val)) {
                return 0;
            }
        } else if (strncmp(arg, "OUT=", 4) == 0) {
            if (!copy_str_exact(o->out_path, sizeof(o->out_path), val)) {
                return 0;
            }
        } else if (strncmp(arg, "LEGACY_FILE=", 12) == 0) {
            if (!copy_str_exact(o->legacy_file, sizeof(o->legacy_file), val)) {
                return 0;
            }
        } else if (strncmp(arg, "RUN_ID=", 7) == 0) {
            if (!copy_str_exact(o->run_id, sizeof(o->run_id), val)) {
                return 0;
            }
        } else if (strncmp(arg, "RUN_ID_A=", 9) == 0) {
            if (!copy_str_exact(o->run_id_a, sizeof(o->run_id_a), val)) {
                return 0;
            }
        } else if (strncmp(arg, "RUN_ID_B=", 9) == 0) {
            if (!copy_str_exact(o->run_id_b, sizeof(o->run_id_b), val)) {
                return 0;
            }
        } else if (strncmp(arg, "INDEX=", 6) == 0) {
            if (!bm_u64_parse_dec(val, &uv) || uv.hi != 0UL) {
                return 0;
            }
            o->idx = (size_t)uv.lo;
        } else if (strncmp(arg, "INDEX_A=", 8) == 0) {
            if (!bm_u64_parse_dec(val, &uv) || uv.hi != 0UL) {
                return 0;
            }
            o->idx_a = (size_t)uv.lo;
        } else if (strncmp(arg, "INDEX_B=", 8) == 0) {
            if (!bm_u64_parse_dec(val, &uv) || uv.hi != 0UL) {
                return 0;
            }
            o->idx_b = (size_t)uv.lo;
        } else if (strcmp(arg, "NO_HEADER=1") == 0) {
            o->no_header = 1;
        } else {
            return 0;
        }
    }
    return (o->mode[0] != '\0');
}

static FILE *open_out_stream(const char *path, int binary_mode)
{
    if (path == NULL || path[0] == '\0') {
        return stdout;
    }
    return fopen(path, binary_mode ? "wb" : "w");
}

static int close_out_stream(FILE *fp, const char *path)
{
    if (fflush(fp) == EOF || ferror(fp)) {
        if (path != NULL && path[0] != '\0') {
            (void)fclose(fp);
        }
        return 0;
    }
    if (path != NULL && path[0] != '\0') {
        if (fclose(fp) == EOF) {
            return 0;
        }
    }
    return 1;
}

int main(int argc, char **argv)
{
    struct cli_opts opt;
    bm_result_t res;
    bm_result_t res_b;
    char err[64];
    int ok = 0;

    if (!parse_cli_args(argc, argv, &opt)) {
        fprintf(stderr, "BMRSLT ERROR=INVALID_ARGS\n");
        return fail_exit();
    }

    if (strcmp(opt.mode, "APPEND") == 0) {
        if (opt.store[0] == '\0' || opt.input[0] == '\0') {
            fprintf(stderr, "BMRSLT ERROR=MISSING_STORE_OR_INPUT\n");
            return fail_exit();
        }
        if (paths_refer_to_same_file(opt.input, opt.store) ||
            (opt.disc_file[0] != '\0' &&
             paths_refer_to_same_file(opt.disc_file, opt.store))) {
            fprintf(stderr, "BMRSLT ERROR=SAME_SOURCE_AND_DEST\n");
            return fail_exit();
        }
        bm_result_init(&res);
        if (opt.disc_file[0] != '\0' &&
            !bm_result_ingest_disc(opt.disc_file, &res, err, sizeof(err))) {
            fprintf(stderr, "BMRSLT ERROR=%s\n", err);
            return fail_exit();
        }
        if (!parse_input_kv_file(opt.input, &res, err, sizeof(err)) ||
            !bm_result_append_file(opt.store, &res, err, sizeof(err))) {
            fprintf(stderr, "BMRSLT ERROR=%s\n", err);
            return fail_exit();
        }
        printf("RESULT_STATUS=APPENDED\n");
        printf("RUN_ID=%s\n", res.run_id);
        printf("SCHEMA_VERSION=%s\n", res.schema_version);
        ok = 1;
    } else if (strcmp(opt.mode, "READ") == 0 ||
               strcmp(opt.mode, "EXPORT_KV") == 0) {
        FILE *out_fp;
        struct bm_mem_buf kv_mb;
        if (opt.out_path[0] != '\0' &&
            paths_refer_to_same_file(opt.store, opt.out_path)) {
            fprintf(stderr, "BMRSLT ERROR=OUT_EQUALS_STORE\n");
            return fail_exit();
        }
        if (opt.store[0] == '\0' ||
            !bm_result_load_file(opt.store, opt.run_id, opt.idx, &res,
                                 err, sizeof(err))) {
            fprintf(stderr, "BMRSLT ERROR=%s\n",
                    opt.store[0] ? err : "MISSING_STORE");
            return fail_exit();
        }
        if (!mem_buf_init(&kv_mb) || !serialize_kv_buf(&kv_mb, &res)) {
            mem_buf_free(&kv_mb);
            fprintf(stderr, "BMRSLT ERROR=SERIALIZE_FAILED\n");
            return fail_exit();
        }
#ifdef __OS400__
        if (opt.out_path[0] != '\0') {
            size_t actual_rcdlen = 0;
            size_t max_line = buf_max_line_len(&kv_mb);
            if (!os400_query_member_rcdlen(opt.out_path, &actual_rcdlen)) {
                mem_buf_free(&kv_mb);
                fprintf(stderr, "BMRSLT ERROR=RCDLEN_LOOKUP_FAILED\n");
                return fail_exit();
            }
            if (actual_rcdlen < max_line) {
                mem_buf_free(&kv_mb);
                fprintf(stderr, "BMRSLT ERROR=RCDLEN_TOO_SMALL\n");
                return fail_exit();
            }
        }
#endif
        out_fp = open_out_stream(opt.out_path, 0);
        if (out_fp == NULL) {
            mem_buf_free(&kv_mb);
            fprintf(stderr, "BMRSLT ERROR=OPEN_OUT_FAILED\n");
            return fail_exit();
        }
        ok = (kv_mb.len == 0 ||
              fwrite(kv_mb.data, 1, kv_mb.len, out_fp) == kv_mb.len);
        mem_buf_free(&kv_mb);
        if (!close_out_stream(out_fp, opt.out_path) || !ok) {
            if (opt.out_path[0] == '\0') {
                abort();
            }
            fprintf(stderr, "BMRSLT ERROR=WRITE_OUT_FAILED\n");
            return fail_exit();
        }
    } else if (strcmp(opt.mode, "VALIDATE") == 0) {
        if (opt.store[0] == '\0' ||
            !bm_result_load_file(opt.store, opt.run_id, opt.idx, &res,
                                 err, sizeof(err))) {
            fprintf(stderr, "BMRSLT ERROR=%s\n",
                    opt.store[0] ? err : "MISSING_STORE");
            return fail_exit();
        }
        printf("RESULT_STATUS=VALID\n");
        printf("RUN_ID=%s\n", res.run_id);
        printf("SCHEMA_VERSION=%s\n", res.schema_version);
        printf("WORKLOAD_VERSION=%s\n", res.workload_version);
        ok = 1;
    } else if (strcmp(opt.mode, "EXPORT_JSON") == 0) {
        FILE *out_fp;
        size_t pad_len = 0;
        if (opt.out_path[0] != '\0' &&
            paths_refer_to_same_file(opt.store, opt.out_path)) {
            fprintf(stderr, "BMRSLT ERROR=OUT_EQUALS_STORE\n");
            return fail_exit();
        }
        if (opt.store[0] == '\0' ||
            !bm_result_load_file(opt.store, opt.run_id, opt.idx, &res,
                                 err, sizeof(err))) {
            fprintf(stderr, "BMRSLT ERROR=%s\n",
                    opt.store[0] ? err : "MISSING_STORE");
            return fail_exit();
        }
#ifdef __OS400__
        if (opt.out_path[0] != '\0') {
            if (!os400_query_member_rcdlen(opt.out_path, &pad_len)) {
                fprintf(stderr, "BMRSLT ERROR=RCDLEN_LOOKUP_FAILED\n");
                return fail_exit();
            }
        }
#endif
        out_fp = open_out_stream(opt.out_path, 1);
        if (out_fp == NULL) {
            fprintf(stderr, "BMRSLT ERROR=OPEN_OUT_FAILED\n");
            return fail_exit();
        }
        ok = export_json_padded(out_fp, &res, pad_len);
        if (!close_out_stream(out_fp, opt.out_path) || !ok) {
            if (opt.out_path[0] == '\0') {
                abort();
            }
            fprintf(stderr, "BMRSLT ERROR=WRITE_OUT_FAILED\n");
            return fail_exit();
        }
    } else if (strcmp(opt.mode, "EXPORT_CSV") == 0) {
        FILE *out_fp;
        struct bm_mem_buf csv_mb;
        if (opt.out_path[0] != '\0' &&
            paths_refer_to_same_file(opt.store, opt.out_path)) {
            fprintf(stderr, "BMRSLT ERROR=OUT_EQUALS_STORE\n");
            return fail_exit();
        }
        if (opt.store[0] == '\0' ||
            !bm_result_load_file(opt.store, opt.run_id, opt.idx, &res,
                                 err, sizeof(err))) {
            fprintf(stderr, "BMRSLT ERROR=%s\n",
                    opt.store[0] ? err : "MISSING_STORE");
            return fail_exit();
        }
        if (!mem_buf_init(&csv_mb) ||
            !serialize_csv_buf(&csv_mb, &res, opt.no_header ? 0 : 1)) {
            mem_buf_free(&csv_mb);
            fprintf(stderr, "BMRSLT ERROR=SERIALIZE_FAILED\n");
            return fail_exit();
        }
#ifdef __OS400__
        if (opt.out_path[0] != '\0') {
            size_t actual_rcdlen = 0;
            size_t max_row = buf_max_line_len(&csv_mb);
            if (!os400_query_member_rcdlen(opt.out_path, &actual_rcdlen)) {
                mem_buf_free(&csv_mb);
                fprintf(stderr, "BMRSLT ERROR=RCDLEN_LOOKUP_FAILED\n");
                return fail_exit();
            }
            if (actual_rcdlen < max_row) {
                mem_buf_free(&csv_mb);
                fprintf(stderr, "BMRSLT ERROR=RCDLEN_TOO_SMALL\n");
                return fail_exit();
            }
        }
#endif
        out_fp = open_out_stream(opt.out_path, 0);
        if (out_fp == NULL) {
            mem_buf_free(&csv_mb);
            fprintf(stderr, "BMRSLT ERROR=OPEN_OUT_FAILED\n");
            return fail_exit();
        }
        ok = (csv_mb.len == 0 ||
              fwrite(csv_mb.data, 1, csv_mb.len, out_fp) == csv_mb.len);
        mem_buf_free(&csv_mb);
        if (!close_out_stream(out_fp, opt.out_path) || !ok) {
            if (opt.out_path[0] == '\0') {
                abort();
            }
            fprintf(stderr, "BMRSLT ERROR=WRITE_OUT_FAILED\n");
            return fail_exit();
        }
    } else if (strcmp(opt.mode, "CHECK_COMPAT") == 0) {
        const char *sa = opt.store_a[0] ? opt.store_a : opt.store;
        const char *sb = opt.store_b[0] ? opt.store_b : opt.store;
        if (sa[0] == '\0' || sb[0] == '\0') {
            fprintf(stderr, "BMRSLT ERROR=MISSING_STORE\n");
            return fail_exit();
        }
        if (!bm_result_load_file(sa, opt.run_id_a, opt.idx_a, &res,
                                 err, sizeof(err)) ||
            !bm_result_load_file(sb, opt.run_id_b, opt.idx_b, &res_b,
                                 err, sizeof(err))) {
            fprintf(stderr, "BMRSLT ERROR=%s\n", err);
            return fail_exit();
        }
        if (!bm_result_check_compat(&res, &res_b, err, sizeof(err))) {
            printf("COMPAT_STATUS=INCOMPATIBLE\n");
            printf("COMPAT_REASON=%s\n", err);
            if (fflush(stdout) == EOF || ferror(stdout)) {
                abort();
            }
            return fail_exit();
        }
        printf("COMPAT_STATUS=COMPATIBLE\n");
        printf("COMPAT_REASON=OK\n");
        ok = 1;
    } else if (strcmp(opt.mode, "MIGRATE_LEGACY") == 0) {
        if (opt.legacy_file[0] == '\0' || opt.store[0] == '\0') {
            fprintf(stderr, "BMRSLT ERROR=MISSING_LEGACY_OR_STORE\n");
            return fail_exit();
        }
        if (paths_refer_to_same_file(opt.legacy_file, opt.store)) {
            fprintf(stderr, "BMRSLT ERROR=SAME_SOURCE_AND_DEST\n");
            return fail_exit();
        }
        if (!bm_result_migrate_legacy(opt.legacy_file, opt.run_id, &res,
                                      err, sizeof(err)) ||
            !bm_result_append_file(opt.store, &res, err, sizeof(err))) {
            fprintf(stderr, "BMRSLT ERROR=%s\n", err);
            return fail_exit();
        }
        printf("RESULT_STATUS=MIGRATED\n");
        printf("RUN_ID=%s\n", res.run_id);
        printf("WORKLOAD_VERSION=%s\n", res.workload_version);
        ok = 1;
    } else {
        fprintf(stderr, "BMRSLT ERROR=UNKNOWN_MODE\n");
        return fail_exit();
    }

    if (fflush(stdout) == EOF || ferror(stdout)) {
        abort();
    }
    return ok ? 0 : fail_exit();
}
