/* Portable C89 target capability discovery for the AS/400 benchmark suite. */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define U32_MASK 0xFFFFFFFFUL
#define S32_SIGN_BIT 0x80000000UL
#define S32_MAX_UL 0x7FFFFFFFUL
#define SSTS0200_BASE_LEN 68UL
#define SSTS0200_V5R2_LEN 100UL
#define SSTS0200_V5R3_LEN 148UL
#define SSTS0300_HDR_LEN 44UL
#define SSTS0300_POOL_MIN 84UL
#define SSTS0300_POOL_LONG_MIN 96UL
#define SSTS0200_BUF_SZ 256
#define SSTS0300_BUF_SZ 16384
#define SYSVAL_BUF_SZ 1024
#define MAX_FIXTURE_SZ 65536

#ifdef __OS400__
#pragma linkage(QWCRSSTS, OS)
void QWCRSSTS(void *rcv, int *rcv_len, char *fmt, char *reset, void *err);
#pragma linkage(QWCRSVAL, OS)
void QWCRSVAL(void *rcv, int *rcv_len, int *cnt, char *names, void *err);
#define INPUT_MODE_TAG "LIVE_OS400"
#define SRC_SSTS0200 "SSTS0200"
#define SRC_SSTS0200_PROC "SSTS0200_NUM_PROC"
#define SRC_SSTS0200_STG "SSTS0200_MAIN_STG"
#define SRC_SSTS0200_LONG "SSTS0200_LONG"
#define SRC_SSTS0300 "SSTS0300"
#define SRC_SSTS0300_SUM "SSTS0300_POOL_SUM"
#define SRC_QWCRSVAL "QWCRSVAL"
#else
#define INPUT_MODE_TAG "FIXTURE"
#define SRC_SSTS0200 "FIXTURE_SSTS0200"
#define SRC_SSTS0200_PROC "FIXTURE_SSTS0200_NUM_PROC"
#define SRC_SSTS0200_STG "FIXTURE_SSTS0200_MAIN_STG"
#define SRC_SSTS0200_LONG "FIXTURE_SSTS0200_LONG"
#define SRC_SSTS0300 "FIXTURE_SSTS0300"
#define SRC_SSTS0300_SUM "FIXTURE_SSTS0300_POOL_SUM"
#define SRC_QWCRSVAL "FIXTURE_QWCRSVAL"
#endif

typedef struct {
    unsigned long hi;
    unsigned long lo;
} u64_t;

enum lay_stat {
    LAY_UNAVAIL = 0,
    LAY_OK,
    LAY_TRUNCATED,
    LAY_MALFORMED,
    LAY_FAILED
};

struct ssts0200_data {
    enum lay_stat status;
    unsigned long bytes_avail;
    unsigned long bytes_ret;
    int has_v5r2;
    int ext_truncated;
    int cpu_pct_avail;
    unsigned long cpu_pct_tenths;
    u64_t main_stg_kb;
    int main_stg_avail;
    int main_stg_is_long;
    int main_stg_exact;
    int proc_cap_avail;
    unsigned long proc_cap_hundredths;
    int num_procs_avail;
    unsigned long num_procs;
    char sys_name[12];
    char err_id[12];
};

struct pool_entry {
    int found;
    unsigned long pool_id;
    int size_valid;
    int size_is_long;
    int size_exact;
    u64_t size_kb;
    int actlvl_valid;
    unsigned long max_actlvl;
    int rates_valid;
    unsigned long db_fault_tenths;
    unsigned long db_pages_tenths;
    unsigned long nondb_fault_tenths;
    unsigned long nondb_pages_tenths;
    char pool_name[12];
    char sbs_name[12];
    char sbs_lib[12];
    char paging_opt[12];
};

struct ssts0300_data {
    enum lay_stat status;
    unsigned long bytes_avail;
    unsigned long bytes_ret;
    unsigned long num_pools;
    unsigned long off_pools;
    unsigned long len_pool;
    u64_t total_stg_kb;
    int total_stg_ovf;
    int total_stg_exact;
    int rates_valid;
    u64_t sys_db_fault_tenths;
    u64_t sys_nondb_fault_tenths;
    int rate_ovf;
    unsigned long match_count;
    int target_ambiguous;
    struct pool_entry target;
    struct pool_entry base_pool;
    char err_id[12];
};

struct sysval_data {
    int qmodel_avail;
    char qmodel[16];
    char qmodel_src[32];
    int qpfradj_avail;
    int qpfradj_val;
    char qpfradj_src[32];
    int qmaxact_avail;
    int qmaxact_nomax;
    unsigned long qmaxact_val;
    char qmaxact_src[32];
    int qbaspool_avail;
    unsigned long qbaspool_val;
    char qbaspool_src[32];
    int qprcfeat_avail;
    char qprcfeat[16];
    char qprcfeat_src[32];
};

struct disc_args {
    char release[16];
    char release_src[24];
    int has_threads_ovr;
    unsigned long threads_ovr;
    int has_pool_req;
    u64_t pool_req_kb;
    int has_actlvl_req;
    unsigned long actlvl_req;
    int has_pool_id;
    unsigned long pool_id;
    char pool_name[16];
    char pool_sbs[16];
    char pool_sbslib[16];
    char pool_paging[16];
#ifndef __OS400__
    char ssts0200_file[256];
    char ssts0300_file[256];
    char sysval_file[256];
    char prcfeat_file[256];
    char ssts0200_err[16];
    char ssts0300_err[16];
    int sv_from_param;
#endif
    struct sysval_data sv;
};

static int fail_exit(void)
{
    (void)fflush(stdout);
    (void)fflush(stderr);
#ifdef __OS400__
    abort();
#endif
    return EXIT_FAILURE;
}

static u64_t u64_zero(void)
{
    u64_t v;
    v.hi = 0UL;
    v.lo = 0UL;
    return v;
}

static u64_t u64_from_u32(unsigned long x)
{
    u64_t v;
    v.hi = 0UL;
    v.lo = x & U32_MASK;
    return v;
}

static int u64_is_zero(u64_t v)
{
    return ((v.hi & U32_MASK) == 0UL && (v.lo & U32_MASK) == 0UL);
}

static int u64_cmp(u64_t a, u64_t b)
{
    unsigned long ah = a.hi & U32_MASK;
    unsigned long bh = b.hi & U32_MASK;
    unsigned long al = a.lo & U32_MASK;
    unsigned long bl = b.lo & U32_MASK;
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

static void u64_add_u32(u64_t *acc, unsigned long x, int *ovf)
{
    unsigned long alo = acc->lo & U32_MASK;
    unsigned long ahi = acc->hi & U32_MASK;
    unsigned long xv = x & U32_MASK;
    unsigned long carry = (xv > (U32_MASK - alo)) ? 1UL : 0UL;

    acc->lo = (alo + xv) & U32_MASK;
    if (carry != 0UL) {
        if (ahi == U32_MASK) {
            *ovf = 1;
        }
        acc->hi = (ahi + 1UL) & U32_MASK;
    }
}

static void u64_add(u64_t *acc, u64_t b, int *ovf)
{
    unsigned long alo = acc->lo & U32_MASK;
    unsigned long ahi = acc->hi & U32_MASK;
    unsigned long blo = b.lo & U32_MASK;
    unsigned long bhi = b.hi & U32_MASK;
    unsigned long carry = (blo > (U32_MASK - alo)) ? 1UL : 0UL;

    acc->lo = (alo + blo) & U32_MASK;
    if (bhi > (U32_MASK - ahi)) {
        *ovf = 1;
    }
    ahi = (ahi + bhi) & U32_MASK;
    if (carry != 0UL) {
        if (ahi == U32_MASK) {
            *ovf = 1;
        }
        ahi = (ahi + 1UL) & U32_MASK;
    }
    acc->hi = ahi;
}

static unsigned long u64_div10(u64_t *v)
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

    v->hi = ((q[0] << 16) | q[1]) & U32_MASK;
    v->lo = ((q[2] << 16) | q[3]) & U32_MASK;
    return rem;
}

static void u64_to_dec(u64_t v, char *out, size_t out_sz)
{
    char rev[24];
    size_t n = 0;
    size_t i;

    if (out_sz < 2) {
        if (out_sz == 1) {
            out[0] = '\0';
        }
        return;
    }
    if (u64_is_zero(v)) {
        out[0] = '0';
        out[1] = '\0';
        return;
    }
    while (!u64_is_zero(v) && n < sizeof(rev)) {
        rev[n++] = (char)('0' + (int)u64_div10(&v));
    }
    if (n >= out_sz) {
        n = out_sz - 1;
    }
    for (i = 0; i < n; i++) {
        out[i] = rev[n - 1 - i];
    }
    out[n] = '\0';
}

static void u64_tenths_to_str(u64_t tenths, char *out, size_t out_sz)
{
    u64_t whole = tenths;
    unsigned long frac = u64_div10(&whole);
    char wbuf[24];

    u64_to_dec(whole, wbuf, sizeof(wbuf));
    if (strlen(wbuf) + 3 <= out_sz) {
        sprintf(out, "%s.%lu", wbuf, frac);
    } else if (out_sz > 0) {
        out[0] = '\0';
    }
}

static int u64_mul10_add(u64_t *v, unsigned long digit)
{
    u64_t a;
    u64_t b;
    unsigned long carry;
    int ovf = 0;

    if ((v->hi & 0xE0000000UL) != 0UL) {
        return 0;
    }
    a.hi = ((v->hi << 3) | ((v->lo >> 29) & 0x7UL)) & U32_MASK;
    a.lo = (v->lo << 3) & U32_MASK;

    b.hi = ((v->hi << 1) | ((v->lo >> 31) & 0x1UL)) & U32_MASK;
    b.lo = (v->lo << 1) & U32_MASK;

    carry = (b.lo > (U32_MASK - a.lo)) ? 1UL : 0UL;
    v->lo = (a.lo + b.lo) & U32_MASK;
    if (b.hi > (U32_MASK - a.hi)) {
        return 0;
    }
    v->hi = (a.hi + b.hi) & U32_MASK;
    if (carry != 0UL) {
        if (v->hi == U32_MASK) {
            return 0;
        }
        v->hi = (v->hi + 1UL) & U32_MASK;
    }
    u64_add_u32(v, digit, &ovf);
    return ovf ? 0 : 1;
}

static int parse_u64_dec(const char *s, u64_t *out)
{
    u64_t acc = u64_zero();
    size_t i = 0;

    if (s == NULL || s[0] == '\0') {
        return 0;
    }
    while (s[i] != '\0') {
        unsigned char c = (unsigned char)s[i];
        if (!isdigit(c)) {
            return 0;
        }
        if (!u64_mul10_add(&acc, (unsigned long)(c - '0'))) {
            return 0;
        }
        i++;
    }
    *out = acc;
    return 1;
}

static int parse_u32_dec(const char *s, unsigned long *out)
{
    u64_t v;
    if (!parse_u64_dec(s, &v) || v.hi != 0UL) {
        return 0;
    }
    *out = v.lo & U32_MASK;
    return 1;
}

static int is_neg_be32(unsigned long v)
{
    return ((v & S32_SIGN_BIT) != 0UL);
}

static unsigned long read_be32(const unsigned char *buf, size_t off)
{
    return (((unsigned long)buf[off] << 24) |
            ((unsigned long)buf[off + 1] << 16) |
            ((unsigned long)buf[off + 2] << 8) |
            ((unsigned long)buf[off + 3])) & U32_MASK;
}

static u64_t read_be64(const unsigned char *buf, size_t off)
{
    u64_t v;
    v.hi = read_be32(buf, off);
    v.lo = read_be32(buf, off + 4);
    return v;
}

static void copy_trim_str(const char *src, size_t max_len,
                          char *dst, size_t dst_sz)
{
    size_t start = 0;
    size_t end = 0;
    size_t n;
    size_t i;

    if (dst_sz == 0) {
        return;
    }
    while (start < max_len && src[start] != '\0' && src[start] == ' ') {
        start++;
    }
    end = start;
    while (end < max_len && src[end] != '\0') {
        end++;
    }
    while (end > start && src[end - 1] == ' ') {
        end--;
    }
    n = end - start;
    if (n >= dst_sz) {
        n = dst_sz - 1;
    }
    for (i = 0; i < n; i++) {
        unsigned char c = (unsigned char)src[start + i];
        dst[i] = isprint(c) ? (char)c : '?';
    }
    dst[n] = '\0';
}

static void copy_trim_fixed(const unsigned char *buf, size_t off, size_t len,
                            char *dst, size_t dst_sz)
{
    size_t start = 0;
    size_t end = len;
    size_t n;
    size_t i;

    if (dst_sz == 0) {
        return;
    }
    while (start < len && buf[off + start] == (unsigned char)' ') {
        start++;
    }
    while (end > start && buf[off + end - 1] == (unsigned char)' ') {
        end--;
    }
    n = end - start;
    if (n >= dst_sz) {
        n = dst_sz - 1;
    }
    for (i = 0; i < n; i++) {
        unsigned char c = buf[off + start + i];
        dst[i] = isprint(c) ? (char)c : '?';
    }
    dst[n] = '\0';
}

static void to_upper_copy(const char *src, char *dst, size_t dst_sz)
{
    size_t i = 0;
    if (dst_sz == 0) {
        return;
    }
    while (src[i] != '\0' && i + 1 < dst_sz) {
        dst[i] = (char)toupper((unsigned char)src[i]);
        i++;
    }
    dst[i] = '\0';
}

static int str_eq_upper(const char *a, const char *b)
{
    size_t i = 0;
    while (a[i] != '\0' && b[i] != '\0') {
        if (toupper((unsigned char)a[i]) != toupper((unsigned char)b[i])) {
            return 0;
        }
        i++;
    }
    return (a[i] == '\0' && b[i] == '\0');
}

static const char *lay_stat_str(enum lay_stat st)
{
    switch (st) {
    case LAY_OK:
        return "AVAILABLE";
    case LAY_TRUNCATED:
        return "TRUNCATED";
    case LAY_MALFORMED:
        return "MALFORMED";
    case LAY_FAILED:
        return "FAILED";
    default:
        return "UNAVAILABLE";
    }
}

static void decode_ssts0200(const unsigned char *buf, size_t buf_len,
                            struct ssts0200_data *out)
{
    unsigned long bytes_avail;
    unsigned long bytes_ret;
    unsigned long cpu_raw;

    memset(out, 0, sizeof(*out));
    out->status = LAY_UNAVAIL;

    if (buf == NULL || buf_len < 8) {
        out->status = LAY_TRUNCATED;
        return;
    }
    bytes_avail = read_be32(buf, 0);
    bytes_ret = read_be32(buf, 4);
    out->bytes_avail = bytes_avail;
    out->bytes_ret = bytes_ret;

    if (is_neg_be32(bytes_avail) || is_neg_be32(bytes_ret)) {
        out->status = LAY_MALFORMED;
        return;
    }
    if (bytes_ret > (unsigned long)buf_len || bytes_avail < bytes_ret) {
        out->status = LAY_MALFORMED;
        return;
    }
    if (bytes_avail < SSTS0200_BASE_LEN) {
        out->status = LAY_MALFORMED;
        return;
    }
    if (bytes_ret < SSTS0200_BASE_LEN) {
        out->status = LAY_TRUNCATED;
        return;
    }

    copy_trim_fixed(buf, 16, 8, out->sys_name, sizeof(out->sys_name));
    cpu_raw = read_be32(buf, 32);
    if (!is_neg_be32(cpu_raw)) {
        out->cpu_pct_tenths = cpu_raw;
        out->cpu_pct_avail = 1;
    }
    out->status = LAY_OK;

    if (bytes_avail > bytes_ret) {
        out->ext_truncated = 1;
    }
    if (bytes_ret >= SSTS0200_V5R2_LEN) {
        unsigned long stg32 = read_be32(buf, 72);
        unsigned long cap_raw = read_be32(buf, 88);
        unsigned long procs_raw = read_be32(buf, 96);

        out->has_v5r2 = 1;
        if (!is_neg_be32(cap_raw)) {
            out->proc_cap_hundredths = cap_raw;
            out->proc_cap_avail = 1;
        }
        if (!is_neg_be32(procs_raw) && procs_raw > 0UL) {
            out->num_procs = procs_raw;
            out->num_procs_avail = 1;
        }
        if (!is_neg_be32(stg32) && stg32 > 0UL) {
            out->main_stg_kb = u64_from_u32(stg32);
            out->main_stg_avail = 1;
            out->main_stg_is_long = 0;
            out->main_stg_exact = (stg32 < S32_MAX_UL) ? 1 : 0;
        }
    }
    /* IBM SSTS0200 Main_Storage_Size_Long is unsigned BINARY(8) at 140..147. */
    if (bytes_ret >= SSTS0200_V5R3_LEN) {
        u64_t stg64 = read_be64(buf, 140);
        if (!u64_is_zero(stg64)) {
            out->main_stg_kb = stg64;
            out->main_stg_avail = 1;
            out->main_stg_is_long = 1;
            out->main_stg_exact = 1;
        }
    }
}

static int extract_pool_entry(const unsigned char *buf, size_t off,
                              unsigned long len_pool, struct pool_entry *pe)
{
    unsigned long id_raw;
    unsigned long sz32;
    unsigned long act_raw;
    unsigned long dbf;
    unsigned long dbp;
    unsigned long ndbf;
    unsigned long ndbp;

    memset(pe, 0, sizeof(*pe));
    id_raw = read_be32(buf, off + 0);
    if (is_neg_be32(id_raw) || id_raw == 0UL) {
        return 0;
    }
    pe->found = 1;
    pe->pool_id = id_raw;

    sz32 = read_be32(buf, off + 4);
    if (len_pool >= SSTS0300_POOL_LONG_MIN) {
        /* IBM SSTS0300 Pool_Size_Long is unsigned BINARY(8) at 88..95. */
        u64_t sz64 = read_be64(buf, off + 88);
        if (!u64_is_zero(sz64)) {
            pe->size_kb = sz64;
            pe->size_valid = 1;
            pe->size_is_long = 1;
            pe->size_exact = 1;
        } else if (!is_neg_be32(sz32)) {
            pe->size_kb = u64_from_u32(sz32);
            pe->size_valid = 1;
            pe->size_is_long = 0;
            pe->size_exact = (sz32 < S32_MAX_UL) ? 1 : 0;
        } else {
            return 0;
        }
    } else {
        if (is_neg_be32(sz32)) {
            return 0;
        }
        pe->size_kb = u64_from_u32(sz32);
        pe->size_valid = 1;
        pe->size_is_long = 0;
        pe->size_exact = (sz32 < S32_MAX_UL) ? 1 : 0;
    }

    act_raw = read_be32(buf, off + 12);
    if (!is_neg_be32(act_raw)) {
        pe->max_actlvl = act_raw;
        pe->actlvl_valid = 1;
    }

    dbf = read_be32(buf, off + 16);
    dbp = read_be32(buf, off + 20);
    ndbf = read_be32(buf, off + 24);
    ndbp = read_be32(buf, off + 28);
    if (!is_neg_be32(dbf) && !is_neg_be32(dbp) &&
        !is_neg_be32(ndbf) && !is_neg_be32(ndbp)) {
        pe->db_fault_tenths = dbf;
        pe->db_pages_tenths = dbp;
        pe->nondb_fault_tenths = ndbf;
        pe->nondb_pages_tenths = ndbp;
        pe->rates_valid = 1;
    }

    copy_trim_fixed(buf, off + 44, 10, pe->pool_name, sizeof(pe->pool_name));
    copy_trim_fixed(buf, off + 54, 10, pe->sbs_name, sizeof(pe->sbs_name));
    copy_trim_fixed(buf, off + 64, 10, pe->sbs_lib, sizeof(pe->sbs_lib));
    copy_trim_fixed(buf, off + 74, 10, pe->paging_opt, sizeof(pe->paging_opt));
    return 1;
}

static int pool_matches_selector(const struct pool_entry *pe,
                                 const struct disc_args *args)
{
    if (args->has_pool_id && pe->pool_id != args->pool_id) {
        return 0;
    }
    if (args->pool_sbs[0] != '\0' &&
        !str_eq_upper(pe->sbs_name, args->pool_sbs)) {
        return 0;
    }
    if (args->pool_sbslib[0] != '\0' &&
        !str_eq_upper(pe->sbs_lib, args->pool_sbslib)) {
        return 0;
    }
    if (args->pool_name[0] != '\0' &&
        !str_eq_upper(pe->pool_name, args->pool_name)) {
        return 0;
    }
    return 1;
}

static int has_explicit_pool_selector(const struct disc_args *args)
{
    return (args->has_pool_id ||
            args->pool_sbs[0] != '\0' ||
            args->pool_sbslib[0] != '\0' ||
            args->pool_name[0] != '\0');
}

static void decode_ssts0300(const unsigned char *buf, size_t buf_len,
                            const struct disc_args *args,
                            struct ssts0300_data *out)
{
    unsigned long bytes_avail;
    unsigned long bytes_ret;
    unsigned long num_pools;
    unsigned long off_pools;
    unsigned long len_pool;
    unsigned long i;
    unsigned long j;
    int explicit_sel = has_explicit_pool_selector(args);

    memset(out, 0, sizeof(*out));
    out->status = LAY_UNAVAIL;
    out->total_stg_exact = 1;
    out->rates_valid = 1;

    if (buf == NULL || buf_len < 8) {
        out->status = LAY_TRUNCATED;
        return;
    }
    bytes_avail = read_be32(buf, 0);
    bytes_ret = read_be32(buf, 4);
    out->bytes_avail = bytes_avail;
    out->bytes_ret = bytes_ret;

    if (is_neg_be32(bytes_avail) || is_neg_be32(bytes_ret)) {
        out->status = LAY_MALFORMED;
        return;
    }
    if (bytes_ret > (unsigned long)buf_len || bytes_avail < bytes_ret) {
        out->status = LAY_MALFORMED;
        return;
    }
    if (bytes_avail < SSTS0300_HDR_LEN) {
        out->status = LAY_MALFORMED;
        return;
    }
    if (bytes_ret < SSTS0300_HDR_LEN) {
        out->status = LAY_TRUNCATED;
        return;
    }
    if (bytes_avail > bytes_ret) {
        out->status = LAY_TRUNCATED;
        return;
    }

    num_pools = read_be32(buf, 32);
    off_pools = read_be32(buf, 36);
    len_pool = read_be32(buf, 40);
    out->num_pools = num_pools;
    out->off_pools = off_pools;
    out->len_pool = len_pool;

    if (num_pools == 0UL || off_pools < SSTS0300_HDR_LEN ||
        len_pool < SSTS0300_POOL_MIN || off_pools > bytes_ret) {
        out->status = LAY_MALFORMED;
        return;
    }
    if (num_pools > (bytes_ret - off_pools) / len_pool) {
        out->status = LAY_MALFORMED;
        return;
    }

    for (i = 0UL; i < num_pools; i++) {
        size_t entry_off = (size_t)off_pools + (size_t)i * (size_t)len_pool;
        struct pool_entry pe;

        if (!extract_pool_entry(buf, entry_off, len_pool, &pe)) {
            out->status = LAY_MALFORMED;
            return;
        }
        /* Reject duplicate System_Pool_ID entries to avoid double-counting. */
        for (j = 0UL; j < i; j++) {
            size_t prev_off = (size_t)off_pools + (size_t)j * (size_t)len_pool;
            if (read_be32(buf, prev_off + 0) == pe.pool_id) {
                out->status = LAY_MALFORMED;
                return;
            }
        }
        u64_add(&out->total_stg_kb, pe.size_kb, &out->total_stg_ovf);
        if (!pe.size_exact) {
            out->total_stg_exact = 0;
        }
        if (pe.rates_valid) {
            u64_add_u32(&out->sys_db_fault_tenths, pe.db_fault_tenths,
                        &out->rate_ovf);
            u64_add_u32(&out->sys_nondb_fault_tenths, pe.nondb_fault_tenths,
                        &out->rate_ovf);
        } else {
            out->rates_valid = 0;
        }

        if (pe.pool_id == 2UL && !out->base_pool.found) {
            out->base_pool = pe;
        }
        if (explicit_sel && pool_matches_selector(&pe, args)) {
            out->match_count++;
            if (out->match_count == 1UL) {
                out->target = pe;
            }
        }
    }

    if (explicit_sel) {
        if (out->match_count > 1UL) {
            out->target_ambiguous = 1;
            out->target.found = 0;
        }
    } else if (out->base_pool.found) {
        out->target = out->base_pool;
        out->match_count = 1UL;
    }
    out->status = LAY_OK;
}

static void set_qmodel(struct sysval_data *sv, const char *val,
                       const char *src)
{
    char tmp[16];
    copy_trim_str(val, strlen(val), tmp, sizeof(tmp));
    if (tmp[0] == '\0' || str_eq_upper(tmp, "UNAVAILABLE")) {
        return;
    }
    to_upper_copy(tmp, sv->qmodel, sizeof(sv->qmodel));
    copy_trim_str(src, strlen(src), sv->qmodel_src, sizeof(sv->qmodel_src));
    sv->qmodel_avail = 1;
}

static void set_qprcfeat(struct sysval_data *sv, const char *val,
                         const char *src)
{
    char tmp[16];
    copy_trim_str(val, strlen(val), tmp, sizeof(tmp));
    if (tmp[0] == '\0' || str_eq_upper(tmp, "UNAVAILABLE")) {
        return;
    }
    to_upper_copy(tmp, sv->qprcfeat, sizeof(sv->qprcfeat));
    copy_trim_str(src, strlen(src), sv->qprcfeat_src,
                  sizeof(sv->qprcfeat_src));
    sv->qprcfeat_avail = 1;
}

static void set_qpfradj(struct sysval_data *sv, const char *val,
                        const char *src)
{
    char tmp[16];
    unsigned long n;
    copy_trim_str(val, strlen(val), tmp, sizeof(tmp));
    if (parse_u32_dec(tmp, &n) && n <= 3UL) {
        sv->qpfradj_val = (int)n;
        copy_trim_str(src, strlen(src), sv->qpfradj_src,
                      sizeof(sv->qpfradj_src));
        sv->qpfradj_avail = 1;
    }
}

static void set_qmaxact_bin(struct sysval_data *sv, unsigned long raw,
                            const char *src)
{
    if (is_neg_be32(raw)) {
        return;
    }
    /* IBM QWCRSVAL QMAXACTLVL: 32767 means *NOMAX; 2..32766 are limits. */
    if (raw == 32767UL) {
        sv->qmaxact_nomax = 1;
        sv->qmaxact_val = 0UL;
        copy_trim_str(src, strlen(src), sv->qmaxact_src,
                      sizeof(sv->qmaxact_src));
        sv->qmaxact_avail = 1;
    } else if (raw >= 2UL && raw <= 32766UL) {
        sv->qmaxact_nomax = 0;
        sv->qmaxact_val = raw;
        copy_trim_str(src, strlen(src), sv->qmaxact_src,
                      sizeof(sv->qmaxact_src));
        sv->qmaxact_avail = 1;
    }
}

#ifndef __OS400__
static void set_qmaxact(struct sysval_data *sv, const char *val,
                        const char *src)
{
    char tmp[16];
    unsigned long n;
    copy_trim_str(val, strlen(val), tmp, sizeof(tmp));
    if (str_eq_upper(tmp, "*NOMAX")) {
        set_qmaxact_bin(sv, 32767UL, src);
    } else if (parse_u32_dec(tmp, &n)) {
        set_qmaxact_bin(sv, n, src);
    }
}
#endif

static void set_qbaspool_bin(struct sysval_data *sv, unsigned long raw,
                             const char *src)
{
    if (!is_neg_be32(raw) && raw >= 32UL && raw <= S32_MAX_UL) {
        sv->qbaspool_val = raw;
        copy_trim_str(src, strlen(src), sv->qbaspool_src,
                      sizeof(sv->qbaspool_src));
        sv->qbaspool_avail = 1;
    }
}

#ifndef __OS400__
static void set_qbaspool(struct sysval_data *sv, const char *val,
                         const char *src)
{
    char tmp[16];
    unsigned long n;
    copy_trim_str(val, strlen(val), tmp, sizeof(tmp));
    if (parse_u32_dec(tmp, &n)) {
        set_qbaspool_bin(sv, n, src);
    }
}
#endif

static void merge_sysval_data(struct sysval_data *dst,
                              const struct sysval_data *src)
{
    /* Decoded QWCRSVAL entries take precedence over synthetic PARAM values. */
    if (src->qmodel_avail) {
        dst->qmodel_avail = 1;
        strcpy(dst->qmodel, src->qmodel);
        strcpy(dst->qmodel_src, src->qmodel_src);
    }
    if (src->qpfradj_avail) {
        dst->qpfradj_avail = 1;
        dst->qpfradj_val = src->qpfradj_val;
        strcpy(dst->qpfradj_src, src->qpfradj_src);
    }
    if (src->qmaxact_avail) {
        dst->qmaxact_avail = 1;
        dst->qmaxact_nomax = src->qmaxact_nomax;
        dst->qmaxact_val = src->qmaxact_val;
        strcpy(dst->qmaxact_src, src->qmaxact_src);
    }
    if (src->qbaspool_avail) {
        dst->qbaspool_avail = 1;
        dst->qbaspool_val = src->qbaspool_val;
        strcpy(dst->qbaspool_src, src->qbaspool_src);
    }
    if (src->qprcfeat_avail) {
        dst->qprcfeat_avail = 1;
        strcpy(dst->qprcfeat, src->qprcfeat);
        strcpy(dst->qprcfeat_src, src->qprcfeat_src);
    }
}

static int decode_qwcrsval(const unsigned char *buf, size_t buf_len,
                           struct sysval_data *sv, const char *src_tag)
{
    struct sysval_data tmp;
    unsigned long starts[64];
    unsigned long ends[64];
    char names[64][12];
    unsigned long count;
    unsigned long i;
    unsigned long j;

    if (buf == NULL || buf_len < 4) {
        return 0;
    }
    count = read_be32(buf, 0);
    if (count == 0UL || count > 64UL ||
        (unsigned long)buf_len < 4UL + count * 4UL) {
        return 0;
    }

    memset(&tmp, 0, sizeof(tmp));
    for (i = 0UL; i < count; i++) {
        unsigned long off = read_be32(buf, 4 + (size_t)i * 4);
        unsigned long dlen;
        unsigned long span_end;
        char name[12];
        char dtype;
        char info_stat;
        char text_val[24];

        if (off < 4UL + count * 4UL || off > (unsigned long)buf_len ||
            (unsigned long)buf_len - off < 16UL) {
            return 0;
        }
        copy_trim_fixed(buf, (size_t)off, 10, name, sizeof(name));
        dtype = (char)buf[off + 10];
        info_stat = (char)buf[off + 11];
        dlen = read_be32(buf, (size_t)off + 12);

        if (dlen > (unsigned long)buf_len - (off + 16UL)) {
            return 0;
        }
        span_end = off + 16UL + dlen;
        for (j = 0UL; j < i; j++) {
            if (off < ends[j] && starts[j] < span_end) {
                return 0;
            }
            if (name[0] != '\0' && str_eq_upper(name, names[j])) {
                return 0;
            }
        }
        starts[i] = off;
        ends[i] = span_end;
        strcpy(names[i], name);

        if (info_stat != ' ') {
            continue;
        }

        /* Enforce exact IBM QWCRSVAL type and width per system value. */
        if (str_eq_upper(name, "QMODEL")) {
            if (dtype == 'C' && dlen == 4UL) {
                copy_trim_fixed(buf, (size_t)off + 16, 4,
                                text_val, sizeof(text_val));
                set_qmodel(&tmp, text_val, src_tag);
            }
        } else if (str_eq_upper(name, "QPFRADJ")) {
            if (dtype == 'C' && dlen == 1UL) {
                copy_trim_fixed(buf, (size_t)off + 16, 1,
                                text_val, sizeof(text_val));
                set_qpfradj(&tmp, text_val, src_tag);
            }
        } else if (str_eq_upper(name, "QMAXACTLVL")) {
            if (dtype == 'B' && dlen == 4UL) {
                set_qmaxact_bin(&tmp, read_be32(buf, (size_t)off + 16),
                                src_tag);
            }
        } else if (str_eq_upper(name, "QBASPOOL")) {
            if (dtype == 'B' && dlen == 4UL) {
                set_qbaspool_bin(&tmp, read_be32(buf, (size_t)off + 16),
                                 src_tag);
            }
        } else if (str_eq_upper(name, "QPRCFEAT")) {
            if (dtype == 'C' && dlen == 4UL) {
                copy_trim_fixed(buf, (size_t)off + 16, 4,
                                text_val, sizeof(text_val));
                set_qprcfeat(&tmp, text_val, src_tag);
            }
        }
    }

    /* Commit atomically only after full table structural validation. */
    merge_sysval_data(sv, &tmp);
    return 1;
}

static void merge_prcfeat_only_reply(const unsigned char *buf, size_t buf_len,
                                     struct sysval_data *sv,
                                     const char *src_tag)
{
    struct sysval_data tmp;

    memset(&tmp, 0, sizeof(tmp));
    if (decode_qwcrsval(buf, buf_len, &tmp, src_tag) && tmp.qprcfeat_avail) {
        sv->qprcfeat_avail = 1;
        strcpy(sv->qprcfeat, tmp.qprcfeat);
        strcpy(sv->qprcfeat_src, tmp.qprcfeat_src);
    }
}

#ifndef __OS400__
static int load_fixture_file(const char *path, unsigned char *buf,
                             size_t max_len, size_t *out_len)
{
    FILE *fp;
    size_t n;

    *out_len = 0;
    fp = fopen(path, "rb");
    if (fp == NULL) {
        return 0;
    }
    n = fread(buf, 1, max_len, fp);
    if (ferror(fp)) {
        fclose(fp);
        return 0;
    }
    fclose(fp);
    *out_len = n;
    return 1;
}
#endif

#ifdef __OS400__
static void write_be32(unsigned char *buf, size_t off, unsigned long val)
{
    buf[off] = (unsigned char)((val >> 24) & 0xFFUL);
    buf[off + 1] = (unsigned char)((val >> 16) & 0xFFUL);
    buf[off + 2] = (unsigned char)((val >> 8) & 0xFFUL);
    buf[off + 3] = (unsigned char)(val & 0xFFUL);
}

static int call_os400_qwcrssts(const char *fmt8, unsigned char *buf,
                               int buf_len, char *err_id, size_t err_sz)
{
    unsigned char err[16];
    char fmt_buf[8];
    char reset_buf[10];
    int len = buf_len;
    unsigned long bytes_avail;

    memset(err, 0, sizeof(err));
    write_be32(err, 0, (unsigned long)sizeof(err));
    memcpy(fmt_buf, fmt8, 8);
    memcpy(reset_buf, "*NO       ", 10);

    QWCRSSTS(buf, &len, fmt_buf, reset_buf, err);
    bytes_avail = read_be32(err, 4);
    if (bytes_avail != 0UL) {
        copy_trim_fixed(err, 8, 7, err_id, err_sz);
        return 0;
    }
    return 1;
}

static int call_os400_qwcrsval_core(struct sysval_data *sv)
{
    unsigned char buf[SYSVAL_BUF_SZ];
    unsigned char err[16];
    char names[40];
    int len = (int)sizeof(buf);
    int cnt = 4;
    unsigned long bytes_avail;

    memset(buf, 0, sizeof(buf));
    memset(err, 0, sizeof(err));
    write_be32(err, 0, (unsigned long)sizeof(err));
    memcpy(names,      "QMODEL    ", 10);
    memcpy(names + 10, "QPFRADJ   ", 10);
    memcpy(names + 20, "QMAXACTLVL", 10);
    memcpy(names + 30, "QBASPOOL  ", 10);

    QWCRSVAL(buf, &len, &cnt, names, err);
    bytes_avail = read_be32(err, 4);
    if (bytes_avail != 0UL) {
        return 0;
    }
    return decode_qwcrsval(buf, sizeof(buf), sv, SRC_QWCRSVAL);
}

static void call_os400_qwcrsval_prcfeat(struct sysval_data *sv)
{
    unsigned char buf[256];
    unsigned char err[16];
    char name[10];
    int len = (int)sizeof(buf);
    int cnt = 1;
    unsigned long bytes_avail;

    memset(buf, 0, sizeof(buf));
    memset(err, 0, sizeof(err));
    write_be32(err, 0, (unsigned long)sizeof(err));
    memcpy(name, "QPRCFEAT  ", 10);

    QWCRSVAL(buf, &len, &cnt, name, err);
    bytes_avail = read_be32(err, 4);
    if (bytes_avail == 0UL) {
        merge_prcfeat_only_reply(buf, sizeof(buf), sv, SRC_QWCRSVAL);
    }
}
#endif

static void derive_arch(const char *release, char *arch, size_t arch_sz,
                        char *arch_src, size_t src_sz, int *avail)
{
    *avail = 0;
    if (str_eq_upper(release, "V2R3M0") ||
        str_eq_upper(release, "V3R1M0") ||
        str_eq_upper(release, "V3R2M0")) {
        copy_trim_str("CISC_IMPI", 9, arch, arch_sz);
        copy_trim_str("RELEASE_TABLE", 13, arch_src, src_sz);
        *avail = 1;
    } else if (str_eq_upper(release, "V4R4M0") ||
               str_eq_upper(release, "V5R2M0")) {
        copy_trim_str("POWER", 5, arch, arch_sz);
        copy_trim_str("RELEASE_TABLE", 13, arch_src, src_sz);
        *avail = 1;
    } else {
        copy_trim_str("UNKNOWN", 7, arch, arch_sz);
        copy_trim_str("UNAVAILABLE", 11, arch_src, src_sz);
        *avail = 0;
    }
}

static int parse_args(int argc, char *argv[], struct disc_args *args)
{
    int i;
    memset(args, 0, sizeof(*args));

    for (i = 1; i < argc; i++) {
        char raw[300];
        char *eq;
        char key[40];
        char val[256];

        copy_trim_str(argv[i], strlen(argv[i]), raw, sizeof(raw));
        if (raw[0] == '\0') {
            continue;
        }
        eq = strchr(raw, '=');
        if (eq == NULL || eq == raw) {
            fprintf(stderr, "BMDISC ERROR: INVALID ARG %s\n", raw);
            return 0;
        }
        copy_trim_str(raw, (size_t)(eq - raw), key, sizeof(key));
        copy_trim_str(eq + 1, strlen(eq + 1), val, sizeof(val));

        if (str_eq_upper(key, "RELEASE")) {
            to_upper_copy(val, args->release, sizeof(args->release));
            strcpy(args->release_src, "PARAM");
        } else if (str_eq_upper(key, "THREADS_OVERRIDE")) {
            if (!str_eq_upper(val, "*NONE")) {
                unsigned long n;
                if (!parse_u32_dec(val, &n) || n == 0UL) {
                    fprintf(stderr, "BMDISC ERROR: INVALID THREADS_OVERRIDE\n");
                    return 0;
                }
                args->has_threads_ovr = 1;
                args->threads_ovr = n;
            }
        } else if (str_eq_upper(key, "POOL_REQ_KB")) {
            if (!str_eq_upper(val, "*NONE") && !str_eq_upper(val, "0")) {
                if (!parse_u64_dec(val, &args->pool_req_kb) ||
                    u64_is_zero(args->pool_req_kb)) {
                    fprintf(stderr, "BMDISC ERROR: INVALID POOL_REQ_KB\n");
                    return 0;
                }
                args->has_pool_req = 1;
            }
        } else if (str_eq_upper(key, "ACTLVL_REQ")) {
            if (!str_eq_upper(val, "*NONE") && !str_eq_upper(val, "0")) {
                if (!parse_u32_dec(val, &args->actlvl_req) ||
                    args->actlvl_req == 0UL) {
                    fprintf(stderr, "BMDISC ERROR: INVALID ACTLVL_REQ\n");
                    return 0;
                }
                args->has_actlvl_req = 1;
            }
        } else if (str_eq_upper(key, "POOL_ID")) {
            if (!str_eq_upper(val, "*NONE")) {
                if (!parse_u32_dec(val, &args->pool_id) ||
                    args->pool_id == 0UL) {
                    fprintf(stderr, "BMDISC ERROR: INVALID POOL_ID\n");
                    return 0;
                }
                args->has_pool_id = 1;
            }
        } else if (str_eq_upper(key, "POOL_NAME")) {
            if (!str_eq_upper(val, "*NONE")) {
                to_upper_copy(val, args->pool_name, sizeof(args->pool_name));
            }
        } else if (str_eq_upper(key, "POOL_SBS")) {
            if (!str_eq_upper(val, "*NONE")) {
                to_upper_copy(val, args->pool_sbs, sizeof(args->pool_sbs));
            }
        } else if (str_eq_upper(key, "POOL_SBSLIB")) {
            if (!str_eq_upper(val, "*NONE")) {
                to_upper_copy(val, args->pool_sbslib,
                              sizeof(args->pool_sbslib));
            }
        } else if (str_eq_upper(key, "POOL_PAGING")) {
            if (!str_eq_upper(val, "*NONE")) {
                to_upper_copy(val, args->pool_paging,
                              sizeof(args->pool_paging));
            }
        }
#ifndef __OS400__
        else if (str_eq_upper(key, "QMODEL")) {
            set_qmodel(&args->sv, val, "PARAM");
            args->sv_from_param = 1;
        } else if (str_eq_upper(key, "QPFRADJ")) {
            set_qpfradj(&args->sv, val, "PARAM");
            args->sv_from_param = 1;
        } else if (str_eq_upper(key, "QMAXACTLVL")) {
            set_qmaxact(&args->sv, val, "PARAM");
            args->sv_from_param = 1;
        } else if (str_eq_upper(key, "QBASPOOL")) {
            set_qbaspool(&args->sv, val, "PARAM");
            args->sv_from_param = 1;
        } else if (str_eq_upper(key, "QPRCFEAT")) {
            set_qprcfeat(&args->sv, val, "PARAM");
            args->sv_from_param = 1;
        } else if (str_eq_upper(key, "SSTS0200_FILE")) {
            copy_trim_str(val, strlen(val), args->ssts0200_file,
                          sizeof(args->ssts0200_file));
        } else if (str_eq_upper(key, "SSTS0300_FILE")) {
            copy_trim_str(val, strlen(val), args->ssts0300_file,
                          sizeof(args->ssts0300_file));
        } else if (str_eq_upper(key, "SYSVAL_FILE")) {
            copy_trim_str(val, strlen(val), args->sysval_file,
                          sizeof(args->sysval_file));
        } else if (str_eq_upper(key, "PRCFEAT_FILE")) {
            copy_trim_str(val, strlen(val), args->prcfeat_file,
                          sizeof(args->prcfeat_file));
        } else if (str_eq_upper(key, "SSTS0200_ERR")) {
            to_upper_copy(val, args->ssts0200_err, sizeof(args->ssts0200_err));
        } else if (str_eq_upper(key, "SSTS0300_ERR")) {
            to_upper_copy(val, args->ssts0300_err, sizeof(args->ssts0300_err));
        }
#endif
        else {
            fprintf(stderr, "BMDISC ERROR: UNKNOWN ARG %s\n", key);
            return 0;
        }
    }
    return 1;
}

static const char *qpfradj_note(int val)
{
    switch (val) {
    case 0:
        return "AUTO_TUNER_OFF_SHARED_ONLY";
    case 1:
        return "IPL_ADJUST_SHARED_ONLY";
    case 2:
        return "IPL_AND_DYNAMIC_ADJUST_SHARED_ONLY";
    case 3:
        return "DYNAMIC_ADJUST_SHARED_ONLY";
    default:
        return "UNKNOWN";
    }
}

int main(int argc, char *argv[])
{
    struct disc_args args;
    struct ssts0200_data s2;
    struct ssts0300_data s3;
    enum lay_stat sv_stat = LAY_UNAVAIL;
    unsigned char *raw_buf = NULL;
    char arch[16];
    char arch_src[24];
    int arch_avail = 0;
    u64_t main_stg = u64_zero();
    int main_stg_avail = 0;
    int main_stg_exact = 0;
    const char *main_stg_src = "UNAVAILABLE";
    unsigned long threads = 1UL;
    const char *threads_src = "FALLBACK_1";
    const char *threads_avail = "FALLBACK";
    const char *disc_status = "OK";
    const char *pool_match_status = "UNAVAILABLE";
    const char *pool_size_match = "UNSPECIFIED";
    const char *actlvl_match = "UNSPECIFIED";
    const char *paging_match = "UNSPECIFIED";
    const char *eff_match = "UNSPECIFIED";
    char dec_buf[32];
    char rate_buf[32];
    int explicit_sel;
    int exit_rc = 0;
#ifndef __OS400__
    size_t raw_len = 0;
#endif

    if (!parse_args(argc, argv, &args)) {
        return fail_exit();
    }

    memset(&s2, 0, sizeof(s2));
    memset(&s3, 0, sizeof(s3));
    s2.status = LAY_UNAVAIL;
    s3.status = LAY_UNAVAIL;

    raw_buf = (unsigned char *)malloc(MAX_FIXTURE_SZ);
    if (raw_buf == NULL) {
        fprintf(stderr, "BMDISC ERROR: OUT OF MEMORY\n");
        return fail_exit();
    }

    /* 1. Load or query system values (QWCRSVAL) with atomic validation. */
#ifdef __OS400__
    if (call_os400_qwcrsval_core(&args.sv)) {
        sv_stat = LAY_OK;
    } else {
        sv_stat = LAY_FAILED;
    }
#else
    if (args.sysval_file[0] != '\0') {
        if (load_fixture_file(args.sysval_file, raw_buf, MAX_FIXTURE_SZ,
                              &raw_len) &&
            decode_qwcrsval(raw_buf, raw_len, &args.sv, SRC_QWCRSVAL)) {
            sv_stat = LAY_OK;
        } else {
            sv_stat = LAY_FAILED;
        }
    } else if (args.sv_from_param) {
        sv_stat = LAY_OK;
    }
    if (args.prcfeat_file[0] != '\0') {
        if (load_fixture_file(args.prcfeat_file, raw_buf, MAX_FIXTURE_SZ,
                              &raw_len)) {
            merge_prcfeat_only_reply(raw_buf, raw_len, &args.sv, SRC_QWCRSVAL);
        }
    }
#endif

    /* 2. Load or query QWCRSSTS SSTS0200. */
#ifdef __OS400__
    memset(raw_buf, 0, SSTS0200_BUF_SZ);
    if (call_os400_qwcrssts("SSTS0200", raw_buf, SSTS0200_BUF_SZ,
                            s2.err_id, sizeof(s2.err_id))) {
        decode_ssts0200(raw_buf, SSTS0200_BUF_SZ, &s2);
    } else {
        s2.status = LAY_FAILED;
    }
#else
    if (args.ssts0200_err[0] != '\0' ||
        str_eq_upper(args.ssts0200_file, "FAIL")) {
        s2.status = LAY_FAILED;
        copy_trim_str(args.ssts0200_err[0] ? args.ssts0200_err : "API_ERROR",
                      11, s2.err_id, sizeof(s2.err_id));
    } else if (args.ssts0200_file[0] != '\0') {
        if (load_fixture_file(args.ssts0200_file, raw_buf, MAX_FIXTURE_SZ,
                              &raw_len)) {
            decode_ssts0200(raw_buf, raw_len, &s2);
        } else {
            s2.status = LAY_FAILED;
            strcpy(s2.err_id, "READ_ERR");
        }
    }
#endif

    /* 3. Load or query QWCRSSTS SSTS0300. */
#ifdef __OS400__
    memset(raw_buf, 0, SSTS0300_BUF_SZ);
    if (call_os400_qwcrssts("SSTS0300", raw_buf, SSTS0300_BUF_SZ,
                            s3.err_id, sizeof(s3.err_id))) {
        decode_ssts0300(raw_buf, SSTS0300_BUF_SZ, &args, &s3);
    } else {
        s3.status = LAY_FAILED;
    }
#else
    if (args.ssts0300_err[0] != '\0' ||
        str_eq_upper(args.ssts0300_file, "FAIL")) {
        s3.status = LAY_FAILED;
        copy_trim_str(args.ssts0300_err[0] ? args.ssts0300_err : "API_ERROR",
                      11, s3.err_id, sizeof(s3.err_id));
    } else if (args.ssts0300_file[0] != '\0') {
        if (load_fixture_file(args.ssts0300_file, raw_buf, MAX_FIXTURE_SZ,
                              &raw_len)) {
            decode_ssts0300(raw_buf, raw_len, &args, &s3);
        } else {
            s3.status = LAY_FAILED;
            strcpy(s3.err_id, "READ_ERR");
        }
    }
#endif

    free(raw_buf);
    raw_buf = NULL;

    /* 4. Derive architecture, optional V4R4+ QPRCFEAT, storage, threads. */
    derive_arch(args.release, arch, sizeof(arch),
                arch_src, sizeof(arch_src), &arch_avail);

#ifdef __OS400__
    if (strcmp(arch, "POWER") == 0 && !args.sv.qprcfeat_avail &&
        !(s2.status == LAY_OK && s2.num_procs_avail)) {
        call_os400_qwcrsval_prcfeat(&args.sv);
    }
#endif

    if (s3.status == LAY_OK && !s3.total_stg_ovf &&
        !u64_is_zero(s3.total_stg_kb)) {
        if (!s3.total_stg_exact && s2.status == LAY_OK &&
            s2.main_stg_avail && s2.main_stg_is_long) {
            main_stg = s2.main_stg_kb;
            main_stg_avail = 1;
            main_stg_exact = 1;
            main_stg_src = SRC_SSTS0200_LONG;
        } else {
            main_stg = s3.total_stg_kb;
            main_stg_avail = 1;
            main_stg_exact = s3.total_stg_exact;
            main_stg_src = SRC_SSTS0300_SUM;
        }
    } else if (s2.status == LAY_OK && s2.main_stg_avail) {
        main_stg = s2.main_stg_kb;
        main_stg_avail = 1;
        main_stg_exact = s2.main_stg_exact;
        main_stg_src = s2.main_stg_is_long ? SRC_SSTS0200_LONG
                                           : SRC_SSTS0200_STG;
    }

    if (args.has_threads_ovr) {
        threads = args.threads_ovr;
        threads_src = "PARAM_OVERRIDE";
        threads_avail = "OVERRIDE";
    } else if (s2.status == LAY_OK && s2.num_procs_avail) {
        threads = s2.num_procs;
        threads_src = SRC_SSTS0200_PROC;
        threads_avail = "AVAILABLE";
    } else {
        threads = 1UL;
        threads_src = "FALLBACK_1";
        threads_avail = "FALLBACK";
    }

    /* 5. Compare requested vs. effective pool and activity settings. */
    explicit_sel = has_explicit_pool_selector(&args);
    if (s3.status == LAY_OK && s3.target_ambiguous) {
        pool_match_status = "AMBIGUOUS";
        pool_size_match = "AMBIGUOUS";
        actlvl_match = "AMBIGUOUS";
        paging_match = "AMBIGUOUS";
        eff_match = "AMBIGUOUS";
    } else if (s3.status == LAY_OK && s3.target.found) {
        pool_match_status = "MATCHED";
        if (args.has_pool_req) {
            int cmp = u64_cmp(s3.target.size_kb, args.pool_req_kb);
            if (!s3.target.size_exact) {
                if (cmp > 0) {
                    pool_size_match = "MISMATCH";
                } else {
                    pool_size_match = "INDETERMINATE";
                }
            } else if (cmp == 0) {
                pool_size_match = "MATCH";
            } else if (cmp < 0) {
                pool_size_match = "CLAMPED";
            } else {
                pool_size_match = "MISMATCH";
            }
        }
        if (args.has_actlvl_req) {
            if (!s3.target.actlvl_valid) {
                actlvl_match = "UNAVAILABLE";
            } else if (s3.target.max_actlvl == args.actlvl_req) {
                actlvl_match = "MATCH";
            } else if (s3.target.max_actlvl < args.actlvl_req) {
                actlvl_match = "CLAMPED";
            } else {
                actlvl_match = "MISMATCH";
            }
        }
        if (args.pool_paging[0] != '\0') {
            paging_match = str_eq_upper(s3.target.paging_opt, args.pool_paging)
                           ? "MATCH" : "MISMATCH";
        }
        if (args.has_pool_req || args.has_actlvl_req ||
            args.pool_paging[0] != '\0' || explicit_sel) {
            int confirmed_mismatch = 0;
            int any_unavail = 0;
            int any_indet = 0;

            if (args.has_pool_req) {
                if (strcmp(pool_size_match, "MISMATCH") == 0 ||
                    strcmp(pool_size_match, "CLAMPED") == 0) {
                    confirmed_mismatch = 1;
                } else if (strcmp(pool_size_match, "UNAVAILABLE") == 0) {
                    any_unavail = 1;
                } else if (strcmp(pool_size_match, "INDETERMINATE") == 0) {
                    any_indet = 1;
                }
            }
            if (args.has_actlvl_req) {
                if (strcmp(actlvl_match, "MISMATCH") == 0 ||
                    strcmp(actlvl_match, "CLAMPED") == 0) {
                    confirmed_mismatch = 1;
                } else if (strcmp(actlvl_match, "UNAVAILABLE") == 0) {
                    any_unavail = 1;
                } else if (strcmp(actlvl_match, "INDETERMINATE") == 0) {
                    any_indet = 1;
                }
            }
            if (args.pool_paging[0] != '\0') {
                if (strcmp(paging_match, "MISMATCH") == 0) {
                    confirmed_mismatch = 1;
                } else if (strcmp(paging_match, "UNAVAILABLE") == 0) {
                    any_unavail = 1;
                }
            }
            if (confirmed_mismatch) {
                eff_match = "MISMATCH";
            } else if (any_unavail) {
                eff_match = "UNAVAILABLE";
            } else if (any_indet) {
                eff_match = "INDETERMINATE";
            } else {
                eff_match = "MATCH";
            }
        }
    } else {
        pool_match_status = (s3.status == LAY_OK) ? "NOT_FOUND" : "UNAVAILABLE";
        if (args.has_pool_req) {
            pool_size_match = "UNAVAILABLE";
        }
        if (args.has_actlvl_req) {
            actlvl_match = "UNAVAILABLE";
        }
        if (args.pool_paging[0] != '\0') {
            paging_match = "UNAVAILABLE";
        }
        if (explicit_sel || args.has_pool_req || args.has_actlvl_req ||
            args.pool_paging[0] != '\0') {
            eff_match = (s3.status == LAY_OK) ? "MISMATCH" : "UNAVAILABLE";
        }
    }

    /* 6. Determine overall discovery status (never fabricate values). */
    if (s3.status != LAY_OK || s3.total_stg_ovf || s3.rate_ovf) {
        disc_status = "FAILED";
        exit_rc = EXIT_FAILURE;
    } else if (s2.status != LAY_OK || sv_stat == LAY_FAILED ||
               !args.sv.qpfradj_avail) {
        disc_status = "DEGRADED";
        exit_rc = 0;
    } else {
        disc_status = "OK";
        exit_rc = 0;
    }

    /* 7. Emit EBCDIC/CCSID-safe KEY=VALUE output. */
    printf("BENCH_VER=1.0\n");
    printf("INPUT_MODE=%s\n", INPUT_MODE_TAG);
    printf("DISCOVERY_STATUS=%s\n", disc_status);
    printf("SYSVAL_AVAIL=%s\n", lay_stat_str(sv_stat));

    printf("OS_RELEASE=%s\n",
           args.release[0] ? args.release : "UNAVAILABLE");
    printf("OS_RELEASE_SRC=%s\n",
           args.release[0] ? args.release_src : "UNAVAILABLE");
    printf("OS_RELEASE_AVAIL=%s\n",
           args.release[0] ? "AVAILABLE" : "UNAVAILABLE");

    printf("ARCH=%s\n", arch);
    printf("ARCH_SRC=%s\n", arch_src);
    printf("ARCH_AVAIL=%s\n", arch_avail ? "AVAILABLE" : "UNAVAILABLE");

    printf("MODEL=%s\n", args.sv.qmodel_avail ? args.sv.qmodel : "UNAVAILABLE");
    printf("MODEL_SRC=%s\n",
           args.sv.qmodel_avail ? args.sv.qmodel_src : "UNAVAILABLE");
    printf("MODEL_AVAIL=%s\n",
           args.sv.qmodel_avail ? "AVAILABLE" : "UNAVAILABLE");

    printf("PRCFEAT=%s\n",
           args.sv.qprcfeat_avail ? args.sv.qprcfeat : "UNAVAILABLE");
    printf("PRCFEAT_SRC=%s\n",
           args.sv.qprcfeat_avail ? args.sv.qprcfeat_src : "UNAVAILABLE");
    printf("PRCFEAT_AVAIL=%s\n",
           args.sv.qprcfeat_avail ? "AVAILABLE" : "UNAVAILABLE");
    if (args.sv.qprcfeat_avail && strcmp(threads_avail, "FALLBACK") == 0) {
        printf("PRCFEAT_NOTE=FEATURE_CODE_ONLY_NO_THREAD_INFERENCE\n");
    }

    if (main_stg_avail) {
        u64_to_dec(main_stg, dec_buf, sizeof(dec_buf));
        printf("MAIN_STG_KB=%s\n", dec_buf);
        printf("MAIN_STG_SRC=%s\n", main_stg_src);
        printf("MAIN_STG_AVAIL=AVAILABLE\n");
        printf("MAIN_STG_EXACT=%s\n", main_stg_exact ? "YES" : "NO");
    } else {
        printf("MAIN_STG_KB=UNAVAILABLE\n");
        printf("MAIN_STG_SRC=UNAVAILABLE\n");
        printf("MAIN_STG_AVAIL=%s\n",
               s3.total_stg_ovf ? "OVERFLOW" : "UNAVAILABLE");
        printf("MAIN_STG_EXACT=NO\n");
    }

    printf("THREADS=%lu\n", threads);
    printf("THREADS_SRC=%s\n", threads_src);
    printf("THREADS_AVAIL=%s\n", threads_avail);

    if (s2.status == LAY_OK && s2.proc_cap_avail) {
        printf("PROC_CAP=%lu.%02lu\n",
               s2.proc_cap_hundredths / 100UL,
               s2.proc_cap_hundredths % 100UL);
        printf("PROC_CAP_SRC=%s\n", SRC_SSTS0200);
        printf("PROC_CAP_AVAIL=AVAILABLE\n");
    } else {
        printf("PROC_CAP=UNAVAILABLE\n");
        printf("PROC_CAP_SRC=UNAVAILABLE\n");
        printf("PROC_CAP_AVAIL=UNAVAILABLE\n");
    }

    if (s2.status == LAY_OK && s2.cpu_pct_avail) {
        printf("CPU_PCT=%lu.%lu\n",
               s2.cpu_pct_tenths / 10UL,
               s2.cpu_pct_tenths % 10UL);
        printf("CPU_PCT_SRC=%s\n", SRC_SSTS0200);
        printf("CPU_PCT_AVAIL=AVAILABLE\n");
    } else {
        printf("CPU_PCT=UNAVAILABLE\n");
        printf("CPU_PCT_SRC=UNAVAILABLE\n");
        printf("CPU_PCT_AVAIL=UNAVAILABLE\n");
    }

    printf("FAC_SSTS0200=%s\n",
           (s2.status == LAY_OK && s2.has_v5r2)
           ? "EXTENDED_V5R2" : lay_stat_str(s2.status));
    printf("FAC_SSTS0200_BYTES=%lu/%lu\n", s2.bytes_ret, s2.bytes_avail);
    if (s2.ext_truncated) {
        printf("FAC_SSTS0200_TRUNCATED=YES\n");
    }
    if (s2.err_id[0] != '\0') {
        printf("FAC_SSTS0200_ERR=%s\n", s2.err_id);
    }

    printf("FAC_SSTS0300=%s\n", lay_stat_str(s3.status));
    printf("FAC_SSTS0300_BYTES=%lu/%lu\n", s3.bytes_ret, s3.bytes_avail);
    if (s3.err_id[0] != '\0') {
        printf("FAC_SSTS0300_ERR=%s\n", s3.err_id);
    }
    printf("FAC_POOL_COUNTERS=%s\n",
           (s3.status == LAY_OK && s3.rates_valid && !s3.rate_ovf)
           ? "AVAILABLE" : "UNAVAILABLE");
    printf("FAC_PROC_CAP=%s\n",
           (s2.status == LAY_OK && s2.proc_cap_avail)
           ? "AVAILABLE" : "UNAVAILABLE");
    printf("FAC_PROC_COUNT=%s\n",
           (s2.status == LAY_OK && s2.num_procs_avail)
           ? "AVAILABLE" : "UNAVAILABLE");

    if (args.sv.qpfradj_avail) {
        printf("QPFRADJ=%d\n", args.sv.qpfradj_val);
        printf("QPFRADJ_SRC=%s\n", args.sv.qpfradj_src);
        printf("QPFRADJ_AVAIL=AVAILABLE\n");
        printf("QPFRADJ_NOTE=%s\n", qpfradj_note(args.sv.qpfradj_val));
    } else {
        printf("QPFRADJ=UNAVAILABLE\n");
        printf("QPFRADJ_SRC=UNAVAILABLE\n");
        printf("QPFRADJ_AVAIL=UNAVAILABLE\n");
    }

    if (args.sv.qmaxact_avail) {
        if (args.sv.qmaxact_nomax) {
            printf("QMAXACTLVL=*NOMAX\n");
        } else {
            printf("QMAXACTLVL=%lu\n", args.sv.qmaxact_val);
        }
        printf("QMAXACTLVL_SRC=%s\n", args.sv.qmaxact_src);
        printf("QMAXACTLVL_AVAIL=AVAILABLE\n");
    } else {
        printf("QMAXACTLVL=UNAVAILABLE\n");
        printf("QMAXACTLVL_SRC=UNAVAILABLE\n");
        printf("QMAXACTLVL_AVAIL=UNAVAILABLE\n");
    }

    if (args.sv.qbaspool_avail) {
        printf("QBASPOOL=%lu\n", args.sv.qbaspool_val);
        printf("QBASPOOL_SRC=%s\n", args.sv.qbaspool_src);
        printf("QBASPOOL_AVAIL=AVAILABLE\n");
        printf("QBASPOOL_EXACT=%s\n",
               (args.sv.qbaspool_val < S32_MAX_UL) ? "YES" : "NO");
    } else {
        printf("QBASPOOL=UNAVAILABLE\n");
        printf("QBASPOOL_SRC=UNAVAILABLE\n");
        printf("QBASPOOL_AVAIL=UNAVAILABLE\n");
        printf("QBASPOOL_EXACT=NO\n");
    }

    if (args.has_pool_req) {
        u64_to_dec(args.pool_req_kb, dec_buf, sizeof(dec_buf));
        printf("POOL_REQ_KB=%s\n", dec_buf);
    } else {
        printf("POOL_REQ_KB=UNSPECIFIED\n");
    }

    if (args.has_actlvl_req) {
        printf("ACTLVL_REQ=%lu\n", args.actlvl_req);
    } else {
        printf("ACTLVL_REQ=UNSPECIFIED\n");
    }

    printf("POOL_MATCH_STATUS=%s\n", pool_match_status);
    printf("POOL_MATCH_COUNT=%lu\n", s3.match_count);

    if (s3.status == LAY_OK && s3.target_ambiguous) {
        printf("POOL_ID=AMBIGUOUS\n");
        printf("POOL_NAME=AMBIGUOUS\n");
        printf("POOL_SBS=AMBIGUOUS\n");
        printf("POOL_SBSLIB=AMBIGUOUS\n");
        printf("POOL_PAGING=AMBIGUOUS\n");
        printf("POOL_GRANT_KB=AMBIGUOUS\n");
        printf("POOL_GRANT_SRC=UNAVAILABLE\n");
        printf("POOL_GRANT_AVAIL=AMBIGUOUS\n");
        printf("POOL_GRANT_EXACT=NO\n");
        printf("ACTLVL_GRANT=AMBIGUOUS\n");
        printf("ACTLVL_GRANT_SRC=UNAVAILABLE\n");
        printf("ACTLVL_GRANT_AVAIL=AMBIGUOUS\n");
    } else if (s3.status == LAY_OK && s3.target.found) {
        u64_to_dec(s3.target.size_kb, dec_buf, sizeof(dec_buf));
        printf("POOL_ID=%lu\n", s3.target.pool_id);
        printf("POOL_NAME=%s\n",
               s3.target.pool_name[0] ? s3.target.pool_name : "NONE");
        printf("POOL_SBS=%s\n",
               s3.target.sbs_name[0] ? s3.target.sbs_name : "NONE");
        printf("POOL_SBSLIB=%s\n",
               s3.target.sbs_lib[0] ? s3.target.sbs_lib : "NONE");
        printf("POOL_PAGING=%s\n",
               s3.target.paging_opt[0] ? s3.target.paging_opt : "NONE");
        printf("POOL_GRANT_KB=%s\n", dec_buf);
        printf("POOL_GRANT_SRC=%s\n", SRC_SSTS0300);
        printf("POOL_GRANT_AVAIL=AVAILABLE\n");
        printf("POOL_GRANT_EXACT=%s\n", s3.target.size_exact ? "YES" : "NO");
        if (s3.target.actlvl_valid) {
            printf("ACTLVL_GRANT=%lu\n", s3.target.max_actlvl);
            printf("ACTLVL_GRANT_SRC=%s\n", SRC_SSTS0300);
            printf("ACTLVL_GRANT_AVAIL=AVAILABLE\n");
        } else {
            printf("ACTLVL_GRANT=UNAVAILABLE\n");
            printf("ACTLVL_GRANT_SRC=UNAVAILABLE\n");
            printf("ACTLVL_GRANT_AVAIL=UNAVAILABLE\n");
        }
        if (s3.target.rates_valid) {
            printf("POOL_DB_FAULT_RATE_TENTHS=%lu\n",
                   s3.target.db_fault_tenths);
            printf("POOL_DB_FAULTS_SEC=%lu.%lu\n",
                   s3.target.db_fault_tenths / 10UL,
                   s3.target.db_fault_tenths % 10UL);
            printf("POOL_NONDB_FAULT_RATE_TENTHS=%lu\n",
                   s3.target.nondb_fault_tenths);
            printf("POOL_NONDB_FAULTS_SEC=%lu.%lu\n",
                   s3.target.nondb_fault_tenths / 10UL,
                   s3.target.nondb_fault_tenths % 10UL);
        } else {
            printf("POOL_DB_FAULTS_SEC=UNAVAILABLE\n");
            printf("POOL_NONDB_FAULTS_SEC=UNAVAILABLE\n");
        }
    } else {
        printf("POOL_ID=UNAVAILABLE\n");
        printf("POOL_NAME=UNAVAILABLE\n");
        printf("POOL_SBS=UNAVAILABLE\n");
        printf("POOL_SBSLIB=UNAVAILABLE\n");
        printf("POOL_PAGING=UNAVAILABLE\n");
        printf("POOL_GRANT_KB=UNAVAILABLE\n");
        printf("POOL_GRANT_SRC=UNAVAILABLE\n");
        printf("POOL_GRANT_AVAIL=UNAVAILABLE\n");
        printf("POOL_GRANT_EXACT=NO\n");
        printf("ACTLVL_GRANT=UNAVAILABLE\n");
        printf("ACTLVL_GRANT_SRC=UNAVAILABLE\n");
        printf("ACTLVL_GRANT_AVAIL=UNAVAILABLE\n");
    }

    printf("POOL_SIZE_MATCH=%s\n", pool_size_match);
    printf("ACTLVL_MATCH=%s\n", actlvl_match);
    printf("POOL_PAGING_MATCH=%s\n", paging_match);
    printf("POOL_EFFECTIVE_MATCH=%s\n", eff_match);

    if (s3.status == LAY_OK) {
        printf("SSTS0300_POOL_COUNT=%lu\n", s3.num_pools);
        printf("SSTS0300_POOL_STRIDE=%lu\n", s3.len_pool);
        if (s3.rates_valid && !s3.rate_ovf) {
            u64_to_dec(s3.sys_db_fault_tenths, dec_buf, sizeof(dec_buf));
            u64_tenths_to_str(s3.sys_db_fault_tenths, rate_buf,
                              sizeof(rate_buf));
            printf("SYS_DB_FAULT_RATE_TENTHS=%s\n", dec_buf);
            printf("SYS_DB_FAULTS_SEC=%s\n", rate_buf);
            u64_to_dec(s3.sys_nondb_fault_tenths, dec_buf, sizeof(dec_buf));
            u64_tenths_to_str(s3.sys_nondb_fault_tenths, rate_buf,
                              sizeof(rate_buf));
            printf("SYS_NONDB_FAULT_RATE_TENTHS=%s\n", dec_buf);
            printf("SYS_NONDB_FAULTS_SEC=%s\n", rate_buf);
        } else {
            printf("SYS_DB_FAULTS_SEC=UNAVAILABLE\n");
            printf("SYS_NONDB_FAULTS_SEC=UNAVAILABLE\n");
        }
    }

    if (fflush(stdout) == EOF || ferror(stdout)) {
        abort();
    }
    if (exit_rc != 0) {
        return fail_exit();
    }
    return 0;
}
