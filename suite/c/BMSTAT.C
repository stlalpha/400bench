/* Portable C89 rate and statistical uncertainty engine for AS/400 benchmark. */
#if defined(__unix__) || defined(__APPLE__) || defined(__linux__)
#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200112L
#endif
#endif

#if !defined(__OS400__) && (defined(__unix__) || defined(__APPLE__) || \
    defined(__linux__))
#define BMSTAT_HAVE_POSIX 1
#else
#define BMSTAT_HAVE_POSIX 0
#endif

#include <ctype.h>
#include <errno.h>
#include <float.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#if BMSTAT_HAVE_POSIX
#include <fcntl.h>
#include <poll.h>
#include <sys/time.h>
#include <unistd.h>
#elif defined(__OS400__) && !defined(__ILEC400__) && \
    (defined(__unix__) || defined(__APPLE__) || defined(__linux__))
#include <sys/stat.h>
#endif

#define U32_MASK 0xFFFFFFFFUL
#define BMSTAT_MAX_SAMPLES 4096
#define BMSTAT_MAX_RATE 1.0e100
#define BMSTAT_MAX_DUR 1.0e100
#define BMSTAT_DEFAULT_MIN_SAMPLES 3UL
#define BMSTAT_DEFAULT_CONF 95
#define BMSTAT_DEFAULT_TARGET_CI 10.0
#define BMSTAT_DEFAULT_TARGET_WORK 384UL
#define BMSTAT_DEFAULT_MIN_STEADY 30.0
#define BMSTAT_DEFAULT_CORR_FLOOR 0.5
#define BMSTAT_CORR_MIN_SAMPLES 6UL
#define BMSTAT_DUR_EQ_REL_TOL 1.0e-6
#define BMSTAT_LINE_MAX 255

#ifdef __OS400__
#define INPUT_MODE_TAG "LIVE_OS400"
#else
#define INPUT_MODE_TAG "HOST_CLI"
#endif

typedef struct {
    unsigned long hi;
    unsigned long lo;
} u64_t;

enum bmstat_mode {
    MODE_UNSET = 0,
    MODE_RATE,
    MODE_SAMPLES
};

enum bmstat_tbase {
    TB_UNSET = 0,
    TB_SEC,
    TB_MS,
    TB_US
};

enum bmstat_rate_st {
    RATE_OK = 0,
    RATE_INVALID_INTERVAL,
    RATE_OVERFLOW,
    RATE_INVALID_INPUT,
    RATE_DEADLINE_OVERRUN,
    RATE_DEADLINE_TIMEOUT
};

enum bmstat_unc_reason {
    UNC_NONE = 0,
    UNC_INSUFFICIENT_SAMPLES,
    UNC_CORRELATED_SAMPLES,
    UNC_ZERO_MEAN_RATE,
    UNC_UNEQUAL_INTERVALS,
    UNC_ZERO_VARIANCE_UNJUSTIFIED,
    UNC_NUMERIC_OVERFLOW
};

enum bmstat_stop_reason {
    STOP_COMPLETE = 0,
    STOP_PRECISION_MET,
    STOP_DEADLINE_REACHED,
    STOP_DEADLINE_OVERRUN
};

struct bmstat_cfg {
    enum bmstat_mode mode;
    int has_unit;
    char unit[24];
    int has_tbase;
    enum bmstat_tbase tbase;
    int conf_level;
    unsigned long min_samples;
    double target_ci_pct;
    u64_t target_work;
    int has_deadline;
    double deadline_sec;
    double min_steady_sec;
    int has_early_stop;
    int early_stop;
    int explicit_correlated;
    int corr_check;
    double corr_floor;
    int has_raw_num;
    u64_t raw_num;
    int has_raw_den;
    double raw_den;
};

struct bmstat_state {
    u64_t total_num;
    int num_ovf;
    double total_den_raw;
    double total_sec;
    int den_ovf;
    unsigned long count;
    double min_dur_sec;
    double max_dur_sec;
    double rates[BMSTAT_MAX_SAMPLES];
    int stopped;
    enum bmstat_stop_reason stop_reason;
    int deadline_reached;
    int overrun;
    int has_overrun_diag;
    double overrun_sec;
    unsigned long seq_looks;
    int has_wall_start;
    double wall_start_sec;
    time_t wall_start_time;
};

struct bmstat_result {
    enum bmstat_rate_st rate_status;
    double raw_rate;
    int has_mean;
    double mean;
    double min_rate;
    double max_rate;
    int has_sd;
    double sd;
    double sem;
    int has_cv;
    double cv_pct;
    int has_lag1;
    double lag1;
    int has_max_autocorr;
    double max_autocorr;
    unsigned long max_autocorr_lag;
    int unc_avail;
    enum bmstat_unc_reason unc_reason;
    double t_crit;
    double ci_half;
    double ci_low;
    double ci_high;
    double ci_rel_pct;
    int precision_met;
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

static int is_finite_dbl(double x)
{
    return (x <= DBL_MAX && x >= -DBL_MAX) ? 1 : 0;
}

static double bmstat_fabs(double x)
{
    return (x < 0.0) ? -x : x;
}

static double deadline_eps(double scale)
{
    return (scale > 0.0) ? (1.0e-12 * scale) : 0.0;
}

#if BMSTAT_HAVE_POSIX
static double wall_now_sec(void)
{
    struct timeval tv;
    if (gettimeofday(&tv, NULL) != 0) {
        return 0.0;
    }
    return (double)tv.tv_sec + (double)tv.tv_usec * 1.0e-6;
}
#endif

static double bmstat_sqrt(double x)
{
    double scale = 1.0;
    double y;
    int i;

    if (!is_finite_dbl(x) || x <= 0.0) {
        return 0.0;
    }
    while (x > 4.0) {
        x *= 0.25;
        scale *= 2.0;
    }
    while (x < 0.25) {
        x *= 4.0;
        scale *= 0.5;
    }
    y = 0.5 * (x + 1.0);
    for (i = 0; i < 12; i++) {
        y = 0.5 * (y + x / y);
    }
    return y * scale;
}

static double bmstat_ln(double x)
{
    static const double ln2 = 0.693147180559945309417232121458176568;
    int k = 0;
    double u;
    double u2;
    double term;
    double sum;
    int i;

    if (!is_finite_dbl(x) || x <= 0.0) {
        return 0.0;
    }
    while (x > 1.4142135623730951) {
        x *= 0.5;
        k++;
    }
    while (x < 0.7071067811865476) {
        x *= 2.0;
        k--;
    }
    u = (x - 1.0) / (x + 1.0);
    u2 = u * u;
    term = u;
    sum = u;
    for (i = 3; i <= 25; i += 2) {
        term *= u2;
        sum += term / (double)i;
    }
    return 2.0 * sum + (double)k * ln2;
}

static double bmstat_exp(double x)
{
    static const double ln2 = 0.693147180559945309417232121458176568;
    int k;
    double r;
    double term = 1.0;
    double sum = 1.0;
    int i;

    if (!is_finite_dbl(x)) {
        return 0.0;
    }
    if (x > 700.0) {
        return DBL_MAX;
    }
    if (x < -700.0) {
        return 0.0;
    }
    k = (int)(x / ln2 + (x >= 0.0 ? 0.5 : -0.5));
    r = x - (double)k * ln2;
    for (i = 1; i <= 20; i++) {
        term *= r / (double)i;
        sum += term;
    }
    while (k > 0) {
        sum *= 2.0;
        k--;
    }
    while (k < 0) {
        sum *= 0.5;
        k++;
    }
    return sum;
}

static double bmstat_lgamma(double z)
{
    static const double c[6] = {
        76.18009172947146,     -86.50532032941677,
        24.01409824083091,     -1.231739572450155,
        0.1208650973866179e-2, -0.5395239384953e-5
    };
    double x = z;
    double y = z;
    double tmp = x + 5.5;
    double ser = 1.000000000190015;
    int j;

    tmp -= (x + 0.5) * bmstat_ln(tmp);
    for (j = 0; j < 6; j++) {
        y += 1.0;
        ser += c[j] / y;
    }
    return -tmp + bmstat_ln(2.5066282746310005 * ser / x);
}

static double betacf(double a, double b, double x)
{
    double qab = a + b;
    double qap = a + 1.0;
    double qam = a - 1.0;
    double c = 1.0;
    double d = 1.0 - qab * x / qap;
    double h;
    int m;

    if (bmstat_fabs(d) < 1.0e-30) {
        d = 1.0e-30;
    }
    d = 1.0 / d;
    h = d;
    for (m = 1; m <= 200; m++) {
        double m2 = (double)(2 * m);
        double dm = (double)m;
        double aa = dm * (b - dm) * x / ((qam + m2) * (a + m2));
        double del;

        d = 1.0 + aa * d;
        if (bmstat_fabs(d) < 1.0e-30) {
            d = 1.0e-30;
        }
        c = 1.0 + aa / c;
        if (bmstat_fabs(c) < 1.0e-30) {
            c = 1.0e-30;
        }
        d = 1.0 / d;
        h *= d * c;

        aa = -(a + dm) * (qab + dm) * x / ((a + m2) * (qap + m2));
        d = 1.0 + aa * d;
        if (bmstat_fabs(d) < 1.0e-30) {
            d = 1.0e-30;
        }
        c = 1.0 + aa / c;
        if (bmstat_fabs(c) < 1.0e-30) {
            c = 1.0e-30;
        }
        d = 1.0 / d;
        del = d * c;
        h *= del;
        if (bmstat_fabs(del - 1.0) < 1.0e-12) {
            break;
        }
    }
    return h;
}

static double betai(double a, double b, double x)
{
    double bt;

    if (x <= 0.0) {
        return 0.0;
    }
    if (x >= 1.0) {
        return 1.0;
    }
    bt = bmstat_exp(bmstat_lgamma(a + b) - bmstat_lgamma(a) -
                    bmstat_lgamma(b) + a * bmstat_ln(x) +
                    b * bmstat_ln(1.0 - x));
    if (x < (a + 1.0) / (a + b + 2.0)) {
        return bt * betacf(a, b, x) / a;
    }
    return 1.0 - bt * betacf(b, a, 1.0 - x) / b;
}

/* Two-sided Student-t tail probability P(|T_df| >= t). */
static double student_t_two_sided_p(double t, unsigned long df)
{
    double ddf = (double)df;
    double x;

    if (t <= 0.0) {
        return 1.0;
    }
    x = ddf / (ddf + t * t);
    return betai(0.5 * ddf, 0.5, x);
}

/* Exact two-sided Student-t critical value for arbitrary alpha and df >= 1. */
static double student_t_crit_alpha(double alpha, unsigned long df)
{
    double lo = 0.0;
    double hi = 2.0;
    int i;

    if (df == 0UL || alpha <= 0.0 || alpha >= 1.0) {
        return 0.0;
    }
    while (student_t_two_sided_p(hi, df) > alpha && hi < 1.0e12) {
        hi *= 2.0;
    }
    for (i = 0; i < 64; i++) {
        double mid = 0.5 * (lo + hi);
        if (student_t_two_sided_p(mid, df) > alpha) {
            lo = mid;
        } else {
            hi = mid;
        }
    }
    return 0.5 * (lo + hi);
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
    return ((v.hi & U32_MASK) == 0UL && (v.lo & U32_MASK) == 0UL) ? 1 : 0;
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

static double u64_to_double(u64_t v)
{
    return (double)(v.hi & U32_MASK) * 4294967296.0 +
           (double)(v.lo & U32_MASK);
}

static int parse_u64_dec(const char *s, u64_t *out, int *ovf_out)
{
    u64_t acc = u64_zero();
    size_t i = 0;

    *ovf_out = 0;
    if (s == NULL || s[0] == '\0') {
        return 0;
    }
    while (s[i] != '\0') {
        unsigned char c = (unsigned char)s[i];
        if (!isdigit(c)) {
            return 0;
        }
        if (!u64_mul10_add(&acc, (unsigned long)(c - (unsigned char)'0'))) {
            *ovf_out = 1;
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
    int ovf = 0;
    if (!parse_u64_dec(s, &v, &ovf) || v.hi != 0UL) {
        return 0;
    }
    *out = v.lo & U32_MASK;
    return 1;
}

static int parse_strict_double(const char *s, double *out, int *ovf_out)
{
    char *endp = NULL;
    double v;
    int has_digit = 0;
    size_t i = 0;

    *ovf_out = 0;
    if (s == NULL || s[0] == '\0') {
        return 0;
    }
    if (isspace((unsigned char)s[0])) {
        return 0;
    }
    if (s[0] == '+' || s[0] == '-') {
        i = 1;
    }
    while (s[i] != '\0') {
        char ch = s[i];
        unsigned char c = (unsigned char)ch;
        if (isdigit(c)) {
            has_digit = 1;
        } else if (ch != '.' && ch != 'e' && ch != 'E' &&
                   ch != '+' && ch != '-') {
            return 0;
        }
        i++;
    }
    if (!has_digit) {
        return 0;
    }
    errno = 0;
    v = strtod(s, &endp);
    if (endp == NULL || *endp != '\0') {
        return 0;
    }
    if (errno == ERANGE || !is_finite_dbl(v)) {
        *ovf_out = 1;
        return 0;
    }
    *out = v;
    return 1;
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
    return (a[i] == '\0' && b[i] == '\0') ? 1 : 0;
}

static int valid_unit_name(const char *s)
{
    size_t i = 0;
    if (s == NULL || s[0] == '\0') {
        return 0;
    }
    while (s[i] != '\0') {
        unsigned char c = (unsigned char)s[i];
        if (!(isalnum(c) || c == '_')) {
            return 0;
        }
        i++;
        if (i > 16) {
            return 0;
        }
    }
    return 1;
}

static double tbase_to_sec_divisor(enum bmstat_tbase tb)
{
    if (tb == TB_MS) {
        return 1000.0;
    }
    if (tb == TB_US) {
        return 1000000.0;
    }
    return 1.0;
}

static const char *tbase_str(enum bmstat_tbase tb)
{
    if (tb == TB_MS) {
        return "MS";
    }
    if (tb == TB_US) {
        return "US";
    }
    if (tb == TB_SEC) {
        return "SEC";
    }
    return "UNSPECIFIED";
}

static enum bmstat_rate_st compute_raw_rate(u64_t num, double den_raw,
                                            enum bmstat_tbase tb,
                                            double *elapsed_sec_out,
                                            double *rate_out)
{
    double div_scale = tbase_to_sec_divisor(tb);
    double elapsed_sec;
    double num_d;
    double rate;

    if (tb == TB_UNSET) {
        return RATE_INVALID_INPUT;
    }
    if (!is_finite_dbl(den_raw) || den_raw <= 0.0) {
        return RATE_INVALID_INTERVAL;
    }
    if (den_raw > BMSTAT_MAX_DUR) {
        return RATE_OVERFLOW;
    }
    elapsed_sec = den_raw / div_scale;
    if (!is_finite_dbl(elapsed_sec) || elapsed_sec <= 0.0) {
        return RATE_INVALID_INTERVAL;
    }
    num_d = u64_to_double(num);
    if (!is_finite_dbl(num_d)) {
        return RATE_OVERFLOW;
    }
    if (num_d > 0.0 && elapsed_sec < num_d / BMSTAT_MAX_RATE) {
        return RATE_OVERFLOW;
    }
    rate = num_d / elapsed_sec;
    if (!is_finite_dbl(rate) || rate > BMSTAT_MAX_RATE) {
        return RATE_OVERFLOW;
    }
    *elapsed_sec_out = elapsed_sec;
    *rate_out = rate;
    return RATE_OK;
}

static void bmstat_evaluate(const struct bmstat_cfg *cfg,
                            const struct bmstat_state *st,
                            unsigned long seq_look_idx,
                            struct bmstat_result *res)
{
    unsigned long i;
    double ref;
    double shift_sum = 0.0;
    double mean_shift;
    double sum_sq = 0.0;
    double mean;
    double var;
    double sd;
    double sem;
    int is_constant = 0;
    int corr_detected = 0;
    double alpha;

    memset(res, 0, sizeof(*res));
    res->rate_status = RATE_OK;
    res->unc_reason = UNC_INSUFFICIENT_SAMPLES;

    if (st->num_ovf || st->den_ovf) {
        res->rate_status = RATE_OVERFLOW;
        res->unc_reason = UNC_NUMERIC_OVERFLOW;
        return;
    }
    if (st->count == 0UL) {
        if (st->overrun) {
            res->rate_status = RATE_DEADLINE_OVERRUN;
        } else if (st->deadline_reached) {
            res->rate_status = RATE_DEADLINE_TIMEOUT;
        } else {
            res->rate_status = RATE_INVALID_INTERVAL;
        }
        res->unc_reason = UNC_INSUFFICIENT_SAMPLES;
        return;
    }

    {
        double el_chk = 0.0;
        double rr = 0.0;
        res->rate_status = compute_raw_rate(st->total_num, st->total_den_raw,
                                            cfg->tbase, &el_chk, &rr);
        if (res->rate_status != RATE_OK) {
            res->unc_reason = UNC_NUMERIC_OVERFLOW;
            return;
        }
        res->raw_rate = rr;
    }

    ref = st->rates[0];
    res->min_rate = ref;
    res->max_rate = ref;
    for (i = 0UL; i < st->count; i++) {
        double r = st->rates[i];
        shift_sum += (r - ref);
        if (r < res->min_rate) {
            res->min_rate = r;
        }
        if (r > res->max_rate) {
            res->max_rate = r;
        }
    }
    if (!is_finite_dbl(shift_sum)) {
        res->rate_status = RATE_OVERFLOW;
        res->unc_reason = UNC_NUMERIC_OVERFLOW;
        return;
    }

    /* Exact constant-series fast path prevents floating-point mean drift. */
    if ((res->max_rate - res->min_rate) == 0.0) {
        is_constant = 1;
        mean_shift = 0.0;
        mean = res->min_rate;
    } else {
        mean_shift = shift_sum / (double)st->count;
        mean = ref + mean_shift;
    }
    if (!is_finite_dbl(mean)) {
        res->rate_status = RATE_OVERFLOW;
        res->unc_reason = UNC_NUMERIC_OVERFLOW;
        return;
    }
    res->has_mean = 1;
    res->mean = mean;

    if (st->count >= 2UL) {
        if (is_constant) {
            sum_sq = 0.0;
            sd = 0.0;
            sem = 0.0;
        } else {
            for (i = 0UL; i < st->count; i++) {
                double d = (st->rates[i] - ref) - mean_shift;
                sum_sq += d * d;
            }
            if (!is_finite_dbl(sum_sq)) {
                res->unc_reason = UNC_NUMERIC_OVERFLOW;
                return;
            }
            var = sum_sq / (double)(st->count - 1UL);
            sd = bmstat_sqrt(var);
            sem = sd / bmstat_sqrt((double)st->count);
            if (!is_finite_dbl(sd) || !is_finite_dbl(sem)) {
                res->unc_reason = UNC_NUMERIC_OVERFLOW;
                return;
            }
        }
        res->has_sd = 1;
        res->sd = sd;
        res->sem = sem;
        if (mean > 0.0) {
            double cv = (100.0 * sd) / mean;
            if (is_finite_dbl(cv)) {
                res->has_cv = 1;
                res->cv_pct = cv;
            }
        }
    }

    /* Overlap-normalized multi-lag autocorrelation (lags 1..k/2). */
    if (st->count >= 4UL && res->has_sd && !is_constant && sum_sq > 0.0) {
        unsigned long max_lag = st->count / 2UL;
        unsigned long lag;
        if (max_lag < 1UL) {
            max_lag = 1UL;
        }
        for (lag = 1UL; lag <= max_lag; lag++) {
            unsigned long m = st->count - lag;
            double sx = 0.0;
            double sy = 0.0;
            double mx;
            double my;
            double sxx = 0.0;
            double syy = 0.0;
            double sxy = 0.0;
            double denom;
            double rk;

            if (m < 3UL) {
                break;
            }
            for (i = 0UL; i < m; i++) {
                sx += (st->rates[i] - ref);
                sy += (st->rates[i + lag] - ref);
            }
            mx = sx / (double)m;
            my = sy / (double)m;
            for (i = 0UL; i < m; i++) {
                double dx = (st->rates[i] - ref) - mx;
                double dy = (st->rates[i + lag] - ref) - my;
                sxx += dx * dx;
                syy += dy * dy;
                sxy += dx * dy;
            }
            if (!is_finite_dbl(sxx) || !is_finite_dbl(syy) ||
                !is_finite_dbl(sxy) || sxx <= 0.0 || syy <= 0.0) {
                continue;
            }
            denom = bmstat_sqrt(sxx) * bmstat_sqrt(syy);
            if (!is_finite_dbl(denom) || denom <= 0.0) {
                continue;
            }
            rk = sxy / denom;
            if (!is_finite_dbl(rk)) {
                continue;
            }
            if (rk > 1.0) {
                rk = 1.0;
            } else if (rk < -1.0) {
                rk = -1.0;
            }
            if (lag == 1UL) {
                res->has_lag1 = 1;
                res->lag1 = rk;
            }
            if (m >= 4UL) {
                double bart = 1.96 / bmstat_sqrt((double)m);
                double thresh = (bart > cfg->corr_floor) ? bart
                                                         : cfg->corr_floor;
                if (!res->has_max_autocorr ||
                    bmstat_fabs(rk) >
                    bmstat_fabs(res->max_autocorr) + 1.0e-12) {
                    res->has_max_autocorr = 1;
                    res->max_autocorr = rk;
                    res->max_autocorr_lag = lag;
                }
                if (cfg->corr_check && st->count >= BMSTAT_CORR_MIN_SAMPLES &&
                    bmstat_fabs(rk) > thresh) {
                    corr_detected = 1;
                }
            }
        }
    }

    /* Uncertainty justification checks: never fabricate precision. */
    if (st->count < cfg->min_samples || st->count < 2UL) {
        res->unc_avail = 0;
        res->unc_reason = UNC_INSUFFICIENT_SAMPLES;
        return;
    }
    if ((st->max_dur_sec - st->min_dur_sec) >
        BMSTAT_DUR_EQ_REL_TOL * st->max_dur_sec) {
        res->unc_avail = 0;
        res->unc_reason = UNC_UNEQUAL_INTERVALS;
        return;
    }
    if (cfg->explicit_correlated || corr_detected) {
        res->unc_avail = 0;
        res->unc_reason = UNC_CORRELATED_SAMPLES;
        return;
    }
    if (mean <= 0.0) {
        res->unc_avail = 0;
        res->unc_reason = UNC_ZERO_MEAN_RATE;
        return;
    }
    if (is_constant) {
        res->unc_avail = 0;
        res->unc_reason = UNC_ZERO_VARIANCE_UNJUSTIFIED;
        return;
    }

    alpha = 1.0 - ((double)cfg->conf_level / 100.0);
    if (seq_look_idx > 0UL) {
        /* Infinite-horizon alpha spending: sum_{m>=1} 1/(m*(m+1)) = 1. */
        double dm = (double)seq_look_idx;
        alpha = alpha / (dm * (dm + 1.0));
    }
    res->t_crit = student_t_crit_alpha(alpha, st->count - 1UL);
    res->ci_half = res->t_crit * res->sem;
    res->ci_low = mean - res->ci_half;
    res->ci_high = mean + res->ci_half;
    res->ci_rel_pct = (100.0 * res->ci_half) / mean;
    if (!is_finite_dbl(res->ci_half) || !is_finite_dbl(res->ci_rel_pct)) {
        res->unc_avail = 0;
        res->unc_reason = UNC_NUMERIC_OVERFLOW;
        return;
    }
    res->unc_avail = 1;
    res->unc_reason = UNC_NONE;
    if (res->ci_rel_pct <= cfg->target_ci_pct) {
        res->precision_met = 1;
    }
}

static int bmstat_ingest_sample(const struct bmstat_cfg *cfg,
                                struct bmstat_state *st,
                                u64_t work, double dur_raw,
                                enum bmstat_rate_st *err_out)
{
    double dur_sec = 0.0;
    double rate = 0.0;
    double eps = 0.0;
    enum bmstat_rate_st rst;

    *err_out = RATE_OK;
    if (st->stopped) {
        return 1;
    }

    rst = compute_raw_rate(work, dur_raw, cfg->tbase, &dur_sec, &rate);
    if (rst != RATE_OK) {
        *err_out = rst;
        return 0;
    }

    if (cfg->has_deadline) {
        eps = deadline_eps(cfg->deadline_sec);
        if (st->total_sec + eps >= cfg->deadline_sec) {
            st->stopped = 1;
            st->deadline_reached = 1;
            st->has_overrun_diag = 1;
            st->overrun_sec = st->total_sec + dur_sec;
            if (st->count == 0UL) {
                st->overrun = 1;
                st->stop_reason = STOP_DEADLINE_OVERRUN;
            } else {
                st->stop_reason = STOP_DEADLINE_REACHED;
            }
            return 1;
        }
        if ((st->total_sec + dur_sec) > (cfg->deadline_sec + eps)) {
            st->stopped = 1;
            st->deadline_reached = 1;
            st->has_overrun_diag = 1;
            st->overrun_sec = st->total_sec + dur_sec;
            if (st->count == 0UL) {
                st->overrun = 1;
                st->stop_reason = STOP_DEADLINE_OVERRUN;
            } else {
                st->stop_reason = STOP_DEADLINE_REACHED;
            }
            return 1;
        }
    }

    if (st->count >= BMSTAT_MAX_SAMPLES) {
        *err_out = RATE_OVERFLOW;
        return 0;
    }

    u64_add(&st->total_num, work, &st->num_ovf);
    if (st->num_ovf) {
        *err_out = RATE_OVERFLOW;
        return 0;
    }
    st->total_den_raw += dur_raw;
    st->total_sec += dur_sec;
    if (!is_finite_dbl(st->total_den_raw) || !is_finite_dbl(st->total_sec) ||
        st->total_den_raw > BMSTAT_MAX_DUR) {
        st->den_ovf = 1;
        *err_out = RATE_OVERFLOW;
        return 0;
    }
    if (st->count == 0UL) {
        st->min_dur_sec = dur_sec;
        st->max_dur_sec = dur_sec;
    } else {
        if (dur_sec < st->min_dur_sec) {
            st->min_dur_sec = dur_sec;
        }
        if (dur_sec > st->max_dur_sec) {
            st->max_dur_sec = dur_sec;
        }
    }
    st->rates[st->count] = rate;
    st->count++;

    /* Record exact deadline attainment independently of precision target. */
    if (cfg->has_deadline && (st->total_sec + eps >= cfg->deadline_sec)) {
        st->stopped = 1;
        st->deadline_reached = 1;
        st->stop_reason = STOP_DEADLINE_REACHED;
    }

    /* Sequential early stop uses alpha-spending critical value. */
    if (!st->stopped && cfg->early_stop &&
        (st->total_sec + deadline_eps(cfg->min_steady_sec) >=
         cfg->min_steady_sec) &&
        u64_cmp(st->total_num, cfg->target_work) >= 0) {
        struct bmstat_result tmp_res;
        st->seq_looks++;
        bmstat_evaluate(cfg, st, st->seq_looks, &tmp_res);
        if (tmp_res.unc_avail && tmp_res.precision_met) {
            st->stopped = 1;
            st->stop_reason = STOP_PRECISION_MET;
        }
    }

    return 1;
}

static int parse_sample_pair(const char *spec, u64_t *work_out,
                             double *dur_out, enum bmstat_rate_st *err_out)
{
    const char *sep;
    char wbuf[64];
    size_t wlen;
    int ovf = 0;

    *err_out = RATE_INVALID_INPUT;
    if (spec == NULL) {
        return 0;
    }
    sep = strchr(spec, ':');
    if (sep == NULL) {
        sep = strchr(spec, ',');
    }
    if (sep == NULL) {
        return 0;
    }
    wlen = (size_t)(sep - spec);
    if (wlen == 0 || wlen >= sizeof(wbuf)) {
        return 0;
    }
    memcpy(wbuf, spec, wlen);
    wbuf[wlen] = '\0';

    if (!parse_u64_dec(wbuf, work_out, &ovf)) {
        *err_out = ovf ? RATE_OVERFLOW : RATE_INVALID_INPUT;
        return 0;
    }
    if (!parse_strict_double(sep + 1, dur_out, &ovf)) {
        *err_out = ovf ? RATE_OVERFLOW : RATE_INVALID_INTERVAL;
        return 0;
    }
    if (*dur_out <= 0.0) {
        *err_out = RATE_INVALID_INTERVAL;
        return 0;
    }
    *err_out = RATE_OK;
    return 1;
}

static int ingest_packed_samples(const struct bmstat_cfg *cfg,
                                 struct bmstat_state *st,
                                 const char *list,
                                 enum bmstat_rate_st *err_out)
{
    const char *p = list;

    *err_out = RATE_OK;
    if (p == NULL || *p == '\0') {
        *err_out = RATE_INVALID_INPUT;
        return 0;
    }
    while (*p != '\0' && !st->stopped) {
        const char *semi = strchr(p, ';');
        char tok[128];
        size_t tlen = (semi != NULL) ? (size_t)(semi - p) : strlen(p);
        u64_t work;
        double dur;

        if (tlen == 0 || tlen >= sizeof(tok)) {
            *err_out = RATE_INVALID_INPUT;
            return 0;
        }
        memcpy(tok, p, tlen);
        tok[tlen] = '\0';
        if (!parse_sample_pair(tok, &work, &dur, err_out)) {
            return 0;
        }
        if (!bmstat_ingest_sample(cfg, st, work, dur, err_out)) {
            return 0;
        }
        if (semi == NULL) {
            break;
        }
        p = semi + 1;
    }
    return 1;
}

static int parse_and_ingest_line(const struct bmstat_cfg *cfg,
                                 struct bmstat_state *st,
                                 char *line,
                                 enum bmstat_rate_st *err_out)
{
    char *p = line;
    char *end;
    char wtok[64];
    char dtok[64];
    size_t wi = 0;
    size_t di = 0;
    u64_t work;
    double dur;
    int ovf = 0;

    while (*p != '\0' && isspace((unsigned char)*p)) {
        p++;
    }
    if (*p == '\0' || *p == '#') {
        return 1;
    }
    end = p + strlen(p);
    while (end > p && isspace((unsigned char)end[-1])) {
        end--;
    }
    *end = '\0';

    if (strchr(p, ':') != NULL || strchr(p, ',') != NULL) {
        if (!parse_sample_pair(p, &work, &dur, err_out)) {
            return 0;
        }
    } else {
        while (*p != '\0' && !isspace((unsigned char)*p)) {
            if (wi + 1 >= sizeof(wtok)) {
                *err_out = RATE_INVALID_INPUT;
                return 0;
            }
            wtok[wi++] = *p++;
        }
        wtok[wi] = '\0';
        while (*p != '\0' && isspace((unsigned char)*p)) {
            p++;
        }
        while (*p != '\0' && !isspace((unsigned char)*p)) {
            if (di + 1 >= sizeof(dtok)) {
                *err_out = RATE_INVALID_INPUT;
                return 0;
            }
            dtok[di++] = *p++;
        }
        dtok[di] = '\0';
        if (wtok[0] == '\0' || dtok[0] == '\0' || *p != '\0') {
            *err_out = RATE_INVALID_INPUT;
            return 0;
        }
        if (!parse_u64_dec(wtok, &work, &ovf)) {
            *err_out = ovf ? RATE_OVERFLOW : RATE_INVALID_INPUT;
            return 0;
        }
        if (!parse_strict_double(dtok, &dur, &ovf)) {
            *err_out = ovf ? RATE_OVERFLOW : RATE_INVALID_INTERVAL;
            return 0;
        }
        if (dur <= 0.0) {
            *err_out = RATE_INVALID_INTERVAL;
            return 0;
        }
    }
    return bmstat_ingest_sample(cfg, st, work, dur, err_out);
}

#if BMSTAT_HAVE_POSIX
static int read_byte_bounded(int fd, const struct bmstat_cfg *cfg,
                             struct bmstat_state *st, unsigned char *ch_out,
                             int *timed_out)
{
    *timed_out = 0;
    for (;;) {
        ssize_t nr;
        if (cfg->has_deadline && st->has_wall_start) {
            double rem = (st->wall_start_sec + cfg->deadline_sec) -
                         wall_now_sec();
            struct pollfd pfd;
            int timeout_ms;
            int pret;

            if (rem <= 0.0) {
                *timed_out = 1;
                return 0;
            }
            if (rem * 1000.0 >= (double)INT_MAX) {
                timeout_ms = INT_MAX;
            } else {
                timeout_ms = (int)(rem * 1000.0 + 0.999999);
                if (timeout_ms < 1) {
                    timeout_ms = 1;
                }
            }
            pfd.fd = fd;
            pfd.events = POLLIN;
            pfd.revents = 0;
            pret = poll(&pfd, (nfds_t)1, timeout_ms);
            if (pret == 0) {
                *timed_out = 1;
                return 0;
            }
            if (pret < 0) {
                if (errno == EINTR) {
                    continue;
                }
                return -1;
            }
        }
        nr = read(fd, ch_out, 1);
        if (nr == 1) {
            return 1;
        }
        if (nr == 0) {
            return 0;
        }
        if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK) {
            continue;
        }
        return -1;
    }
}
#endif

#if !BMSTAT_HAVE_POSIX
#if defined(__OS400__) && defined(__ILEC400__)
#if !defined(__GNUC__)
#pragma linkage(QUSROBJD, OS)
#endif
void QUSROBJD(void *rcv, int *rcv_len, char *fmt, char *qual_obj,
              char *obj_type, void *err);
#endif

static int is_os400_ident(const char *s, size_t len)
{
    static const char first_ok[] =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";
    static const char rest_ok[] =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_";
    size_t i;

    if (len == 0 || len > 10) {
        return 0;
    }
    if (strchr(first_ok, s[0]) == NULL) {
        return 0;
    }
    for (i = 1; i < len; i++) {
        if (strchr(rest_ok, s[i]) == NULL) {
            return 0;
        }
    }
    return 1;
}

static void pad_upper_10(const char *src, size_t len, char out[10])
{
    size_t i;
    for (i = 0; i < 10; i++) {
        if (i < len) {
            out[i] = (char)toupper((unsigned char)src[i]);
        } else {
            out[i] = ' ';
        }
    }
}

/* Parse native OS/400 DB2 path: LIB/FILE or LIB/FILE(MBR). */
static int parse_os400_db_member_path(const char *path, char lib10[10],
                                      char file10[10])
{
    const char *slash;
    const char *lparen;
    const char *rparen;
    size_t lib_len;
    size_t file_len;
    size_t mbr_len;

    if (path == NULL || path[0] == '\0') {
        return 0;
    }
    slash = strchr(path, '/');
    if (slash == NULL) {
        return 0;
    }
    lib_len = (size_t)(slash - path);
    if (!is_os400_ident(path, lib_len)) {
        return 0;
    }
    lparen = strchr(slash + 1, '(');
    if (lparen == NULL) {
        file_len = strlen(slash + 1);
        if (!is_os400_ident(slash + 1, file_len)) {
            return 0;
        }
    } else {
        file_len = (size_t)(lparen - (slash + 1));
        if (!is_os400_ident(slash + 1, file_len)) {
            return 0;
        }
        rparen = strchr(lparen + 1, ')');
        if (rparen == NULL || rparen[1] != '\0') {
            return 0;
        }
        mbr_len = (size_t)(rparen - (lparen + 1));
        if (!is_os400_ident(lparen + 1, mbr_len)) {
            return 0;
        }
    }
    pad_upper_10(path, lib_len, lib10);
    pad_upper_10(slash + 1, file_len, file10);
    return 1;
}

/* Verify deadline source resolves to a finite DB file before any open. */
static int verify_os400_deadline_source(const char *path)
{
    char lib10[10];
    char file10[10];

    if (!parse_os400_db_member_path(path, lib10, file10)) {
        return 0;
    }
#if defined(__OS400__) && defined(__ILEC400__)
    {
        struct {
            int bytes_prov;
            int bytes_avail;
            char msg_id[7];
            char rsv;
        } api_err;
        char rcv[100];
        int rcv_len = 100;
        char fmt[8];
        char qual_obj[20];
        char obj_type[10];

        memset(&api_err, 0, sizeof(api_err));
        api_err.bytes_prov = (int)sizeof(api_err);
        memset(rcv, 0, sizeof(rcv));
        memcpy(fmt, "OBJD0200", 8);
        memcpy(qual_obj, file10, 10);
        memcpy(qual_obj + 10, lib10, 10);
        memcpy(obj_type, "*FILE     ", 10);
        QUSROBJD(rcv, &rcv_len, fmt, qual_obj, obj_type, &api_err);
        if (api_err.bytes_avail != 0) {
            return 0;
        }
        if (memcmp(rcv + 90, "PF        ", 10) != 0 &&
            memcmp(rcv + 90, "LF        ", 10) != 0) {
            return 0;
        }
        return 1;
    }
#elif defined(__OS400__) && !defined(__ILEC400__) && \
    (defined(__unix__) || defined(__APPLE__) || defined(__linux__))
    {
        struct stat sb;
        if (stat(path, &sb) != 0 || !S_ISREG(sb.st_mode)) {
            return 0;
        }
        return 1;
    }
#else
    return 0;
#endif
}
#endif

static int load_samples_file(const struct bmstat_cfg *cfg,
                             struct bmstat_state *st,
                             const char *path,
                             enum bmstat_rate_st *err_out,
                             const char **detail_out)
{
#if BMSTAT_HAVE_POSIX
    int fd;
#else
    FILE *fp;
    unsigned long bytes_since_chk = 0UL;
#endif
    char line[BMSTAT_LINE_MAX + 1];

    *detail_out = NULL;
    if (st->stopped) {
        return 1;
    }
    if (cfg->has_deadline &&
        (st->total_sec + deadline_eps(cfg->deadline_sec) >=
         cfg->deadline_sec)) {
        st->stopped = 1;
        st->deadline_reached = 1;
        st->stop_reason = STOP_DEADLINE_REACHED;
        return 1;
    }

#if BMSTAT_HAVE_POSIX
    fd = open(path, cfg->has_deadline ? (O_RDONLY | O_NONBLOCK) : O_RDONLY);
    if (fd < 0) {
        *err_out = RATE_INVALID_INPUT;
        *detail_out = "UNABLE_TO_OPEN_SAMPLES_FILE";
        return 0;
    }
#else
    if (cfg->has_deadline && !verify_os400_deadline_source(path)) {
        *err_out = RATE_INVALID_INPUT;
        *detail_out = "DEADLINE_UNSUPPORTED_STREAM";
        return 0;
    }
    fp = fopen(path, "r");
    if (fp == NULL) {
        *err_out = RATE_INVALID_INPUT;
        *detail_out = "UNABLE_TO_OPEN_SAMPLES_FILE";
        return 0;
    }
    if (cfg->has_deadline) {
        if (fseek(fp, 0L, SEEK_END) != 0 || ftell(fp) < 0L ||
            fseek(fp, 0L, SEEK_SET) != 0) {
            (void)fclose(fp);
            *err_out = RATE_INVALID_INPUT;
            *detail_out = "DEADLINE_UNSUPPORTED_STREAM";
            return 0;
        }
    }
#endif

    while (!st->stopped) {
        size_t len = 0;
        int saw_nul = 0;
        int in_comment = 0;
        int saw_nonspace = 0;
        int got_any = 0;
        int overlong = 0;
        int timed_out = 0;

        for (;;) {
            unsigned char uc = 0;
#if BMSTAT_HAVE_POSIX
            int r = read_byte_bounded(fd, cfg, st, &uc, &timed_out);
            if (timed_out) {
                st->stopped = 1;
                st->deadline_reached = 1;
                st->stop_reason = STOP_DEADLINE_REACHED;
                break;
            }
            if (r < 0) {
                (void)close(fd);
                *err_out = RATE_INVALID_INPUT;
                return 0;
            }
            if (r == 0) {
                break;
            }
#else
            int ic;
            (void)timed_out;
            if (cfg->has_deadline && st->has_wall_start &&
                (bytes_since_chk == 0UL || bytes_since_chk >= 256UL)) {
                time_t now_t = time(NULL);
                bytes_since_chk = 0UL;
                if (now_t != (time_t)-1 &&
                    difftime(now_t, st->wall_start_time) >=
                    cfg->deadline_sec) {
                    st->stopped = 1;
                    st->deadline_reached = 1;
                    st->stop_reason = STOP_DEADLINE_REACHED;
                    break;
                }
            }
            bytes_since_chk++;
            ic = fgetc(fp);
            if (ic == EOF) {
                if (ferror(fp)) {
                    (void)fclose(fp);
                    *err_out = RATE_INVALID_INPUT;
                    return 0;
                }
                break;
            }
            uc = (unsigned char)ic;
#endif
            got_any = 1;
            if (uc == '\n') {
                break;
            }
            if (in_comment) {
                continue;
            }
            if (uc == '\0') {
                saw_nul = 1;
            }
            if (!saw_nonspace) {
                if (uc == '#') {
                    in_comment = 1;
                    continue;
                }
                if (!isspace(uc)) {
                    saw_nonspace = 1;
                }
            }
            if (len < BMSTAT_LINE_MAX) {
                line[len++] = (char)uc;
            } else {
                overlong = 1;
            }
        }

        if (st->stopped || !got_any) {
            break;
        }
        if (in_comment) {
            continue;
        }
        if (saw_nul) {
#if BMSTAT_HAVE_POSIX
            (void)close(fd);
#else
            (void)fclose(fp);
#endif
            *err_out = RATE_INVALID_INPUT;
            *detail_out = "EMBEDDED_NUL";
            return 0;
        }
        if (overlong) {
#if BMSTAT_HAVE_POSIX
            (void)close(fd);
#else
            (void)fclose(fp);
#endif
            *err_out = RATE_INVALID_INPUT;
            *detail_out = "LINE_TOO_LONG";
            return 0;
        }
        line[len] = '\0';
        if (!parse_and_ingest_line(cfg, st, line, err_out)) {
#if BMSTAT_HAVE_POSIX
            (void)close(fd);
#else
            (void)fclose(fp);
#endif
            return 0;
        }
    }

#if BMSTAT_HAVE_POSIX
    (void)close(fd);
#else
    (void)fclose(fp);
#endif
    return 1;
}

static const char *rate_status_str(enum bmstat_rate_st st)
{
    if (st == RATE_OK) {
        return "OK";
    }
    if (st == RATE_INVALID_INTERVAL) {
        return "INVALID_INTERVAL";
    }
    if (st == RATE_OVERFLOW) {
        return "OVERFLOW";
    }
    if (st == RATE_DEADLINE_OVERRUN) {
        return "DEADLINE_OVERRUN";
    }
    if (st == RATE_DEADLINE_TIMEOUT) {
        return "DEADLINE_REACHED";
    }
    return "INVALID_INPUT";
}

static const char *unc_reason_str(enum bmstat_unc_reason r)
{
    if (r == UNC_NONE) {
        return "NONE";
    }
    if (r == UNC_INSUFFICIENT_SAMPLES) {
        return "INSUFFICIENT_SAMPLES";
    }
    if (r == UNC_CORRELATED_SAMPLES) {
        return "CORRELATED_SAMPLES";
    }
    if (r == UNC_ZERO_MEAN_RATE) {
        return "ZERO_MEAN_RATE";
    }
    if (r == UNC_UNEQUAL_INTERVALS) {
        return "UNEQUAL_INTERVALS";
    }
    if (r == UNC_ZERO_VARIANCE_UNJUSTIFIED) {
        return "ZERO_VARIANCE_UNJUSTIFIED";
    }
    return "NUMERIC_OVERFLOW";
}

static const char *stop_reason_str(enum bmstat_stop_reason r)
{
    if (r == STOP_PRECISION_MET) {
        return "PRECISION_MET";
    }
    if (r == STOP_DEADLINE_REACHED) {
        return "DEADLINE_REACHED";
    }
    if (r == STOP_DEADLINE_OVERRUN) {
        return "DEADLINE_OVERRUN";
    }
    return "COMPLETE";
}

static int parse_yes_no(const char *v, int *out)
{
    if (str_eq_upper(v, "YES") || str_eq_upper(v, "1") ||
        str_eq_upper(v, "TRUE")) {
        *out = 1;
        return 1;
    }
    if (str_eq_upper(v, "NO") || str_eq_upper(v, "0") ||
        str_eq_upper(v, "FALSE")) {
        *out = 0;
        return 1;
    }
    return 0;
}

static void bmstat_init_cfg(struct bmstat_cfg *cfg)
{
    memset(cfg, 0, sizeof(*cfg));
    cfg->mode = MODE_UNSET;
    strcpy(cfg->unit, "UNSPECIFIED");
    cfg->tbase = TB_UNSET;
    cfg->conf_level = BMSTAT_DEFAULT_CONF;
    cfg->min_samples = BMSTAT_DEFAULT_MIN_SAMPLES;
    cfg->target_ci_pct = BMSTAT_DEFAULT_TARGET_CI;
    cfg->target_work = u64_from_u32(BMSTAT_DEFAULT_TARGET_WORK);
    cfg->deadline_sec = 0.0;
    cfg->min_steady_sec = BMSTAT_DEFAULT_MIN_STEADY;
    cfg->early_stop = 0;
    cfg->corr_check = 1;
    cfg->corr_floor = BMSTAT_DEFAULT_CORR_FLOOR;
}

static int emit_error_report(const struct bmstat_cfg *cfg,
                             enum bmstat_rate_st rst,
                             const char *detail)
{
    printf("BENCH_VER=1.0\n");
    printf("COMPONENT=BMSTAT\n");
    printf("INPUT_MODE=%s\n", INPUT_MODE_TAG);
    printf("UNIT=%s\n", cfg->unit);
    printf("TIME_BASE=%s\n", tbase_str(cfg->tbase));
    if (cfg->has_unit) {
        printf("RATE_UNIT=%s/SEC\n", cfg->unit);
    } else {
        printf("RATE_UNIT=UNSPECIFIED\n");
    }
    printf("RAW_RATE=UNAVAILABLE\n");
    printf("RATE_STATUS=%s\n", rate_status_str(rst));
    printf("ERROR_DETAIL=%s\n", detail);
    printf("STAT_STATUS=INVALID\n");
    if (fflush(stdout) == EOF || ferror(stdout)) {
        abort();
    }
    return fail_exit();
}

#ifndef BMSTAT_NO_MAIN
int main(int argc, char **argv)
{
    struct bmstat_cfg cfg;
    struct bmstat_state st;
    struct bmstat_result res;
    int i;
    int saw_sample_arg = 0;
    enum bmstat_rate_st err_st = RATE_OK;
    char num_buf[32];

    if (CHAR_BIT != 8 || sizeof(unsigned long) < 4) {
        fprintf(stderr, "BMSTAT: unsupported integer width\n");
        return fail_exit();
    }

    bmstat_init_cfg(&cfg);
    memset(&st, 0, sizeof(st));
#if BMSTAT_HAVE_POSIX
    st.wall_start_sec = wall_now_sec();
    st.has_wall_start = 1;
#else
    st.wall_start_time = time(NULL);
    st.has_wall_start = (st.wall_start_time != (time_t)-1) ? 1 : 0;
#endif

    /* First pass: parse configuration parameters (defer sample validation). */
    for (i = 1; i < argc; i++) {
        const char *arg = argv[i];
        const char *eq = strchr(arg, '=');
        char key[32];
        const char *val;
        size_t klen;
        int ovf = 0;

        if (eq == NULL) {
            return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                     "EXPECTED_KEY_VALUE");
        }
        klen = (size_t)(eq - arg);
        if (klen == 0 || klen >= sizeof(key)) {
            return emit_error_report(&cfg, RATE_INVALID_INPUT, "BAD_KEY");
        }
        memcpy(key, arg, klen);
        key[klen] = '\0';
        val = eq + 1;

        if (str_eq_upper(key, "MODE")) {
            if (str_eq_upper(val, "RATE")) {
                cfg.mode = MODE_RATE;
            } else if (str_eq_upper(val, "SAMPLES")) {
                cfg.mode = MODE_SAMPLES;
            } else {
                return emit_error_report(&cfg, RATE_INVALID_INPUT, "BAD_MODE");
            }
        } else if (str_eq_upper(key, "UNIT")) {
            if (!valid_unit_name(val)) {
                return emit_error_report(&cfg, RATE_INVALID_INPUT, "BAD_UNIT");
            }
            strcpy(cfg.unit, val);
            cfg.has_unit = 1;
        } else if (str_eq_upper(key, "TIME_BASE")) {
            if (str_eq_upper(val, "SEC")) {
                cfg.tbase = TB_SEC;
            } else if (str_eq_upper(val, "MS")) {
                cfg.tbase = TB_MS;
            } else if (str_eq_upper(val, "US")) {
                cfg.tbase = TB_US;
            } else {
                return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                         "BAD_TIME_BASE");
            }
            cfg.has_tbase = 1;
        } else if (str_eq_upper(key, "NUMERATOR")) {
            if (!parse_u64_dec(val, &cfg.raw_num, &ovf)) {
                return emit_error_report(
                    &cfg, ovf ? RATE_OVERFLOW : RATE_INVALID_INPUT,
                    ovf ? "NUMERATOR_OVERFLOW" : "BAD_NUMERATOR");
            }
            cfg.has_raw_num = 1;
        } else if (str_eq_upper(key, "DENOMINATOR")) {
            if (!parse_strict_double(val, &cfg.raw_den, &ovf)) {
                return emit_error_report(
                    &cfg, ovf ? RATE_OVERFLOW : RATE_INVALID_INTERVAL,
                    ovf ? "DENOMINATOR_OVERFLOW" : "BAD_DENOMINATOR");
            }
            cfg.has_raw_den = 1;
        } else if (str_eq_upper(key, "CONFIDENCE")) {
            unsigned long cl = 0UL;
            if (!parse_u32_dec(val, &cl) ||
                (cl != 90UL && cl != 95UL && cl != 99UL)) {
                return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                         "BAD_CONFIDENCE");
            }
            cfg.conf_level = (int)cl;
        } else if (str_eq_upper(key, "MIN_SAMPLES")) {
            unsigned long ms = 0UL;
            if (!parse_u32_dec(val, &ms) || ms < 2UL ||
                ms > BMSTAT_MAX_SAMPLES) {
                return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                         "BAD_MIN_SAMPLES");
            }
            cfg.min_samples = ms;
        } else if (str_eq_upper(key, "TARGET_CI_PCT")) {
            double tc = 0.0;
            if (!parse_strict_double(val, &tc, &ovf) || tc <= 0.0) {
                return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                         "BAD_TARGET_CI_PCT");
            }
            cfg.target_ci_pct = tc;
        } else if (str_eq_upper(key, "TARGET_WORK")) {
            u64_t tw;
            if (!parse_u64_dec(val, &tw, &ovf)) {
                return emit_error_report(
                    &cfg, ovf ? RATE_OVERFLOW : RATE_INVALID_INPUT,
                    "BAD_TARGET_WORK");
            }
            cfg.target_work = tw;
        } else if (str_eq_upper(key, "DEADLINE_SEC")) {
            double dl = 0.0;
            if (!parse_strict_double(val, &dl, &ovf) || dl < 0.0) {
                return emit_error_report(
                    &cfg, ovf ? RATE_OVERFLOW : RATE_INVALID_INPUT,
                    "BAD_DEADLINE_SEC");
            }
            cfg.deadline_sec = dl;
            cfg.has_deadline = 1;
        } else if (str_eq_upper(key, "MIN_STEADY_SEC")) {
            double ms = 0.0;
            if (!parse_strict_double(val, &ms, &ovf) || ms < 0.0) {
                return emit_error_report(
                    &cfg, ovf ? RATE_OVERFLOW : RATE_INVALID_INPUT,
                    "BAD_MIN_STEADY_SEC");
            }
            cfg.min_steady_sec = ms;
        } else if (str_eq_upper(key, "EARLY_STOP")) {
            if (!parse_yes_no(val, &cfg.early_stop)) {
                return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                         "BAD_EARLY_STOP");
            }
            cfg.has_early_stop = 1;
        } else if (str_eq_upper(key, "CORRELATED")) {
            if (!parse_yes_no(val, &cfg.explicit_correlated)) {
                return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                         "BAD_CORRELATED");
            }
        } else if (str_eq_upper(key, "CORR_CHECK")) {
            if (!parse_yes_no(val, &cfg.corr_check)) {
                return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                         "BAD_CORR_CHECK");
            }
        } else if (str_eq_upper(key, "CORR_THRESHOLD")) {
            double ct = 0.0;
            if (!parse_strict_double(val, &ct, &ovf) || ct <= 0.0 ||
                ct >= 1.0) {
                return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                         "BAD_CORR_THRESHOLD");
            }
            cfg.corr_floor = ct;
        } else if (str_eq_upper(key, "SAMPLE") ||
                   str_eq_upper(key, "SAMPLES") ||
                   str_eq_upper(key, "SAMPLES_FILE")) {
            saw_sample_arg = 1;
        } else {
            return emit_error_report(&cfg, RATE_INVALID_INPUT, "UNKNOWN_ARG");
        }
    }

    if (!cfg.has_unit) {
        return emit_error_report(&cfg, RATE_INVALID_INPUT, "MISSING_UNIT");
    }
    if (!cfg.has_tbase) {
        return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                 "MISSING_TIME_BASE");
    }

    if (cfg.mode == MODE_UNSET) {
        if (saw_sample_arg && (cfg.has_raw_num || cfg.has_raw_den)) {
            return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                     "CONFLICTING_MODE_ARGS");
        }
        if (saw_sample_arg) {
            cfg.mode = MODE_SAMPLES;
        } else if (cfg.has_raw_num || cfg.has_raw_den) {
            cfg.mode = MODE_RATE;
        } else {
            return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                     "NO_INPUT_DATA");
        }
    } else if (cfg.mode == MODE_RATE && saw_sample_arg) {
        return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                 "CONFLICTING_MODE_ARGS");
    } else if (cfg.mode == MODE_SAMPLES &&
               (cfg.has_raw_num || cfg.has_raw_den)) {
        return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                 "CONFLICTING_MODE_ARGS");
    }

    if (cfg.mode == MODE_RATE) {
        double elapsed_sec = 0.0;
        double rate = 0.0;
        enum bmstat_rate_st rst;

        if (!cfg.has_raw_num || !cfg.has_raw_den) {
            return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                     "MISSING_NUM_OR_DEN");
        }
        rst = compute_raw_rate(cfg.raw_num, cfg.raw_den, cfg.tbase,
                               &elapsed_sec, &rate);
        if (rst != RATE_OK) {
            return emit_error_report(&cfg, rst, rate_status_str(rst));
        }
        u64_to_dec(cfg.raw_num, num_buf, sizeof(num_buf));
        printf("BENCH_VER=1.0\n");
        printf("COMPONENT=BMSTAT\n");
        printf("INPUT_MODE=%s\n", INPUT_MODE_TAG);
        printf("MODE=RATE\n");
        printf("UNIT=%s\n", cfg.unit);
        printf("TIME_BASE=%s\n", tbase_str(cfg.tbase));
        printf("RATE_UNIT=%s/SEC\n", cfg.unit);
        printf("NUMERATOR=%s\n", num_buf);
        printf("DENOMINATOR=%.10g\n", cfg.raw_den);
        printf("ELAPSED_SEC=%.10g\n", elapsed_sec);
        printf("RAW_RATE=%.10g\n", rate);
        printf("RATE_STATUS=OK\n");
        printf("SAMPLE_COUNT=1\n");
        printf("CONFIDENCE_LEVEL=%d\n", cfg.conf_level);
        printf("DF=0\n");
        printf("UNCERTAINTY_STATUS=UNAVAILABLE\n");
        printf("UNCERTAINTY_REASON=INSUFFICIENT_SAMPLES\n");
        printf("CI_REL_PCT=NA\n");
        printf("CI95_PCT=NA\n");
        printf("STAT_STATUS=OK\n");
        if (fflush(stdout) == EOF || ferror(stdout)) {
            abort();
        }
        return 0;
    }

    /* Check already-exhausted deadline before opening any sample source. */
    if (cfg.has_deadline && cfg.deadline_sec <= 0.0) {
        st.stopped = 1;
        st.deadline_reached = 1;
        st.overrun = 1;
        st.stop_reason = STOP_DEADLINE_OVERRUN;
    }

    /* Second pass: ingest sample sources in exact CLI order; stop at cutoff. */
    for (i = 1; i < argc && !st.stopped; i++) {
        const char *arg = argv[i];
        const char *eq = strchr(arg, '=');
        char key[32];
        const char *val;
        size_t klen;

        if (eq == NULL) {
            continue;
        }
        klen = (size_t)(eq - arg);
        if (klen >= sizeof(key)) {
            continue;
        }
        memcpy(key, arg, klen);
        key[klen] = '\0';
        val = eq + 1;

        if (str_eq_upper(key, "SAMPLE")) {
            u64_t work;
            double dur;
            if (val[0] == '\0') {
                return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                         "EMPTY_SAMPLE_SOURCE");
            }
            if (!parse_sample_pair(val, &work, &dur, &err_st)) {
                return emit_error_report(&cfg, err_st,
                                         rate_status_str(err_st));
            }
            if (!bmstat_ingest_sample(&cfg, &st, work, dur, &err_st)) {
                return emit_error_report(&cfg, err_st,
                                         rate_status_str(err_st));
            }
        } else if (str_eq_upper(key, "SAMPLES")) {
            if (val[0] == '\0') {
                return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                         "EMPTY_SAMPLE_SOURCE");
            }
            if (!ingest_packed_samples(&cfg, &st, val, &err_st)) {
                return emit_error_report(&cfg, err_st,
                                         rate_status_str(err_st));
            }
        } else if (str_eq_upper(key, "SAMPLES_FILE")) {
            const char *detail = NULL;
            if (val[0] == '\0') {
                return emit_error_report(&cfg, RATE_INVALID_INPUT,
                                         "EMPTY_SAMPLE_SOURCE");
            }
            if (!load_samples_file(&cfg, &st, val, &err_st, &detail)) {
                return emit_error_report(
                    &cfg, err_st,
                    detail != NULL ? detail : rate_status_str(err_st));
            }
        }
    }

    if (st.count == 0UL && !st.overrun && !st.deadline_reached) {
        return emit_error_report(&cfg, RATE_INVALID_INTERVAL, "NO_SAMPLES");
    }

    bmstat_evaluate(&cfg, &st, cfg.early_stop ? st.seq_looks : 0UL, &res);
    if (res.rate_status != RATE_OK &&
        res.rate_status != RATE_DEADLINE_OVERRUN &&
        res.rate_status != RATE_DEADLINE_TIMEOUT) {
        return emit_error_report(&cfg, res.rate_status,
                                 rate_status_str(res.rate_status));
    }

    u64_to_dec(st.total_num, num_buf, sizeof(num_buf));
    printf("BENCH_VER=1.0\n");
    printf("COMPONENT=BMSTAT\n");
    printf("INPUT_MODE=%s\n", INPUT_MODE_TAG);
    printf("MODE=SAMPLES\n");
    printf("UNIT=%s\n", cfg.unit);
    printf("TIME_BASE=%s\n", tbase_str(cfg.tbase));
    printf("RATE_UNIT=%s/SEC\n", cfg.unit);
    printf("NUMERATOR=%s\n", num_buf);
    printf("DENOMINATOR=%.15g\n", st.total_den_raw);
    printf("ELAPSED_SEC=%.15g\n", st.total_sec);
    if (res.rate_status == RATE_OK) {
        printf("RAW_RATE=%.15g\n", res.raw_rate);
    } else {
        printf("RAW_RATE=UNAVAILABLE\n");
    }
    printf("RATE_STATUS=%s\n", rate_status_str(res.rate_status));
    printf("SAMPLE_COUNT=%lu\n", st.count);
    printf("CONFIDENCE_LEVEL=%d\n", cfg.conf_level);
    printf("METHOD=%s\n",
           (cfg.early_stop && st.seq_looks > 0UL) ? "STUDENT_T_SEQUENTIAL"
                                                  : "STUDENT_T");
    printf("DF=%lu\n", (st.count > 0UL) ? (st.count - 1UL) : 0UL);
    if (res.has_mean) {
        printf("SAMPLE_MEAN=%.17g\n", res.mean);
        printf("SAMPLE_MIN=%.17g\n", res.min_rate);
        printf("SAMPLE_MAX=%.17g\n", res.max_rate);
    } else {
        printf("SAMPLE_MEAN=UNAVAILABLE\n");
        printf("SAMPLE_MIN=UNAVAILABLE\n");
        printf("SAMPLE_MAX=UNAVAILABLE\n");
    }
    if (res.has_sd) {
        printf("SAMPLE_SD=%.10g\n", res.sd);
        printf("SAMPLE_SEM=%.10g\n", res.sem);
    } else {
        printf("SAMPLE_SD=UNAVAILABLE\n");
        printf("SAMPLE_SEM=UNAVAILABLE\n");
    }
    if (res.has_cv) {
        printf("SAMPLE_CV_PCT=%.6g\n", res.cv_pct);
    } else {
        printf("SAMPLE_CV_PCT=UNAVAILABLE\n");
    }
    if (res.has_lag1) {
        printf("LAG1_AUTOCORR=%.6f\n", res.lag1);
    } else {
        printf("LAG1_AUTOCORR=UNAVAILABLE\n");
    }
    if (res.has_max_autocorr) {
        printf("MAX_AUTOCORR=%.6f\n", res.max_autocorr);
        printf("MAX_AUTOCORR_LAG=%lu\n", res.max_autocorr_lag);
    } else {
        printf("MAX_AUTOCORR=UNAVAILABLE\n");
        printf("MAX_AUTOCORR_LAG=UNAVAILABLE\n");
    }
    printf("UNCERTAINTY_STATUS=%s\n",
           res.unc_avail ? "AVAILABLE" : "UNAVAILABLE");
    printf("UNCERTAINTY_REASON=%s\n", unc_reason_str(res.unc_reason));
    if (res.unc_avail) {
        printf("T_CRIT=%.6f\n", res.t_crit);
        printf("CI_HALF=%.10g\n", res.ci_half);
        printf("CI_LOW=%.17g\n", res.ci_low);
        printf("CI_HIGH=%.17g\n", res.ci_high);
        printf("CI_REL_PCT=%.6g\n", res.ci_rel_pct);
        if (cfg.conf_level == 95) {
            printf("CI95_PCT=%.6g\n", res.ci_rel_pct);
        } else {
            printf("CI95_PCT=NA\n");
        }
    } else {
        printf("T_CRIT=UNAVAILABLE\n");
        printf("CI_HALF=UNAVAILABLE\n");
        printf("CI_LOW=UNAVAILABLE\n");
        printf("CI_HIGH=UNAVAILABLE\n");
        printf("CI_REL_PCT=NA\n");
        printf("CI95_PCT=NA\n");
    }
    printf("TARGET_CI_PCT=%.6g\n", cfg.target_ci_pct);
    if (cfg.has_deadline) {
        printf("DEADLINE_SEC=%.15g\n", cfg.deadline_sec);
    } else {
        printf("DEADLINE_SEC=NONE\n");
    }
    printf("MIN_STEADY_SEC=%.15g\n", cfg.min_steady_sec);
    printf("DEADLINE_REACHED=%s\n", st.deadline_reached ? "YES" : "NO");
    if (st.has_overrun_diag) {
        printf("OVERRUN_ELAPSED_SEC=%.15g\n", st.overrun_sec);
    }
    if (!res.unc_avail) {
        printf("PRECISION_STATUS=UNAVAILABLE\n");
    } else {
        printf("PRECISION_STATUS=%s\n", res.precision_met ? "MET" : "UNMET");
    }
    printf("STOP_REASON=%s\n", stop_reason_str(st.stop_reason));
    if (st.overrun) {
        printf("STAT_STATUS=OVERRUN\n");
    } else if (st.deadline_reached && !res.precision_met) {
        printf("STAT_STATUS=DEADLINE_STOP\n");
    } else {
        printf("STAT_STATUS=OK\n");
    }

    if (fflush(stdout) == EOF || ferror(stdout)) {
        abort();
    }
    return 0;
}
#endif
