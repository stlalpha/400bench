/* Portable C89 phase-scoped measurement collector for AS/400 benchmark suite. */
#ifndef __OS400__
#define _POSIX_C_SOURCE 200112L
#endif
#include <ctype.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#ifndef __OS400__
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include "BMCOL.H"
#else
/* Self-contained interface declarations matching BMCOL.H so CRTBNDC needs no H file. */
#define BMCOL_BENCH_VER "1.0"
#define BMCOL_IFACE_VER "1.0"
#define BMCOL_IFACE_MAJOR 1
#define BMCOL_IFACE_MINOR 0
#define BMCOL_MAX_POOLS 64
#define BMCOL_MAX_DEV_UNITS 32
#define BMCOL_DEV_SERIAL_SZ 12
#define BMCOL_DEV_EXTSER_SZ 16
#define BMCOL_DEV_RES_SZ 12
#define BMCOL_MATRMD_HDR_MIN 80UL
#define BMCOL_MATRMD_UNIT_MIN 208UL
#define BMCOL_MATRMD_EX_REASON "MATRMD_MI_EXCEPTION"

typedef struct {
    unsigned long hi;
    unsigned long lo;
} bmcol_u64_t;

enum bmcol_phase {
    BMCOL_PHASE_SETUP = 0,
    BMCOL_PHASE_TIMED_WORK = 1,
    BMCOL_PHASE_VERIFICATION = 2,
    BMCOL_PHASE_COLLECTION_OVERHEAD = 3
};

enum bmcol_status {
    BMCOL_STAT_OK = 0,
    BMCOL_STAT_UNAVAILABLE,
    BMCOL_STAT_UNSUPPORTED,
    BMCOL_STAT_TRUNCATED,
    BMCOL_STAT_MALFORMED,
    BMCOL_STAT_IDENTITY_CHANGED,
    BMCOL_STAT_COUNTER_RESET,
    BMCOL_STAT_INVALID_INTERVAL,
    BMCOL_STAT_OVERFLOW,
    BMCOL_STAT_FAILED
};

enum bmcol_scope {
    BMCOL_SCOPE_POOL = 0,
    BMCOL_SCOPE_SYSTEM_WIDE = 1
};

struct bmcol_pool_selector {
    int has_pool_id;
    unsigned long pool_id;
    char pool_name[16];
    char pool_sbs[16];
    char pool_sbslib[16];
};

struct bmcol_pool_member {
    unsigned long pool_id;
    char pool_name[12];
    char sbs_name[12];
    char sbs_lib[12];
};

struct bmcol_pool_snap {
    enum bmcol_status status;
    unsigned long bytes_avail;
    unsigned long bytes_ret;
    unsigned long num_pools;
    unsigned long len_pool;
    char sys_name[12];
    int elapsed_valid;
    unsigned long elapsed_sec;
    int pool_found;
    int pool_ambiguous;
    unsigned long match_count;
    unsigned long pool_id;
    bmcol_u64_t size_kb;
    int size_exact;
    int actlvl_valid;
    unsigned long max_actlvl;
    char pool_name[12];
    char sbs_name[12];
    char sbs_lib[12];
    char paging_opt[12];
    int rates_valid;
    unsigned long db_fault_tenths;
    unsigned long db_pages_tenths;
    unsigned long nondb_fault_tenths;
    unsigned long nondb_pages_tenths;
    int sys_rates_valid;
    bmcol_u64_t sys_db_fault_tenths;
    bmcol_u64_t sys_nondb_fault_tenths;
    int rate_ovf;
    unsigned int pool_member_count;
    int pool_members_overflow;
    struct bmcol_pool_member pool_members[BMCOL_MAX_POOLS];
    char err_id[12];
};

struct bmcol_sys_snap {
    enum bmcol_status status;
    unsigned long bytes_avail;
    unsigned long bytes_ret;
    int ext_truncated;
    char sys_name[12];
    int elapsed_valid;
    unsigned long elapsed_sec;
    int cpu_pct_avail;
    unsigned long cpu_pct_tenths;
    char err_id[12];
};

struct bmcol_dev_unit {
    unsigned int unit_num;
    char disk_type[8];
    char disk_model[8];
    char iop_name[BMCOL_DEV_RES_SZ];
    char serial_num[BMCOL_DEV_SERIAL_SZ];
    char ext_serial[BMCOL_DEV_EXTSER_SZ];
    char resource_name[BMCOL_DEV_RES_SZ];
    unsigned int mirror_subunit;
    int counters_valid;
    unsigned long read_reqs;
    unsigned long write_reqs;
    unsigned long read_blocks;
    unsigned long write_blocks;
};

struct bmcol_dev_snap {
    enum bmcol_status status;
    char reason[48];
    unsigned long bytes_provided;
    unsigned long bytes_used;
    unsigned long info_offset;
    unsigned long unit_stride;
    unsigned int unit_count;
    unsigned int unalloc_skipped;
    unsigned int multipath_skipped;
    int incomplete_counters;
    struct bmcol_dev_unit units[BMCOL_MAX_DEV_UNITS];
};

struct bmcol_obs {
    int ts_start_valid;
    bmcol_u64_t ts_start_ms;
    int ts_end_valid;
    bmcol_u64_t ts_end_ms;
    int overhead_valid;
    unsigned long collect_overhead_ms;
    unsigned long clock_res_ms;
    struct bmcol_pool_snap pool;
    struct bmcol_sys_snap sys;
    struct bmcol_dev_snap dev;
};

struct bmcol_dev_unit_delta {
    unsigned int unit_num;
    char disk_type[8];
    char disk_model[8];
    char serial_num[BMCOL_DEV_SERIAL_SZ];
    char resource_name[BMCOL_DEV_RES_SZ];
    unsigned long read_reqs;
    unsigned long write_reqs;
    unsigned long read_blocks;
    unsigned long write_blocks;
};

struct bmcol_interval {
    enum bmcol_phase phase;
    enum bmcol_status interval_status;
    bmcol_u64_t elapsed_ms;
    int overhead_valid;
    unsigned long collect_overhead_ms;
    unsigned long clock_res_ms;
    int overhead_below_res;
    int net_work_valid;
    bmcol_u64_t net_work_ms;
    int overhead_exceeds_interval;

    enum bmcol_status pool_status;
    int pool_config_changed;
    int pool_reset_aligned;
    unsigned long pool_elapsed_begin_sec;
    unsigned long pool_elapsed_end_sec;
    unsigned long pool_elapsed_delta_sec;
    int pool_phase_rates_valid;
    unsigned long pool_db_fault_tenths;
    unsigned long pool_db_pages_tenths;
    unsigned long pool_nondb_fault_tenths;
    unsigned long pool_nondb_pages_tenths;

    enum bmcol_status sys_pool_status;
    char sys_pool_reason[48];
    int sys_pool_phase_rates_valid;
    bmcol_u64_t sys_db_fault_tenths;
    bmcol_u64_t sys_nondb_fault_tenths;
    struct bmcol_pool_snap pool_begin;
    struct bmcol_pool_snap pool_end;

    enum bmcol_status sys_status;
    int sys_reset_aligned;
    int sys_ext_truncated;
    unsigned long sys_elapsed_begin_sec;
    unsigned long sys_elapsed_end_sec;
    unsigned long sys_elapsed_delta_sec;
    int sys_phase_cpu_valid;
    unsigned long sys_cpu_pct_tenths;
    struct bmcol_sys_snap sys_begin;
    struct bmcol_sys_snap sys_end;

    enum bmcol_status dev_status;
    char dev_reason[48];
    unsigned int dev_unit_count;
    unsigned int dev_unalloc_skipped;
    unsigned int dev_multipath_skipped;
    bmcol_u64_t dev_read_reqs;
    bmcol_u64_t dev_write_reqs;
    bmcol_u64_t dev_read_blocks;
    bmcol_u64_t dev_write_blocks;
    struct bmcol_dev_unit_delta dev_units[BMCOL_MAX_DEV_UNITS];
};
#endif

/* Compile-time C89 portability guards: 8-bit bytes and >=32-bit unsigned long. */
typedef char bmcol_chk_char_bit[(CHAR_BIT == 8) ? 1 : -1];
typedef char bmcol_chk_ulong_32[(sizeof(unsigned long) >= 4) ? 1 : -1];

#define U32_MASK 0xFFFFFFFFUL
#define S32_SIGN_BIT 0x80000000UL
#define S32_MAX_UL 0x7FFFFFFFUL

#define SSTS0200_BASE_LEN 68UL
#define SSTS0300_HDR_LEN 44UL
#define SSTS0300_POOL_MIN 84UL
#define SSTS0300_POOL_LONG_MIN 96UL
#define SSTS0200_BUF_SZ 256
#define SSTS0300_BUF_SZ 16384
#define MAX_FIXTURE_SZ 65536
#define STATE_MAGIC "BMCOLST3"
#define STATE_MAGIC_LEN 8
#define MATRMD_MIRROR_MASK 0x80U
#define MATRMD_REPORTED_MASK 0x20U

#ifdef __OS400__
#pragma linkage(QWCRSSTS, OS)
void QWCRSSTS(void *rcv, int *rcv_len, char *fmt, char *reset, void *err);
#ifdef BMCOL_ENABLE_MATRMD
#include <except.h>
#include <milib.h>
#include <mirsc.h>
#endif
#define INPUT_MODE_TAG "LIVE_OS400"
#define SRC_POOL "QWCRSSTS_SSTS0300"
#define SRC_SYS "QWCRSSTS_SSTS0200"
#define SRC_DEV "MATRMD_0X12"
#define CLOCK_SRC_TAG "WALL_TIME_S"
#define DEFAULT_CLOCK_RES_MS 1000UL
#else
#define INPUT_MODE_TAG "FIXTURE"
#define SRC_POOL "FIXTURE_SSTS0300"
#define SRC_SYS "FIXTURE_SSTS0200"
#define SRC_DEV "FIXTURE_MATRMD_0X12"
#define CLOCK_SRC_TAG "FIXTURE_WALL_MS"
#define DEFAULT_CLOCK_RES_MS 1UL
#endif

#define COL_POOL_UNITS "FAULTS_PER_SEC_AND_PAGES_PER_SEC"
#define COL_POOL_RES "0.1_PER_SEC_ELAPSED_1S"
#define COL_POOL_ATTR "POOL_SCOPED_TARGET_POOL_PLUS_SYSTEM_WIDE_POOL_SUM"
#define COL_SYS_UNITS "PERCENT"
#define COL_SYS_RES "0.1_PCT_ELAPSED_1S"
#define COL_SYS_ATTR "SYSTEM_WIDE_INCLUDES_ALL_JOBS"
#define COL_DEV_UNITS "REQUESTS_AND_BLOCKS"
#define COL_DEV_RES "1_COUNT"
#define COL_DEV_ATTR "SYSTEM_WIDE_INCLUDES_OTHER_JOBS_AND_MIRRORING_NO_IDLE_SUBTRACTION"

#ifndef BMCOL_NO_MAIN
enum col_mode {
    MODE_DESCRIBE = 0,
    MODE_BEGIN = 1,
    MODE_END = 2,
    MODE_OBSERVE = 3
};

struct state_record {
    char magic[STATE_MAGIC_LEN];
    unsigned long iface_major;
    unsigned long iface_minor;
    unsigned long payload_size;
    unsigned long checksum;
    enum bmcol_phase phase;
    struct bmcol_pool_selector sel;
    struct bmcol_obs obs;
};

struct col_args {
    enum col_mode mode;
    enum bmcol_phase phase;
    int has_phase;
    int reset_on_begin;
    int has_begin_done_ms;
    bmcol_u64_t begin_done_ms;
    char state_file[256];
    struct bmcol_pool_selector sel;
#ifndef __OS400__
    int has_begin_start_ms;
    bmcol_u64_t begin_start_ms;
    int has_begin_end_ms;
    bmcol_u64_t begin_end_ms;
    int has_end_start_ms;
    bmcol_u64_t end_start_ms;
    int has_end_end_ms;
    bmcol_u64_t end_end_ms;
    int has_overhead_begin;
    unsigned long overhead_begin_ms;
    int has_overhead_end;
    unsigned long overhead_end_ms;
    unsigned long state_io_delay_ms;
    unsigned long clock_res_ms;
    int has_begin_publish_ms;
    bmcol_u64_t begin_publish_ms;
    int has_sibling_seed;
    unsigned long sibling_seed_val;
    int clock_fail;
    char ssts0300_begin_file[256];
    char ssts0300_end_file[256];
    char ssts0200_begin_file[256];
    char ssts0200_end_file[256];
    char matrmd_begin_file[256];
    char matrmd_end_file[256];
    char ssts0300_begin_err[16];
    char ssts0300_end_err[16];
    char ssts0200_begin_err[16];
    char ssts0200_end_err[16];
    int matrmd_unavail;
    int matrmd_unsupported;
    char matrmd_runtime_err[32];
    char matrmd_begin_runtime_err[32];
    char matrmd_end_runtime_err[32];
#endif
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
#endif

static bmcol_u64_t u64_zero(void)
{
    bmcol_u64_t v;
    v.hi = 0UL;
    v.lo = 0UL;
    return v;
}

static bmcol_u64_t u64_from_u32(unsigned long x)
{
    bmcol_u64_t v;
    v.hi = 0UL;
    v.lo = x & U32_MASK;
    return v;
}

static int u64_is_zero(bmcol_u64_t v)
{
    return ((v.hi & U32_MASK) == 0UL && (v.lo & U32_MASK) == 0UL);
}

static int u64_cmp(bmcol_u64_t a, bmcol_u64_t b)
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

static void u64_add_u32(bmcol_u64_t *acc, unsigned long x, int *ovf)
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

static bmcol_u64_t u64_sub(bmcol_u64_t a, bmcol_u64_t b, int *underflow)
{
    bmcol_u64_t r;
    unsigned long al = a.lo & U32_MASK;
    unsigned long ah = a.hi & U32_MASK;
    unsigned long bl = b.lo & U32_MASK;
    unsigned long bh = b.hi & U32_MASK;
    unsigned long borrow = 0UL;

    if (u64_cmp(a, b) < 0) {
        *underflow = 1;
        return u64_zero();
    }
    if (al < bl) {
        borrow = 1UL;
    }
    r.lo = (al - bl) & U32_MASK;
    r.hi = (ah - bh - borrow) & U32_MASK;
    return r;
}

static bmcol_u64_t u64_div_u32(bmcol_u64_t num, unsigned long den,
                               unsigned long *rem_out)
{
    bmcol_u64_t q = u64_zero();
    bmcol_u64_t rem = u64_zero();
    bmcol_u64_t den64 = u64_from_u32(den);
    int bit;

    if (den == 0UL) {
        if (rem_out != NULL) {
            *rem_out = 0UL;
        }
        return u64_zero();
    }
    for (bit = 63; bit >= 0; bit--) {
        unsigned long in_bit;
        int uf = 0;

        if (bit >= 32) {
            in_bit = (num.hi >> (bit - 32)) & 1UL;
        } else {
            in_bit = (num.lo >> bit) & 1UL;
        }
        rem.hi = ((rem.hi << 1) | ((rem.lo >> 31) & 1UL)) & U32_MASK;
        rem.lo = ((rem.lo << 1) | in_bit) & U32_MASK;
        if (u64_cmp(rem, den64) >= 0) {
            rem = u64_sub(rem, den64, &uf);
            if (bit >= 32) {
                q.hi |= (1UL << (bit - 32));
            } else {
                q.lo |= (1UL << bit);
            }
        }
    }
    if (rem_out != NULL) {
        *rem_out = rem.lo & U32_MASK;
    }
    return q;
}

#ifndef BMCOL_NO_MAIN
static bmcol_u64_t u64_mul_u32(bmcol_u64_t a, unsigned long b, int *ovf)
{
    unsigned long a0 = a.lo & 0xFFFFUL;
    unsigned long a1 = (a.lo >> 16) & 0xFFFFUL;
    unsigned long a2 = a.hi & 0xFFFFUL;
    unsigned long a3 = (a.hi >> 16) & 0xFFFFUL;
    unsigned long b0 = b & 0xFFFFUL;
    unsigned long b1 = (b >> 16) & 0xFFFFUL;
    unsigned long r0;
    unsigned long r1;
    unsigned long r2;
    unsigned long r3;
    unsigned long carry;
    unsigned long t;
    bmcol_u64_t res;

    t = a0 * b0;
    r0 = t & 0xFFFFUL;
    carry = t >> 16;

    t = a1 * b0 + carry;
    r1 = t & 0xFFFFUL;
    carry = t >> 16;

    t = a0 * b1 + r1;
    r1 = t & 0xFFFFUL;
    carry += t >> 16;

    t = a2 * b0 + carry;
    r2 = t & 0xFFFFUL;
    carry = t >> 16;

    t = a1 * b1 + r2;
    r2 = t & 0xFFFFUL;
    carry += t >> 16;

    t = a3 * b0 + carry;
    r3 = t & 0xFFFFUL;
    carry = t >> 16;

    t = a2 * b1 + r3;
    r3 = t & 0xFFFFUL;
    carry += t >> 16;

    if (carry != 0UL || (a3 != 0UL && b1 != 0UL)) {
        *ovf = 1;
    }
    res.lo = ((r1 << 16) | r0) & U32_MASK;
    res.hi = ((r3 << 16) | r2) & U32_MASK;
    return res;
}

static unsigned long u64_div10(bmcol_u64_t *v)
{
    unsigned long rem = 0UL;
    *v = u64_div_u32(*v, 10UL, &rem);
    return rem;
}

static void u64_to_dec(bmcol_u64_t v, char *out, size_t out_sz)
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

static void u64_tenths_to_str(bmcol_u64_t tenths, char *out, size_t out_sz)
{
    bmcol_u64_t whole = tenths;
    unsigned long frac = u64_div10(&whole);
    char wbuf[24];

    u64_to_dec(whole, wbuf, sizeof(wbuf));
    if (strlen(wbuf) + 3 <= out_sz) {
        sprintf(out, "%s.%lu", wbuf, frac);
    } else if (out_sz > 0) {
        out[0] = '\0';
    }
}

static int u64_mul10_add(bmcol_u64_t *v, unsigned long digit)
{
    int ovf = 0;
    *v = u64_mul_u32(*v, 10UL, &ovf);
    if (ovf) {
        return 0;
    }
    u64_add_u32(v, digit, &ovf);
    return ovf ? 0 : 1;
}

static int parse_u64_dec(const char *s, bmcol_u64_t *out)
{
    bmcol_u64_t acc = u64_zero();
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
    bmcol_u64_t v;

    if (!parse_u64_dec(s, &v) || v.hi != 0UL) {
        return 0;
    }
    *out = v.lo & U32_MASK;
    return 1;
}
#endif

static int is_neg_be32(unsigned long v)
{
    return ((v & S32_SIGN_BIT) != 0UL);
}

static unsigned int read_be16(const unsigned char *buf, size_t off)
{
    return (unsigned int)(((unsigned int)buf[off] << 8) |
                          (unsigned int)buf[off + 1]);
}

static unsigned long read_be32(const unsigned char *buf, size_t off)
{
    return (((unsigned long)buf[off] << 24) |
            ((unsigned long)buf[off + 1] << 16) |
            ((unsigned long)buf[off + 2] << 8) |
            ((unsigned long)buf[off + 3])) & U32_MASK;
}

static bmcol_u64_t read_be64(const unsigned char *buf, size_t off)
{
    bmcol_u64_t v;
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

#ifndef BMCOL_NO_MAIN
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
#endif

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

const char *bmcol_phase_str(enum bmcol_phase phase)
{
    switch (phase) {
    case BMCOL_PHASE_SETUP:
        return "SETUP";
    case BMCOL_PHASE_TIMED_WORK:
        return "TIMED_WORK";
    case BMCOL_PHASE_VERIFICATION:
        return "VERIFICATION";
    case BMCOL_PHASE_COLLECTION_OVERHEAD:
        return "COLLECTION_OVERHEAD";
    default:
        return "UNKNOWN";
    }
}

const char *bmcol_status_str(enum bmcol_status st)
{
    switch (st) {
    case BMCOL_STAT_OK:
        return "AVAILABLE";
    case BMCOL_STAT_UNAVAILABLE:
        return "UNAVAILABLE";
    case BMCOL_STAT_UNSUPPORTED:
        return "UNSUPPORTED";
    case BMCOL_STAT_TRUNCATED:
        return "TRUNCATED";
    case BMCOL_STAT_MALFORMED:
        return "MALFORMED";
    case BMCOL_STAT_IDENTITY_CHANGED:
        return "IDENTITY_CHANGED";
    case BMCOL_STAT_COUNTER_RESET:
        return "COUNTER_RESET";
    case BMCOL_STAT_INVALID_INTERVAL:
        return "INVALID_INTERVAL";
    case BMCOL_STAT_OVERFLOW:
        return "OVERFLOW";
    case BMCOL_STAT_FAILED:
        return "FAILED";
    default:
        return "UNKNOWN";
    }
}

#ifndef BMCOL_NO_MAIN
static const char *delta_status_str(enum bmcol_status st)
{
    if (st == BMCOL_STAT_OK) {
        return "VALID";
    }
    return bmcol_status_str(st);
}
#endif

const char *bmcol_scope_str(enum bmcol_scope sc)
{
    if (sc == BMCOL_SCOPE_POOL) {
        return "POOL_SCOPED";
    }
    return "SYSTEM_WIDE_ALL_JOBS";
}

/* Decode 6-character HHMMSS elapsed time from SSTS0200/SSTS0300 offset 24..29. */
static int parse_hhmmss(const unsigned char *buf, size_t off,
                        unsigned long *out_sec)
{
    unsigned long hh;
    unsigned long mm;
    unsigned long ss;
    int i;

    for (i = 0; i < 6; i++) {
        if (!isdigit(buf[off + (size_t)i])) {
            return 0;
        }
    }
    hh = (unsigned long)(buf[off] - '0') * 10UL +
         (unsigned long)(buf[off + 1] - '0');
    mm = (unsigned long)(buf[off + 2] - '0') * 10UL +
         (unsigned long)(buf[off + 3] - '0');
    ss = (unsigned long)(buf[off + 4] - '0') * 10UL +
         (unsigned long)(buf[off + 5] - '0');
    if (mm >= 60UL || ss >= 60UL) {
        return 0;
    }
    *out_sec = hh * 3600UL + mm * 60UL + ss;
    return 1;
}

static int has_explicit_selector(const struct bmcol_pool_selector *sel)
{
    if (sel == NULL) {
        return 0;
    }
    return (sel->has_pool_id ||
            sel->pool_name[0] != '\0' ||
            sel->pool_sbs[0] != '\0' ||
            sel->pool_sbslib[0] != '\0');
}

static int pool_entry_matches(const struct bmcol_pool_snap *cand,
                              const struct bmcol_pool_selector *sel)
{
    if (sel == NULL) {
        return 0;
    }
    if (sel->has_pool_id && cand->pool_id != sel->pool_id) {
        return 0;
    }
    if (sel->pool_sbs[0] != '\0' &&
        !str_eq_upper(cand->sbs_name, sel->pool_sbs)) {
        return 0;
    }
    if (sel->pool_sbslib[0] != '\0' &&
        !str_eq_upper(cand->sbs_lib, sel->pool_sbslib)) {
        return 0;
    }
    if (sel->pool_name[0] != '\0' &&
        !str_eq_upper(cand->pool_name, sel->pool_name)) {
        return 0;
    }
    return 1;
}

void bmcol_decode_ssts0200(const unsigned char *buf, size_t buf_len,
                           struct bmcol_sys_snap *out)
{
    unsigned long bytes_avail;
    unsigned long bytes_ret;
    unsigned long cpu_raw;

    memset(out, 0, sizeof(*out));
    out->status = BMCOL_STAT_UNAVAILABLE;

    if (buf == NULL || buf_len < 8) {
        out->status = BMCOL_STAT_TRUNCATED;
        return;
    }
    bytes_avail = read_be32(buf, 0);
    bytes_ret = read_be32(buf, 4);
    out->bytes_avail = bytes_avail;
    out->bytes_ret = bytes_ret;

    if (is_neg_be32(bytes_avail) || is_neg_be32(bytes_ret)) {
        out->status = BMCOL_STAT_MALFORMED;
        return;
    }
    if (bytes_ret > (unsigned long)buf_len || bytes_avail < bytes_ret) {
        out->status = BMCOL_STAT_MALFORMED;
        return;
    }
    if (bytes_avail < SSTS0200_BASE_LEN) {
        out->status = BMCOL_STAT_MALFORMED;
        return;
    }
    if (bytes_ret < SSTS0200_BASE_LEN) {
        out->status = BMCOL_STAT_TRUNCATED;
        return;
    }

    if (bytes_avail > bytes_ret) {
        out->ext_truncated = 1;
    }

    copy_trim_fixed(buf, 16, 8, out->sys_name, sizeof(out->sys_name));
    if (!parse_hhmmss(buf, 24, &out->elapsed_sec)) {
        out->status = BMCOL_STAT_MALFORMED;
        return;
    }
    out->elapsed_valid = 1;

    cpu_raw = read_be32(buf, 32);
    if (!is_neg_be32(cpu_raw)) {
        out->cpu_pct_tenths = cpu_raw;
        out->cpu_pct_avail = 1;
    }
    out->status = BMCOL_STAT_OK;
}

void bmcol_decode_ssts0300(const unsigned char *buf, size_t buf_len,
                           const struct bmcol_pool_selector *sel,
                           struct bmcol_pool_snap *out)
{
    unsigned long bytes_avail;
    unsigned long bytes_ret;
    unsigned long num_pools;
    unsigned long off_pools;
    unsigned long len_pool;
    unsigned long i;
    unsigned long j;
    unsigned int a;
    unsigned int b;
    int explicit_sel = has_explicit_selector(sel);
    int base_found = 0;
    struct bmcol_pool_snap base_entry;

    memset(out, 0, sizeof(*out));
    memset(&base_entry, 0, sizeof(base_entry));
    out->status = BMCOL_STAT_UNAVAILABLE;
    out->sys_rates_valid = 1;

    if (buf == NULL || buf_len < 8) {
        out->status = BMCOL_STAT_TRUNCATED;
        return;
    }
    bytes_avail = read_be32(buf, 0);
    bytes_ret = read_be32(buf, 4);
    out->bytes_avail = bytes_avail;
    out->bytes_ret = bytes_ret;

    if (is_neg_be32(bytes_avail) || is_neg_be32(bytes_ret)) {
        out->status = BMCOL_STAT_MALFORMED;
        return;
    }
    if (bytes_ret > (unsigned long)buf_len || bytes_avail < bytes_ret) {
        out->status = BMCOL_STAT_MALFORMED;
        return;
    }
    if (bytes_avail < SSTS0300_HDR_LEN) {
        out->status = BMCOL_STAT_MALFORMED;
        return;
    }
    if (bytes_ret < SSTS0300_HDR_LEN || bytes_avail > bytes_ret) {
        out->status = BMCOL_STAT_TRUNCATED;
        return;
    }

    copy_trim_fixed(buf, 16, 8, out->sys_name, sizeof(out->sys_name));
    if (!parse_hhmmss(buf, 24, &out->elapsed_sec)) {
        out->status = BMCOL_STAT_MALFORMED;
        return;
    }
    out->elapsed_valid = 1;

    num_pools = read_be32(buf, 32);
    off_pools = read_be32(buf, 36);
    len_pool = read_be32(buf, 40);
    out->num_pools = num_pools;
    out->len_pool = len_pool;

    if (num_pools == 0UL || off_pools < SSTS0300_HDR_LEN ||
        len_pool < SSTS0300_POOL_MIN || off_pools > bytes_ret) {
        out->status = BMCOL_STAT_MALFORMED;
        return;
    }
    if (num_pools > (bytes_ret - off_pools) / len_pool) {
        out->status = BMCOL_STAT_MALFORMED;
        return;
    }

    for (i = 0UL; i < num_pools; i++) {
        size_t off = (size_t)off_pools + (size_t)i * (size_t)len_pool;
        struct bmcol_pool_snap cand;
        unsigned long id_raw;
        unsigned long sz32;
        unsigned long act_raw;
        unsigned long dbf;
        unsigned long dbp;
        unsigned long ndbf;
        unsigned long ndbp;

        memset(&cand, 0, sizeof(cand));
        id_raw = read_be32(buf, off + 0);
        if (is_neg_be32(id_raw) || id_raw == 0UL) {
            out->status = BMCOL_STAT_MALFORMED;
            return;
        }
        for (j = 0UL; j < i; j++) {
            size_t poff = (size_t)off_pools + (size_t)j * (size_t)len_pool;
            if (read_be32(buf, poff + 0) == id_raw) {
                out->status = BMCOL_STAT_MALFORMED;
                return;
            }
        }
        cand.pool_id = id_raw;

        sz32 = read_be32(buf, off + 4);
        if (len_pool >= SSTS0300_POOL_LONG_MIN) {
            bmcol_u64_t sz64 = read_be64(buf, off + 88);
            if (!u64_is_zero(sz64)) {
                cand.size_kb = sz64;
                cand.size_exact = 1;
            } else if (!is_neg_be32(sz32)) {
                cand.size_kb = u64_from_u32(sz32);
                cand.size_exact = (sz32 < S32_MAX_UL) ? 1 : 0;
            } else {
                out->status = BMCOL_STAT_MALFORMED;
                return;
            }
        } else {
            if (is_neg_be32(sz32)) {
                out->status = BMCOL_STAT_MALFORMED;
                return;
            }
            cand.size_kb = u64_from_u32(sz32);
            cand.size_exact = (sz32 < S32_MAX_UL) ? 1 : 0;
        }

        act_raw = read_be32(buf, off + 12);
        if (!is_neg_be32(act_raw)) {
            cand.max_actlvl = act_raw;
            cand.actlvl_valid = 1;
        }

        dbf = read_be32(buf, off + 16);
        dbp = read_be32(buf, off + 20);
        ndbf = read_be32(buf, off + 24);
        ndbp = read_be32(buf, off + 28);
        if (!is_neg_be32(dbf) && !is_neg_be32(dbp) &&
            !is_neg_be32(ndbf) && !is_neg_be32(ndbp)) {
            cand.db_fault_tenths = dbf;
            cand.db_pages_tenths = dbp;
            cand.nondb_fault_tenths = ndbf;
            cand.nondb_pages_tenths = ndbp;
            cand.rates_valid = 1;
            u64_add_u32(&out->sys_db_fault_tenths, dbf, &out->rate_ovf);
            u64_add_u32(&out->sys_nondb_fault_tenths, ndbf, &out->rate_ovf);
        } else {
            out->sys_rates_valid = 0;
        }

        copy_trim_fixed(buf, off + 44, 10, cand.pool_name,
                        sizeof(cand.pool_name));
        copy_trim_fixed(buf, off + 54, 10, cand.sbs_name,
                        sizeof(cand.sbs_name));
        copy_trim_fixed(buf, off + 64, 10, cand.sbs_lib,
                        sizeof(cand.sbs_lib));
        copy_trim_fixed(buf, off + 74, 10, cand.paging_opt,
                        sizeof(cand.paging_opt));

        if (out->pool_member_count < BMCOL_MAX_POOLS) {
            struct bmcol_pool_member *pm =
                &out->pool_members[out->pool_member_count++];
            pm->pool_id = cand.pool_id;
            strcpy(pm->pool_name, cand.pool_name);
            strcpy(pm->sbs_name, cand.sbs_name);
            strcpy(pm->sbs_lib, cand.sbs_lib);
        } else {
            out->pool_members_overflow = 1;
        }

        if (cand.pool_id == 2UL && !base_found) {
            base_entry = cand;
            base_found = 1;
        }
        if (explicit_sel && pool_entry_matches(&cand, sel)) {
            out->match_count++;
            if (out->match_count == 1UL) {
                out->pool_found = 1;
                out->pool_id = cand.pool_id;
                out->size_kb = cand.size_kb;
                out->size_exact = cand.size_exact;
                out->actlvl_valid = cand.actlvl_valid;
                out->max_actlvl = cand.max_actlvl;
                strcpy(out->pool_name, cand.pool_name);
                strcpy(out->sbs_name, cand.sbs_name);
                strcpy(out->sbs_lib, cand.sbs_lib);
                strcpy(out->paging_opt, cand.paging_opt);
                out->rates_valid = cand.rates_valid;
                out->db_fault_tenths = cand.db_fault_tenths;
                out->db_pages_tenths = cand.db_pages_tenths;
                out->nondb_fault_tenths = cand.nondb_fault_tenths;
                out->nondb_pages_tenths = cand.nondb_pages_tenths;
            }
        }
    }

    /* Sort retained pool_members ascending by pool_id for membership check. */
    for (a = 0U; a < out->pool_member_count; a++) {
        for (b = a + 1U; b < out->pool_member_count; b++) {
            if (out->pool_members[b].pool_id < out->pool_members[a].pool_id) {
                struct bmcol_pool_member tmp_pm = out->pool_members[a];
                out->pool_members[a] = out->pool_members[b];
                out->pool_members[b] = tmp_pm;
            }
        }
    }

    if (explicit_sel) {
        if (out->match_count > 1UL) {
            out->pool_ambiguous = 1;
            out->pool_found = 0;
        }
    } else if (base_found) {
        out->match_count = 1UL;
        out->pool_found = 1;
        out->pool_id = base_entry.pool_id;
        out->size_kb = base_entry.size_kb;
        out->size_exact = base_entry.size_exact;
        out->actlvl_valid = base_entry.actlvl_valid;
        out->max_actlvl = base_entry.max_actlvl;
        strcpy(out->pool_name, base_entry.pool_name);
        strcpy(out->sbs_name, base_entry.sbs_name);
        strcpy(out->sbs_lib, base_entry.sbs_lib);
        strcpy(out->paging_opt, base_entry.paging_opt);
        out->rates_valid = base_entry.rates_valid;
        out->db_fault_tenths = base_entry.db_fault_tenths;
        out->db_pages_tenths = base_entry.db_pages_tenths;
        out->nondb_fault_tenths = base_entry.nondb_fault_tenths;
        out->nondb_pages_tenths = base_entry.nondb_pages_tenths;
    }

    out->status = BMCOL_STAT_OK;
}

static int dev_unit_same_phys_id(const struct bmcol_dev_unit *a,
                                 const struct bmcol_dev_unit *b)
{
    return (a->unit_num == b->unit_num &&
            str_eq_upper(a->disk_type, b->disk_type) &&
            str_eq_upper(a->disk_model, b->disk_model) &&
            str_eq_upper(a->iop_name, b->iop_name) &&
            str_eq_upper(a->serial_num, b->serial_num) &&
            str_eq_upper(a->ext_serial, b->ext_serial) &&
            str_eq_upper(a->resource_name, b->resource_name) &&
            a->mirror_subunit == b->mirror_subunit);
}

/* Official IBM i MATRMD option 0x12 receiver decoder (shared live & host).
 * Header (>=80B; offset 240 on V3R2 AS400SYS):
 *   0..3   Bytes_Provided (Bin(4))
 *   4..7   Bytes_Available (Bin(4))
 *   16..17 Num_ASP (Bin(2))
 *   18..19 Num_Alloc_Units (Group 1: non-mirrored + mirrored pairs, Bin(2))
 *   20..21 Num_Unalloc_Units (Group 2: unallocated, Bin(2))
 *   22..23 Reserved (0)
 *   44..47 Unit_Info_Offset (Bin(4))
 *   48..49 Num_Mirror_Pairs (Group 3: mirrored mates, Bin(2))
 *   78..79 Num_Additional_Multipath (UBin(2))
 * Unit Information Entry (208B each):
 *   0..3     Disk_Type (Char(4))
 *   4..7     Disk_Model (Char(4))
 *   8..9     Unit_Num (Bin(2); 0 = unallocated, excluded)
 *   22       Logical_Mirror_Status (0x80=mirrored, 0x40=protected, 0x20=reported)
 *   70..79   IOP_Name (Char(10))
 *   122..131 Serial_Num (Char(10))
 *   132..141 Resource_Name (Char(10))
 *   144..147 Blocks_To (read blocks, Bin(4))
 *   148..151 Blocks_From (write blocks, Bin(4))
 *   152..155 Blocks_To_Req (read reqs, Bin(4))
 *   156..159 Blocks_From_Req (write reqs, Bin(4))
 *   184..198 Extended_Serial_Num (Char(15))
 *   201      Mirror_Subunit (Char(1))
 */
void bmcol_decode_matrmd(const unsigned char *buf, size_t buf_len,
                         struct bmcol_dev_snap *out)
{
    unsigned long bytes_prov;
    unsigned long bytes_used;
    unsigned long info_off;
    unsigned long stride = BMCOL_MATRMD_UNIT_MIN;
    unsigned long payload;
    unsigned long total_entries;
    unsigned long phys_entries;
    unsigned long declared_entries;
    unsigned long min_unit_off;
    unsigned long i;
    unsigned int j;
    unsigned int n_asp;
    unsigned int n_alloc;
    unsigned int n_unalloc;
    unsigned int n_mirror;
    unsigned int n_add_mp;

    memset(out, 0, sizeof(*out));
    out->status = BMCOL_STAT_UNAVAILABLE;

    if (buf == NULL || buf_len < BMCOL_MATRMD_HDR_MIN) {
        out->status = BMCOL_STAT_TRUNCATED;
        strcpy(out->reason, "MATRMD_HEADER_TRUNCATED");
        return;
    }
    bytes_prov = read_be32(buf, 0);
    bytes_used = read_be32(buf, 4);
    n_asp = read_be16(buf, 16);
    n_alloc = read_be16(buf, 18);
    n_unalloc = read_be16(buf, 20);
    info_off = read_be32(buf, 44);
    n_mirror = read_be16(buf, 48);
    n_add_mp = read_be16(buf, 78);

    out->bytes_provided = bytes_prov;
    out->bytes_used = bytes_used;
    out->info_offset = info_off;
    out->unit_stride = stride;

    if (is_neg_be32(bytes_prov) || is_neg_be32(bytes_used) ||
        is_neg_be32(info_off)) {
        out->status = BMCOL_STAT_MALFORMED;
        strcpy(out->reason, "MATRMD_NEGATIVE_HEADER_FIELD");
        return;
    }
    if (n_asp == 0U) {
        out->status = BMCOL_STAT_MALFORMED;
        strcpy(out->reason, "MATRMD_INVALID_ASP_COUNT");
        return;
    }
    /* Control header (80B) + n_asp * 160B ASP entries precede unit array. */
    min_unit_off = BMCOL_MATRMD_HDR_MIN + (unsigned long)n_asp * 160UL;
    if (bytes_prov < min_unit_off || info_off < min_unit_off) {
        out->status = BMCOL_STAT_MALFORMED;
        strcpy(out->reason, "MATRMD_OFFSET_OVERLAPS_ASP_REGION");
        return;
    }
    if (bytes_used > bytes_prov || bytes_used > (unsigned long)buf_len) {
        out->status = BMCOL_STAT_TRUNCATED;
        strcpy(out->reason, "MATRMD_BUFFER_TRUNCATED");
        return;
    }
    if (bytes_used < info_off) {
        out->status = BMCOL_STAT_TRUNCATED;
        strcpy(out->reason, "MATRMD_PAYLOAD_TRUNCATED");
        return;
    }

    payload = bytes_used - info_off;
    if (payload == 0UL || (payload % stride) != 0UL) {
        out->status = BMCOL_STAT_MALFORMED;
        strcpy(out->reason, "MATRMD_UNIT_ARRAY_MISALIGNED");
        return;
    }
    total_entries = payload / stride;
    phys_entries = (unsigned long)n_alloc + (unsigned long)n_unalloc +
                   (unsigned long)n_mirror;
    declared_entries = phys_entries + (unsigned long)n_add_mp;
    if (declared_entries > total_entries) {
        out->status = BMCOL_STAT_TRUNCATED;
        strcpy(out->reason, "MATRMD_GROUP_COUNT_EXCEEDS_ENTRIES");
        return;
    }
    if (phys_entries == 0UL || declared_entries != total_entries) {
        out->status = BMCOL_STAT_MALFORMED;
        strcpy(out->reason, "MATRMD_UNDECLARED_PAYLOAD_ENTRIES");
        return;
    }
    out->multipath_skipped = n_add_mp;

    for (i = 0UL; i < phys_entries; i++) {
        size_t off = (size_t)info_off + (size_t)i * (size_t)stride;
        unsigned int unit_num = read_be16(buf, off + 8);
        unsigned int mstat = (unsigned int)buf[off + 22];
        struct bmcol_dev_unit cand;

        if (unit_num == 0U) {
            out->unalloc_skipped++;
            continue;
        }
        if (out->unit_count >= BMCOL_MAX_DEV_UNITS) {
            out->status = BMCOL_STAT_MALFORMED;
            strcpy(out->reason, "MATRMD_UNIT_COUNT_OUT_OF_RANGE");
            out->unit_count = 0U;
            return;
        }

        memset(&cand, 0, sizeof(cand));
        copy_trim_fixed(buf, off + 0, 4, cand.disk_type,
                        sizeof(cand.disk_type));
        copy_trim_fixed(buf, off + 4, 4, cand.disk_model,
                        sizeof(cand.disk_model));
        cand.unit_num = unit_num;
        copy_trim_fixed(buf, off + 70, 10, cand.iop_name,
                        sizeof(cand.iop_name));
        copy_trim_fixed(buf, off + 122, 10, cand.serial_num,
                        sizeof(cand.serial_num));
        copy_trim_fixed(buf, off + 132, 10, cand.resource_name,
                        sizeof(cand.resource_name));
        copy_trim_fixed(buf, off + 184, 15, cand.ext_serial,
                        sizeof(cand.ext_serial));
        cand.mirror_subunit = (unsigned int)buf[off + 201];

        /* Logical mirror status (byte 22): 0x80=mirrored, 0x20=reported. */
        if ((mstat & MATRMD_MIRROR_MASK) != 0U &&
            (mstat & MATRMD_REPORTED_MASK) == 0U) {
            cand.counters_valid = 0;
            out->incomplete_counters = 1;
        } else {
            cand.counters_valid = 1;
        }

        cand.read_blocks = read_be32(buf, off + 144);
        cand.write_blocks = read_be32(buf, off + 148);
        cand.read_reqs = read_be32(buf, off + 152);
        cand.write_reqs = read_be32(buf, off + 156);

        for (j = 0U; j < out->unit_count; j++) {
            if (dev_unit_same_phys_id(&out->units[j], &cand)) {
                out->status = BMCOL_STAT_MALFORMED;
                strcpy(out->reason, "MATRMD_AMBIGUOUS_UNIT_IDENTITY");
                out->unit_count = 0U;
                return;
            }
        }
        out->units[out->unit_count++] = cand;
    }

    if (out->unit_count == 0U) {
        out->status = BMCOL_STAT_UNAVAILABLE;
        strcpy(out->reason, "MATRMD_NO_ALLOCATED_UNITS");
        return;
    }
    if (out->incomplete_counters) {
        out->status = BMCOL_STAT_UNAVAILABLE;
        strcpy(out->reason, "CONFIGURED_UNIT_COUNTERS_UNDEFINED");
        return;
    }

    out->status = BMCOL_STAT_OK;
    strcpy(out->reason, "OK");
}

static enum bmcol_status combine_snap_err(enum bmcol_status a,
                                          enum bmcol_status b)
{
    if (a != BMCOL_STAT_OK) {
        return a;
    }
    return b;
}

static int pool_membership_equal(const struct bmcol_pool_snap *a,
                                 const struct bmcol_pool_snap *b)
{
    unsigned int k;

    if (a->pool_members_overflow || b->pool_members_overflow) {
        return 0;
    }
    if (a->pool_member_count != b->pool_member_count ||
        a->pool_member_count == 0U) {
        return 0;
    }
    for (k = 0U; k < a->pool_member_count; k++) {
        const struct bmcol_pool_member *ma = &a->pool_members[k];
        const struct bmcol_pool_member *mb = &b->pool_members[k];
        if (ma->pool_id != mb->pool_id ||
            !str_eq_upper(ma->pool_name, mb->pool_name) ||
            !str_eq_upper(ma->sbs_name, mb->sbs_name) ||
            !str_eq_upper(ma->sbs_lib, mb->sbs_lib)) {
            return 0;
        }
    }
    return 1;
}

static int ssts_delta_matches_wall(unsigned long ssts_delta_sec,
                                   bmcol_u64_t wall_ms,
                                   int overhead_valid,
                                   unsigned long overhead_ms)
{
    bmcol_u64_t wall_sec_floor = u64_div_u32(wall_ms, 1000UL, NULL);
    bmcol_u64_t wall_plus = wall_ms;
    bmcol_u64_t wall_sec_ceil;
    unsigned long tol = 2UL;
    bmcol_u64_t ssts64 = u64_from_u32(ssts_delta_sec);
    bmcol_u64_t hi_bound;
    bmcol_u64_t lo_check;
    int ovf = 0;

    if (overhead_valid) {
        unsigned long oh_sec = (overhead_ms + 999UL) / 1000UL;
        if (oh_sec <= (U32_MASK - tol)) {
            tol += oh_sec;
        }
    }
    u64_add_u32(&wall_plus, 999UL, &ovf);
    wall_sec_ceil = ovf ? wall_sec_floor : u64_div_u32(wall_plus, 1000UL, NULL);

    hi_bound = wall_sec_ceil;
    ovf = 0;
    u64_add_u32(&hi_bound, tol, &ovf);
    if (!ovf && u64_cmp(ssts64, hi_bound) > 0) {
        return 0;
    }

    lo_check = ssts64;
    ovf = 0;
    u64_add_u32(&lo_check, tol, &ovf);
    if (!ovf && u64_cmp(lo_check, wall_sec_floor) < 0) {
        return 0;
    }
    return 1;
}

void bmcol_compute_interval(enum bmcol_phase phase,
                            const struct bmcol_obs *begin_obs,
                            const struct bmcol_obs *end_obs,
                            struct bmcol_interval *out)
{
    int underflow = 0;
    int ovf = 0;
    int sys_id_mismatch = 0;
    unsigned int i;
    unsigned int j;
    unsigned char matched[BMCOL_MAX_DEV_UNITS];

    memset(out, 0, sizeof(*out));
    out->phase = phase;
    out->interval_status = BMCOL_STAT_INVALID_INTERVAL;
    out->pool_status = BMCOL_STAT_INVALID_INTERVAL;
    out->sys_pool_status = BMCOL_STAT_INVALID_INTERVAL;
    out->sys_status = BMCOL_STAT_INVALID_INTERVAL;
    out->dev_status = BMCOL_STAT_INVALID_INTERVAL;

    if (begin_obs == NULL || end_obs == NULL) {
        return;
    }
    out->clock_res_ms =
        (begin_obs->clock_res_ms >= end_obs->clock_res_ms)
        ? begin_obs->clock_res_ms : end_obs->clock_res_ms;
    if (out->clock_res_ms == 0UL) {
        out->clock_res_ms = DEFAULT_CLOCK_RES_MS;
    }

    if (!begin_obs->ts_start_valid || !begin_obs->ts_end_valid ||
        !end_obs->ts_start_valid || !end_obs->ts_end_valid) {
        return;
    }
    if (u64_cmp(begin_obs->ts_end_ms, begin_obs->ts_start_ms) < 0 ||
        u64_cmp(end_obs->ts_end_ms, end_obs->ts_start_ms) < 0 ||
        u64_cmp(end_obs->ts_start_ms, begin_obs->ts_end_ms) < 0 ||
        u64_cmp(end_obs->ts_end_ms, begin_obs->ts_start_ms) <= 0) {
        return;
    }

    out->elapsed_ms = u64_sub(end_obs->ts_end_ms, begin_obs->ts_start_ms,
                              &underflow);
    if (underflow || u64_is_zero(out->elapsed_ms)) {
        return;
    }
    out->interval_status = BMCOL_STAT_OK;

    if (!begin_obs->overhead_valid || !end_obs->overhead_valid) {
        out->overhead_valid = 0;
        out->net_work_valid = 0;
    } else if (end_obs->collect_overhead_ms >
               (U32_MASK - begin_obs->collect_overhead_ms)) {
        out->overhead_valid = 1;
        out->collect_overhead_ms = U32_MASK;
        out->overhead_exceeds_interval = 1;
        out->net_work_valid = 0;
    } else {
        bmcol_u64_t oh_u64;
        out->overhead_valid = 1;
        out->collect_overhead_ms =
            begin_obs->collect_overhead_ms + end_obs->collect_overhead_ms;
        if (out->clock_res_ms >= 1000UL && out->collect_overhead_ms == 0UL) {
            out->overhead_below_res = 1;
        }
        oh_u64 = u64_from_u32(out->collect_overhead_ms);
        if (u64_cmp(oh_u64, out->elapsed_ms) > 0) {
            out->overhead_exceeds_interval = 1;
            out->net_work_valid = 0;
        } else {
            out->overhead_exceeds_interval = 0;
            if (phase == BMCOL_PHASE_COLLECTION_OVERHEAD) {
                out->net_work_ms = u64_zero();
                out->net_work_valid = 1;
            } else {
                out->net_work_ms = u64_sub(out->elapsed_ms, oh_u64, &underflow);
                out->net_work_valid = underflow ? 0 : 1;
            }
        }
    }

    if (begin_obs->pool.status == BMCOL_STAT_OK &&
        end_obs->pool.status == BMCOL_STAT_OK &&
        !str_eq_upper(begin_obs->pool.sys_name, end_obs->pool.sys_name)) {
        sys_id_mismatch = 1;
    }
    if (begin_obs->sys.status == BMCOL_STAT_OK &&
        end_obs->sys.status == BMCOL_STAT_OK &&
        !str_eq_upper(begin_obs->sys.sys_name, end_obs->sys.sys_name)) {
        sys_id_mismatch = 1;
    }

    /* 1. Pool paging collector (SSTS0300) interval validation. */
    out->pool_begin = begin_obs->pool;
    out->pool_end = end_obs->pool;
    if (begin_obs->pool.status != BMCOL_STAT_OK ||
        end_obs->pool.status != BMCOL_STAT_OK) {
        out->pool_status = combine_snap_err(begin_obs->pool.status,
                                            end_obs->pool.status);
        out->sys_pool_status = out->pool_status;
    } else if (!begin_obs->pool.pool_found || !end_obs->pool.pool_found) {
        out->pool_status = BMCOL_STAT_UNAVAILABLE;
        out->sys_pool_status = BMCOL_STAT_UNAVAILABLE;
    } else if (sys_id_mismatch ||
               begin_obs->pool.pool_id != end_obs->pool.pool_id ||
               !str_eq_upper(begin_obs->pool.pool_name,
                             end_obs->pool.pool_name) ||
               !str_eq_upper(begin_obs->pool.sbs_name,
                             end_obs->pool.sbs_name) ||
               !str_eq_upper(begin_obs->pool.sbs_lib,
                             end_obs->pool.sbs_lib)) {
        out->pool_status = BMCOL_STAT_IDENTITY_CHANGED;
        out->sys_pool_status = BMCOL_STAT_IDENTITY_CHANGED;
    } else if (!begin_obs->pool.elapsed_valid || !end_obs->pool.elapsed_valid ||
               end_obs->pool.elapsed_sec == 0UL ||
               end_obs->pool.elapsed_sec == begin_obs->pool.elapsed_sec) {
        out->pool_status = BMCOL_STAT_INVALID_INTERVAL;
        out->sys_pool_status = BMCOL_STAT_INVALID_INTERVAL;
    } else if (end_obs->pool.elapsed_sec < begin_obs->pool.elapsed_sec) {
        out->pool_status = BMCOL_STAT_COUNTER_RESET;
        out->sys_pool_status = BMCOL_STAT_COUNTER_RESET;
    } else if (!ssts_delta_matches_wall(
                   end_obs->pool.elapsed_sec - begin_obs->pool.elapsed_sec,
                   out->elapsed_ms, out->overhead_valid,
                   out->collect_overhead_ms)) {
        out->pool_status = BMCOL_STAT_INVALID_INTERVAL;
        out->sys_pool_status = BMCOL_STAT_INVALID_INTERVAL;
    } else if (end_obs->pool.rate_ovf || begin_obs->pool.rate_ovf) {
        out->pool_status = BMCOL_STAT_OVERFLOW;
        out->sys_pool_status = BMCOL_STAT_OVERFLOW;
    } else {
        out->pool_elapsed_begin_sec = begin_obs->pool.elapsed_sec;
        out->pool_elapsed_end_sec = end_obs->pool.elapsed_sec;
        out->pool_elapsed_delta_sec =
            end_obs->pool.elapsed_sec - begin_obs->pool.elapsed_sec;
        out->pool_reset_aligned = (begin_obs->pool.elapsed_sec == 0UL) ? 1 : 0;

        if (u64_cmp(begin_obs->pool.size_kb, end_obs->pool.size_kb) != 0 ||
            begin_obs->pool.max_actlvl != end_obs->pool.max_actlvl ||
            !str_eq_upper(begin_obs->pool.paging_opt,
                          end_obs->pool.paging_opt)) {
            out->pool_config_changed = 1;
        }

        /* Only reset-aligned windows yield unquantized exact phase rates. */
        if (out->pool_reset_aligned && end_obs->pool.rates_valid) {
            out->pool_db_fault_tenths = end_obs->pool.db_fault_tenths;
            out->pool_db_pages_tenths = end_obs->pool.db_pages_tenths;
            out->pool_nondb_fault_tenths = end_obs->pool.nondb_fault_tenths;
            out->pool_nondb_pages_tenths = end_obs->pool.nondb_pages_tenths;
            out->pool_phase_rates_valid = 1;
        }
        out->pool_status = BMCOL_STAT_OK;

        /* Validate system-wide pool membership independently of selected pool. */
        if (!pool_membership_equal(&begin_obs->pool, &end_obs->pool)) {
            out->sys_pool_status = BMCOL_STAT_IDENTITY_CHANGED;
            strcpy(out->sys_pool_reason, "POOL_MEMBERSHIP_CHANGED");
        } else if (!end_obs->pool.sys_rates_valid) {
            out->sys_pool_status = BMCOL_STAT_UNAVAILABLE;
        } else {
            out->sys_pool_status = BMCOL_STAT_OK;
            if (out->pool_reset_aligned) {
                out->sys_db_fault_tenths = end_obs->pool.sys_db_fault_tenths;
                out->sys_nondb_fault_tenths =
                    end_obs->pool.sys_nondb_fault_tenths;
                out->sys_pool_phase_rates_valid = 1;
            }
        }
    }

    /* 2. System status collector (SSTS0200) interval validation. */
    out->sys_begin = begin_obs->sys;
    out->sys_end = end_obs->sys;
    out->sys_ext_truncated =
        (begin_obs->sys.ext_truncated || end_obs->sys.ext_truncated) ? 1 : 0;
    if (begin_obs->sys.status != BMCOL_STAT_OK ||
        end_obs->sys.status != BMCOL_STAT_OK) {
        out->sys_status = combine_snap_err(begin_obs->sys.status,
                                           end_obs->sys.status);
    } else if (sys_id_mismatch) {
        out->sys_status = BMCOL_STAT_IDENTITY_CHANGED;
    } else if (!begin_obs->sys.elapsed_valid || !end_obs->sys.elapsed_valid ||
               end_obs->sys.elapsed_sec == 0UL ||
               end_obs->sys.elapsed_sec == begin_obs->sys.elapsed_sec) {
        out->sys_status = BMCOL_STAT_INVALID_INTERVAL;
    } else if (end_obs->sys.elapsed_sec < begin_obs->sys.elapsed_sec) {
        out->sys_status = BMCOL_STAT_COUNTER_RESET;
    } else if (!ssts_delta_matches_wall(
                   end_obs->sys.elapsed_sec - begin_obs->sys.elapsed_sec,
                   out->elapsed_ms, out->overhead_valid,
                   out->collect_overhead_ms)) {
        out->sys_status = BMCOL_STAT_INVALID_INTERVAL;
    } else {
        out->sys_elapsed_begin_sec = begin_obs->sys.elapsed_sec;
        out->sys_elapsed_end_sec = end_obs->sys.elapsed_sec;
        out->sys_elapsed_delta_sec =
            end_obs->sys.elapsed_sec - begin_obs->sys.elapsed_sec;
        out->sys_reset_aligned = (begin_obs->sys.elapsed_sec == 0UL) ? 1 : 0;
        if (out->sys_reset_aligned && end_obs->sys.cpu_pct_avail) {
            out->sys_cpu_pct_tenths = end_obs->sys.cpu_pct_tenths;
            out->sys_phase_cpu_valid = 1;
        }
        out->sys_status = BMCOL_STAT_OK;
    }

    /* 3. Optional system-wide device collector (MATRMD 0x12) validation. */
    out->dev_unalloc_skipped =
        (begin_obs->dev.unalloc_skipped >= end_obs->dev.unalloc_skipped)
        ? begin_obs->dev.unalloc_skipped : end_obs->dev.unalloc_skipped;
    out->dev_multipath_skipped =
        (begin_obs->dev.multipath_skipped >= end_obs->dev.multipath_skipped)
        ? begin_obs->dev.multipath_skipped : end_obs->dev.multipath_skipped;
    if (begin_obs->dev.status != BMCOL_STAT_OK ||
        end_obs->dev.status != BMCOL_STAT_OK) {
        out->dev_status = combine_snap_err(begin_obs->dev.status,
                                           end_obs->dev.status);
        /* Give MI exception at either endpoint precedence for DEGRADED status. */
        if (strcmp(begin_obs->dev.reason, BMCOL_MATRMD_EX_REASON) == 0 ||
            strcmp(end_obs->dev.reason, BMCOL_MATRMD_EX_REASON) == 0) {
            strcpy(out->dev_reason, BMCOL_MATRMD_EX_REASON);
        } else if (begin_obs->dev.status != BMCOL_STAT_OK &&
                   begin_obs->dev.reason[0] != '\0') {
            copy_trim_str(begin_obs->dev.reason, sizeof(begin_obs->dev.reason),
                          out->dev_reason, sizeof(out->dev_reason));
        } else if (end_obs->dev.reason[0] != '\0') {
            copy_trim_str(end_obs->dev.reason, sizeof(end_obs->dev.reason),
                          out->dev_reason, sizeof(out->dev_reason));
        }
        return;
    }
    if (sys_id_mismatch) {
        out->dev_status = BMCOL_STAT_IDENTITY_CHANGED;
        strcpy(out->dev_reason, "SYSTEM_IDENTITY_CHANGED");
        return;
    }
    if (begin_obs->dev.unit_count > BMCOL_MAX_DEV_UNITS ||
        end_obs->dev.unit_count > BMCOL_MAX_DEV_UNITS) {
        out->dev_status = BMCOL_STAT_MALFORMED;
        strcpy(out->dev_reason, "DEVICE_UNIT_COUNT_OUT_OF_RANGE");
        return;
    }
    if (begin_obs->dev.incomplete_counters || end_obs->dev.incomplete_counters) {
        out->dev_status = BMCOL_STAT_UNAVAILABLE;
        strcpy(out->dev_reason, "CONFIGURED_UNIT_COUNTERS_UNDEFINED");
        return;
    }
    if (begin_obs->dev.unit_count == 0U ||
        begin_obs->dev.unit_count != end_obs->dev.unit_count) {
        out->dev_status = BMCOL_STAT_IDENTITY_CHANGED;
        strcpy(out->dev_reason, "DEVICE_UNIT_COUNT_CHANGED");
        return;
    }

    for (i = 0U; i < begin_obs->dev.unit_count; i++) {
        if (!begin_obs->dev.units[i].counters_valid ||
            !end_obs->dev.units[i].counters_valid) {
            out->dev_status = BMCOL_STAT_UNAVAILABLE;
            strcpy(out->dev_reason, "CONFIGURED_UNIT_COUNTERS_UNDEFINED");
            return;
        }
        for (j = i + 1U; j < begin_obs->dev.unit_count; j++) {
            if (dev_unit_same_phys_id(&begin_obs->dev.units[i],
                                      &begin_obs->dev.units[j]) ||
                dev_unit_same_phys_id(&end_obs->dev.units[i],
                                      &end_obs->dev.units[j])) {
                out->dev_status = BMCOL_STAT_MALFORMED;
                strcpy(out->dev_reason, "DEVICE_IDENTITY_AMBIGUOUS");
                return;
            }
        }
    }

    memset(matched, 0, sizeof(matched));
    for (i = 0U; i < begin_obs->dev.unit_count; i++) {
        const struct bmcol_dev_unit *bu = &begin_obs->dev.units[i];
        const struct bmcol_dev_unit *eu = NULL;
        unsigned int match_idx = 0U;
        unsigned int hits = 0U;
        struct bmcol_dev_unit_delta *du = &out->dev_units[i];

        for (j = 0U; j < end_obs->dev.unit_count; j++) {
            if (dev_unit_same_phys_id(bu, &end_obs->dev.units[j])) {
                hits++;
                match_idx = j;
            }
        }
        if (hits == 0U || matched[match_idx]) {
            out->dev_status = BMCOL_STAT_IDENTITY_CHANGED;
            strcpy(out->dev_reason, "DEVICE_IDENTITY_CHANGED");
            out->dev_unit_count = 0U;
            return;
        }
        if (hits > 1U) {
            out->dev_status = BMCOL_STAT_MALFORMED;
            strcpy(out->dev_reason, "DEVICE_IDENTITY_AMBIGUOUS");
            out->dev_unit_count = 0U;
            return;
        }
        matched[match_idx] = 1;
        eu = &end_obs->dev.units[match_idx];

        if (eu->read_reqs < bu->read_reqs ||
            eu->write_reqs < bu->write_reqs ||
            eu->read_blocks < bu->read_blocks ||
            eu->write_blocks < bu->write_blocks) {
            out->dev_status = BMCOL_STAT_COUNTER_RESET;
            strcpy(out->dev_reason, "DEVICE_COUNTER_DECREASED_OR_WRAPPED");
            out->dev_unit_count = 0U;
            out->dev_read_reqs = u64_zero();
            out->dev_write_reqs = u64_zero();
            out->dev_read_blocks = u64_zero();
            out->dev_write_blocks = u64_zero();
            return;
        }

        du->unit_num = bu->unit_num;
        strcpy(du->disk_type, bu->disk_type);
        strcpy(du->disk_model, bu->disk_model);
        strcpy(du->serial_num, bu->serial_num);
        strcpy(du->resource_name, bu->resource_name);
        du->read_reqs = (eu->read_reqs - bu->read_reqs) & U32_MASK;
        du->write_reqs = (eu->write_reqs - bu->write_reqs) & U32_MASK;
        du->read_blocks = (eu->read_blocks - bu->read_blocks) & U32_MASK;
        du->write_blocks = (eu->write_blocks - bu->write_blocks) & U32_MASK;

        u64_add_u32(&out->dev_read_reqs, du->read_reqs, &ovf);
        u64_add_u32(&out->dev_write_reqs, du->write_reqs, &ovf);
        u64_add_u32(&out->dev_read_blocks, du->read_blocks, &ovf);
        u64_add_u32(&out->dev_write_blocks, du->write_blocks, &ovf);
    }

    if (ovf) {
        out->dev_status = BMCOL_STAT_OVERFLOW;
        strcpy(out->dev_reason, "DEVICE_DELTA_OVERFLOW");
        out->dev_unit_count = 0U;
        out->dev_read_reqs = u64_zero();
        out->dev_write_reqs = u64_zero();
        out->dev_read_blocks = u64_zero();
        out->dev_write_blocks = u64_zero();
        return;
    }

    out->dev_unit_count = begin_obs->dev.unit_count;
    out->dev_status = BMCOL_STAT_OK;
    strcpy(out->dev_reason, "OK");
}

#ifndef BMCOL_NO_MAIN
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

static unsigned long state_checksum(const struct state_record *rec)
{
    const unsigned char *p = (const unsigned char *)rec;
    size_t i;
    unsigned long h = 2166136261UL;
    struct state_record copy = *rec;

    copy.checksum = 0UL;
    p = (const unsigned char *)&copy;
    for (i = 0; i < sizeof(copy); i++) {
        h ^= (unsigned long)p[i];
        h = (h * 16777619UL) & U32_MASK;
    }
    return h;
}

static int pool_selector_equal(const struct bmcol_pool_selector *a,
                               const struct bmcol_pool_selector *b)
{
    return (a->has_pool_id == b->has_pool_id &&
            a->pool_id == b->pool_id &&
            str_eq_upper(a->pool_name, b->pool_name) &&
            str_eq_upper(a->pool_sbs, b->pool_sbs) &&
            str_eq_upper(a->pool_sbslib, b->pool_sbslib));
}

static int is_ibmi_name_char(unsigned char c, int is_first)
{
    if (isalpha(c) || c == '$' || c == '#' || c == '@') {
        return 1;
    }
    if (!is_first && (isdigit(c) || c == '_' || c == '.')) {
        return 1;
    }
    return 0;
}

static int is_native_lib_file(const char *path, char *lib_out, size_t lib_sz)
{
    const char *slash;
    size_t lib_len;
    size_t file_len;
    size_t i;

    if (path == NULL || path[0] == '\0' || path[0] == '/') {
        return 0;
    }
    slash = strchr(path, '/');
    if (slash == NULL || strchr(slash + 1, '/') != NULL) {
        return 0;
    }
    lib_len = (size_t)(slash - path);
    file_len = strlen(slash + 1);
    if (lib_len == 0 || lib_len > 10 || file_len == 0 || file_len > 10 ||
        lib_len >= lib_sz) {
        return 0;
    }
    for (i = 0; i < lib_len; i++) {
        if (!is_ibmi_name_char((unsigned char)path[i], i == 0)) {
            return 0;
        }
    }
    for (i = 0; i < file_len; i++) {
        if (!is_ibmi_name_char((unsigned char)slash[1 + i], i == 0)) {
            return 0;
        }
    }
    memcpy(lib_out, path, lib_len);
    lib_out[lib_len] = '\0';
    return 1;
}

static int format_sibling_path(const char *path, const char *prefix4,
                               unsigned long tag, char *out, size_t out_sz)
{
    char lib[16];

    if (is_native_lib_file(path, lib, sizeof(lib))) {
        if (strlen(lib) + 12 >= out_sz) {
            return 0;
        }
        sprintf(out, "%s/%.4s%06lu", lib, prefix4, tag % 1000000UL);
    } else {
        if (strlen(path) + 16 >= out_sz) {
            return 0;
        }
        sprintf(out, "%s.%.4s.%06lu", path, prefix4, tag % 1000000UL);
    }
    return 1;
}

static int same_state_path(const char *cand, const char *target)
{
    char lib[16];
    if (is_native_lib_file(target, lib, sizeof(lib))) {
        return str_eq_upper(cand, target);
    }
    return (strcmp(cand, target) == 0);
}

static unsigned long sibling_seed(int has_override, unsigned long override_val)
{
    unsigned long s;

    if (has_override) {
        return override_val % 1000000UL;
    }
    s = (unsigned long)time(NULL) ^ (unsigned long)clock();
#ifndef __OS400__
    s ^= ((unsigned long)getpid() << 8);
#endif
    return s % 900000UL;
}

#ifndef __OS400__
/* Serialize publication and consumption for a given state_path via fcntl(). */
static int lock_state_path(const char *path)
{
    char lock_path[300];
    struct flock fl;
    int fd;

    if (path == NULL || strlen(path) + 6 >= sizeof(lock_path)) {
        return -1;
    }
    sprintf(lock_path, "%s.lock", path);
    fd = open(lock_path, O_RDWR | O_CREAT, 0600);
    if (fd < 0) {
        return -1;
    }
    memset(&fl, 0, sizeof(fl));
    fl.l_type = F_WRLCK;
    fl.l_whence = SEEK_SET;
    fl.l_start = 0;
    fl.l_len = 0;
    while (fcntl(fd, F_SETLKW, &fl) != 0) {
        if (errno != EINTR) {
            close(fd);
            return -1;
        }
    }
    return fd;
}

static void unlock_state_path(int fd)
{
    if (fd >= 0) {
        (void)close(fd);
    }
}
#endif

/* Single-publish BEGIN handoff: atomically acquire stage -> write once -> rename. */
static int publish_state_once(const char *path, struct state_record *rec,
                              int has_seed_ovr, unsigned long seed_ovr)
{
    char stage_path[300];
    unsigned long seed = sibling_seed(has_seed_ovr, seed_ovr);
    unsigned long attempt;

    if (path == NULL || path[0] == '\0') {
        return 0;
    }
    rec->payload_size = (unsigned long)sizeof(*rec);
    rec->checksum = state_checksum(rec);

    for (attempt = 0UL; attempt < 256UL; attempt++) {
        unsigned long tag = (seed + attempt * 997UL) % 1000000UL;

        if (!format_sibling_path(path, "BMST", tag, stage_path,
                                 sizeof(stage_path))) {
            return 0;
        }
        if (same_state_path(stage_path, path)) {
            continue;
        }
#ifndef __OS400__
        {
            int fd = open(stage_path, O_WRONLY | O_CREAT | O_EXCL, 0600);
            const unsigned char *p = (const unsigned char *)rec;
            size_t left = sizeof(*rec);
            int lock_fd;
            int ren_rc;

            if (fd < 0) {
                if (errno == EEXIST) {
                    continue;
                }
                return 0;
            }
            while (left > 0) {
                ssize_t w = write(fd, p, left);
                if (w <= 0) {
                    close(fd);
                    (void)unlink(stage_path);
                    return 0;
                }
                p += (size_t)w;
                left -= (size_t)w;
            }
            if (close(fd) != 0) {
                (void)unlink(stage_path);
                return 0;
            }
            lock_fd = lock_state_path(path);
            if (lock_fd < 0) {
                (void)unlink(stage_path);
                return 0;
            }
            ren_rc = rename(stage_path, path);
            unlock_state_path(lock_fd);
            if (ren_rc != 0) {
                (void)unlink(stage_path);
                return 0;
            }
            return 1;
        }
#else
        {
            char lib_buf[16];
            char crt_cmd[96];
            FILE *fp;
            size_t n;

            /* On OS/400 native LIB/FILE, CRTPF fails closed if object exists. */
            if (!is_native_lib_file(stage_path, lib_buf, sizeof(lib_buf))) {
                return 0;
            }
            sprintf(crt_cmd, "CRTPF FILE(%s) RCDLEN(512)", stage_path);
            if (system(crt_cmd) != 0) {
                continue;
            }
            fp = fopen(stage_path, "wb");
            if (fp == NULL) {
                (void)remove(stage_path);
                return 0;
            }
            n = fwrite(rec, 1, sizeof(*rec), fp);
            {
                int write_ok = (n == sizeof(*rec) && !ferror(fp));
                int close_ok = (fclose(fp) == 0);
                if (!write_ok || !close_ok) {
                    (void)remove(stage_path);
                    return 0;
                }
            }
            if (rename(stage_path, path) != 0) {
                (void)remove(stage_path);
                return 0;
            }
            return 1;
        }
#endif
    }
    return 0;
}

/* Read and validate state file WITHOUT modifying it; accepts zero-padded PF. */
static int validate_state_file(const char *path,
                               enum bmcol_phase expect_phase,
                               const struct bmcol_pool_selector *expect_sel,
                               struct state_record *rec)
{
    FILE *fp;
    size_t n;
    int ch;

    memset(rec, 0, sizeof(*rec));
    if (path == NULL || path[0] == '\0') {
        return 0;
    }
    fp = fopen(path, "rb");
    if (fp == NULL) {
        return 0;
    }
    n = fread(rec, 1, sizeof(*rec), fp);
    if (n != sizeof(*rec) || ferror(fp)) {
        fclose(fp);
        return 0;
    }
    /* OS/400 PF binary streams may zero-pad the final record; reject non-zero. */
    while ((ch = fgetc(fp)) != EOF) {
        if (ch != 0) {
            fclose(fp);
            return 0;
        }
    }
    if (ferror(fp)) {
        fclose(fp);
        return 0;
    }
    fclose(fp);

    if (memcmp(rec->magic, STATE_MAGIC, STATE_MAGIC_LEN) != 0 ||
        rec->iface_major != (unsigned long)BMCOL_IFACE_MAJOR ||
        rec->iface_minor != (unsigned long)BMCOL_IFACE_MINOR ||
        rec->payload_size != (unsigned long)sizeof(*rec) ||
        rec->checksum != state_checksum(rec)) {
        return 0;
    }
    if (rec->phase != expect_phase ||
        !pool_selector_equal(&rec->sel, expect_sel)) {
        return 0;
    }
    return 1;
}

/* Exclusively claim and consume a validated state file without overwriting
 * any pre-existing sibling (even write-only). On POSIX serializes against
 * BEGIN via fcntl(F_SETLKW) so END only unlinks the generation it linked.
 */
static int claim_and_consume_state(const char *path,
                                   enum bmcol_phase expect_phase,
                                   const struct bmcol_pool_selector *expect_sel,
                                   int has_seed_ovr, unsigned long seed_ovr,
                                   struct state_record *rec)
{
    char claim_path[300];
    unsigned long seed = sibling_seed(has_seed_ovr, seed_ovr);
    unsigned long attempt;
    FILE *fp;
    unsigned char zero_hdr[16];
#ifndef __OS400__
    int lock_fd = -1;
#endif

    if (!validate_state_file(path, expect_phase, expect_sel, rec)) {
        return 0;
    }
#ifndef __OS400__
    lock_fd = lock_state_path(path);
    if (lock_fd < 0) {
        return 0;
    }
    if (!validate_state_file(path, expect_phase, expect_sel, rec)) {
        unlock_state_path(lock_fd);
        return 0;
    }
#endif
    for (attempt = 0UL; attempt < 256UL; attempt++) {
        unsigned long tag = (seed + attempt * 997UL) % 1000000UL;

        if (!format_sibling_path(path, "BMCL", tag, claim_path,
                                 sizeof(claim_path))) {
#ifndef __OS400__
            unlock_state_path(lock_fd);
#endif
            return 0;
        }
        if (same_state_path(claim_path, path)) {
            continue;
        }
#ifndef __OS400__
        if (link(path, claim_path) != 0) {
            if (errno == EEXIST) {
                continue;
            }
            unlock_state_path(lock_fd);
            return 0;
        }
        if (unlink(path) != 0) {
            (void)unlink(claim_path);
            unlock_state_path(lock_fd);
            return 0;
        }
        unlock_state_path(lock_fd);
#else
        if (rename(path, claim_path) != 0) {
            continue;
        }
#endif
        if (!validate_state_file(claim_path, expect_phase, expect_sel, rec)) {
            (void)remove(claim_path);
            return 0;
        }
        fp = fopen(claim_path, "wb");
        if (fp != NULL) {
            memset(zero_hdr, 0, sizeof(zero_hdr));
            (void)fwrite(zero_hdr, 1, sizeof(zero_hdr), fp);
            (void)fclose(fp);
        }
        if (remove(claim_path) != 0) {
            return 0;
        }
        return 1;
    }
#ifndef __OS400__
    unlock_state_path(lock_fd);
#endif
    return 0;
}

static int wall_now_ms(bmcol_u64_t *out_ms)
{
    time_t now_s = time(NULL);
    bmcol_u64_t ms;

    if (now_s == (time_t)-1 || now_s < (time_t)0) {
        *out_ms = u64_zero();
        return 0;
    }
    ms = u64_from_u32((unsigned long)now_s);
    if (!u64_mul10_add(&ms, 0UL) ||
        !u64_mul10_add(&ms, 0UL) ||
        !u64_mul10_add(&ms, 0UL)) {
        *out_ms = u64_zero();
        return 0;
    }
    *out_ms = ms;
    return 1;
}

#ifdef __OS400__
static void write_be32(unsigned char *buf, size_t off, unsigned long val)
{
    buf[off] = (unsigned char)((val >> 24) & 0xFFUL);
    buf[off + 1] = (unsigned char)((val >> 16) & 0xFFUL);
    buf[off + 2] = (unsigned char)((val >> 8) & 0xFFUL);
    buf[off + 3] = (unsigned char)(val & 0xFFUL);
}

static int call_os400_qwcrssts(const char *fmt8, int reset_stats,
                               unsigned char *buf, int buf_len,
                               char *err_id, size_t err_sz)
{
    unsigned char err[16];
    char fmt_buf[8];
    char reset_buf[10];
    int len = buf_len;
    unsigned long bytes_avail;

    memset(err, 0, sizeof(err));
    write_be32(err, 0, (unsigned long)sizeof(err));
    memcpy(fmt_buf, fmt8, 8);
    if (reset_stats) {
        memcpy(reset_buf, "*YES      ", 10);
    } else {
        memcpy(reset_buf, "*NO       ", 10);
    }

    QWCRSSTS(buf, &len, fmt_buf, reset_buf, err);
    bytes_avail = read_be32(err, 4);
    if (bytes_avail != 0UL) {
        copy_trim_fixed(err, 8, 7, err_id, err_sz);
        return 0;
    }
    return 1;
}

static void capture_os400_dev(struct bmcol_dev_snap *out)
{
    memset(out, 0, sizeof(*out));
#ifdef BMCOL_ENABLE_MATRMD
    {
        static union {
            _MATRMD_Template_T align;
            unsigned char bytes[MAX_FIXTURE_SZ];
        } snap;
        char selector[8];
        volatile int ex_caught = 0;

        memset(selector, 0, sizeof(selector));
        selector[0] = 0x12;
        memset(&snap, 0, sizeof(snap));
        write_be32(snap.bytes, 0, (unsigned long)sizeof(snap.bytes));

        /* Isolate optional MI instruction so any exception preserves core output. */
#pragma exception_handler(matrmd_trap, 0, 0, _C2_MH_ESCAPE, _CTLA_HANDLE)
        _MATRMD(&snap.align, selector);
#pragma disable_handler
        if (ex_caught) {
            goto matrmd_trap;
        }
        if (0) {
        matrmd_trap:
            ex_caught = 1;
        }
        if (ex_caught) {
            out->status = BMCOL_STAT_UNAVAILABLE;
            strcpy(out->reason, BMCOL_MATRMD_EX_REASON);
            return;
        }

        /* Share the exact same production decoder as host fixtures. */
        bmcol_decode_matrmd(snap.bytes, sizeof(snap.bytes), out);
    }
#else
    out->status = BMCOL_STAT_UNAVAILABLE;
    strcpy(out->reason, "OPTIONAL_DEVICE_API_NOT_ENABLED");
#endif
}

static void capture_os400_obs(const struct bmcol_pool_selector *sel,
                              int reset_stats,
                              unsigned char *raw_buf,
                              struct bmcol_obs *obs)
{
    int uf = 0;
    bmcol_u64_t oh_u64;

    memset(obs, 0, sizeof(*obs));
    obs->clock_res_ms = DEFAULT_CLOCK_RES_MS;
    obs->ts_start_valid = wall_now_ms(&obs->ts_start_ms);

    memset(raw_buf, 0, SSTS0300_BUF_SZ);
    if (call_os400_qwcrssts("SSTS0300", reset_stats, raw_buf, SSTS0300_BUF_SZ,
                            obs->pool.err_id, sizeof(obs->pool.err_id))) {
        bmcol_decode_ssts0300(raw_buf, SSTS0300_BUF_SZ, sel, &obs->pool);
    } else {
        obs->pool.status = BMCOL_STAT_FAILED;
    }

    memset(raw_buf, 0, SSTS0200_BUF_SZ);
    if (call_os400_qwcrssts("SSTS0200", 0, raw_buf, SSTS0200_BUF_SZ,
                            obs->sys.err_id, sizeof(obs->sys.err_id))) {
        bmcol_decode_ssts0200(raw_buf, SSTS0200_BUF_SZ, &obs->sys);
    } else {
        obs->sys.status = BMCOL_STAT_FAILED;
    }

    capture_os400_dev(&obs->dev);
    obs->ts_end_valid = wall_now_ms(&obs->ts_end_ms);
    if (obs->ts_start_valid && obs->ts_end_valid &&
        u64_cmp(obs->ts_end_ms, obs->ts_start_ms) >= 0) {
        oh_u64 = u64_sub(obs->ts_end_ms, obs->ts_start_ms, &uf);
        if (!uf && oh_u64.hi == 0UL) {
            obs->collect_overhead_ms = oh_u64.lo & U32_MASK;
            obs->overhead_valid = 1;
        }
    }
}
#endif

static int parse_phase(const char *val, enum bmcol_phase *out)
{
    if (str_eq_upper(val, "SETUP")) {
        *out = BMCOL_PHASE_SETUP;
        return 1;
    }
    if (str_eq_upper(val, "TIMED_WORK")) {
        *out = BMCOL_PHASE_TIMED_WORK;
        return 1;
    }
    if (str_eq_upper(val, "VERIFICATION")) {
        *out = BMCOL_PHASE_VERIFICATION;
        return 1;
    }
    if (str_eq_upper(val, "COLLECTION_OVERHEAD")) {
        *out = BMCOL_PHASE_COLLECTION_OVERHEAD;
        return 1;
    }
    return 0;
}

static int parse_args(int argc, char *argv[], struct col_args *args)
{
    int i;

    memset(args, 0, sizeof(*args));
    args->mode = MODE_DESCRIBE;
    args->reset_on_begin = 1;
#ifndef __OS400__
    args->clock_res_ms = DEFAULT_CLOCK_RES_MS;
#endif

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
            fprintf(stderr, "BMCOL ERROR: INVALID ARG %s\n", raw);
            return 0;
        }
        copy_trim_str(raw, (size_t)(eq - raw), key, sizeof(key));
        copy_trim_str(eq + 1, strlen(eq + 1), val, sizeof(val));

        if (str_eq_upper(key, "MODE")) {
            if (str_eq_upper(val, "DESCRIBE")) {
                args->mode = MODE_DESCRIBE;
            } else if (str_eq_upper(val, "BEGIN")) {
                args->mode = MODE_BEGIN;
            } else if (str_eq_upper(val, "END")) {
                args->mode = MODE_END;
            } else if (str_eq_upper(val, "OBSERVE")) {
#ifdef __OS400__
                fprintf(stderr,
                        "BMCOL ERROR: USE MODE=BEGIN AND MODE=END ON OS/400\n");
                return 0;
#else
                args->mode = MODE_OBSERVE;
#endif
            } else {
                fprintf(stderr, "BMCOL ERROR: INVALID MODE %s\n", val);
                return 0;
            }
        } else if (str_eq_upper(key, "PHASE")) {
            if (!parse_phase(val, &args->phase)) {
                fprintf(stderr, "BMCOL ERROR: INVALID PHASE %s\n", val);
                return 0;
            }
            args->has_phase = 1;
        } else if (str_eq_upper(key, "RESET")) {
            if (str_eq_upper(val, "*YES") || str_eq_upper(val, "YES")) {
                args->reset_on_begin = 1;
            } else if (str_eq_upper(val, "*NO") || str_eq_upper(val, "NO")) {
                args->reset_on_begin = 0;
            } else {
                fprintf(stderr, "BMCOL ERROR: INVALID RESET %s\n", val);
                return 0;
            }
        } else if (str_eq_upper(key, "STATE_FILE")) {
            copy_trim_str(val, strlen(val), args->state_file,
                          sizeof(args->state_file));
        } else if (str_eq_upper(key, "BEGIN_DONE_MS")) {
            if (!parse_u64_dec(val, &args->begin_done_ms)) {
                fprintf(stderr, "BMCOL ERROR: INVALID BEGIN_DONE_MS\n");
                return 0;
            }
            args->has_begin_done_ms = 1;
        } else if (str_eq_upper(key, "POOL_ID")) {
            if (!str_eq_upper(val, "*NONE")) {
                if (!parse_u32_dec(val, &args->sel.pool_id) ||
                    args->sel.pool_id == 0UL) {
                    fprintf(stderr, "BMCOL ERROR: INVALID POOL_ID\n");
                    return 0;
                }
                args->sel.has_pool_id = 1;
            }
        } else if (str_eq_upper(key, "POOL_NAME")) {
            if (!str_eq_upper(val, "*NONE")) {
                to_upper_copy(val, args->sel.pool_name,
                              sizeof(args->sel.pool_name));
            }
        } else if (str_eq_upper(key, "POOL_SBS")) {
            if (!str_eq_upper(val, "*NONE")) {
                to_upper_copy(val, args->sel.pool_sbs,
                              sizeof(args->sel.pool_sbs));
            }
        } else if (str_eq_upper(key, "POOL_SBSLIB")) {
            if (!str_eq_upper(val, "*NONE")) {
                to_upper_copy(val, args->sel.pool_sbslib,
                              sizeof(args->sel.pool_sbslib));
            }
        }
#ifndef __OS400__
        else if (str_eq_upper(key, "BEGIN_MS")) {
            if (!parse_u64_dec(val, &args->begin_start_ms)) {
                fprintf(stderr, "BMCOL ERROR: INVALID BEGIN_MS\n");
                return 0;
            }
            args->has_begin_start_ms = 1;
        } else if (str_eq_upper(key, "BEGIN_START_MS")) {
            if (!parse_u64_dec(val, &args->begin_start_ms)) {
                fprintf(stderr, "BMCOL ERROR: INVALID BEGIN_START_MS\n");
                return 0;
            }
            args->has_begin_start_ms = 1;
        } else if (str_eq_upper(key, "BEGIN_END_MS")) {
            if (!parse_u64_dec(val, &args->begin_end_ms)) {
                fprintf(stderr, "BMCOL ERROR: INVALID BEGIN_END_MS\n");
                return 0;
            }
            args->has_begin_end_ms = 1;
        } else if (str_eq_upper(key, "END_MS")) {
            if (!parse_u64_dec(val, &args->end_end_ms)) {
                fprintf(stderr, "BMCOL ERROR: INVALID END_MS\n");
                return 0;
            }
            args->has_end_end_ms = 1;
        } else if (str_eq_upper(key, "END_START_MS")) {
            if (!parse_u64_dec(val, &args->end_start_ms)) {
                fprintf(stderr, "BMCOL ERROR: INVALID END_START_MS\n");
                return 0;
            }
            args->has_end_start_ms = 1;
        } else if (str_eq_upper(key, "END_END_MS")) {
            if (!parse_u64_dec(val, &args->end_end_ms)) {
                fprintf(stderr, "BMCOL ERROR: INVALID END_END_MS\n");
                return 0;
            }
            args->has_end_end_ms = 1;
        } else if (str_eq_upper(key, "OVERHEAD_BEGIN_MS")) {
            if (!parse_u32_dec(val, &args->overhead_begin_ms)) {
                fprintf(stderr, "BMCOL ERROR: INVALID OVERHEAD_BEGIN_MS\n");
                return 0;
            }
            args->has_overhead_begin = 1;
        } else if (str_eq_upper(key, "OVERHEAD_END_MS")) {
            if (!parse_u32_dec(val, &args->overhead_end_ms)) {
                fprintf(stderr, "BMCOL ERROR: INVALID OVERHEAD_END_MS\n");
                return 0;
            }
            args->has_overhead_end = 1;
        } else if (str_eq_upper(key, "STATE_IO_DELAY_MS")) {
            if (!parse_u32_dec(val, &args->state_io_delay_ms)) {
                fprintf(stderr, "BMCOL ERROR: INVALID STATE_IO_DELAY_MS\n");
                return 0;
            }
        } else if (str_eq_upper(key, "CLOCK_RES_MS")) {
            if (!parse_u32_dec(val, &args->clock_res_ms) ||
                args->clock_res_ms == 0UL) {
                fprintf(stderr, "BMCOL ERROR: INVALID CLOCK_RES_MS\n");
                return 0;
            }
        } else if (str_eq_upper(key, "BEGIN_PUBLISH_MS")) {
            if (!parse_u64_dec(val, &args->begin_publish_ms)) {
                fprintf(stderr, "BMCOL ERROR: INVALID BEGIN_PUBLISH_MS\n");
                return 0;
            }
            args->has_begin_publish_ms = 1;
        } else if (str_eq_upper(key, "SIBLING_SEED")) {
            if (!parse_u32_dec(val, &args->sibling_seed_val)) {
                fprintf(stderr, "BMCOL ERROR: INVALID SIBLING_SEED\n");
                return 0;
            }
            args->has_sibling_seed = 1;
        } else if (str_eq_upper(key, "CLOCK_FAIL")) {
            args->clock_fail = str_eq_upper(val, "1") ||
                               str_eq_upper(val, "YES");
        } else if (str_eq_upper(key, "SSTS0300_BEGIN_FILE")) {
            copy_trim_str(val, strlen(val), args->ssts0300_begin_file,
                          sizeof(args->ssts0300_begin_file));
        } else if (str_eq_upper(key, "SSTS0300_END_FILE")) {
            copy_trim_str(val, strlen(val), args->ssts0300_end_file,
                          sizeof(args->ssts0300_end_file));
        } else if (str_eq_upper(key, "SSTS0200_BEGIN_FILE")) {
            copy_trim_str(val, strlen(val), args->ssts0200_begin_file,
                          sizeof(args->ssts0200_begin_file));
        } else if (str_eq_upper(key, "SSTS0200_END_FILE")) {
            copy_trim_str(val, strlen(val), args->ssts0200_end_file,
                          sizeof(args->ssts0200_end_file));
        } else if (str_eq_upper(key, "MATRMD_BEGIN_FILE")) {
            copy_trim_str(val, strlen(val), args->matrmd_begin_file,
                          sizeof(args->matrmd_begin_file));
        } else if (str_eq_upper(key, "MATRMD_END_FILE")) {
            copy_trim_str(val, strlen(val), args->matrmd_end_file,
                          sizeof(args->matrmd_end_file));
        } else if (str_eq_upper(key, "SSTS0300_BEGIN_ERR")) {
            to_upper_copy(val, args->ssts0300_begin_err,
                          sizeof(args->ssts0300_begin_err));
        } else if (str_eq_upper(key, "SSTS0300_END_ERR")) {
            to_upper_copy(val, args->ssts0300_end_err,
                          sizeof(args->ssts0300_end_err));
        } else if (str_eq_upper(key, "SSTS0200_BEGIN_ERR")) {
            to_upper_copy(val, args->ssts0200_begin_err,
                          sizeof(args->ssts0200_begin_err));
        } else if (str_eq_upper(key, "SSTS0200_END_ERR")) {
            to_upper_copy(val, args->ssts0200_end_err,
                          sizeof(args->ssts0200_end_err));
        } else if (str_eq_upper(key, "MATRMD_UNAVAIL")) {
            args->matrmd_unavail = str_eq_upper(val, "1") ||
                                   str_eq_upper(val, "YES");
        } else if (str_eq_upper(key, "MATRMD_UNSUPPORTED")) {
            args->matrmd_unsupported = str_eq_upper(val, "1") ||
                                       str_eq_upper(val, "YES");
        } else if (str_eq_upper(key, "MATRMD_RUNTIME_ERR")) {
            to_upper_copy(val, args->matrmd_runtime_err,
                          sizeof(args->matrmd_runtime_err));
        } else if (str_eq_upper(key, "MATRMD_BEGIN_RUNTIME_ERR")) {
            to_upper_copy(val, args->matrmd_begin_runtime_err,
                          sizeof(args->matrmd_begin_runtime_err));
        } else if (str_eq_upper(key, "MATRMD_END_RUNTIME_ERR")) {
            to_upper_copy(val, args->matrmd_end_runtime_err,
                          sizeof(args->matrmd_end_runtime_err));
        }
#endif
        else {
            fprintf(stderr, "BMCOL ERROR: UNKNOWN ARG %s\n", key);
            return 0;
        }
    }

    if ((args->mode == MODE_OBSERVE || args->mode == MODE_BEGIN ||
         args->mode == MODE_END) && !args->has_phase) {
        fprintf(stderr, "BMCOL ERROR: PHASE IS REQUIRED\n");
        return 0;
    }
    if ((args->mode == MODE_BEGIN || args->mode == MODE_END) &&
        args->state_file[0] == '\0') {
        fprintf(stderr, "BMCOL ERROR: STATE_FILE IS REQUIRED FOR BEGIN/END\n");
        return 0;
    }
    return 1;
}

#ifndef __OS400__
static void load_host_obs(const struct col_args *args, int is_end,
                          unsigned char *raw_buf, struct bmcol_obs *obs)
{
    size_t raw_len = 0;
    const char *s3_file = is_end ? args->ssts0300_end_file
                                 : args->ssts0300_begin_file;
    const char *s3_err = is_end ? args->ssts0300_end_err
                                : args->ssts0300_begin_err;
    const char *s2_file = is_end ? args->ssts0200_end_file
                                 : args->ssts0200_begin_file;
    const char *s2_err = is_end ? args->ssts0200_end_err
                                : args->ssts0200_begin_err;
    const char *md_file = is_end ? args->matrmd_end_file
                                 : args->matrmd_begin_file;

    memset(obs, 0, sizeof(*obs));
    obs->clock_res_ms = args->clock_res_ms;
    obs->pool.status = BMCOL_STAT_UNAVAILABLE;
    obs->sys.status = BMCOL_STAT_UNAVAILABLE;
    obs->dev.status = BMCOL_STAT_UNAVAILABLE;

    if (args->clock_fail) {
        obs->ts_start_valid = 0;
        obs->ts_end_valid = 0;
        obs->overhead_valid = 0;
    } else if (!is_end) {
        if (args->has_begin_start_ms) {
            obs->ts_start_valid = 1;
            obs->ts_start_ms = args->begin_start_ms;
            if (args->has_begin_end_ms) {
                int uf = 0;
                obs->ts_end_valid = 1;
                obs->ts_end_ms = args->begin_end_ms;
                if (u64_cmp(obs->ts_end_ms, obs->ts_start_ms) >= 0) {
                    bmcol_u64_t diff = u64_sub(obs->ts_end_ms,
                                               obs->ts_start_ms, &uf);
                    if (!uf && diff.hi == 0UL) {
                        obs->collect_overhead_ms = diff.lo & U32_MASK;
                        obs->overhead_valid = 1;
                    }
                }
            } else {
                obs->ts_end_valid = 1;
                obs->ts_end_ms = args->begin_start_ms;
                obs->collect_overhead_ms = args->has_overhead_begin
                                           ? args->overhead_begin_ms : 0UL;
                obs->overhead_valid = 1;
            }
        } else {
            obs->ts_start_valid = wall_now_ms(&obs->ts_start_ms);
            obs->ts_end_valid = obs->ts_start_valid;
            obs->ts_end_ms = obs->ts_start_ms;
            obs->overhead_valid = obs->ts_start_valid;
            obs->collect_overhead_ms = 0UL;
        }
    } else {
        if (args->has_end_end_ms) {
            obs->ts_end_valid = 1;
            obs->ts_end_ms = args->end_end_ms;
            if (args->has_end_start_ms) {
                int uf = 0;
                obs->ts_start_valid = 1;
                obs->ts_start_ms = args->end_start_ms;
                if (u64_cmp(obs->ts_end_ms, obs->ts_start_ms) >= 0) {
                    bmcol_u64_t diff = u64_sub(obs->ts_end_ms,
                                               obs->ts_start_ms, &uf);
                    if (!uf && diff.hi == 0UL) {
                        obs->collect_overhead_ms = diff.lo & U32_MASK;
                        obs->overhead_valid = 1;
                    }
                }
            } else {
                obs->ts_start_valid = 1;
                obs->ts_start_ms = args->end_end_ms;
                obs->collect_overhead_ms = args->has_overhead_end
                                           ? args->overhead_end_ms : 0UL;
                obs->overhead_valid = 1;
            }
        } else {
            obs->ts_start_valid = wall_now_ms(&obs->ts_start_ms);
            obs->ts_end_valid = obs->ts_start_valid;
            obs->ts_end_ms = obs->ts_start_ms;
            obs->overhead_valid = obs->ts_start_valid;
            obs->collect_overhead_ms = 0UL;
        }
    }

    /* Include simulated state I/O delay inside capture overhead, never net work. */
    if (!args->clock_fail && args->state_io_delay_ms > 0UL &&
        obs->ts_start_valid && obs->ts_end_valid &&
        u64_cmp(obs->ts_end_ms, obs->ts_start_ms) >= 0) {
        int ovf = 0;
        u64_add_u32(&obs->ts_end_ms, args->state_io_delay_ms, &ovf);
        if (ovf) {
            obs->ts_end_valid = 0;
            obs->overhead_valid = 0;
        } else if (obs->overhead_valid) {
            if (args->state_io_delay_ms <=
                (U32_MASK - obs->collect_overhead_ms)) {
                obs->collect_overhead_ms += args->state_io_delay_ms;
            } else {
                obs->overhead_valid = 0;
            }
        }
    }

    if (s3_err[0] != '\0') {
        obs->pool.status = BMCOL_STAT_FAILED;
        copy_trim_str(s3_err, 11, obs->pool.err_id, sizeof(obs->pool.err_id));
    } else if (s3_file[0] != '\0') {
        if (load_fixture_file(s3_file, raw_buf, MAX_FIXTURE_SZ, &raw_len)) {
            bmcol_decode_ssts0300(raw_buf, raw_len, &args->sel, &obs->pool);
        } else {
            obs->pool.status = BMCOL_STAT_FAILED;
        }
    }

    if (s2_err[0] != '\0') {
        obs->sys.status = BMCOL_STAT_FAILED;
        copy_trim_str(s2_err, 11, obs->sys.err_id, sizeof(obs->sys.err_id));
    } else if (s2_file[0] != '\0') {
        if (load_fixture_file(s2_file, raw_buf, MAX_FIXTURE_SZ, &raw_len)) {
            bmcol_decode_ssts0200(raw_buf, raw_len, &obs->sys);
        } else {
            obs->sys.status = BMCOL_STAT_FAILED;
        }
    }

    if (args->matrmd_runtime_err[0] != '\0' ||
        (!is_end && args->matrmd_begin_runtime_err[0] != '\0') ||
        (is_end && args->matrmd_end_runtime_err[0] != '\0')) {
        obs->dev.status = BMCOL_STAT_UNAVAILABLE;
        strcpy(obs->dev.reason, BMCOL_MATRMD_EX_REASON);
    } else if (args->matrmd_unsupported) {
        obs->dev.status = BMCOL_STAT_UNSUPPORTED;
        strcpy(obs->dev.reason, "OPTIONAL_DEVICE_API_UNSUPPORTED");
    } else if (args->matrmd_unavail || md_file[0] == '\0') {
        obs->dev.status = BMCOL_STAT_UNAVAILABLE;
        strcpy(obs->dev.reason, "OPTIONAL_DEVICE_API_UNAVAILABLE");
    } else if (load_fixture_file(md_file, raw_buf, MAX_FIXTURE_SZ, &raw_len)) {
        bmcol_decode_matrmd(raw_buf, raw_len, &obs->dev);
    } else {
        obs->dev.status = BMCOL_STAT_FAILED;
        strcpy(obs->dev.reason, "MATRMD_FIXTURE_READ_ERR");
    }
}
#endif

static void emit_interface_meta(enum bmcol_status pool_avail,
                                enum bmcol_status sys_avail,
                                int sys_ext_trunc,
                                enum bmcol_status dev_avail,
                                const char *dev_reason,
                                unsigned long clock_res_ms)
{
    printf("BENCH_VER=%s\n", BMCOL_BENCH_VER);
    printf("COLLECTOR_IFACE_VER=%s\n", BMCOL_IFACE_VER);
    printf("INPUT_MODE=%s\n", INPUT_MODE_TAG);
    printf("COL_CLOCK_SOURCE=%s\n", CLOCK_SRC_TAG);
    printf("COL_CLOCK_RESOLUTION_MS=%lu\n",
           clock_res_ms > 0UL ? clock_res_ms : DEFAULT_CLOCK_RES_MS);

    printf("COL_POOL_AVAIL=%s\n", bmcol_status_str(pool_avail));
    printf("COL_POOL_SOURCE=%s\n", SRC_POOL);
    printf("COL_POOL_UNITS=%s\n", COL_POOL_UNITS);
    printf("COL_POOL_RESOLUTION=%s\n", COL_POOL_RES);
    printf("COL_POOL_SCOPE=%s\n", bmcol_scope_str(BMCOL_SCOPE_POOL));
    printf("COL_POOL_ATTRIBUTION=%s\n", COL_POOL_ATTR);

    printf("COL_SYS_AVAIL=%s\n", bmcol_status_str(sys_avail));
    printf("COL_SYS_EXT_TRUNCATED=%s\n", sys_ext_trunc ? "YES" : "NO");
    printf("COL_SYS_SOURCE=%s\n", SRC_SYS);
    printf("COL_SYS_UNITS=%s\n", COL_SYS_UNITS);
    printf("COL_SYS_RESOLUTION=%s\n", COL_SYS_RES);
    printf("COL_SYS_SCOPE=%s\n", bmcol_scope_str(BMCOL_SCOPE_SYSTEM_WIDE));
    printf("COL_SYS_ATTRIBUTION=%s\n", COL_SYS_ATTR);

    printf("COL_DEV_AVAIL=%s\n", bmcol_status_str(dev_avail));
    printf("COL_DEV_SOURCE=%s\n", SRC_DEV);
    printf("COL_DEV_UNITS=%s\n", COL_DEV_UNITS);
    printf("COL_DEV_RESOLUTION=%s\n", COL_DEV_RES);
    printf("COL_DEV_SCOPE=%s\n", bmcol_scope_str(BMCOL_SCOPE_SYSTEM_WIDE));
    printf("COL_DEV_ATTRIBUTION=%s\n", COL_DEV_ATTR);
    printf("COL_DEV_IDLE_SUBTRACTION=FORBIDDEN\n");
    if (dev_reason != NULL && dev_reason[0] != '\0') {
        printf("COL_DEV_REASON=%s\n", dev_reason);
    }
}

static int emit_interval_report(const struct bmcol_interval *iv)
{
    char dec_buf[32];
    char rate_buf[32];
    const char *overall = "OK";
    int exit_rc = 0;
    unsigned int i;

    if (iv->interval_status != BMCOL_STAT_OK ||
        iv->pool_status != BMCOL_STAT_OK) {
        overall = "FAILED";
        exit_rc = EXIT_FAILURE;
    } else if (strcmp(iv->dev_reason, BMCOL_MATRMD_EX_REASON) == 0 ||
               iv->sys_status != BMCOL_STAT_OK ||
               iv->sys_pool_status != BMCOL_STAT_OK ||
               (iv->dev_status != BMCOL_STAT_OK &&
                iv->dev_status != BMCOL_STAT_UNAVAILABLE &&
                iv->dev_status != BMCOL_STAT_UNSUPPORTED)) {
        overall = "DEGRADED";
        exit_rc = 0;
    } else {
        overall = "OK";
        exit_rc = 0;
    }

    printf("COLLECTOR_STATUS=%s\n", overall);
    printf("PHASE=%s\n", bmcol_phase_str(iv->phase));
    printf("INTERVAL_STATUS=%s\n", delta_status_str(iv->interval_status));

    if (iv->interval_status == BMCOL_STAT_OK) {
        u64_to_dec(iv->elapsed_ms, dec_buf, sizeof(dec_buf));
        printf("PHASE_ELAPSED_MS=%s\n", dec_buf);
        if (iv->overhead_valid) {
            printf("PHASE_COLLECTION_OVERHEAD_MS=%lu\n",
                   iv->collect_overhead_ms);
            printf("PHASE_COLLECTION_OVERHEAD_NOTE=%s\n",
                   iv->overhead_below_res ? "BELOW_CLOCK_RESOLUTION"
                                          : "MEASURED");
            printf("OVERHEAD_EXCEEDS_INTERVAL=%s\n",
                   iv->overhead_exceeds_interval ? "YES" : "NO");
        } else {
            printf("PHASE_COLLECTION_OVERHEAD_MS=UNAVAILABLE\n");
            printf("PHASE_COLLECTION_OVERHEAD_NOTE=UNAVAILABLE\n");
            printf("OVERHEAD_EXCEEDS_INTERVAL=UNKNOWN\n");
        }
        if (iv->net_work_valid) {
            u64_to_dec(iv->net_work_ms, dec_buf, sizeof(dec_buf));
            printf("PHASE_NET_WORK_MS=%s\n", dec_buf);
        } else {
            printf("PHASE_NET_WORK_MS=UNAVAILABLE\n");
        }
    } else {
        printf("PHASE_ELAPSED_MS=INVALID\n");
        printf("PHASE_COLLECTION_OVERHEAD_MS=UNAVAILABLE\n");
        printf("PHASE_COLLECTION_OVERHEAD_NOTE=UNAVAILABLE\n");
        printf("PHASE_NET_WORK_MS=UNAVAILABLE\n");
        printf("OVERHEAD_EXCEEDS_INTERVAL=UNKNOWN\n");
    }

    /* Pool paging section. */
    printf("POOL_DELTA_STATUS=%s\n", delta_status_str(iv->pool_status));
    printf("POOL_SCOPE=%s\n", bmcol_scope_str(BMCOL_SCOPE_POOL));
    if (iv->pool_status == BMCOL_STAT_OK) {
        printf("POOL_RATE_WINDOW=%s\n",
               iv->pool_reset_aligned ? "PHASE_RESET_ALIGNED"
                                      : "SINCE_RESET_ONLY");
        printf("POOL_ID=%lu\n", iv->pool_end.pool_id);
        printf("POOL_NAME=%s\n",
               iv->pool_end.pool_name[0] ? iv->pool_end.pool_name : "NONE");
        printf("POOL_SBS=%s\n",
               iv->pool_end.sbs_name[0] ? iv->pool_end.sbs_name : "NONE");
        printf("POOL_SBSLIB=%s\n",
               iv->pool_end.sbs_lib[0] ? iv->pool_end.sbs_lib : "NONE");
        printf("POOL_CONFIG_CHANGED=%s\n",
               iv->pool_config_changed ? "YES" : "NO");
        printf("POOL_SSTS_ELAPSED_BEGIN_SEC=%lu\n", iv->pool_elapsed_begin_sec);
        printf("POOL_SSTS_ELAPSED_END_SEC=%lu\n", iv->pool_elapsed_end_sec);
        printf("POOL_SSTS_ELAPSED_DELTA_SEC=%lu\n", iv->pool_elapsed_delta_sec);
        if (iv->pool_phase_rates_valid) {
            printf("POOL_DB_FAULTS_SEC=%lu.%lu\n",
                   iv->pool_db_fault_tenths / 10UL,
                   iv->pool_db_fault_tenths % 10UL);
            printf("POOL_DB_PAGES_SEC=%lu.%lu\n",
                   iv->pool_db_pages_tenths / 10UL,
                   iv->pool_db_pages_tenths % 10UL);
            printf("POOL_NONDB_FAULTS_SEC=%lu.%lu\n",
                   iv->pool_nondb_fault_tenths / 10UL,
                   iv->pool_nondb_fault_tenths % 10UL);
            printf("POOL_NONDB_PAGES_SEC=%lu.%lu\n",
                   iv->pool_nondb_pages_tenths / 10UL,
                   iv->pool_nondb_pages_tenths % 10UL);
        } else {
            if (!iv->pool_reset_aligned) {
                printf("POOL_PHASE_RATE_REASON=NON_RESET_QUANTIZED\n");
            }
            printf("POOL_DB_FAULTS_SEC=UNAVAILABLE\n");
            printf("POOL_DB_PAGES_SEC=UNAVAILABLE\n");
            printf("POOL_NONDB_FAULTS_SEC=UNAVAILABLE\n");
            printf("POOL_NONDB_PAGES_SEC=UNAVAILABLE\n");
        }
        if (iv->pool_end.rates_valid) {
            printf("POOL_DB_FAULTS_SINCE_RESET_SEC=%lu.%lu\n",
                   iv->pool_end.db_fault_tenths / 10UL,
                   iv->pool_end.db_fault_tenths % 10UL);
        }
        printf("SYS_POOL_SUM_STATUS=%s\n",
               delta_status_str(iv->sys_pool_status));
        printf("SYS_POOL_SUM_SCOPE=%s\n",
               bmcol_scope_str(BMCOL_SCOPE_SYSTEM_WIDE));
        if (iv->sys_pool_reason[0] != '\0') {
            printf("SYS_POOL_SUM_REASON=%s\n", iv->sys_pool_reason);
        }
        if (iv->sys_pool_status == BMCOL_STAT_OK &&
            iv->sys_pool_phase_rates_valid) {
            u64_tenths_to_str(iv->sys_db_fault_tenths, rate_buf,
                              sizeof(rate_buf));
            printf("SYS_DB_FAULTS_SEC=%s\n", rate_buf);
            u64_tenths_to_str(iv->sys_nondb_fault_tenths, rate_buf,
                              sizeof(rate_buf));
            printf("SYS_NONDB_FAULTS_SEC=%s\n", rate_buf);
        } else {
            printf("SYS_DB_FAULTS_SEC=UNAVAILABLE\n");
            printf("SYS_NONDB_FAULTS_SEC=UNAVAILABLE\n");
        }
    } else {
        printf("POOL_DB_FAULTS_SEC=UNAVAILABLE\n");
        printf("POOL_DB_PAGES_SEC=UNAVAILABLE\n");
        printf("POOL_NONDB_FAULTS_SEC=UNAVAILABLE\n");
        printf("POOL_NONDB_PAGES_SEC=UNAVAILABLE\n");
        printf("SYS_POOL_SUM_STATUS=%s\n",
               delta_status_str(iv->sys_pool_status));
        printf("SYS_DB_FAULTS_SEC=UNAVAILABLE\n");
        printf("SYS_NONDB_FAULTS_SEC=UNAVAILABLE\n");
    }

    /* System CPU section. */
    printf("SYS_DELTA_STATUS=%s\n", delta_status_str(iv->sys_status));
    printf("SYS_SCOPE=%s\n", bmcol_scope_str(BMCOL_SCOPE_SYSTEM_WIDE));
    printf("SYS_EXT_TRUNCATED=%s\n", iv->sys_ext_truncated ? "YES" : "NO");
    if (iv->sys_status == BMCOL_STAT_OK) {
        printf("SYS_RATE_WINDOW=%s\n",
               iv->sys_reset_aligned ? "PHASE_RESET_ALIGNED"
                                     : "SINCE_RESET_ONLY");
        printf("SYS_SSTS_ELAPSED_BEGIN_SEC=%lu\n", iv->sys_elapsed_begin_sec);
        printf("SYS_SSTS_ELAPSED_END_SEC=%lu\n", iv->sys_elapsed_end_sec);
        printf("SYS_SSTS_ELAPSED_DELTA_SEC=%lu\n", iv->sys_elapsed_delta_sec);
        if (iv->sys_phase_cpu_valid) {
            printf("SYS_CPU_PCT=%lu.%lu\n",
                   iv->sys_cpu_pct_tenths / 10UL,
                   iv->sys_cpu_pct_tenths % 10UL);
        } else {
            if (!iv->sys_reset_aligned) {
                printf("SYS_PHASE_RATE_REASON=NON_RESET_QUANTIZED\n");
            }
            printf("SYS_CPU_PCT=UNAVAILABLE\n");
        }
        if (iv->sys_end.cpu_pct_avail) {
            printf("SYS_CPU_SINCE_RESET_PCT=%lu.%lu\n",
                   iv->sys_end.cpu_pct_tenths / 10UL,
                   iv->sys_end.cpu_pct_tenths % 10UL);
        }
    } else {
        printf("SYS_CPU_PCT=UNAVAILABLE\n");
    }

    /* Optional system-wide device evidence section. */
    printf("DEV_DELTA_STATUS=%s\n", delta_status_str(iv->dev_status));
    printf("DEV_SCOPE=%s\n", bmcol_scope_str(BMCOL_SCOPE_SYSTEM_WIDE));
    printf("DEV_ATTRIBUTION=%s\n", COL_DEV_ATTR);
    printf("DEV_IDLE_SUBTRACTION=FORBIDDEN\n");
    printf("DEV_UNALLOC_SKIPPED=%u\n", iv->dev_unalloc_skipped);
    printf("DEV_MULTIPATH_SKIPPED=%u\n", iv->dev_multipath_skipped);
    if (iv->dev_reason[0] != '\0') {
        printf("DEV_STATUS_REASON=%s\n", iv->dev_reason);
    }
    if (iv->dev_status == BMCOL_STAT_OK) {
        printf("DEV_UNIT_COUNT=%u\n", iv->dev_unit_count);
        u64_to_dec(iv->dev_read_reqs, dec_buf, sizeof(dec_buf));
        printf("DEV_READ_REQS=%s\n", dec_buf);
        u64_to_dec(iv->dev_write_reqs, dec_buf, sizeof(dec_buf));
        printf("DEV_WRITE_REQS=%s\n", dec_buf);
        u64_to_dec(iv->dev_read_blocks, dec_buf, sizeof(dec_buf));
        printf("DEV_READ_BLOCKS=%s\n", dec_buf);
        u64_to_dec(iv->dev_write_blocks, dec_buf, sizeof(dec_buf));
        printf("DEV_WRITE_BLOCKS=%s\n", dec_buf);
        for (i = 0U; i < iv->dev_unit_count; i++) {
            const struct bmcol_dev_unit_delta *du = &iv->dev_units[i];
            printf("DEV_UNIT_%u=UNIT:%u TYPE:%s MDL:%s SER:%s RES:%s "
                   "RREQ:%lu WREQ:%lu RBLK:%lu WBLK:%lu\n",
                   i, du->unit_num, du->disk_type,
                   du->disk_model[0] ? du->disk_model : "NONE",
                   du->serial_num[0] ? du->serial_num : "NONE",
                   du->resource_name[0] ? du->resource_name : "NONE",
                   du->read_reqs, du->write_reqs,
                   du->read_blocks, du->write_blocks);
        }
    } else {
        printf("DEV_UNIT_COUNT=UNAVAILABLE\n");
        printf("DEV_READ_REQS=UNAVAILABLE\n");
        printf("DEV_WRITE_REQS=UNAVAILABLE\n");
        printf("DEV_READ_BLOCKS=UNAVAILABLE\n");
        printf("DEV_WRITE_BLOCKS=UNAVAILABLE\n");
    }

    return exit_rc;
}

int main(int argc, char *argv[])
{
    struct col_args args;
    unsigned char *raw_buf = NULL;
    struct bmcol_obs begin_obs;
    struct bmcol_obs end_obs;
    struct bmcol_interval iv;
    struct state_record st_rec;
    int exit_rc = 0;

    if (!parse_args(argc, argv, &args)) {
        return fail_exit();
    }

    raw_buf = (unsigned char *)malloc(MAX_FIXTURE_SZ);
    if (raw_buf == NULL) {
        fprintf(stderr, "BMCOL ERROR: OUT OF MEMORY\n");
        return fail_exit();
    }

    memset(&begin_obs, 0, sizeof(begin_obs));
    memset(&end_obs, 0, sizeof(end_obs));
    begin_obs.pool.status = BMCOL_STAT_UNAVAILABLE;
    begin_obs.sys.status = BMCOL_STAT_UNAVAILABLE;
    begin_obs.dev.status = BMCOL_STAT_UNAVAILABLE;
    end_obs.pool.status = BMCOL_STAT_UNAVAILABLE;
    end_obs.sys.status = BMCOL_STAT_UNAVAILABLE;
    end_obs.dev.status = BMCOL_STAT_UNAVAILABLE;

    if (args.mode == MODE_DESCRIBE) {
#ifdef __OS400__
        capture_os400_obs(&args.sel, 0, raw_buf, &begin_obs);
        emit_interface_meta(begin_obs.pool.status, begin_obs.sys.status,
                            begin_obs.sys.ext_truncated,
                            begin_obs.dev.status, begin_obs.dev.reason,
                            begin_obs.clock_res_ms);
        if (begin_obs.pool.status != BMCOL_STAT_OK) {
            printf("COLLECTOR_STATUS=FAILED\n");
            exit_rc = EXIT_FAILURE;
        } else if (strcmp(begin_obs.dev.reason, BMCOL_MATRMD_EX_REASON) == 0) {
            printf("COLLECTOR_STATUS=DEGRADED\n");
            exit_rc = 0;
        } else {
            printf("COLLECTOR_STATUS=OK\n");
            exit_rc = 0;
        }
#else
        int pool_supplied = (args.ssts0300_begin_file[0] != '\0' ||
                             args.ssts0300_begin_err[0] != '\0');
        load_host_obs(&args, 0, raw_buf, &begin_obs);
        emit_interface_meta(begin_obs.pool.status, begin_obs.sys.status,
                            begin_obs.sys.ext_truncated,
                            begin_obs.dev.status, begin_obs.dev.reason,
                            begin_obs.clock_res_ms);
        if (pool_supplied && begin_obs.pool.status != BMCOL_STAT_OK) {
            printf("COLLECTOR_STATUS=FAILED\n");
            exit_rc = EXIT_FAILURE;
        } else if (strcmp(begin_obs.dev.reason, BMCOL_MATRMD_EX_REASON) == 0) {
            printf("COLLECTOR_STATUS=DEGRADED\n");
            exit_rc = 0;
        } else {
            printf("COLLECTOR_STATUS=OK\n");
            exit_rc = 0;
        }
#endif
        free(raw_buf);
        if (fflush(stdout) == EOF || ferror(stdout)) {
            abort();
        }
        if (exit_rc != 0) {
            return fail_exit();
        }
        return 0;
    }

    if (args.mode == MODE_BEGIN) {
#ifdef __OS400__
        capture_os400_obs(&args.sel, args.reset_on_begin, raw_buf, &begin_obs);
#else
        load_host_obs(&args, 0, raw_buf, &begin_obs);
#endif
        free(raw_buf);
        raw_buf = NULL;
        if (begin_obs.pool.status != BMCOL_STAT_OK ||
            !begin_obs.ts_start_valid || !begin_obs.ts_end_valid ||
            u64_cmp(begin_obs.ts_end_ms, begin_obs.ts_start_ms) < 0) {
            printf("COLLECTOR_MODE=BEGIN\n");
            printf("PHASE=%s\n", bmcol_phase_str(args.phase));
            printf("COLLECTOR_STATUS=FAILED\n");
            if (fflush(stdout) == EOF || ferror(stdout)) {
                abort();
            }
            return fail_exit();
        }
        memset(&st_rec, 0, sizeof(st_rec));
        memcpy(st_rec.magic, STATE_MAGIC, STATE_MAGIC_LEN);
        st_rec.iface_major = (unsigned long)BMCOL_IFACE_MAJOR;
        st_rec.iface_minor = (unsigned long)BMCOL_IFACE_MINOR;
        st_rec.phase = args.phase;
        st_rec.sel = args.sel;
        st_rec.obs = begin_obs;
        if (!publish_state_once(args.state_file, &st_rec,
#ifndef __OS400__
                                args.has_sibling_seed, args.sibling_seed_val
#else
                                0, 0UL
#endif
                                )) {
            fprintf(stderr, "BMCOL ERROR: UNABLE TO PUBLISH STATE_FILE\n");
            printf("COLLECTOR_MODE=BEGIN\n");
            printf("PHASE=%s\n", bmcol_phase_str(args.phase));
            printf("COLLECTOR_STATUS=FAILED\n");
            if (fflush(stdout) == EOF || ferror(stdout)) {
                abort();
            }
            return fail_exit();
        }
        /* Sample workload-start boundary strictly AFTER state publication. */
        {
            bmcol_u64_t pub_ms;
            char pub_buf[32];
            int pub_ok;
#ifdef __OS400__
            pub_ok = wall_now_ms(&pub_ms);
#else
            if (args.has_begin_publish_ms) {
                pub_ms = args.begin_publish_ms;
                pub_ok = 1;
            } else if (!args.has_begin_start_ms) {
                pub_ok = wall_now_ms(&pub_ms);
            } else {
                pub_ms = st_rec.obs.ts_end_ms;
                pub_ok = st_rec.obs.ts_end_valid;
            }
#endif
            printf("BENCH_VER=%s\n", BMCOL_BENCH_VER);
            printf("COLLECTOR_IFACE_VER=%s\n", BMCOL_IFACE_VER);
            printf("COLLECTOR_MODE=BEGIN\n");
            printf("PHASE=%s\n", bmcol_phase_str(args.phase));
            printf("RESET_APPLIED=%s\n", args.reset_on_begin ? "YES" : "NO");
            if (pub_ok) {
                u64_to_dec(pub_ms, pub_buf, sizeof(pub_buf));
                printf("BEGIN_PUBLISHED_MS=%s\n", pub_buf);
            } else {
                printf("BEGIN_PUBLISHED_MS=UNAVAILABLE\n");
            }
            printf("COLLECTOR_STATUS=OK\n");
        }
        if (fflush(stdout) == EOF || ferror(stdout)) {
            abort();
        }
        return 0;
    }

    if (args.mode == MODE_END) {
#ifdef __OS400__
        bmcol_u64_t end_t0;
        int end_t0_valid = wall_now_ms(&end_t0);
        if (!claim_and_consume_state(args.state_file, args.phase, &args.sel,
                                     0, 0UL, &st_rec)) {
            free(raw_buf);
            fprintf(stderr, "BMCOL ERROR: MISSING OR INVALID BEGIN STATE\n");
            printf("COLLECTOR_MODE=END\n");
            printf("PHASE=%s\n", bmcol_phase_str(args.phase));
            printf("COLLECTOR_STATUS=FAILED\n");
            if (fflush(stdout) == EOF || ferror(stdout)) {
                abort();
            }
            return fail_exit();
        }
        begin_obs = st_rec.obs;
        if (args.has_begin_done_ms) {
            if (begin_obs.ts_start_valid && begin_obs.ts_end_valid &&
                u64_cmp(begin_obs.ts_end_ms, begin_obs.ts_start_ms) >= 0 &&
                u64_cmp(args.begin_done_ms, begin_obs.ts_end_ms) >= 0) {
                int uf = 0;
                bmcol_u64_t oh = u64_sub(args.begin_done_ms,
                                         begin_obs.ts_start_ms, &uf);
                begin_obs.ts_end_valid = 1;
                begin_obs.ts_end_ms = args.begin_done_ms;
                if (!uf && oh.hi == 0UL) {
                    begin_obs.collect_overhead_ms = oh.lo & U32_MASK;
                    begin_obs.overhead_valid = 1;
                } else {
                    begin_obs.overhead_valid = 0;
                }
            } else {
                begin_obs.ts_end_valid = 0;
                begin_obs.overhead_valid = 0;
            }
        } else {
            /* Without post-publication boundary, withhold unmeasured net work. */
            begin_obs.overhead_valid = 0;
        }
        capture_os400_obs(&args.sel, 0, raw_buf, &end_obs);
        /* Anchor end capture start before state-file I/O so it is in overhead. */
        if (end_t0_valid && end_obs.ts_end_valid &&
            u64_cmp(end_obs.ts_end_ms, end_t0) >= 0) {
            int uf = 0;
            bmcol_u64_t oh = u64_sub(end_obs.ts_end_ms, end_t0, &uf);
            end_obs.ts_start_valid = 1;
            end_obs.ts_start_ms = end_t0;
            if (!uf && oh.hi == 0UL) {
                end_obs.collect_overhead_ms = oh.lo & U32_MASK;
                end_obs.overhead_valid = 1;
            }
        }
#else
        {
            bmcol_u64_t end_t0;
            int end_t0_valid = wall_now_ms(&end_t0);
            if (!claim_and_consume_state(args.state_file, args.phase, &args.sel,
                                         args.has_sibling_seed,
                                         args.sibling_seed_val, &st_rec)) {
                free(raw_buf);
                fprintf(stderr, "BMCOL ERROR: MISSING OR INVALID BEGIN STATE\n");
                printf("COLLECTOR_MODE=END\n");
                printf("PHASE=%s\n", bmcol_phase_str(args.phase));
                printf("COLLECTOR_STATUS=FAILED\n");
                if (fflush(stdout) == EOF || ferror(stdout)) {
                    abort();
                }
                return fail_exit();
            }
            begin_obs = st_rec.obs;
            if (args.has_begin_done_ms) {
                if (begin_obs.ts_start_valid && begin_obs.ts_end_valid &&
                    u64_cmp(begin_obs.ts_end_ms, begin_obs.ts_start_ms) >= 0 &&
                    u64_cmp(args.begin_done_ms, begin_obs.ts_end_ms) >= 0) {
                    int uf = 0;
                    bmcol_u64_t oh = u64_sub(args.begin_done_ms,
                                             begin_obs.ts_start_ms, &uf);
                    begin_obs.ts_end_valid = 1;
                    begin_obs.ts_end_ms = args.begin_done_ms;
                    if (!uf && oh.hi == 0UL) {
                        begin_obs.collect_overhead_ms = oh.lo & U32_MASK;
                        begin_obs.overhead_valid = 1;
                    } else {
                        begin_obs.overhead_valid = 0;
                    }
                } else {
                    begin_obs.ts_end_valid = 0;
                    begin_obs.overhead_valid = 0;
                }
            } else {
                /* Without post-publication boundary, withhold unmeasured net work. */
                begin_obs.overhead_valid = 0;
            }
            load_host_obs(&args, 1, raw_buf, &end_obs);
            /* For host wall-clock runs, outer pre-claim/post-capture samples are
             * authoritative; invalidate on failure/reversal, then apply delay once.
             */
            if (!args.has_end_end_ms && !args.clock_fail) {
                bmcol_u64_t end_t1;
                int end_t1_valid = wall_now_ms(&end_t1);
                if (!end_t0_valid || !end_t1_valid ||
                    u64_cmp(end_t1, end_t0) < 0) {
                    end_obs.ts_start_valid = 0;
                    end_obs.ts_end_valid = 0;
                    end_obs.overhead_valid = 0;
                } else {
                    int uf = 0;
                    bmcol_u64_t oh = u64_sub(end_t1, end_t0, &uf);
                    end_obs.ts_start_valid = 1;
                    end_obs.ts_start_ms = end_t0;
                    end_obs.ts_end_valid = 1;
                    end_obs.ts_end_ms = end_t1;
                    if (!uf && oh.hi == 0UL) {
                        end_obs.collect_overhead_ms = oh.lo & U32_MASK;
                        end_obs.overhead_valid = 1;
                    } else {
                        end_obs.overhead_valid = 0;
                    }
                    if (args.state_io_delay_ms > 0UL) {
                        int ovf = 0;
                        u64_add_u32(&end_obs.ts_end_ms,
                                    args.state_io_delay_ms, &ovf);
                        if (ovf) {
                            end_obs.ts_end_valid = 0;
                            end_obs.overhead_valid = 0;
                        } else if (end_obs.overhead_valid) {
                            if (args.state_io_delay_ms <=
                                (U32_MASK - end_obs.collect_overhead_ms)) {
                                end_obs.collect_overhead_ms +=
                                    args.state_io_delay_ms;
                            } else {
                                end_obs.overhead_valid = 0;
                            }
                        }
                    }
                }
            }
        }
#endif
    } else {
#ifndef __OS400__
        load_host_obs(&args, 0, raw_buf, &begin_obs);
        load_host_obs(&args, 1, raw_buf, &end_obs);
#endif
    }

    free(raw_buf);
    raw_buf = NULL;

    bmcol_compute_interval(args.phase, &begin_obs, &end_obs, &iv);
    emit_interface_meta(
        (begin_obs.pool.status == BMCOL_STAT_OK &&
         end_obs.pool.status == BMCOL_STAT_OK)
        ? BMCOL_STAT_OK : combine_snap_err(begin_obs.pool.status,
                                           end_obs.pool.status),
        (begin_obs.sys.status == BMCOL_STAT_OK &&
         end_obs.sys.status == BMCOL_STAT_OK)
        ? BMCOL_STAT_OK : combine_snap_err(begin_obs.sys.status,
                                           end_obs.sys.status),
        iv.sys_ext_truncated,
        (begin_obs.dev.status == BMCOL_STAT_OK &&
         end_obs.dev.status == BMCOL_STAT_OK)
        ? BMCOL_STAT_OK : combine_snap_err(begin_obs.dev.status,
                                           end_obs.dev.status),
        iv.dev_reason, iv.clock_res_ms);
    exit_rc = emit_interval_report(&iv);

    if (fflush(stdout) == EOF || ferror(stdout)) {
        abort();
    }
    if (exit_rc != 0) {
        return fail_exit();
    }
    return 0;
}
#endif
