/* Portable C89 private-pool policy, manifest, bounds, and readback engine. */
#ifndef __OS400__
#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif
#endif
#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef __OS400__
#include <sys/stat.h>
#endif

static void emit_out(FILE *out, const char *fmt, ...)
{
    va_list ap;
    if (out == NULL) {
        return;
    }
    va_start(ap, fmt);
    vfprintf(out, fmt, ap);
    va_end(ap);
}

#define U32_MASK 0xFFFFFFFFUL
#define S32_SIGN_BIT 0x80000000UL
#define S32_MAX_UL 0x7FFFFFFFUL
#define OWN_BAK_PATH_SZ 264

#define SSTS0300_HDR_LEN 44UL
#define SSTS0300_POOL_MIN 84UL
#define SSTS0300_POOL_LONG_MIN 96UL
#define SBSI0100_MIN_LEN 136UL
#define JOBI0150_MIN_LEN 116UL
#define JOBI0200_MIN_LEN 62UL
#define OBJD0200_MIN_LEN 150UL
#define MBRD0100_MIN_LEN 134UL
#define JOBQ0100_MIN_LEN 122UL
#define JOBQ0100_EXT_LEN 132UL

#define SSTS0300_BUF_SZ 16384
#define SYSVAL_BUF_SZ 1024
#define SBSI0100_BUF_SZ 512
#define JOBI0150_BUF_SZ 256
#define OBJD0200_BUF_SZ 256
#define MBRD0100_BUF_SZ 256
#define JOBQ0100_BUF_SZ 160
#ifndef __OS400__
#define MAX_FIXTURE_SZ 65536
#endif

/* OS/400 CRTSBSD/CHGSBSD/SBSI0100 4-byte KiB bounds & pool activity range. */
#define MIN_POOL_KB 256UL
#define REL_MAX_POOL_KB_32 S32_MAX_UL
#define REL_MAX_POOL_ACTLVL 32767UL
#define BASE_HEADROOM_KB 1024UL

#define OWN_MAGIC_STR "BMSUITE_POOL_OWN_V1"
#define QJOB_STR_SZ 32

#ifdef __OS400__
#pragma linkage(QWCRSSTS, OS)
void QWCRSSTS(void *rcv, int *rcv_len, char *fmt, char *reset, void *err);
#pragma linkage(QWCRSVAL, OS)
void QWCRSVAL(void *rcv, int *rcv_len, int *cnt, char *names, void *err);
#pragma linkage(QWDRSBSD, OS)
void QWDRSBSD(void *rcv, int *rcv_len, char *fmt, char *sbs_qual, void *err);
#pragma linkage(QUSRJOBI, OS)
void QUSRJOBI(void *rcv, int *rcv_len, char *fmt, char *job_qual,
              char *int_job_id, void *err);
#pragma linkage(QUSROBJD, OS)
void QUSROBJD(void *rcv, int *rcv_len, char *fmt, char *obj_qual,
              char *obj_type, void *err);
#pragma linkage(QUSRMBRD, OS)
void QUSRMBRD(void *rcv, int *rcv_len, char *fmt, char *file_qual,
              char *mbr_name, char *ovr_proc, void *err);
#pragma linkage(QMHRCVPM, OS)
void QMHRCVPM(void *rcv, int *rcv_len, char *fmt, char *stack_entry,
              int *stack_cnt, char *msg_type, char *msg_key,
              int *wait_time, char *msg_act, void *err);
#pragma linkage(QSYRUSRA, OS)
void QSYRUSRA(void *rcv, int *rcv_len, char *fmt, char *user_prf,
              char *obj_qual, char *obj_type, void *err);
#pragma linkage(QSPRJOBQ, OS)
void QSPRJOBQ(void *rcv, int *rcv_len, char *fmt, char *qual_jobq, void *err);
#pragma linkage(QCAPCMD, OS)
void QCAPCMD(char *src_cmd, int *src_len, void *opt_ctl, int *opt_len,
             char *opt_fmt, char *chg_cmd, int *chg_len_prov,
             int *chg_len_avail, void *err);
#define INPUT_MODE_TAG "LIVE_OS400"
#define SRC_SSTS0300 "SSTS0300"
#define SRC_QWCRSVAL "QWCRSVAL"
#define SRC_QWDRSBSD "QWDRSBSD"
#define SRC_QUSRJOBI "QUSRJOBI"
#define SRC_QUSROBJD "QUSROBJD"
#else
#define INPUT_MODE_TAG "FIXTURE"
#define SRC_SSTS0300 "FIXTURE_SSTS0300"
#define SRC_QWCRSVAL "FIXTURE_QWCRSVAL"
#define SRC_QWDRSBSD "FIXTURE_QWDRSBSD"
#define SRC_QUSRJOBI "FIXTURE_QUSRJOBI"
#define SRC_QUSROBJD "FIXTURE_QUSROBJD"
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

enum pool_action {
    ACT_PLAN = 0,
    ACT_INSPECT_SBS,
    ACT_VERIFY_ALLOC,
    ACT_VERIFY_WORKER,
    ACT_CHECK_STOP_ID,
    ACT_CHECK_INACTIVE,
    ACT_OWN_READ,
    ACT_OWN_SAVE,
    ACT_VERIFY_OBJ,
    ACT_CHECK_JOB_END,
    ACT_PREPARE,
    ACT_VERIFY_PF,
    ACT_WRITE_RTAG,
    ACT_CHECK_RTAG,
    ACT_PRINT_WRK,
    ACT_SUBMIT_WORKER,
    ACT_APPEND_PJOB,
    ACT_LOAD_PJOB_LOG,
    ACT_SYNC_PJOB_LOG,
    ACT_PRINT_WRK_ALL,
    ACT_CHECK_PLOG,
    ACT_VERIFY_LOCK
};

struct rel_bounds {
    int valid;
    int sbsi_has_units;
    char release[16];
    char arch[16];
    unsigned long min_pool_kb;
    u64_t max_pool_kb;
    unsigned long max_actlvl;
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
    unsigned long nondb_fault_tenths;
    char pool_name[12];
    char sbs_name[12];
    char sbs_lib[12];
    char paging_opt[12];
};

struct ssts0300_info {
    enum lay_stat status;
    unsigned long num_pools;
    unsigned long len_pool;
    u64_t total_stg_kb;
    int total_stg_ovf;
    int total_stg_exact;
    struct pool_entry mach_pool;
    struct pool_entry base_pool;
    struct pool_entry target_by_id;
    struct pool_entry target_by_sbs;
    unsigned long sbs_match_count;
    char err_id[12];
};

struct sysval_info {
    enum lay_stat status;
    int qpfradj_avail;
    int qpfradj_val;
    char qpfradj_src[32];
    int qmaxact_avail;
    int qmaxact_nomax;
    unsigned long qmaxact_val;
    char qmaxact_src[32];
    int qbaspool_avail;
    int qbaspool_exact;
    unsigned long qbaspool_val;
    char qbaspool_src[32];
};

struct sbsi0100_info {
    enum lay_stat status;
    char sbs_status[16];
    int max_jobs_nomax;
    unsigned long max_jobs;
    unsigned long active_jobs;
    unsigned long num_pools;
    unsigned long pool1_id;
    char pool1_name[16];
    unsigned long pool2_id;
    char pool2_name[16];
    u64_t pool2_size_kb;
    unsigned long pool2_actlvl;
    char err_id[12];
};

struct jobi0150_info {
    enum lay_stat status;
    char job_name[12];
    char user_name[12];
    char job_num[8];
    char job_type;
    unsigned long run_pty;
    unsigned long time_slice;
    unsigned long sys_pool_id;
    char job_status[12];
    char err_id[12];
};

struct objd0200_info {
    enum lay_stat status;
    char obj_name[12];
    char obj_lib[12];
    char obj_type[12];
    char obj_attr[12];
    char crt_ts[16];
    char text_desc[56];
    char err_id[12];
};

struct usra0100_info {
    enum lay_stat status;
    char obj_aut[12];
    char autl_name[12];
    int is_public_exclude;
    char err_id[12];
};

struct mbrd0100_info {
    enum lay_stat status;
    char db_file[12];
    char db_lib[12];
    char db_mbr[12];
    char text_desc[56];
    char err_id[12];
};

struct jobq0100_info {
    enum lay_stat status;
    unsigned long num_jobs;
    char jq_status[12];
    char sbs_name[12];
    char sbs_lib[12];
    int has_sbs_lib;
    char err_id[12];
};

struct pjob_list {
    char (*items)[QJOB_STR_SZ];
    size_t count;
    size_t cap;
    size_t *ht_slots;
    size_t ht_cap;
};

struct own_record {
    int valid;
    int file_exists;
    int has_content;
    int has_own_magic;
    int identity_confirmed;
    int identity_mismatch;
    int parse_err;
    int read_error;
    int clean_truncated;
    int recovered_from_bak;
    unsigned long gen;
    char lib[12];
    char sbs[12];
    int jobq;
    int cls;
    int jobd;
    int sbsd;
    int started;
    int chgd;
    int starting;
    int changing;
    u64_t prev_kb;
    unsigned long prev_act;
    char crt_jobq[16];
    char crt_cls[16];
    char crt_jobd[16];
    char crt_sbsd[16];
    char unresolved_sbm[16];
    char reserved_rtag[8];
    char creating_obj[32];
    unsigned long pjob_log_count;
    struct pjob_list pjobs;
};

struct pool_args {
    enum pool_action action;
    char release[16];
    int release_set;
    int release_invalid;
    char pool_sbs[12];
    char pool_sbslib[12];
    char obj_type[12];
    char pf_name[12];
    char qual_job[QJOB_STR_SZ];
    char expect_job[QJOB_STR_SZ];
    char worker_pgm[12];
    char run_tag[8];
    int has_pool_req;
    int pool_req_auto;
    int pool_req_invalid;
    u64_t pool_req_kb;
    int has_actlvl_req;
    int actlvl_req_invalid;
    unsigned long actlvl_req;
    int strict_match;
    int owner_verified;
    int sbs_exists;
    int has_jobqe_attached;
    int jobqe_attached;
    int jobqe_foreign;
    int has_jobqe_maxact;
    int jobqe_maxact_nomax;
    unsigned long jobqe_maxact;
    int has_jobqe_maxpty5;
    int jobqe_maxpty5_nomax;
    unsigned long jobqe_maxpty5;
    int has_rtge_poolid;
    unsigned long rtge_poolid;
    int has_rtge_maxact;
    int rtge_maxact_nomax;
    unsigned long rtge_maxact;
    int sbs_entries_err;
    int rtge_ambiguous;
    int rtge_bad_pgm;
    char rtge_cls[24];
    char sbs_entries_file[256];
    char own_file[256];
    char own_bak[256];
    char rtag_file[256];
    char rtag_mbr[12];
    char pjob_log[256];
    char pjob_mbr[12];
    int expect_owner;
    int allow_failed;
    char wrk_file[256];
    char wrk_mbr[12];
    unsigned long wrk_idx;
    int wrk_idx_invalid;
    unsigned long expect_count;
    char out_file[256];
    int quiet;
    /* Explicit merge updates for ACTION=OWN_SAVE. */
    int set_jobq;
    int val_jobq;
    int set_cls;
    int val_cls;
    int set_jobd;
    int val_jobd;
    int set_sbsd;
    int val_sbsd;
    int set_started;
    int val_started;
    int set_chgd;
    int val_chgd;
    int set_starting;
    int val_starting;
    int set_changing;
    int val_changing;
    int set_prev_kb;
    u64_t val_prev_kb;
    int set_prev_act;
    unsigned long val_prev_act;
    int set_unresolved;
    char val_unresolved[16];
    int set_rtag;
    char val_rtag[8];
    int set_creating;
    char val_creating[32];
    int add_pjob;
    char val_add_pjob[QJOB_STR_SZ];
    int del_pjob;
    char val_del_pjob[QJOB_STR_SZ];
    int clear_pjobs;
    int inc_pjob_log_cnt;
    int capture_obj;
#ifndef __OS400__
    char ssts0300_file[256];
    char sysval_file[256];
    char sbsi0100_file[256];
    char jobi0150_file[256];
    char jobi0200_file[256];
    char objd0200_file[256];
    char objd_jobd_file[256];
    char objd_jobq_file[256];
    char objd_cls_file[256];
    char mbrd0100_file[256];
    char wrk_mbrd_file[256];
    char usra0100_file[256];
    char jobq0100_file[256];
    char cpc1221_file[256];
    int cpc1221_file_set;
    int cpc1221_file_invalid;
    char ssts0300_err[16];
    char sbsi0100_err[16];
    char jobi0150_err[16];
    char jobi0200_err[16];
    char objd0200_err[16];
    char jobq0100_err[16];
    char submit_err[16];
    int sv_from_param;
    int fail_own_write;
    int fail_clear_own_write;
    int fail_bak_write;
    int fail_remove_cpc;
#endif
    struct sysval_info sv;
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

static unsigned long pjob_hash_str(const char *s)
{
    unsigned long h = 5381UL;
    while (*s != '\0') {
        h = (((h << 5) + h) ^ (unsigned long)(unsigned char)(*s)) & U32_MASK;
        s++;
    }
    return h;
}

static void pjob_init(struct pjob_list *pl)
{
    pl->items = NULL;
    pl->count = 0;
    pl->cap = 0;
    pl->ht_slots = NULL;
    pl->ht_cap = 0;
}

static void pjob_free(struct pjob_list *pl)
{
    if (pl->items != NULL) {
        free(pl->items);
        pl->items = NULL;
    }
    if (pl->ht_slots != NULL) {
        free(pl->ht_slots);
        pl->ht_slots = NULL;
    }
    pl->count = 0;
    pl->cap = 0;
    pl->ht_cap = 0;
}

static int pjob_rehash(struct pjob_list *pl, size_t new_ht_cap)
{
    size_t *nslots;
    size_t i;
    size_t mask;

    nslots = (size_t *)calloc(new_ht_cap, sizeof(size_t));
    if (nslots == NULL) {
        return 0;
    }
    mask = new_ht_cap - 1;
    for (i = 0; i < pl->count; i++) {
        size_t pos = (size_t)(pjob_hash_str(pl->items[i]) & mask);
        while (nslots[pos] != 0) {
            pos = (pos + 1) & mask;
        }
        nslots[pos] = i + 1;
    }
    if (pl->ht_slots != NULL) {
        free(pl->ht_slots);
    }
    pl->ht_slots = nslots;
    pl->ht_cap = new_ht_cap;
    return 1;
}

static int pjob_contains(const struct pjob_list *pl, const char *qjob)
{
    size_t mask;
    size_t pos;

    if (qjob == NULL || pl->ht_slots == NULL || pl->ht_cap == 0) {
        return 0;
    }
    mask = pl->ht_cap - 1;
    pos = (size_t)(pjob_hash_str(qjob) & mask);
    while (pl->ht_slots[pos] != 0) {
        size_t idx = pl->ht_slots[pos] - 1;
        if (strcmp(pl->items[idx], qjob) == 0) {
            return 1;
        }
        pos = (pos + 1) & mask;
    }
    return 0;
}

static int is_valid_qual_job(const char *s);

static int pjob_add(struct pjob_list *pl, const char *qjob)
{
    size_t mask;
    size_t pos;

    if (qjob == NULL || qjob[0] == '\0' || strcmp(qjob, "NONE") == 0 ||
        strlen(qjob) >= QJOB_STR_SZ || !is_valid_qual_job(qjob)) {
        return 0;
    }
    if (pjob_contains(pl, qjob)) {
        return 0;
    }
    if (pl->count >= pl->cap) {
        size_t ncap = (pl->cap == 0) ? 16 : (pl->cap * 2);
        char (*nitems)[QJOB_STR_SZ];
        if (ncap < pl->cap || ncap > 65536) {
            return 0;
        }
        nitems = (char (*)[QJOB_STR_SZ])realloc(pl->items,
                                                ncap * QJOB_STR_SZ);
        if (nitems == NULL) {
            return 0;
        }
        pl->items = nitems;
        pl->cap = ncap;
    }
    if (pl->ht_cap == 0 || (pl->count + 1) * 2 >= pl->ht_cap) {
        size_t nhcap = (pl->ht_cap == 0) ? 64 : (pl->ht_cap * 2);
        if (nhcap < pl->ht_cap || nhcap > 131072) {
            return 0;
        }
        if (!pjob_rehash(pl, nhcap)) {
            return 0;
        }
    }
    strcpy(pl->items[pl->count], qjob);
    mask = pl->ht_cap - 1;
    pos = (size_t)(pjob_hash_str(qjob) & mask);
    while (pl->ht_slots[pos] != 0) {
        pos = (pos + 1) & mask;
    }
    pl->ht_slots[pos] = pl->count + 1;
    pl->count++;
    return 1;
}

static void pjob_remove(struct pjob_list *pl, const char *qjob)
{
    size_t i;
    for (i = 0; i < pl->count; i++) {
        if (strcmp(pl->items[i], qjob) == 0) {
            size_t j;
            for (j = i + 1; j < pl->count; j++) {
                strcpy(pl->items[j - 1], pl->items[j]);
            }
            pl->count--;
            if (pl->ht_cap > 0) {
                (void)pjob_rehash(pl, pl->ht_cap);
            }
            return;
        }
    }
}

static void own_init(struct own_record *rec)
{
    memset(rec, 0, sizeof(*rec));
    strcpy(rec->unresolved_sbm, "NONE");
    strcpy(rec->reserved_rtag, "NONE");
    strcpy(rec->creating_obj, "NONE");
    pjob_init(&rec->pjobs);
}

static void own_free(struct own_record *rec)
{
    pjob_free(&rec->pjobs);
}

static u64_t u64_make(unsigned long hi, unsigned long lo)
{
    u64_t v;
    v.hi = hi & U32_MASK;
    v.lo = lo & U32_MASK;
    return v;
}

static u64_t u64_zero(void)
{
    return u64_make(0UL, 0UL);
}

static u64_t u64_from_u32(unsigned long x)
{
    return u64_make(0UL, x);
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

static u64_t u64_sub_clamped(u64_t a, u64_t b)
{
    u64_t res;
    unsigned long borrow;

    if (u64_cmp(a, b) <= 0) {
        return u64_zero();
    }
    borrow = (a.lo < b.lo) ? 1UL : 0UL;
    res.lo = (a.lo - b.lo) & U32_MASK;
    res.hi = (a.hi - b.hi - borrow) & U32_MASK;
    return res;
}

static u64_t u64_shr2(u64_t v)
{
    u64_t res;
    res.lo = ((v.lo >> 2) | ((v.hi & 3UL) << 30)) & U32_MASK;
    res.hi = (v.hi >> 2) & U32_MASK;
    return res;
}

static u64_t u64_shl10(u64_t v, int *ovf)
{
    u64_t res;
    if ((v.hi & 0xFFC00000UL) != 0UL) {
        *ovf = 1;
        return u64_zero();
    }
    res.hi = (((v.hi << 10) & U32_MASK) | ((v.lo >> 22) & 0x3FFUL)) & U32_MASK;
    res.lo = (v.lo << 10) & U32_MASK;
    return res;
}

static u64_t u64_align4_down(u64_t v)
{
    u64_t res;
    res.hi = v.hi & U32_MASK;
    res.lo = v.lo & 0xFFFFFFFCUL;
    return res;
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
        if (!u64_mul10_add(&acc, (unsigned long)(c - (unsigned char)'0'))) {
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

static int parse_bit01(const char *s, int *out)
{
    if (strcmp(s, "0") == 0) {
        *out = 0;
        return 1;
    }
    if (strcmp(s, "1") == 0) {
        *out = 1;
        return 1;
    }
    return 0;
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

static int copy_trim_exact(const char *src, size_t src_len,
                           char *dst, size_t dst_sz)
{
    size_t start = 0;
    size_t end = src_len;
    size_t n;
    size_t i;

    if (dst_sz == 0) {
        return 0;
    }
    while (start < src_len &&
           (src[start] == ' ' || src[start] == '\r' || src[start] == '\n')) {
        start++;
    }
    while (end > start &&
           (src[end - 1] == ' ' || src[end - 1] == '\r' ||
            src[end - 1] == '\n')) {
        end--;
    }
    n = end - start;
    if (n >= dst_sz) {
        dst[0] = '\0';
        return 0;
    }
    for (i = 0; i < n; i++) {
        unsigned char c = (unsigned char)src[start + i];
        if (!isprint(c)) {
            dst[0] = '\0';
            return 0;
        }
        dst[i] = (char)c;
    }
    dst[n] = '\0';
    return 1;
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

static int is_valid_obj10(const char *s)
{
    size_t i;
    size_t len;
    if (s == NULL) {
        return 0;
    }
    len = strlen(s);
    if (len == 0 || len > 10) {
        return 0;
    }
    if (!isalpha((unsigned char)s[0])) {
        return 0;
    }
    for (i = 1; i < len; i++) {
        unsigned char c = (unsigned char)s[i];
        if (!isalnum(c) && c != '_') {
            return 0;
        }
    }
    return 1;
}

static int is_bmwrkt_mbr(const char *s, char prefix)
{
    int i;
    if (s == NULL || strlen(s) != 5 ||
        toupper((unsigned char)s[0]) != toupper((unsigned char)prefix)) {
        return 0;
    }
    for (i = 1; i < 5; i++) {
        if (!isdigit((unsigned char)s[i])) {
            return 0;
        }
    }
    return 1;
}

static int is_valid_crt_ts(const char *s)
{
    static const int mdays[12] = {
        31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31
    };
    int i;
    int yy;
    int mm;
    int dd;
    int hh;
    int mi;
    int ss;
    int full_yr;
    int leap;
    int max_d;

    if (s == NULL || strlen(s) != 13) {
        return 0;
    }
    for (i = 0; i < 13; i++) {
        if (!isdigit((unsigned char)s[i])) {
            return 0;
        }
    }
    if (s[0] != '0' && s[0] != '1') {
        return 0;
    }
    yy = ((int)(unsigned char)s[1] - (int)(unsigned char)'0') * 10 +
         ((int)(unsigned char)s[2] - (int)(unsigned char)'0');
    mm = ((int)(unsigned char)s[3] - (int)(unsigned char)'0') * 10 +
         ((int)(unsigned char)s[4] - (int)(unsigned char)'0');
    dd = ((int)(unsigned char)s[5] - (int)(unsigned char)'0') * 10 +
         ((int)(unsigned char)s[6] - (int)(unsigned char)'0');
    hh = ((int)(unsigned char)s[7] - (int)(unsigned char)'0') * 10 +
         ((int)(unsigned char)s[8] - (int)(unsigned char)'0');
    mi = ((int)(unsigned char)s[9] - (int)(unsigned char)'0') * 10 +
         ((int)(unsigned char)s[10] - (int)(unsigned char)'0');
    ss = ((int)(unsigned char)s[11] - (int)(unsigned char)'0') * 10 +
         ((int)(unsigned char)s[12] - (int)(unsigned char)'0');
    if (mm < 1 || mm > 12 || hh > 23 || mi > 59 || ss > 59) {
        return 0;
    }
    full_yr = 1900 +
              ((int)(unsigned char)s[0] - (int)(unsigned char)'0') * 100 + yy;
    leap = ((full_yr % 4 == 0 && full_yr % 100 != 0) ||
            (full_yr % 400 == 0));
    max_d = (mm == 2 && leap) ? 29 : mdays[mm - 1];
    if (dd < 1 || dd > max_d) {
        return 0;
    }
    return 1;
}

static int is_valid_user10(const char *s)
{
    size_t i;
    size_t len;
    if (s == NULL) {
        return 0;
    }
    len = strlen(s);
    if (len == 0 || len > 10) {
        return 0;
    }
    if (isdigit((unsigned char)s[0])) {
        return 0;
    }
    for (i = 0; i < len; i++) {
        unsigned char c = (unsigned char)s[i];
        if (!isgraph(c)) {
            return 0;
        }
        if (c == (unsigned char)'/' || c == (unsigned char)'\'' ||
            c == (unsigned char)'"' || c == (unsigned char)'(' ||
            c == (unsigned char)')' || c == (unsigned char)';' ||
            c == (unsigned char)'*' || c == (unsigned char)'=' ||
            c == (unsigned char)':') {
            return 0;
        }
    }
    return 1;
}

static int is_valid_qual_job(const char *s)
{
    const char *s1;
    const char *s2;
    size_t i;
    char usr[12];
    char jnam[12];
    size_t ulen;
    size_t jlen;

    if (s == NULL || s[0] == '\0' || strlen(s) >= QJOB_STR_SZ) {
        return 0;
    }
    s1 = strchr(s, '/');
    if (s1 == NULL || (size_t)(s1 - s) != 6) {
        return 0;
    }
    for (i = 0; i < 6; i++) {
        if (!isdigit((unsigned char)s[i])) {
            return 0;
        }
    }
    s2 = strchr(s1 + 1, '/');
    if (s2 == NULL || strchr(s2 + 1, '/') != NULL) {
        return 0;
    }
    ulen = (size_t)(s2 - (s1 + 1));
    jlen = strlen(s2 + 1);
    if (ulen == 0 || ulen > 10 || jlen == 0 || jlen > 10) {
        return 0;
    }
    memcpy(usr, s1 + 1, ulen);
    usr[ulen] = '\0';
    memcpy(jnam, s2 + 1, jlen);
    jnam[jlen] = '\0';
    return (is_valid_user10(usr) && is_valid_obj10(jnam));
}

static int read_line_no_nul(FILE *fp, char *buf, size_t sz,
                            int *saw_nul, int *saw_trunc)
{
    size_t pos = 0;
    int got_any = 0;
    int ch;

    *saw_nul = 0;
    *saw_trunc = 0;
    if (sz == 0) {
        return 0;
    }
    buf[0] = '\0';
    while ((ch = fgetc(fp)) != EOF) {
        got_any = 1;
        if (ch == '\n') {
            break;
        }
        if (ch == '\0') {
            *saw_nul = 1;
            continue;
        }
        if (pos + 1 < sz) {
            buf[pos++] = (char)ch;
        } else {
            *saw_trunc = 1;
        }
    }
    buf[pos] = '\0';
    return got_any;
}

static int is_shared_pool_name(const char *name)
{
    if (name == NULL || name[0] == '\0') {
        return 0;
    }
    return (name[0] == '*') ? 1 : 0;
}

static int is_reserved_system_name(const char *name)
{
    static const char *const reserved[] = {
        "QSYS", "QGPL", "QTEMP", "QUSRSYS", "QBATCH", "QINTER", "QCTL",
        "QSPL", "QCMN", "QSERVER", "QUSRWRK", "QHTTPSVR", "QBASE",
        "*BASE", "*MACHINE", "*INTERACT", "*SPOOL"
    };
    size_t i;
    for (i = 0; i < sizeof(reserved) / sizeof(reserved[0]); i++) {
        if (str_eq_upper(name, reserved[i])) {
            return 1;
        }
    }
    return 0;
}

static int is_supported_worker_release(const char *rel)
{
    if (rel == NULL) {
        return 0;
    }
    return (str_eq_upper(rel, "V2R3M0") ||
            str_eq_upper(rel, "V3R1M0") ||
            str_eq_upper(rel, "V3R2M0") ||
            str_eq_upper(rel, "V4R4M0") ||
            str_eq_upper(rel, "V5R2M0"));
}

static void resolve_release_bounds(const char *release, struct rel_bounds *rb)
{
    memset(rb, 0, sizeof(*rb));
    rb->min_pool_kb = MIN_POOL_KB;
    rb->max_pool_kb = u64_from_u32(REL_MAX_POOL_KB_32);
    rb->max_actlvl = REL_MAX_POOL_ACTLVL;

    if (str_eq_upper(release, "V2R3M0") ||
        str_eq_upper(release, "V3R1M0") ||
        str_eq_upper(release, "V3R2M0")) {
        rb->valid = 1;
        rb->sbsi_has_units = 0;
        to_upper_copy(release, rb->release, sizeof(rb->release));
        strcpy(rb->arch, "CISC_IMPI");
    } else if (str_eq_upper(release, "V4R4M0") ||
               str_eq_upper(release, "V5R2M0") ||
               str_eq_upper(release, "V5R4M0")) {
        rb->valid = 1;
        rb->sbsi_has_units = 0;
        to_upper_copy(release, rb->release, sizeof(rb->release));
        strcpy(rb->arch, "POWER");
    } else if (str_eq_upper(release, "V6R1M0") ||
               str_eq_upper(release, "V7R1M0") ||
               str_eq_upper(release, "V7R4M0") ||
               str_eq_upper(release, "V7R5M0")) {
        rb->valid = 1;
        rb->sbsi_has_units = 1;
        to_upper_copy(release, rb->release, sizeof(rb->release));
        strcpy(rb->arch, "POWER");
    } else {
        rb->valid = 0;
        rb->sbsi_has_units = 0;
        strcpy(rb->release, "UNSUPPORTED");
        strcpy(rb->arch, "UNKNOWN");
        rb->max_pool_kb = u64_zero();
    }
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

static void set_qpfradj(struct sysval_info *sv, const char *val,
                        const char *src)
{
    char tmp[16];
    unsigned long n;
    if (copy_trim_exact(val, strlen(val), tmp, sizeof(tmp)) &&
        parse_u32_dec(tmp, &n) && n <= 3UL) {
        sv->qpfradj_val = (int)n;
        copy_trim_exact(src, strlen(src), sv->qpfradj_src,
                        sizeof(sv->qpfradj_src));
        sv->qpfradj_avail = 1;
    }
}

static void set_qmaxact_bin(struct sysval_info *sv, unsigned long raw,
                            const char *src)
{
    if (is_neg_be32(raw)) {
        return;
    }
    if (raw == 32767UL) {
        sv->qmaxact_nomax = 1;
        sv->qmaxact_val = 0UL;
        copy_trim_exact(src, strlen(src), sv->qmaxact_src,
                        sizeof(sv->qmaxact_src));
        sv->qmaxact_avail = 1;
    } else if (raw >= 2UL && raw <= 32766UL) {
        sv->qmaxact_nomax = 0;
        sv->qmaxact_val = raw;
        copy_trim_exact(src, strlen(src), sv->qmaxact_src,
                        sizeof(sv->qmaxact_src));
        sv->qmaxact_avail = 1;
    }
}

static void set_qbaspool_bin(struct sysval_info *sv, unsigned long raw,
                             const char *src)
{
    if (!is_neg_be32(raw) && raw >= 32UL && raw <= S32_MAX_UL) {
        sv->qbaspool_val = raw;
        sv->qbaspool_exact = (raw < S32_MAX_UL) ? 1 : 0;
        copy_trim_exact(src, strlen(src), sv->qbaspool_src,
                        sizeof(sv->qbaspool_src));
        sv->qbaspool_avail = 1;
    }
}

#ifndef __OS400__
static void set_qmaxact_str(struct sysval_info *sv, const char *val,
                            const char *src)
{
    char tmp[16];
    unsigned long n;
    if (!copy_trim_exact(val, strlen(val), tmp, sizeof(tmp))) {
        return;
    }
    if (str_eq_upper(tmp, "*NOMAX")) {
        set_qmaxact_bin(sv, 32767UL, src);
    } else if (parse_u32_dec(tmp, &n)) {
        set_qmaxact_bin(sv, n, src);
    }
}

static void set_qbaspool_str(struct sysval_info *sv, const char *val,
                             const char *src)
{
    char tmp[16];
    unsigned long n;
    if (copy_trim_exact(val, strlen(val), tmp, sizeof(tmp)) &&
        parse_u32_dec(tmp, &n)) {
        set_qbaspool_bin(sv, n, src);
    }
}
#endif

static int decode_qwcrsval(const unsigned char *buf, size_t buf_len,
                           struct sysval_info *sv, const char *src_tag)
{
    struct sysval_info tmp;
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
        if (str_eq_upper(name, "QPFRADJ")) {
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
        }
    }

    if (tmp.qpfradj_avail) {
        sv->qpfradj_avail = 1;
        sv->qpfradj_val = tmp.qpfradj_val;
        strcpy(sv->qpfradj_src, tmp.qpfradj_src);
    }
    if (tmp.qmaxact_avail) {
        sv->qmaxact_avail = 1;
        sv->qmaxact_nomax = tmp.qmaxact_nomax;
        sv->qmaxact_val = tmp.qmaxact_val;
        strcpy(sv->qmaxact_src, tmp.qmaxact_src);
    }
    if (tmp.qbaspool_avail) {
        sv->qbaspool_avail = 1;
        sv->qbaspool_exact = tmp.qbaspool_exact;
        sv->qbaspool_val = tmp.qbaspool_val;
        strcpy(sv->qbaspool_src, tmp.qbaspool_src);
    }
    return 1;
}

static int extract_pool_entry(const unsigned char *buf, size_t off,
                              unsigned long len_pool, struct pool_entry *pe)
{
    unsigned long id_raw;
    unsigned long sz32;
    unsigned long act_raw;
    unsigned long dbf;
    unsigned long ndbf;

    memset(pe, 0, sizeof(*pe));
    id_raw = read_be32(buf, off + 0);
    if (is_neg_be32(id_raw) || id_raw == 0UL) {
        return 0;
    }
    pe->found = 1;
    pe->pool_id = id_raw;

    sz32 = read_be32(buf, off + 4);
    if (len_pool >= SSTS0300_POOL_LONG_MIN) {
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
    ndbf = read_be32(buf, off + 24);
    if (!is_neg_be32(dbf) && !is_neg_be32(ndbf)) {
        pe->db_fault_tenths = dbf;
        pe->nondb_fault_tenths = ndbf;
        pe->rates_valid = 1;
    }

    copy_trim_fixed(buf, off + 44, 10, pe->pool_name, sizeof(pe->pool_name));
    copy_trim_fixed(buf, off + 54, 10, pe->sbs_name, sizeof(pe->sbs_name));
    copy_trim_fixed(buf, off + 64, 10, pe->sbs_lib, sizeof(pe->sbs_lib));
    copy_trim_fixed(buf, off + 74, 10, pe->paging_opt, sizeof(pe->paging_opt));
    return 1;
}

static void decode_ssts0300(const unsigned char *buf, size_t buf_len,
                            unsigned long want_pool_id,
                            const char *want_sbs, const char *want_sbslib,
                            struct ssts0300_info *out)
{
    unsigned long bytes_avail;
    unsigned long bytes_ret;
    unsigned long num_pools;
    unsigned long off_pools;
    unsigned long len_pool;
    unsigned long i;
    unsigned long j;

    memset(out, 0, sizeof(*out));
    out->status = LAY_UNAVAIL;
    out->total_stg_exact = 1;

    if (buf == NULL || buf_len < 8) {
        out->status = LAY_TRUNCATED;
        return;
    }
    bytes_avail = read_be32(buf, 0);
    bytes_ret = read_be32(buf, 4);
    if (is_neg_be32(bytes_avail) || is_neg_be32(bytes_ret) ||
        bytes_ret > (unsigned long)buf_len || bytes_avail < bytes_ret ||
        bytes_avail < SSTS0300_HDR_LEN) {
        out->status = LAY_MALFORMED;
        return;
    }
    if (bytes_ret < SSTS0300_HDR_LEN || bytes_avail > bytes_ret) {
        out->status = LAY_TRUNCATED;
        return;
    }

    num_pools = read_be32(buf, 32);
    off_pools = read_be32(buf, 36);
    len_pool = read_be32(buf, 40);
    out->num_pools = num_pools;
    out->len_pool = len_pool;

    if (num_pools == 0UL || off_pools < SSTS0300_HDR_LEN ||
        len_pool < SSTS0300_POOL_MIN || off_pools > bytes_ret ||
        num_pools > (bytes_ret - off_pools) / len_pool) {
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
        for (j = 0UL; j < i; j++) {
            size_t prev_off = (size_t)off_pools + (size_t)j * (size_t)len_pool;
            if (read_be32(buf, prev_off) == pe.pool_id) {
                out->status = LAY_MALFORMED;
                return;
            }
        }

        u64_add(&out->total_stg_kb, pe.size_kb, &out->total_stg_ovf);
        if (!pe.size_exact) {
            out->total_stg_exact = 0;
        }
        if (pe.pool_id == 1UL && !out->mach_pool.found) {
            out->mach_pool = pe;
        }
        if (pe.pool_id == 2UL && !out->base_pool.found) {
            out->base_pool = pe;
        }
        if (want_pool_id != 0UL && pe.pool_id == want_pool_id) {
            out->target_by_id = pe;
        }
        if (want_sbs[0] != '\0' && want_sbslib[0] != '\0' &&
            str_eq_upper(pe.sbs_name, want_sbs) &&
            str_eq_upper(pe.sbs_lib, want_sbslib)) {
            out->sbs_match_count++;
            if (out->sbs_match_count == 1UL) {
                out->target_by_sbs = pe;
            }
        }
    }
    out->status = LAY_OK;
}

static void decode_sbsi0100(const unsigned char *buf, size_t buf_len,
                            int has_units, struct sbsi0100_info *out)
{
    unsigned long bytes_ret;
    unsigned long bytes_avail;
    unsigned long max_jobs_raw;
    unsigned long act_jobs_raw;
    unsigned long num_pools_raw;

    memset(out, 0, sizeof(*out));
    out->status = LAY_UNAVAIL;

    if (buf == NULL || buf_len < 8) {
        out->status = LAY_TRUNCATED;
        return;
    }
    bytes_ret = read_be32(buf, 0);
    bytes_avail = read_be32(buf, 4);
    if (is_neg_be32(bytes_ret) || is_neg_be32(bytes_avail) ||
        bytes_ret > (unsigned long)buf_len || bytes_avail < bytes_ret) {
        out->status = LAY_MALFORMED;
        return;
    }
    if (bytes_ret < SBSI0100_MIN_LEN) {
        out->status = LAY_TRUNCATED;
        return;
    }

    copy_trim_fixed(buf, 28, 10, out->sbs_status, sizeof(out->sbs_status));
    max_jobs_raw = read_be32(buf, 68);
    if (max_jobs_raw == 0xFFFFFFFFUL) {
        out->max_jobs_nomax = 1;
        out->max_jobs = 0UL;
    } else if (is_neg_be32(max_jobs_raw)) {
        out->status = LAY_MALFORMED;
        return;
    } else {
        out->max_jobs_nomax = 0;
        out->max_jobs = max_jobs_raw;
    }

    act_jobs_raw = read_be32(buf, 72);
    num_pools_raw = read_be32(buf, 76);
    if (is_neg_be32(act_jobs_raw) || is_neg_be32(num_pools_raw)) {
        out->status = LAY_MALFORMED;
        return;
    }
    out->active_jobs = act_jobs_raw;
    out->num_pools = num_pools_raw;

    out->pool1_id = read_be32(buf, 80);
    copy_trim_fixed(buf, 84, 10, out->pool1_name, sizeof(out->pool1_name));
    out->pool2_id = read_be32(buf, 108);
    copy_trim_fixed(buf, 112, 10, out->pool2_name, sizeof(out->pool2_name));
    {
        unsigned long raw_sz = read_be32(buf, 128);
        unsigned long raw_act = read_be32(buf, 132);
        unsigned char unit_ch = buf[122];
        int ovf = 0;
        if (is_neg_be32(raw_sz) || is_neg_be32(raw_act)) {
            out->status = LAY_MALFORMED;
            return;
        }
        if (str_eq_upper(out->pool2_name, "*USERPOOL")) {
            if (!has_units) {
                /* Legacy V2R3-V5R4 reserves byte 14 and reports KiB directly. */
                out->pool2_size_kb = u64_from_u32(raw_sz);
            } else if (unit_ch == (unsigned char)'K' ||
                       unit_ch == (unsigned char)'k' ||
                       unit_ch == (unsigned char)'\0' ||
                       unit_ch == (unsigned char)' ') {
                out->pool2_size_kb = u64_from_u32(raw_sz);
            } else if (unit_ch == (unsigned char)'M' ||
                       unit_ch == (unsigned char)'m') {
                out->pool2_size_kb = u64_shl10(u64_from_u32(raw_sz), &ovf);
                if (ovf) {
                    out->status = LAY_MALFORMED;
                    return;
                }
            } else {
                out->status = LAY_MALFORMED;
                return;
            }
        } else {
            out->pool2_size_kb = u64_from_u32(raw_sz);
        }
        out->pool2_actlvl = raw_act;
    }
    out->status = LAY_OK;
}

static void decode_jobi0150(const unsigned char *buf, size_t buf_len,
                            struct jobi0150_info *out)
{
    unsigned long bytes_ret;
    unsigned long bytes_avail;
    unsigned long pty_raw;
    unsigned long slice_raw;
    unsigned long pool_raw;

    memset(out, 0, sizeof(*out));
    out->status = LAY_UNAVAIL;

    if (buf == NULL || buf_len < 8) {
        out->status = LAY_TRUNCATED;
        return;
    }
    bytes_ret = read_be32(buf, 0);
    bytes_avail = read_be32(buf, 4);
    if (is_neg_be32(bytes_ret) || is_neg_be32(bytes_avail) ||
        bytes_ret > (unsigned long)buf_len || bytes_avail < bytes_ret) {
        out->status = LAY_MALFORMED;
        return;
    }
    if (bytes_ret < JOBI0150_MIN_LEN) {
        out->status = LAY_TRUNCATED;
        return;
    }

    copy_trim_fixed(buf, 8, 10, out->job_name, sizeof(out->job_name));
    copy_trim_fixed(buf, 18, 10, out->user_name, sizeof(out->user_name));
    copy_trim_fixed(buf, 28, 6, out->job_num, sizeof(out->job_num));
    out->job_type = (char)buf[60];

    pty_raw = read_be32(buf, 64);
    slice_raw = read_be32(buf, 68);
    pool_raw = read_be32(buf, 100);
    if (is_neg_be32(pty_raw) || is_neg_be32(slice_raw) ||
        is_neg_be32(pool_raw) || pool_raw == 0UL) {
        out->status = LAY_MALFORMED;
        return;
    }
    out->run_pty = pty_raw;
    out->time_slice = slice_raw;
    out->sys_pool_id = pool_raw;
    out->status = LAY_OK;
}

static void decode_jobi0200(const unsigned char *buf, size_t buf_len,
                            struct jobi0150_info *out)
{
    unsigned long bytes_ret;
    unsigned long bytes_avail;

    memset(out, 0, sizeof(*out));
    out->status = LAY_UNAVAIL;

    if (buf == NULL || buf_len < 8) {
        out->status = LAY_TRUNCATED;
        return;
    }
    bytes_ret = read_be32(buf, 0);
    bytes_avail = read_be32(buf, 4);
    if (is_neg_be32(bytes_ret) || is_neg_be32(bytes_avail) ||
        bytes_ret > (unsigned long)buf_len || bytes_avail < bytes_ret) {
        out->status = LAY_MALFORMED;
        return;
    }
    if (bytes_ret < JOBI0200_MIN_LEN) {
        out->status = LAY_TRUNCATED;
        return;
    }
    /* JOBI0200 offset 50..59 = Job_Status (*OUTQ / *ACTIVE / *JOBQ). */
    copy_trim_fixed(buf, 50, 10, out->job_status, sizeof(out->job_status));
    out->status = LAY_OK;
}

static void decode_objd0200(const unsigned char *buf, size_t buf_len,
                            struct objd0200_info *out)
{
    unsigned long bytes_ret;
    unsigned long bytes_avail;

    memset(out, 0, sizeof(*out));
    out->status = LAY_UNAVAIL;

    if (buf == NULL || buf_len < 8) {
        out->status = LAY_TRUNCATED;
        return;
    }
    bytes_ret = read_be32(buf, 0);
    bytes_avail = read_be32(buf, 4);
    if (is_neg_be32(bytes_ret) || is_neg_be32(bytes_avail) ||
        bytes_ret > (unsigned long)buf_len || bytes_avail < bytes_ret) {
        out->status = LAY_MALFORMED;
        return;
    }
    if (bytes_ret < OBJD0200_MIN_LEN) {
        out->status = LAY_TRUNCATED;
        return;
    }
    copy_trim_fixed(buf, 8, 10, out->obj_name, sizeof(out->obj_name));
    copy_trim_fixed(buf, 18, 10, out->obj_lib, sizeof(out->obj_lib));
    copy_trim_fixed(buf, 28, 10, out->obj_type, sizeof(out->obj_type));
    copy_trim_fixed(buf, 64, 13, out->crt_ts, sizeof(out->crt_ts));
    if (!is_valid_crt_ts(out->crt_ts)) {
        out->crt_ts[0] = '\0';
        out->status = LAY_MALFORMED;
        return;
    }
    copy_trim_fixed(buf, 90, 10, out->obj_attr, sizeof(out->obj_attr));
    copy_trim_fixed(buf, 100, 50, out->text_desc, sizeof(out->text_desc));
    out->status = LAY_OK;
}

static void decode_usra0100(const unsigned char *buf, size_t buf_len,
                            struct usra0100_info *out)
{
    unsigned long bytes_ret;
    unsigned long bytes_avail;
    size_t i;
    int all_no = 1;
    int ext_ok = 1;

    memset(out, 0, sizeof(*out));
    out->status = LAY_UNAVAIL;

    if (buf == NULL || buf_len < 8) {
        out->status = LAY_TRUNCATED;
        return;
    }
    bytes_ret = read_be32(buf, 0);
    bytes_avail = read_be32(buf, 4);
    if (is_neg_be32(bytes_ret) || is_neg_be32(bytes_avail) ||
        bytes_ret > (unsigned long)buf_len || bytes_avail < bytes_ret) {
        out->status = LAY_MALFORMED;
        return;
    }
    /* Official IBM USRA0100: 8..17 Object_Authority, 18..25 8 'Y'/'N' flags, */
    /* 26..35 Authorization_List, optional 80/91/92 ('Y'/'N') extensions. */
    if (bytes_ret < 36UL) {
        out->status = LAY_TRUNCATED;
        return;
    }
    copy_trim_fixed(buf, 8, 10, out->obj_aut, sizeof(out->obj_aut));
    for (i = 18; i <= 25; i++) {
        if (buf[i] != (unsigned char)'N') {
            all_no = 0;
        }
    }
    copy_trim_fixed(buf, 26, 10, out->autl_name, sizeof(out->autl_name));
    if (bytes_ret >= 81UL && buf[80] == (unsigned char)'Y') {
        ext_ok = 0;
    }
    if (bytes_ret >= 92UL && buf[91] == (unsigned char)'Y') {
        ext_ok = 0;
    }
    if (bytes_ret >= 93UL && buf[92] == (unsigned char)'Y') {
        ext_ok = 0;
    }
    if (str_eq_upper(out->obj_aut, "*EXCLUDE") && all_no &&
        str_eq_upper(out->autl_name, "*NONE") && ext_ok) {
        out->is_public_exclude = 1;
    }
    out->status = LAY_OK;
}

static void decode_mbrd0100(const unsigned char *buf, size_t buf_len,
                            struct mbrd0100_info *out)
{
    unsigned long bytes_ret;
    unsigned long bytes_avail;

    memset(out, 0, sizeof(*out));
    out->status = LAY_UNAVAIL;

    if (buf == NULL || buf_len < 8) {
        out->status = LAY_TRUNCATED;
        return;
    }
    bytes_ret = read_be32(buf, 0);
    bytes_avail = read_be32(buf, 4);
    if (is_neg_be32(bytes_ret) || is_neg_be32(bytes_avail) ||
        bytes_ret > (unsigned long)buf_len || bytes_avail < bytes_ret) {
        out->status = LAY_MALFORMED;
        return;
    }
    if (bytes_ret < MBRD0100_MIN_LEN) {
        out->status = LAY_TRUNCATED;
        return;
    }
    /* IBM QUSRMBRD MBRD0100 offsets 8..37 = DB file/lib/member (10 each), */
    /* offset 84..133 = Member text description (50). */
    copy_trim_fixed(buf, 8, 10, out->db_file, sizeof(out->db_file));
    copy_trim_fixed(buf, 18, 10, out->db_lib, sizeof(out->db_lib));
    copy_trim_fixed(buf, 28, 10, out->db_mbr, sizeof(out->db_mbr));
    copy_trim_fixed(buf, 84, 50, out->text_desc, sizeof(out->text_desc));
    out->status = LAY_OK;
}

static void decode_jobq0100(const unsigned char *buf, size_t buf_len,
                            struct jobq0100_info *out)
{
    unsigned long bytes_ret;
    unsigned long bytes_avail;
    unsigned long njobs;

    memset(out, 0, sizeof(*out));
    out->status = LAY_UNAVAIL;

    if (buf == NULL || buf_len < 8) {
        out->status = LAY_TRUNCATED;
        return;
    }
    bytes_ret = read_be32(buf, 0);
    bytes_avail = read_be32(buf, 4);
    if (is_neg_be32(bytes_ret) || is_neg_be32(bytes_avail) ||
        bytes_ret > (unsigned long)buf_len || bytes_avail < bytes_ret) {
        out->status = LAY_MALFORMED;
        return;
    }
    if (bytes_ret < JOBQ0100_MIN_LEN) {
        out->status = LAY_TRUNCATED;
        return;
    }
    if (bytes_avail == JOBQ0100_MIN_LEN && bytes_ret == JOBQ0100_MIN_LEN) {
        out->has_sbs_lib = 0;
    } else if (bytes_avail >= JOBQ0100_EXT_LEN &&
               bytes_ret >= JOBQ0100_EXT_LEN) {
        out->has_sbs_lib = 1;
    } else {
        out->status = LAY_TRUNCATED;
        return;
    }
    /* IBM QSPRJOBQ JOBQ0100: 48..51 num_jobs, 52..61 status, */
    /* 62..71 subsystem name (122 bytes on V3R1/V3R2M0); */
    /* 122..131 subsystem library (132 bytes on later releases). */
    njobs = read_be32(buf, 48);
    if (is_neg_be32(njobs)) {
        out->status = LAY_MALFORMED;
        return;
    }
    out->num_jobs = njobs;
    copy_trim_fixed(buf, 52, 10, out->jq_status, sizeof(out->jq_status));
    copy_trim_fixed(buf, 62, 10, out->sbs_name, sizeof(out->sbs_name));
    if (out->has_sbs_lib) {
        copy_trim_fixed(buf, 122, 10, out->sbs_lib, sizeof(out->sbs_lib));
    } else {
        out->sbs_lib[0] = '\0';
    }
    out->status = LAY_OK;
}

static int split_ws_tokens_checked(const char *line, char toks[][32],
                                   int max_toks, int *tok_trunc,
                                   int *more_toks)
{
    int n = 0;
    const char *p = line;

    if (tok_trunc != NULL) {
        *tok_trunc = 0;
    }
    if (more_toks != NULL) {
        *more_toks = 0;
    }
    while (*p != '\0') {
        size_t len = 0;
        while (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n') {
            p++;
        }
        if (*p == '\0') {
            break;
        }
        if (n >= max_toks) {
            if (more_toks != NULL) {
                *more_toks = 1;
            }
            break;
        }
        while (*p != '\0' && *p != ' ' && *p != '\t' &&
               *p != '\r' && *p != '\n') {
            if (len + 1 < 32) {
                toks[n][len++] = *p;
            } else if (tok_trunc != NULL) {
                *tok_trunc = 1;
            }
            p++;
        }
        toks[n][len] = '\0';
        n++;
    }
    return n;
}

static int split_ws_tokens(const char *line, char toks[][32], int max_toks)
{
    return split_ws_tokens_checked(line, toks, max_toks, NULL, NULL);
}

static int str_starts_upper(const char *s, const char *pfx)
{
    while (*pfx != '\0') {
        if (*s == '\0' ||
            toupper((unsigned char)*s) != toupper((unsigned char)*pfx)) {
            return 0;
        }
        s++;
        pfx++;
    }
    return 1;
}

static int is_ibm_prod_banner(const char *s)
{
    static const char *const pids[] = {
        "5716", "5722", "5738", "5761", "5763", "5769", "5770"
    };
    size_t i;
    int match_p = 0;
    const char *p;

    if (s == NULL || strlen(s) < 9) {
        return 0;
    }
    for (i = 0; i < sizeof(pids) / sizeof(pids[0]); i++) {
        if (strncmp(s, pids[i], 4) == 0) {
            match_p = 1;
            break;
        }
    }
    if (!match_p) {
        return 0;
    }
    p = s + 4;
    if (*p == '-') {
        p++;
    }
    for (i = 0; i < 3; i++) {
        if (!(isupper((unsigned char)p[i]) || isdigit((unsigned char)p[i]))) {
            return 0;
        }
    }
    if (p[3] != ' ') {
        return 0;
    }
    p += 4;
    while (*p == ' ') {
        p++;
    }
    if (p[0] == 'V' && isdigit((unsigned char)p[1]) &&
        p[2] == 'R' && isdigit((unsigned char)p[3]) &&
        p[4] == 'M' && isdigit((unsigned char)p[5]) &&
        (p[6] == '\0' || p[6] == ' ')) {
        return 1;
    }
    if (str_starts_upper(p, "OS/400") && (p[6] == '\0' || p[6] == ' ')) {
        return 1;
    }
    if (str_starts_upper(p, "IBM I") && (p[5] == '\0' || p[5] == ' ')) {
        return 1;
    }
    return 0;
}

static void normalize_ibm_label(const char *src, char *dst, size_t dst_sz)
{
    size_t di = 0;
    int in_sp = 0;

    if (dst == NULL || dst_sz == 0) {
        return;
    }
    dst[0] = '\0';
    if (src == NULL) {
        return;
    }
    while (*src == ' ') {
        src++;
    }
    for (; *src != '\0'; src++) {
        if (*src == ' ') {
            if (!in_sp && di + 1 < dst_sz) {
                dst[di++] = ' ';
            }
            in_sp = 1;
        } else {
            in_sp = 0;
            if (di + 1 < dst_sz) {
                dst[di++] = (char)toupper((unsigned char)*src);
            }
        }
    }
    while (di > 0 && (dst[di - 1] == ' ' || dst[di - 1] == '.')) {
        di--;
    }
    dst[di] = '\0';
}

static int is_exact_end_of_listing(const char *s)
{
    char norm[128];
    size_t ni = 0;
    int in_sp = 0;

    if (s == NULL) {
        return 0;
    }
    while (*s == ' ') {
        s++;
    }
    for (; *s != '\0'; s++) {
        if (*s == ' ') {
            if (!in_sp && ni + 1 < sizeof(norm)) {
                norm[ni++] = ' ';
            }
            in_sp = 1;
        } else {
            in_sp = 0;
            if (ni + 1 >= sizeof(norm)) {
                return 0;
            }
            norm[ni++] = (char)toupper((unsigned char)*s);
        }
    }
    while (ni > 0 && norm[ni - 1] == ' ') {
        ni--;
    }
    norm[ni] = '\0';
    return (strcmp(norm, "* * * * * E N D O F L I S T I N G * * * * *") == 0);
}

static int is_sbs_page_meta_line(const char *s, const struct pool_args *args)
{
    size_t i;
    int all_sep = 1;
    const char *col;

    if (s == NULL || s[0] == '\0') {
        return 1;
    }
    for (i = 0; s[i] != '\0'; i++) {
        if (s[i] != '-' && s[i] != '=' && s[i] != '*' && s[i] != ' ') {
            all_sep = 0;
            break;
        }
    }
    if (all_sep || is_ibm_prod_banner(s) || is_exact_end_of_listing(s)) {
        return 1;
    }
    col = strchr(s, ':');
    if (col != NULL) {
        char toks[6][32];
        int nt;
        if (str_starts_upper(s, "SUBSYSTEM DESCRIPTION") &&
            strchr(col + 1, ':') != NULL) {
            nt = split_ws_tokens(col + 1, toks, 6);
            if (nt >= 1 && args != NULL && args->pool_sbs[0] != '\0' &&
                str_eq_upper(toks[0], args->pool_sbs)) {
                return 1;
            }
            return 0;
        }
        if (str_starts_upper(s, "SUBSYSTEM LIBRARY")) {
            nt = split_ws_tokens(col + 1, toks, 6);
            if (nt >= 1 && args != NULL && args->pool_sbslib[0] != '\0' &&
                str_eq_upper(toks[0], args->pool_sbslib)) {
                return 1;
            }
            return 0;
        }
    }
    return 0;
}

static int is_spool_banner_line(const char *s, const struct pool_args *args)
{
    static const char *const hdrs[] = {
        "OPT", "SEQ", "SEQUENCE", "NBR", "PAGE", "JOB QUEUE",
        "ROUTING", "PROGRAM", "LIBRARY", "COMPARE", "MAXIMUM", "POOL",
        "CLASS"
    };
    size_t i;

    if (is_sbs_page_meta_line(s, args)) {
        return 1;
    }
    for (i = 0; i < sizeof(hdrs) / sizeof(hdrs[0]); i++) {
        if (str_starts_upper(s, hdrs[i])) {
            size_t hlen = strlen(hdrs[i]);
            if (s[hlen] == '\0' || s[hlen] == ' ') {
                return 1;
            }
        }
    }
    return 0;
}

static int is_aje_col_hdr(const char *s)
{
    char toks[6][32];
    int nt = split_ws_tokens(s, toks, 6);
    return (nt == 4 &&
            str_eq_upper(toks[0], "JOB") &&
            str_eq_upper(toks[1], "JOB") &&
            str_eq_upper(toks[2], "DESCRIPTION") &&
            str_eq_upper(toks[3], "LIBRARY"));
}

static int is_pje_col_hdr(const char *s)
{
    char toks[8][32];
    int nt = split_ws_tokens(s, toks, 8);
    if (nt == 4 &&
        str_eq_upper(toks[0], "PROGRAM") &&
        str_eq_upper(toks[1], "LIBRARY") &&
        str_eq_upper(toks[2], "USER") &&
        str_eq_upper(toks[3], "PROFILE")) {
        return 1;
    }
    if (nt == 5 &&
        str_eq_upper(toks[0], "START") &&
        str_eq_upper(toks[1], "INITIAL") &&
        str_eq_upper(toks[2], "THRESHOLD") &&
        str_eq_upper(toks[3], "ADDITIONAL") &&
        str_eq_upper(toks[4], "MAXIMUM")) {
        return 1;
    }
    return 0;
}

static int is_wsn_col_hdr(const char *s)
{
    char toks[8][32];
    int nt = split_ws_tokens(s, toks, 8);
    return (nt == 5 &&
            str_eq_upper(toks[0], "NAME") &&
            str_eq_upper(toks[1], "JOB") &&
            str_eq_upper(toks[2], "DESCRIPTION") &&
            str_eq_upper(toks[3], "LIBRARY") &&
            str_eq_upper(toks[4], "AT"));
}

static int is_wst_col_hdr(const char *s)
{
    char toks[8][32];
    int nt = split_ws_tokens(s, toks, 8);
    return (nt == 5 &&
            str_eq_upper(toks[0], "TYPE") &&
            str_eq_upper(toks[1], "JOB") &&
            str_eq_upper(toks[2], "DESCRIPTION") &&
            str_eq_upper(toks[3], "LIBRARY") &&
            str_eq_upper(toks[4], "AT"));
}

static int is_cmn_col_hdr(const char *s)
{
    char toks[8][32];
    int nt = split_ws_tokens(s, toks, 8);
    if (nt == 3 &&
        str_eq_upper(toks[0], "JOB") &&
        str_eq_upper(toks[1], "DEFAULT") &&
        str_eq_upper(toks[2], "MAX")) {
        return 1;
    }
    if (nt == 6 &&
        str_eq_upper(toks[0], "DEVICE") &&
        str_eq_upper(toks[1], "MODE") &&
        str_eq_upper(toks[2], "DESCRIPTION") &&
        str_eq_upper(toks[3], "LIBRARY") &&
        str_eq_upper(toks[4], "USER") &&
        str_eq_upper(toks[5], "ACTIVE")) {
        return 1;
    }
    return 0;
}

static int is_rmt_col_hdr(const char *s)
{
    char toks[8][32];
    int nt = split_ws_tokens(s, toks, 8);
    if (nt == 4 &&
        str_eq_upper(toks[0], "REMOTE") &&
        str_eq_upper(toks[1], "JOB") &&
        str_eq_upper(toks[2], "DEFAULT") &&
        str_eq_upper(toks[3], "MAX")) {
        return 1;
    }
    if (nt == 6 &&
        str_eq_upper(toks[0], "LOCATION") &&
        str_eq_upper(toks[1], "MODE") &&
        str_eq_upper(toks[2], "DESCRIPTION") &&
        str_eq_upper(toks[3], "LIBRARY") &&
        str_eq_upper(toks[4], "USER") &&
        str_eq_upper(toks[5], "ACTIVE")) {
        return 1;
    }
    return 0;
}

static int is_ignored_sbs_section_hdr(const char *s)
{
    static const char *const secs[] = {
        "POOL DEFINITIONS",
        "RELATIONAL DATABASE ENTRIES"
    };
    size_t i;

    for (i = 0; i < sizeof(secs) / sizeof(secs[0]); i++) {
        if (str_eq_upper(s, secs[i])) {
            return 1;
        }
    }
    return 0;
}

struct rtge_eff {
    int have;
    unsigned long best_seq;
    char pgm[32];
    char pgmlib[32];
    unsigned long poolid;
    char cls[24];
    int has_maxact;
    int maxact_nomax;
    unsigned long maxact;
};

struct rtge_detail {
    int active;
    int has_seq;
    unsigned long seq;
    int has_pgm;
    char pgm[32];
    int has_pgmlib;
    char pgmlib[32];
    int has_cls;
    char cls[32];
    int has_clslib;
    char clslib[32];
    int has_maxact;
    int maxact_nomax;
    unsigned long maxact;
    int has_poolid;
    unsigned long poolid;
    int has_cmpval;
    char cmpval[64];
    int has_startpos;
    unsigned long startpos;
    int last_key; /* 1 = PGM, 2 = CLS */
};

static void eval_rtge_candidate(struct pool_args *args, struct rtge_eff *eff,
                                unsigned long seq, const char *pgm,
                                const char *pgmlib, const char *cmp_raw,
                                unsigned long startpos, unsigned long pid,
                                const char *cls_name, const char *cls_lib,
                                int has_ma, int ma_nomax, unsigned long ma_val)
{
    int matches_worker = 0;
    const char *cmp_s = cmp_raw;
    int was_quoted = (cmp_raw[0] == '\'');
    char unq[64];
    int bad_q = 0;

    if (was_quoted) {
        size_t rlen = strlen(cmp_s);
        size_t ui = 0;
        size_t qi = 1;
        if (rlen < 2 || cmp_s[rlen - 1] != '\'') {
            bad_q = 1;
        } else {
            while (qi < rlen - 1) {
                if (cmp_s[qi] == '\'') {
                    if (qi + 1 < rlen - 1 && cmp_s[qi + 1] == '\'') {
                        if (ui + 1 < sizeof(unq)) {
                            unq[ui++] = '\'';
                        }
                        qi += 2;
                    } else {
                        bad_q = 1;
                        break;
                    }
                } else {
                    if (ui + 1 < sizeof(unq)) {
                        unq[ui++] = cmp_s[qi];
                    }
                    qi++;
                }
            }
            unq[ui] = '\0';
            if (ui == 0) {
                bad_q = 1;
            }
        }
        if (bad_q) {
            args->rtge_ambiguous = 1;
        } else {
            cmp_s = unq;
        }
    }
    if (!bad_q && !was_quoted && str_eq_upper(cmp_s, "*ANY")) {
        matches_worker = 1;
    } else if (!bad_q && startpos >= 1UL && startpos <= 5UL) {
        const char *rtg = "QCMDB";
        size_t off = (size_t)(startpos - 1UL);
        size_t clen = strlen(cmp_s);
        if (clen > 0 && off + clen <= 5) {
            size_t ci;
            matches_worker = 1;
            for (ci = 0; ci < clen; ci++) {
                if (cmp_s[ci] != rtg[off + ci]) {
                    matches_worker = 0;
                    break;
                }
            }
        }
    }
    if (matches_worker) {
        if (!eff->have || seq < eff->best_seq) {
            size_t ll = strlen(cls_lib);
            size_t lc = strlen(cls_name);
            eff->have = 1;
            eff->best_seq = seq;
            strcpy(eff->pgm, pgm);
            strcpy(eff->pgmlib, pgmlib);
            eff->poolid = pid;
            eff->cls[0] = '\0';
            if (ll + 1 + lc < sizeof(eff->cls)) {
                memcpy(eff->cls, cls_lib, ll);
                eff->cls[ll] = '/';
                memcpy(eff->cls + ll + 1, cls_name, lc + 1);
            }
            eff->has_maxact = has_ma;
            eff->maxact_nomax = ma_nomax;
            eff->maxact = ma_val;
        } else if (seq == eff->best_seq) {
            args->rtge_ambiguous = 1;
        }
    }
}

struct rtge_sum_row {
    unsigned long seq;
    char pgm[32];
    char pgmlib[32];
    char cmpval[64];
    unsigned long startpos;
    int matched;
};

static void finalize_rtge_detail(struct pool_args *args, struct rtge_eff *eff,
                                 struct rtge_detail *det,
                                 struct rtge_sum_row *sum_rows, size_t sum_cnt)
{
    if (!det->active) {
        return;
    }
    if (!det->has_seq || !det->has_pgm || !det->has_pgmlib ||
        !det->has_cls || !det->has_clslib || !det->has_maxact ||
        !det->has_poolid || !det->has_cmpval) {
        args->rtge_ambiguous = 1;
    } else {
        size_t si;
        int found_sum = 0;
        for (si = 0; si < sum_cnt; si++) {
            if (sum_rows[si].seq == det->seq) {
                if (!sum_rows[si].matched &&
                    str_eq_upper(sum_rows[si].pgm, det->pgm) &&
                    str_eq_upper(sum_rows[si].pgmlib, det->pgmlib) &&
                    strcmp(sum_rows[si].cmpval, det->cmpval) == 0 &&
                    sum_rows[si].startpos == det->startpos) {
                    sum_rows[si].matched = 1;
                    found_sum = 1;
                }
                break;
            }
        }
        if (!found_sum) {
            args->rtge_ambiguous = 1;
        }
        eval_rtge_candidate(args, eff, det->seq, det->pgm, det->pgmlib,
                            det->cmpval, det->startpos, det->poolid,
                            det->cls, det->clslib, 1, det->maxact_nomax,
                            det->maxact);
    }
    memset(det, 0, sizeof(*det));
    det->startpos = 1UL;
}

/* Parse observed JOBQE/RTGE entries from DSPSBSD CPYSPLF or KV entries file. */
static void load_sbs_entries_file(const char *path, struct pool_args *args)
{
    FILE *fp;
    char line[256];
    int sec = 0; /* 1=JOBQE,2=RTGE,3=AJE,4=PJE,5=DET,6=WSN,7=WST,8=CMN,9=RMT,10=OP */
    int saw_spool = 0;
    int found_jobqe = 0;
    int saw_rtge_summary = 0;
    int saw_rtge_detail = 0;
    int saw_legacy_rtge = 0;
    int saw_kv_entry = 0;
    int saw_non13_jobqe = 0;
    int is_full_ibm_spool = 0;
    int saw_aje_empty = 0;
    int saw_pje_empty = 0;
    int saw_wsn_empty = 0;
    int saw_wst_empty = 0;
    int saw_cmn_empty = 0;
    int saw_rmt_empty = 0;
    int saw_op_attr = 0;
    int saw_op_sbsd_name = 0;
    int saw_op_sbsd_lib = 0;
    int last_op_key = 0; /* 1 = SBSD */
    struct rtge_sum_row *sum_rows = NULL;
    size_t sum_cnt = 0;
    size_t sum_cap = 0;
    struct rtge_eff eff;
    struct rtge_detail det;

    memset(&eff, 0, sizeof(eff));
    memset(&det, 0, sizeof(det));
    det.startpos = 1UL;

    if (path == NULL || path[0] == '\0') {
        return;
    }
    fp = fopen(path, "r");
    if (fp == NULL) {
        return;
    }
    {
    int s_nul = 0;
    int s_tr = 0;
    while (read_line_no_nul(fp, line, sizeof(line), &s_nul, &s_tr)) {
        char clean[256];
        char *eq;
        char k[40];
        char v[128];
        size_t ti;

        if (s_nul || s_tr) {
            args->sbs_entries_err = 1;
            continue;
        }
        for (ti = 0; line[ti] != '\0'; ti++) {
            if (line[ti] == '\t') {
                line[ti] = ' ';
            }
        }
        if (!copy_trim_exact(line, strlen(line), clean, sizeof(clean))) {
            args->sbs_entries_err = 1;
            continue;
        }
        if (clean[0] == '\0') {
            continue;
        }
        if (is_ibm_prod_banner(clean)) {
            is_full_ibm_spool = 1;
        }
        /* Page-header line ("Subsystem description ... : <name>  Status ... : ..."). */
        /* Always take first token after ':' so a literal SBSD named 'SBSD' works! */
        if (str_starts_upper(clean, "SUBSYSTEM DESCRIPTION") &&
            strchr(clean, ':') != NULL) {
            const char *scol = strchr(clean, ':');
            if (strchr(scol + 1, ':') != NULL) {
                char stoks[6][32];
                int snt = split_ws_tokens(scol + 1, stoks, 6);
                if (snt < 1 || args->pool_sbs[0] == '\0' ||
                    !str_eq_upper(stoks[0], args->pool_sbs)) {
                    args->sbs_entries_err = 1;
                }
            }
        }
        /* Real IBM DSPSBSD OUTPUT(*PRINT) exact trimmed section headings. */
        /* Page metadata (5763SS1, Subsystem description/library) preserves sec. */
        if (str_eq_upper(clean, "OPERATIONAL ATTRIBUTES")) {
            finalize_rtge_detail(args, &eff, &det, sum_rows, sum_cnt);
            sec = 10;
            saw_spool = 1;
            saw_op_attr = 1;
            is_full_ibm_spool = 1;
            last_op_key = 0;
            continue;
        }
        if (str_eq_upper(clean, "JOB QUEUE ENTRIES")) {
            finalize_rtge_detail(args, &eff, &det, sum_rows, sum_cnt);
            sec = 1;
            saw_spool = 1;
            continue;
        }
        if (str_eq_upper(clean, "ROUTING ENTRIES")) {
            finalize_rtge_detail(args, &eff, &det, sum_rows, sum_cnt);
            sec = 2;
            saw_spool = 1;
            continue;
        }
        if (str_eq_upper(clean, "AUTOSTART JOB ENTRIES")) {
            finalize_rtge_detail(args, &eff, &det, sum_rows, sum_cnt);
            sec = 3;
            saw_spool = 1;
            continue;
        }
        if (str_eq_upper(clean, "PRESTART JOB ENTRIES")) {
            finalize_rtge_detail(args, &eff, &det, sum_rows, sum_cnt);
            sec = 4;
            saw_spool = 1;
            continue;
        }
        if (str_eq_upper(clean, "ROUTING ENTRY DETAIL")) {
            finalize_rtge_detail(args, &eff, &det, sum_rows, sum_cnt);
            sec = 5;
            saw_spool = 1;
            saw_rtge_detail = 1;
            is_full_ibm_spool = 1;
            continue;
        }
        if (str_eq_upper(clean, "WORK STATION NAME ENTRIES")) {
            finalize_rtge_detail(args, &eff, &det, sum_rows, sum_cnt);
            sec = 6;
            saw_spool = 1;
            continue;
        }
        if (str_eq_upper(clean, "WORK STATION TYPE ENTRIES")) {
            finalize_rtge_detail(args, &eff, &det, sum_rows, sum_cnt);
            sec = 7;
            saw_spool = 1;
            continue;
        }
        if (str_eq_upper(clean, "COMMUNICATIONS ENTRIES")) {
            finalize_rtge_detail(args, &eff, &det, sum_rows, sum_cnt);
            sec = 8;
            saw_spool = 1;
            continue;
        }
        if (str_eq_upper(clean, "REMOTE LOCATION NAME ENTRIES")) {
            finalize_rtge_detail(args, &eff, &det, sum_rows, sum_cnt);
            sec = 9;
            saw_spool = 1;
            continue;
        }
        if (is_ignored_sbs_section_hdr(clean)) {
            finalize_rtge_detail(args, &eff, &det, sum_rows, sum_cnt);
            if (str_eq_upper(clean, "POOL DEFINITIONS")) {
                is_full_ibm_spool = 1;
            }
            sec = 0;
            saw_spool = 1;
            continue;
        }
        /* Detect standalone synthetic KV lines anywhere (trim spaces around LHS). */
        {
            const char *eqp = strchr(clean, '=');
            if (eqp != NULL && eqp != clean) {
                const char *ks = clean;
                const char *ke = eqp;
                const char *qp;
                int key_ok = 1;
                while (ks < ke && (*ks == ' ' || *ks == '\t')) {
                    ks++;
                }
                while (ke > ks && (ke[-1] == ' ' || ke[-1] == '\t')) {
                    ke--;
                }
                if (ks == ke) {
                    key_ok = 0;
                }
                for (qp = ks; qp < ke; qp++) {
                    if (*qp == ':' || *qp == ' ' || *qp == '\t') {
                        key_ok = 0;
                        break;
                    }
                }
                if (key_ok &&
                    (str_starts_upper(ks, "JOBQE_") ||
                     str_starts_upper(ks, "RTGE_") ||
                     str_starts_upper(ks, "SBS_") ||
                     str_starts_upper(ks, "POOL_") ||
                     str_starts_upper(ks, "WORK_") ||
                     str_starts_upper(ks, "AUTO_") ||
                     str_starts_upper(ks, "PRESTART_"))) {
                    saw_kv_entry = 1;
                }
            }
        }
        if (sec == 1) {
            char toks[16][32];
            int t_tr = 0;
            int t_more = 0;
            int nt = split_ws_tokens_checked(clean, toks, 16, &t_tr, &t_more);
            unsigned long jseq = 0UL;
            /* Check numbered spool rows BEFORE KV '=' parsing! */
            if (nt >= 1 && parse_u32_dec(toks[0], &jseq)) {
                if (nt != 13 || t_more) {
                    saw_non13_jobqe = 1;
                }
                if (t_tr || t_more || (is_full_ibm_spool && nt != 13)) {
                    args->sbs_entries_err = 1;
                    continue;
                }
                if (nt >= 4 && str_eq_upper(toks[1], args->pool_sbs) &&
                    str_eq_upper(toks[2], args->pool_sbslib)) {
                    const char *ma = toks[3];
                    int kti;
                    if (found_jobqe) {
                        args->sbs_entries_err = 1;
                        continue;
                    }
                    found_jobqe = 1;
                    args->has_jobqe_attached = 1;
                    args->jobqe_attached = 1;
                    if (str_eq_upper(ma, "*NOMAX")) {
                        args->has_jobqe_maxact = 1;
                        args->jobqe_maxact_nomax = 1;
                        args->jobqe_maxact = 0UL;
                    } else if (parse_u32_dec(ma, &args->jobqe_maxact)) {
                        args->has_jobqe_maxact = 1;
                        args->jobqe_maxact_nomax = 0;
                    } else {
                        args->sbs_entries_err = 1;
                    }
                    /* Check optional MAXPTY5 column (positional or MAXPTY5=). */
                    if (nt >= 9) {
                        if (str_eq_upper(toks[8], "*NOMAX")) {
                            args->has_jobqe_maxpty5 = 1;
                            args->jobqe_maxpty5_nomax = 1;
                            args->jobqe_maxpty5 = 0UL;
                        } else if (parse_u32_dec(toks[8],
                                                 &args->jobqe_maxpty5)) {
                            args->has_jobqe_maxpty5 = 1;
                            args->jobqe_maxpty5_nomax = 0;
                        } else {
                            args->sbs_entries_err = 1;
                        }
                    }
                    for (kti = 4; kti < nt; kti++) {
                        if (str_starts_upper(toks[kti], "MAXPTY5=")) {
                            const char *p5v = toks[kti] + 8;
                            saw_kv_entry = 1;
                            if (is_full_ibm_spool) {
                                args->sbs_entries_err = 1;
                            } else if (str_eq_upper(p5v, "*NOMAX")) {
                                args->has_jobqe_maxpty5 = 1;
                                args->jobqe_maxpty5_nomax = 1;
                                args->jobqe_maxpty5 = 0UL;
                            } else if (parse_u32_dec(p5v,
                                                     &args->jobqe_maxpty5)) {
                                args->has_jobqe_maxpty5 = 1;
                                args->jobqe_maxpty5_nomax = 0;
                            } else {
                                args->sbs_entries_err = 1;
                            }
                        }
                    }
                } else {
                    /* Incomplete or foreign attached JOBQE invalidates reuse! */
                    args->jobqe_foreign = 1;
                }
                continue;
            }
            if (!is_spool_banner_line(clean, args)) {
                args->sbs_entries_err = 1;
                continue;
            }
            continue;
        } else if (sec == 2) {
            char toks[12][32];
            int t_tr = 0;
            int t_more = 0;
            int nt = split_ws_tokens_checked(clean, toks, 12, &t_tr, &t_more);
            unsigned long seq = 0UL;
            unsigned long pid = 0UL;
            unsigned long startpos = 1UL;
            int cls_idx = 5;
            int lib_idx = 6;
            int ma_idx = 7;
            int ok_row = 0;
            /* Check numbered routing rows BEFORE KV '=' parsing! */
            if (nt >= 1 && parse_u32_dec(toks[0], &seq)) {
                if (t_tr || t_more) {
                    args->sbs_entries_err = 1;
                    args->rtge_ambiguous = 1;
                    continue;
                }
                /* Real IBM 4/5-tok summary: <seq> <pgm> <pgmlib> <cmpval> [pos] */
                startpos = 1UL;
                if ((nt == 4 || (nt == 5 && parse_u32_dec(toks[4], &startpos))) &&
                    toks[1][0] != '\0' && toks[2][0] != '\0') {
                    size_t si;
                    int dup_seq = 0;
                    saw_rtge_summary = 1;
                    is_full_ibm_spool = 1;
                    for (si = 0; si < sum_cnt; si++) {
                        if (sum_rows[si].seq == seq) {
                            dup_seq = 1;
                            break;
                        }
                    }
                    if (dup_seq) {
                        args->rtge_ambiguous = 1;
                    } else {
                        if (sum_cnt >= sum_cap) {
                            size_t ncap = (sum_cap == 0) ? 16 : (sum_cap * 2);
                            struct rtge_sum_row *nbuf = NULL;
                            if (ncap > sum_cap &&
                                ncap <= ((size_t)-1) / sizeof(*sum_rows)) {
                                nbuf = (struct rtge_sum_row *)realloc(
                                    sum_rows, ncap * sizeof(*sum_rows));
                            }
                            if (nbuf == NULL) {
                                args->rtge_ambiguous = 1;
                                continue;
                            }
                            sum_rows = nbuf;
                            sum_cap = ncap;
                        }
                        sum_rows[sum_cnt].seq = seq;
                        strcpy(sum_rows[sum_cnt].pgm, toks[1]);
                        strcpy(sum_rows[sum_cnt].pgmlib, toks[2]);
                        strcpy(sum_rows[sum_cnt].cmpval, toks[3]);
                        sum_rows[sum_cnt].startpos = startpos;
                        sum_rows[sum_cnt].matched = 0;
                        sum_cnt++;
                    }
                    continue;
                }
                /* Legacy 7/8-tok single-line format (synthetic fixtures only; */
                /* disallowed inside a recognized full IBM DSPSBSD listing). */
                if (!is_full_ibm_spool && nt >= 8 &&
                    parse_u32_dec(toks[4], &startpos) &&
                    parse_u32_dec(toks[5], &pid)) {
                    cls_idx = 6;
                    lib_idx = 7;
                    ma_idx = 8;
                    ok_row = 1;
                    saw_legacy_rtge = 1;
                } else if (!is_full_ibm_spool && nt >= 7 &&
                           parse_u32_dec(toks[4], &pid)) {
                    startpos = 1UL;
                    cls_idx = 5;
                    lib_idx = 6;
                    ma_idx = 7;
                    ok_row = 1;
                    saw_legacy_rtge = 1;
                } else {
                    /* Unparseable numbered routing entry -> fail closed! */
                    args->rtge_ambiguous = 1;
                }
                if (ok_row) {
                    int has_ma = 0;
                    int ma_nomax = 0;
                    unsigned long ma_val = 0UL;
                    if (nt > ma_idx) {
                        if (str_eq_upper(toks[ma_idx], "*NOMAX")) {
                            has_ma = 1;
                            ma_nomax = 1;
                        } else if (parse_u32_dec(toks[ma_idx], &ma_val)) {
                            has_ma = 1;
                            ma_nomax = 0;
                        }
                    }
                    eval_rtge_candidate(args, &eff, seq, toks[1], toks[2],
                                        toks[3], startpos, pid, toks[cls_idx],
                                        toks[lib_idx], has_ma, ma_nomax, ma_val);
                }
                continue;
            }
            if (!is_spool_banner_line(clean, args)) {
                args->sbs_entries_err = 1;
                args->rtge_ambiguous = 1;
                continue;
            }
            continue;
        } else if (sec == 3) {
            /* Autostart Job Entries: suite subsystems must have ZERO entries. */
            if (str_eq_upper(clean, "NO AUTOSTART JOB ENTRIES.") ||
                str_eq_upper(clean, "NO AUTOSTART JOB ENTRIES")) {
                saw_aje_empty = 1;
                continue;
            }
            if (is_sbs_page_meta_line(clean, args) || is_aje_col_hdr(clean)) {
                continue;
            }
            args->sbs_entries_err = 1;
            continue;
        } else if (sec == 4) {
            /* Prestart Job Entries: suite subsystems must have ZERO entries. */
            if (str_eq_upper(clean, "NO PRESTART JOB ENTRIES.") ||
                str_eq_upper(clean, "NO PRESTART JOB ENTRIES")) {
                saw_pje_empty = 1;
                continue;
            }
            if (is_sbs_page_meta_line(clean, args) || is_pje_col_hdr(clean)) {
                continue;
            }
            args->sbs_entries_err = 1;
            continue;
        } else if (sec == 6) {
            /* Work Station Name Entries: suite subsystems must have ZERO. */
            if (str_eq_upper(clean, "NO WORK STATION NAME ENTRIES.") ||
                str_eq_upper(clean, "NO WORK STATION NAME ENTRIES")) {
                saw_wsn_empty = 1;
                continue;
            }
            if (is_sbs_page_meta_line(clean, args) || is_wsn_col_hdr(clean)) {
                continue;
            }
            args->sbs_entries_err = 1;
            continue;
        } else if (sec == 7) {
            /* Work Station Type Entries: suite subsystems must have ZERO. */
            if (str_eq_upper(clean, "NO WORK STATION TYPE ENTRIES.") ||
                str_eq_upper(clean, "NO WORK STATION TYPE ENTRIES")) {
                saw_wst_empty = 1;
                continue;
            }
            if (is_sbs_page_meta_line(clean, args) || is_wst_col_hdr(clean)) {
                continue;
            }
            args->sbs_entries_err = 1;
            continue;
        } else if (sec == 8) {
            /* Communications Entries: suite subsystems must have ZERO. */
            if (str_eq_upper(clean, "NO COMMUNICATIONS ENTRIES.") ||
                str_eq_upper(clean, "NO COMMUNICATIONS ENTRIES")) {
                saw_cmn_empty = 1;
                continue;
            }
            if (is_sbs_page_meta_line(clean, args) || is_cmn_col_hdr(clean)) {
                continue;
            }
            args->sbs_entries_err = 1;
            continue;
        } else if (sec == 9) {
            /* Remote Location Name Entries: suite subsystems must have ZERO. */
            if (str_eq_upper(clean, "NO REMOTE LOCATION NAME ENTRIES.") ||
                str_eq_upper(clean, "NO REMOTE LOCATION NAME ENTRIES")) {
                saw_rmt_empty = 1;
                continue;
            }
            if (is_sbs_page_meta_line(clean, args) || is_rmt_col_hdr(clean)) {
                continue;
            }
            args->sbs_entries_err = 1;
            continue;
        } else if (sec == 10) {
            /* Operational Attributes: verify BOTH SBSD name AND Library! */
            char *col;
            if (is_sbs_page_meta_line(clean, args)) {
                continue;
            }
            col = strchr(clean, ':');
            if (col != NULL) {
                char olhs[128];
                char nlbl[128];
                char orhs[128];
                char otoks[6][32];
                int ot_tr = 0;
                int ot_more = 0;
                int ont;
                if (copy_trim_exact(clean, (size_t)(col - clean),
                                    olhs, sizeof(olhs)) &&
                    copy_trim_exact(col + 1, strlen(col + 1),
                                    orhs, sizeof(orhs))) {
                    normalize_ibm_label(olhs, nlbl, sizeof(nlbl));
                    ont = split_ws_tokens_checked(orhs, otoks, 6,
                                                  &ot_tr, &ot_more);
                    if (ot_tr) {
                        args->sbs_entries_err = 1;
                    }
                    if (strcmp(nlbl, "SUBSYSTEM DESCRIPTION") == 0) {
                        if (ot_more || saw_op_sbsd_name || ont != 2 ||
                            !str_eq_upper(otoks[0], "SBSD") ||
                            args->pool_sbs[0] == '\0' ||
                            !str_eq_upper(otoks[1], args->pool_sbs)) {
                            args->sbs_entries_err = 1;
                        } else {
                            saw_op_sbsd_name = 1;
                        }
                        last_op_key = 1;
                    } else if (strcmp(nlbl, "LIBRARY") == 0) {
                        if (last_op_key == 1) {
                            if (saw_op_sbsd_lib || ont != 1 ||
                                args->pool_sbslib[0] == '\0' ||
                                !str_eq_upper(otoks[0], args->pool_sbslib)) {
                                args->sbs_entries_err = 1;
                            } else {
                                saw_op_sbsd_lib = 1;
                            }
                        }
                        last_op_key = 0;
                    } else {
                        last_op_key = 0;
                    }
                }
            }
            continue;
        } else if (sec == 5) {
            /* Routing Entry Detail KV blocks. */
            char *col;
            if (is_sbs_page_meta_line(clean, args)) {
                continue;
            }
            col = strchr(clean, ':');
            if (col == NULL) {
                args->sbs_entries_err = 1;
                args->rtge_ambiguous = 1;
                continue;
            }
            {
                char lhs[128];
                char nlbl[128];
                char rhs[128];
                char rtoks[6][32];
                int rt_tr = 0;
                int rt_more = 0;
                int rnt;
                if (!copy_trim_exact(clean, (size_t)(col - clean),
                                     lhs, sizeof(lhs)) ||
                    !copy_trim_exact(col + 1, strlen(col + 1),
                                     rhs, sizeof(rhs))) {
                    args->rtge_ambiguous = 1;
                    continue;
                }
                normalize_ibm_label(lhs, nlbl, sizeof(nlbl));
                rnt = split_ws_tokens_checked(rhs, rtoks, 6, &rt_tr, &rt_more);
                if (rt_tr || (rt_more && strcmp(nlbl, "COMPARE VALUE") != 0)) {
                    args->sbs_entries_err = 1;
                    args->rtge_ambiguous = 1;
                    continue;
                }
                if (strcmp(nlbl, "ROUTING ENTRY SEQUENCE NUMBER") == 0) {
                    unsigned long sv = 0UL;
                    finalize_rtge_detail(args, &eff, &det, sum_rows, sum_cnt);
                    det.active = 1;
                    det.startpos = 1UL;
                    det.last_key = 0;
                    if (rnt == 2 && str_eq_upper(rtoks[0], "SEQNBR") &&
                        parse_u32_dec(rtoks[1], &sv)) {
                        det.has_seq = 1;
                        det.seq = sv;
                    } else {
                        args->rtge_ambiguous = 1;
                    }
                } else if (strcmp(nlbl, "LIBRARY") == 0) {
                    if (det.last_key == 1) {
                        if (det.has_pgmlib || rnt != 1) {
                            args->rtge_ambiguous = 1;
                        } else {
                            strcpy(det.pgmlib, rtoks[0]);
                        }
                        det.has_pgmlib = 1;
                    } else if (det.last_key == 2) {
                        if (det.has_clslib || rnt != 1) {
                            args->rtge_ambiguous = 1;
                        } else {
                            strcpy(det.clslib, rtoks[0]);
                        }
                        det.has_clslib = 1;
                    } else {
                        args->rtge_ambiguous = 1;
                    }
                    det.last_key = 0;
                } else if (strcmp(nlbl, "PROGRAM") == 0) {
                    if (det.has_pgm || rnt != 2 ||
                        !str_eq_upper(rtoks[0], "PGM")) {
                        args->rtge_ambiguous = 1;
                    } else {
                        det.active = 1;
                        strcpy(det.pgm, rtoks[1]);
                        det.last_key = 1;
                    }
                    det.has_pgm = 1;
                } else if (strcmp(nlbl, "CLASS") == 0) {
                    if (det.has_cls || rnt != 2 ||
                        !str_eq_upper(rtoks[0], "CLS")) {
                        args->rtge_ambiguous = 1;
                    } else {
                        det.active = 1;
                        strcpy(det.cls, rtoks[1]);
                        det.last_key = 2;
                    }
                    det.has_cls = 1;
                } else if (strcmp(nlbl, "MAXIMUM ACTIVE ROUTING STEPS") == 0) {
                    det.last_key = 0;
                    if (det.has_maxact || rnt != 2 ||
                        !str_eq_upper(rtoks[0], "MAXACT")) {
                        args->rtge_ambiguous = 1;
                    } else if (str_eq_upper(rtoks[1], "*NOMAX")) {
                        det.maxact_nomax = 1;
                        det.maxact = 0UL;
                    } else if (parse_u32_dec(rtoks[1], &det.maxact)) {
                        det.maxact_nomax = 0;
                    } else {
                        args->rtge_ambiguous = 1;
                    }
                    det.has_maxact = 1;
                } else if (strcmp(nlbl, "POOL IDENTIFIER") == 0) {
                    det.last_key = 0;
                    if (det.has_poolid || rnt != 2 ||
                        !str_eq_upper(rtoks[0], "POOLID") ||
                        !parse_u32_dec(rtoks[1], &det.poolid)) {
                        args->rtge_ambiguous = 1;
                    }
                    det.has_poolid = 1;
                } else if (strcmp(nlbl, "COMPARE VALUE") == 0) {
                    det.last_key = 0;
                    if (det.has_cmpval || rnt < 2 ||
                        !str_eq_upper(rtoks[0], "CMPVAL")) {
                        args->rtge_ambiguous = 1;
                    } else {
                        const char *cv = rhs + 6;
                        while (*cv == ' ') {
                            cv++;
                        }
                        if (*cv == '\0' ||
                            !copy_trim_exact(cv, strlen(cv),
                                             det.cmpval, sizeof(det.cmpval))) {
                            args->rtge_ambiguous = 1;
                        } else if (str_eq_upper(det.cmpval, "*ANY")) {
                            if (rnt != 2) {
                                args->rtge_ambiguous = 1;
                            }
                        } else if (det.cmpval[0] == '\'') {
                            size_t clen = strlen(det.cmpval);
                            if (clen < 2 || det.cmpval[clen - 1] != '\'') {
                                args->rtge_ambiguous = 1;
                            }
                        } else if (rnt != 2) {
                            args->rtge_ambiguous = 1;
                        }
                    }
                    det.has_cmpval = 1;
                } else if (strcmp(nlbl, "STARTING POSITION") == 0) {
                    unsigned long sp = 0UL;
                    det.last_key = 0;
                    if (det.has_startpos || rnt != 2 ||
                        !str_eq_upper(rtoks[0], "STARTPOS") ||
                        !parse_u32_dec(rtoks[1], &sp) || sp < 1UL) {
                        args->rtge_ambiguous = 1;
                    } else {
                        det.startpos = sp;
                    }
                    det.has_startpos = 1;
                } else {
                    args->rtge_ambiguous = 1;
                }
            }
            continue;
        }
        eq = strchr(clean, '=');
        if (eq != NULL && eq != clean) {
            if (!copy_trim_exact(clean, (size_t)(eq - clean), k, sizeof(k)) ||
                !copy_trim_exact(eq + 1, strlen(eq + 1), v, sizeof(v))) {
                continue;
            }
            if (str_eq_upper(k, "JOBQE_ATTACHED")) {
                saw_kv_entry = 1;
                if (str_eq_upper(v, "YES")) {
                    args->has_jobqe_attached = 1;
                    args->jobqe_attached = 1;
                } else if (str_eq_upper(v, "NO")) {
                    args->has_jobqe_attached = 1;
                    args->jobqe_attached = 0;
                }
            } else if (str_eq_upper(k, "JOBQE_MAXACT")) {
                saw_kv_entry = 1;
                if (str_eq_upper(v, "*NOMAX")) {
                    args->has_jobqe_maxact = 1;
                    args->jobqe_maxact_nomax = 1;
                    args->jobqe_maxact = 0UL;
                } else if (parse_u32_dec(v, &args->jobqe_maxact)) {
                    args->has_jobqe_maxact = 1;
                    args->jobqe_maxact_nomax = 0;
                }
            } else if (str_eq_upper(k, "JOBQE_MAXPTY5")) {
                saw_kv_entry = 1;
                if (str_eq_upper(v, "*NOMAX")) {
                    args->has_jobqe_maxpty5 = 1;
                    args->jobqe_maxpty5_nomax = 1;
                    args->jobqe_maxpty5 = 0UL;
                } else if (parse_u32_dec(v, &args->jobqe_maxpty5)) {
                    args->has_jobqe_maxpty5 = 1;
                    args->jobqe_maxpty5_nomax = 0;
                } else {
                    args->sbs_entries_err = 1;
                }
            } else if (str_eq_upper(k, "RTGE_POOLID")) {
                saw_kv_entry = 1;
                if (parse_u32_dec(v, &args->rtge_poolid)) {
                    args->has_rtge_poolid = 1;
                }
            } else if (str_eq_upper(k, "RTGE_CLS")) {
                saw_kv_entry = 1;
                if (strlen(v) < sizeof(args->rtge_cls)) {
                    to_upper_copy(v, args->rtge_cls, sizeof(args->rtge_cls));
                }
            } else if (str_eq_upper(k, "RTGE_MAXACT")) {
                saw_kv_entry = 1;
                if (str_eq_upper(v, "*NOMAX")) {
                    args->has_rtge_maxact = 1;
                    args->rtge_maxact_nomax = 1;
                    args->rtge_maxact = 0UL;
                } else if (parse_u32_dec(v, &args->rtge_maxact)) {
                    args->has_rtge_maxact = 1;
                    args->rtge_maxact_nomax = 0;
                }
            }
            continue;
        }
    }
    }
    finalize_rtge_detail(args, &eff, &det, sum_rows, sum_cnt);
    if (ferror(fp)) {
        args->sbs_entries_err = 1;
        fclose(fp);
        free(sum_rows);
        return;
    }
    fclose(fp);
    if (saw_spool && saw_rtge_summary) {
        size_t si;
        if (!saw_rtge_detail) {
            args->rtge_ambiguous = 1;
        }
        for (si = 0; si < sum_cnt; si++) {
            if (!sum_rows[si].matched) {
                args->rtge_ambiguous = 1;
                break;
            }
        }
    }
    free(sum_rows);
    if (is_full_ibm_spool && saw_non13_jobqe) {
        args->sbs_entries_err = 1;
    }
    if (is_full_ibm_spool && (saw_legacy_rtge || saw_kv_entry || !eff.have)) {
        args->sbs_entries_err = 1;
        args->rtge_ambiguous = 1;
    }
    if (is_full_ibm_spool &&
        (!saw_aje_empty || !saw_pje_empty ||
         !saw_wsn_empty || !saw_wst_empty ||
         !saw_cmn_empty || !saw_rmt_empty)) {
        args->sbs_entries_err = 1;
    }
    if ((is_full_ibm_spool || saw_op_attr) &&
        (!saw_op_sbsd_name || !saw_op_sbsd_lib)) {
        args->sbs_entries_err = 1;
    }
    if (saw_spool && !found_jobqe && !args->has_jobqe_attached) {
        args->has_jobqe_attached = 1;
        args->jobqe_attached = 0;
    }
    if (eff.have) {
        if (!str_eq_upper(eff.pgm, "QCMD") ||
            !str_eq_upper(eff.pgmlib, "QSYS")) {
            args->rtge_bad_pgm = 1;
        }
        args->has_rtge_poolid = 1;
        args->rtge_poolid = eff.poolid;
        strcpy(args->rtge_cls, eff.cls);
        if (eff.has_maxact) {
            args->has_rtge_maxact = 1;
            args->rtge_maxact_nomax = eff.maxact_nomax;
            args->rtge_maxact = eff.maxact;
        }
    }
}

static int is_own_id_line(const char *s)
{
    if (s == NULL) {
        return 0;
    }
    while (*s == ' ' || *s == '\t') {
        s++;
    }
    if ((strncmp(s, "OWN_LIB", 7) == 0 &&
         (s[7] == '\0' || s[7] == '=' || s[7] == ' ' || s[7] == '\t' ||
          s[7] == '\r' || s[7] == '\n')) ||
        (strncmp(s, "OWN_SBS", 7) == 0 &&
         (s[7] == '\0' || s[7] == '=' || s[7] == ' ' || s[7] == '\t' ||
          s[7] == '\r' || s[7] == '\n'))) {
        return 1;
    }
    return 0;
}

static int is_valid_rtag_val(const char *s)
{
    size_t len;
    size_t i;

    if (s == NULL || s[0] == '\0') {
        return 0;
    }
    if (strcmp(s, "NONE") == 0) {
        return 1;
    }
    len = strlen(s);
    if (len < 1 || len > 9) {
        return 0;
    }
    for (i = 0; i < len; i++) {
        if (!isalnum((unsigned char)s[i])) {
            return 0;
        }
    }
    return 1;
}

static int is_valid_crt_token(const char *s)
{
    size_t i;
    size_t len;
    if (s == NULL) {
        return 0;
    }
    len = strlen(s);
    if (len < 4 || len > 12) {
        return 0;
    }
    for (i = 0; i < len; i++) {
        if (!isalnum((unsigned char)s[i])) {
            return 0;
        }
    }
    return 1;
}

static int parse_creating_parts(const char *s, const char *want_type,
                                const char *want_name, char *tok_out,
                                size_t tok_sz)
{
    const char *c1;
    const char *c2;
    char tbuf[12];
    char nbuf[12];
    size_t tlen;
    size_t nlen;

    if (s == NULL || strcmp(s, "NONE") == 0) {
        return 0;
    }
    c1 = strchr(s, ':');
    if (c1 == NULL) {
        return 0;
    }
    c2 = strchr(c1 + 1, ':');
    if (c2 == NULL || strchr(c2 + 1, ':') != NULL) {
        return 0;
    }
    tlen = (size_t)(c1 - s);
    nlen = (size_t)(c2 - (c1 + 1));
    if (tlen == 0 || tlen >= sizeof(tbuf) ||
        nlen == 0 || nlen >= sizeof(nbuf)) {
        return 0;
    }
    memcpy(tbuf, s, tlen);
    tbuf[tlen] = '\0';
    memcpy(nbuf, c1 + 1, nlen);
    nbuf[nlen] = '\0';
    if (!str_eq_upper(tbuf, "*JOBQ") && !str_eq_upper(tbuf, "*CLS") &&
        !str_eq_upper(tbuf, "*JOBD") && !str_eq_upper(tbuf, "*SBSD")) {
        return 0;
    }
    if (!is_valid_obj10(nbuf) || !is_valid_crt_token(c2 + 1)) {
        return 0;
    }
    if (want_type != NULL && !str_eq_upper(tbuf, want_type)) {
        return 0;
    }
    if (want_name != NULL && !str_eq_upper(nbuf, want_name)) {
        return 0;
    }
    if (tok_out != NULL && tok_sz > 0) {
        if (strlen(c2 + 1) >= tok_sz) {
            return 0;
        }
        to_upper_copy(c2 + 1, tok_out, tok_sz);
    }
    return 1;
}

static int is_valid_creating_val(const char *s)
{
    if (s == NULL || s[0] == '\0') {
        return 0;
    }
    if (strcmp(s, "NONE") == 0) {
        return 1;
    }
    return parse_creating_parts(s, NULL, NULL, NULL, 0);
}

static int own_canon_key_idx(const char *k)
{
    static const char *const keys[] = {
        "OWN_MAGIC", "OWN_LIB", "OWN_SBS", "OWN_GEN",
        "OWN_JOBQ", "OWN_CLS", "OWN_JOBD", "OWN_SBSD",
        "OWN_STARTED", "OWN_CHGD", "OWN_STARTING", "OWN_CHANGING",
        "OWN_PREV_KB", "OWN_PREV_ACT",
        "OWN_CRT_JOBQ", "OWN_CRT_CLS", "OWN_CRT_JOBD", "OWN_CRT_SBSD",
        "OWN_UNRESOLVED", "OWN_RTAG", "OWN_CREATING", "OWN_PJOB_LOG_CNT"
    };
    int i;
    for (i = 0; i < (int)(sizeof(keys) / sizeof(keys[0])); i++) {
        if (strcmp(k, keys[i]) == 0) {
            return i;
        }
    }
    if (strcmp(k, "OWN_PJOB") == 0) {
        return 22;
    }
    if (strcmp(k, "OWN_END") == 0) {
        return 23;
    }
    return -1;
}

static void load_own_single(const char *path, const char *want_lib,
                            const char *want_sbs, struct own_record *rec)
{
    FILE *fp;
    char line[256];
    int got_magic = 0;
    int seen_lib = 0;
    int seen_sbs = 0;
    int got_lib = 0;
    int got_sbs = 0;
    int got_jobq = 0;
    int got_cls = 0;
    int got_jobd = 0;
    int got_sbsd = 0;
    int got_started = 0;
    int got_chgd = 0;
    int got_starting = 0;
    int got_changing = 0;
    int got_prev_kb = 0;
    int got_prev_act = 0;
    int seen_crt_jobq = 0;
    int seen_crt_cls = 0;
    int seen_crt_jobd = 0;
    int seen_crt_sbsd = 0;
    int seen_gen = 0;
    int seen_unres = 0;
    int seen_rtag = 0;
    int seen_creating = 0;
    int seen_plog_cnt = 0;
    int canon_idx = 0;
    int order_ok = 1;
    int got_end = 0;
    int bad_trailing = 0;
    int parse_err = 0;
    int has_content = 0;

    own_free(rec);
    own_init(rec);
    if (path == NULL || path[0] == '\0') {
        return;
    }
    errno = 0;
    fp = fopen(path, "r");
    if (fp == NULL) {
        if (errno != ENOENT) {
            rec->file_exists = 1;
            rec->read_error = 1;
        }
        return;
    }
    /* Scan all the way to EOF without early return so a malformed non-id */
    /* record before a conflicting OWN_LIB/OWN_SBS still sets mismatch! */
    {
        int saw_nul = 0;
        int saw_trunc = 0;
        while (read_line_no_nul(fp, line, sizeof(line), &saw_nul, &saw_trunc)) {
            char clean[256];
            char *eq;
            char k[40];
            char v[200];

            rec->file_exists = 1;
            if (saw_nul || saw_trunc) {
                parse_err = 1;
                has_content = 1;
                if (is_own_id_line(line)) {
                    rec->identity_mismatch = 1;
                }
                continue;
            }
            if (!copy_trim_exact(line, strlen(line), clean, sizeof(clean))) {
            parse_err = 1;
            if (is_own_id_line(line)) {
                rec->identity_mismatch = 1;
            }
            continue;
        }
        if (clean[0] == '\0') {
            continue;
        }
        has_content = 1;
        if (got_end) {
            bad_trailing = 1;
            parse_err = 1;
            if (is_own_id_line(clean)) {
                rec->identity_mismatch = 1;
            }
            continue;
        }
        eq = strchr(clean, '=');
        if (eq == NULL || eq == clean) {
            parse_err = 1;
            if (is_own_id_line(clean)) {
                rec->identity_mismatch = 1;
            }
            continue;
        }
            if (!copy_trim_exact(clean, (size_t)(eq - clean), k, sizeof(k)) ||
                !copy_trim_exact(eq + 1, strlen(eq + 1), v, sizeof(v))) {
                parse_err = 1;
                if (is_own_id_line(clean)) {
                    rec->identity_mismatch = 1;
                }
                continue;
            }
            {
                int kidx = own_canon_key_idx(k);
                if (kidx >= 0 && kidx <= 21) {
                    if (kidx != canon_idx) {
                        order_ok = 0;
                    } else {
                        canon_idx++;
                    }
                } else if (kidx == 22) {
                    if (canon_idx != 22) {
                        order_ok = 0;
                    }
                } else if (kidx == 23) {
                    if (canon_idx != 22) {
                        order_ok = 0;
                    }
                } else {
                    order_ok = 0;
                }
            }
            if (strcmp(k, "OWN_MAGIC") == 0) {
            if (got_magic || strcmp(v, OWN_MAGIC_STR) != 0) {
                parse_err = 1;
            } else {
                got_magic = 1;
                rec->has_own_magic = 1;
            }
        } else if (strcmp(k, "OWN_LIB") == 0) {
            if (seen_lib) {
                rec->identity_mismatch = 1;
            } else {
                seen_lib = 1;
                if (!is_valid_obj10(v)) {
                    rec->identity_mismatch = 1;
                } else {
                    to_upper_copy(v, rec->lib, sizeof(rec->lib));
                    got_lib = 1;
                    if (want_lib != NULL && want_lib[0] != '\0' &&
                        !str_eq_upper(rec->lib, want_lib)) {
                        rec->identity_mismatch = 1;
                    }
                }
            }
        } else if (strcmp(k, "OWN_SBS") == 0) {
            if (seen_sbs) {
                rec->identity_mismatch = 1;
            } else {
                seen_sbs = 1;
                if (!is_valid_obj10(v)) {
                    rec->identity_mismatch = 1;
                } else {
                    to_upper_copy(v, rec->sbs, sizeof(rec->sbs));
                    got_sbs = 1;
                    if (want_sbs != NULL && want_sbs[0] != '\0' &&
                        !str_eq_upper(rec->sbs, want_sbs)) {
                        rec->identity_mismatch = 1;
                    }
                }
            }
        } else if (strcmp(k, "OWN_GEN") == 0) {
            unsigned long gval = 0UL;
            if (seen_gen || !parse_u32_dec(v, &gval) || gval < 1UL) {
                parse_err = 1;
            } else {
                rec->gen = gval;
                seen_gen = 1;
            }
        } else if (strcmp(k, "OWN_JOBQ") == 0) {
            if (!got_jobq && parse_bit01(v, &rec->jobq)) {
                got_jobq = 1;
            } else {
                parse_err = 1;
            }
        } else if (strcmp(k, "OWN_CLS") == 0) {
            if (!got_cls && parse_bit01(v, &rec->cls)) {
                got_cls = 1;
            } else {
                parse_err = 1;
            }
        } else if (strcmp(k, "OWN_JOBD") == 0) {
            if (!got_jobd && parse_bit01(v, &rec->jobd)) {
                got_jobd = 1;
            } else {
                parse_err = 1;
            }
        } else if (strcmp(k, "OWN_SBSD") == 0) {
            if (!got_sbsd && parse_bit01(v, &rec->sbsd)) {
                got_sbsd = 1;
            } else {
                parse_err = 1;
            }
        } else if (strcmp(k, "OWN_STARTED") == 0) {
            if (!got_started && parse_bit01(v, &rec->started)) {
                got_started = 1;
            } else {
                parse_err = 1;
            }
        } else if (strcmp(k, "OWN_CHGD") == 0) {
            if (!got_chgd && parse_bit01(v, &rec->chgd)) {
                got_chgd = 1;
            } else {
                parse_err = 1;
            }
        } else if (strcmp(k, "OWN_STARTING") == 0) {
            if (!got_starting && parse_bit01(v, &rec->starting)) {
                got_starting = 1;
            } else {
                parse_err = 1;
            }
        } else if (strcmp(k, "OWN_CHANGING") == 0) {
            if (!got_changing && parse_bit01(v, &rec->changing)) {
                got_changing = 1;
            } else {
                parse_err = 1;
            }
        } else if (strcmp(k, "OWN_PREV_KB") == 0) {
            if (!got_prev_kb && parse_u64_dec(v, &rec->prev_kb) &&
                u64_cmp(rec->prev_kb, u64_from_u32(REL_MAX_POOL_KB_32)) <= 0 &&
                !((rec->chgd || rec->changing) &&
                  u64_cmp(rec->prev_kb, u64_from_u32(MIN_POOL_KB)) < 0)) {
                got_prev_kb = 1;
            } else {
                parse_err = 1;
            }
        } else if (strcmp(k, "OWN_PREV_ACT") == 0) {
            if (!got_prev_act && parse_u32_dec(v, &rec->prev_act) &&
                !((rec->chgd || rec->changing) &&
                  (rec->prev_act == 0UL ||
                   rec->prev_act > REL_MAX_POOL_ACTLVL))) {
                got_prev_act = 1;
            } else {
                parse_err = 1;
            }
        } else if (strcmp(k, "OWN_CRT_JOBQ") == 0) {
            if (!seen_crt_jobq &&
                (strcmp(v, "NONE") == 0 || is_valid_crt_ts(v))) {
                strcpy(rec->crt_jobq, v);
                seen_crt_jobq = 1;
            } else {
                parse_err = 1;
            }
        } else if (strcmp(k, "OWN_CRT_CLS") == 0) {
            if (!seen_crt_cls &&
                (strcmp(v, "NONE") == 0 || is_valid_crt_ts(v))) {
                strcpy(rec->crt_cls, v);
                seen_crt_cls = 1;
            } else {
                parse_err = 1;
            }
        } else if (strcmp(k, "OWN_CRT_JOBD") == 0) {
            if (!seen_crt_jobd &&
                (strcmp(v, "NONE") == 0 || is_valid_crt_ts(v))) {
                strcpy(rec->crt_jobd, v);
                seen_crt_jobd = 1;
            } else {
                parse_err = 1;
            }
        } else if (strcmp(k, "OWN_CRT_SBSD") == 0) {
            if (!seen_crt_sbsd &&
                (strcmp(v, "NONE") == 0 || is_valid_crt_ts(v))) {
                strcpy(rec->crt_sbsd, v);
                seen_crt_sbsd = 1;
            } else {
                parse_err = 1;
            }
        } else if (strcmp(k, "OWN_UNRESOLVED") == 0) {
            if (seen_unres ||
                (strcmp(v, "NONE") != 0 && !is_valid_obj10(v)) ||
                strlen(v) >= sizeof(rec->unresolved_sbm)) {
                parse_err = 1;
            } else {
                to_upper_copy(v, rec->unresolved_sbm,
                              sizeof(rec->unresolved_sbm));
                seen_unres = 1;
            }
        } else if (strcmp(k, "OWN_RTAG") == 0) {
            if (seen_rtag || !is_valid_rtag_val(v) ||
                strlen(v) >= sizeof(rec->reserved_rtag)) {
                parse_err = 1;
            } else {
                to_upper_copy(v, rec->reserved_rtag,
                              sizeof(rec->reserved_rtag));
                seen_rtag = 1;
            }
        } else if (strcmp(k, "OWN_CREATING") == 0) {
            if (seen_creating || !is_valid_creating_val(v) ||
                strlen(v) >= sizeof(rec->creating_obj)) {
                parse_err = 1;
            } else {
                to_upper_copy(v, rec->creating_obj,
                              sizeof(rec->creating_obj));
                seen_creating = 1;
            }
        } else if (strcmp(k, "OWN_PJOB_LOG_CNT") == 0) {
            unsigned long plc = 0UL;
            if (seen_plog_cnt || !parse_u32_dec(v, &plc) || plc > 32767UL ||
                (plc > 0UL &&
                 (!seen_rtag || strcmp(rec->reserved_rtag, "NONE") == 0))) {
                parse_err = 1;
            } else {
                rec->pjob_log_count = plc;
                seen_plog_cnt = 1;
            }
        } else if (strcmp(k, "OWN_PJOB") == 0) {
            if (!seen_plog_cnt || rec->pjob_log_count > 0UL ||
                !seen_rtag || strcmp(rec->reserved_rtag, "NONE") == 0 ||
                !pjob_add(&rec->pjobs, v)) {
                parse_err = 1;
            }
        } else if (strcmp(k, "OWN_END") == 0) {
            if (strcmp(v, "1") == 0) {
                got_end = 1;
            } else {
                bad_trailing = 1;
                parse_err = 1;
            }
        } else {
            parse_err = 1;
        }
    }
    }
    if (ferror(fp)) {
        rec->file_exists = 1;
        rec->read_error = 1;
        rec->has_content = has_content;
        fclose(fp);
        return;
    }
    fclose(fp);
    rec->has_content = has_content;
    rec->parse_err = parse_err;

    if (rec->identity_mismatch) {
        return;
    }
    if (got_lib && want_lib != NULL && want_lib[0] != '\0' &&
        !str_eq_upper(rec->lib, want_lib)) {
        rec->identity_mismatch = 1;
        return;
    }
    if (got_sbs && want_sbs != NULL && want_sbs[0] != '\0' &&
        !str_eq_upper(rec->sbs, want_sbs)) {
        rec->identity_mismatch = 1;
        return;
    }
    if (got_magic && got_lib && got_sbs && !rec->identity_mismatch) {
        rec->identity_confirmed = 1;
    }
    if (has_content && order_ok && rec->has_own_magic && !parse_err &&
        !got_end && !rec->identity_mismatch && !rec->read_error &&
        !bad_trailing) {
        rec->clean_truncated = 1;
    }
    if (!has_content || !order_ok || !rec->identity_confirmed || parse_err ||
        bad_trailing || !seen_gen || !seen_unres || !seen_rtag ||
        !seen_creating || !seen_plog_cnt || !got_jobq || !got_cls ||
        !got_jobd || !got_sbsd || !got_started || !got_chgd ||
        !got_starting || !got_changing || !got_prev_kb || !got_prev_act ||
        !seen_crt_jobq || !seen_crt_cls || !seen_crt_jobd || !seen_crt_sbsd ||
        !got_end) {
        return;
    }
    if ((rec->chgd || rec->changing) &&
        (u64_cmp(rec->prev_kb, u64_from_u32(MIN_POOL_KB)) < 0 ||
         rec->prev_act == 0UL ||
         rec->prev_act > REL_MAX_POOL_ACTLVL)) {
        return;
    }
    if (rec->pjobs.count > 0 && strcmp(rec->reserved_rtag, "NONE") == 0) {
        return;
    }
    if (rec->pjob_log_count > 0UL && strcmp(rec->reserved_rtag, "NONE") == 0) {
        return;
    }
    if (rec->pjobs.count > 0 && rec->pjob_log_count > 0UL) {
        return;
    }
    rec->valid = 1;
}

static void resolve_bak_path(const char *own_file, const char *own_bak,
                             char *out_bak, size_t out_sz)
{
    out_bak[0] = '\0';
    if (own_bak != NULL && own_bak[0] != '\0') {
        if (strlen(own_bak) < out_sz) {
            strcpy(out_bak, own_bak);
        }
        return;
    }
#ifndef __OS400__
    if (own_file != NULL && own_file[0] != '\0' &&
        strlen(own_file) + 4 < out_sz) {
        sprintf(out_bak, "%s.bak", own_file);
    }
#else
    (void)own_file;
#endif
}

static int own_records_equal(const struct own_record *a,
                             const struct own_record *b)
{
    size_t i;
    if (a->gen != b->gen || !str_eq_upper(a->lib, b->lib) ||
        !str_eq_upper(a->sbs, b->sbs) || a->jobq != b->jobq ||
        a->cls != b->cls || a->jobd != b->jobd || a->sbsd != b->sbsd ||
        a->started != b->started || a->chgd != b->chgd ||
        a->starting != b->starting || a->changing != b->changing ||
        u64_cmp(a->prev_kb, b->prev_kb) != 0 || a->prev_act != b->prev_act ||
        strcmp(a->crt_jobq, b->crt_jobq) != 0 ||
        strcmp(a->crt_cls, b->crt_cls) != 0 ||
        strcmp(a->crt_jobd, b->crt_jobd) != 0 ||
        strcmp(a->crt_sbsd, b->crt_sbsd) != 0 ||
        strcmp(a->unresolved_sbm, b->unresolved_sbm) != 0 ||
        strcmp(a->reserved_rtag, b->reserved_rtag) != 0 ||
        strcmp(a->creating_obj, b->creating_obj) != 0 ||
        a->pjob_log_count != b->pjob_log_count ||
        a->pjobs.count != b->pjobs.count) {
        return 0;
    }
    for (i = 0; i < a->pjobs.count; i++) {
        if (strcmp(a->pjobs.items[i], b->pjobs.items[i]) != 0) {
            return 0;
        }
    }
    return 1;
}

#ifdef __OS400__
static int verify_os400_mbr_no_ovr(const char *file, const char *lib,
                                   const char *mbr, int allow_missing);
#else
static int is_symlink_path(const char *p);
#endif

static void load_own_manifest(const char *path, const char *bak_override,
                              const char *want_lib, const char *want_sbs,
                              struct own_record *rec)
{
    char bak_path[OWN_BAK_PATH_SZ];
    const char *use_path = path;

#ifdef __OS400__
    char exp_own[64];
    char exp_bak[64];
    if (want_lib == NULL || want_sbs == NULL ||
        want_lib[0] == '\0' || want_sbs[0] == '\0' ||
        path == NULL || path[0] == '\0') {
        own_free(rec);
        own_init(rec);
        rec->parse_err = 1;
        rec->file_exists = 1;
        return;
    }
    sprintf(exp_own, "%s/BMOWN(%s)", want_lib, want_sbs);
    sprintf(exp_bak, "%s/BMOWNB(%s)", want_lib, want_sbs);
    if (!str_eq_upper(path, exp_own) ||
        (bak_override != NULL && bak_override[0] != '\0' &&
         !str_eq_upper(bak_override, exp_bak)) ||
        !verify_os400_mbr_no_ovr("BMOWN", want_lib, want_sbs, 1) ||
        !verify_os400_mbr_no_ovr("BMOWNB", want_lib, want_sbs, 1)) {
        own_free(rec);
        own_init(rec);
        rec->parse_err = 1;
        rec->file_exists = 1;
        return;
    }
    use_path = exp_own;
    strcpy(bak_path, exp_bak);
#else
    resolve_bak_path(path, bak_override, bak_path, sizeof(bak_path));
#endif
    load_own_single(use_path, want_lib, want_sbs, rec);

    if (rec->valid) {
        /* When primary is valid, validate backup: */
        /* - Equal OWN_GEN with any state disagreement -> fail closed! */
        /* - Higher valid OWN_GEN -> recover backup. */
        /* - Cleanly truncated backup (OWN_MAGIC, no errors/mismatch) -> keep */
        /*   valid primary so OWN_SAVE can repair backup first. */
        /* - Any foreign/malformed/mismatched backup -> fail closed! */
        if (bak_path[0] != '\0') {
            struct own_record bak;
            own_init(&bak);
            load_own_single(bak_path, want_lib, want_sbs, &bak);
            if (bak.valid && bak.identity_confirmed && !bak.identity_mismatch) {
                if (bak.gen > rec->gen) {
                    own_free(rec);
                    *rec = bak;
                    rec->recovered_from_bak = 1;
                    return;
                }
                if (bak.gen == rec->gen && !own_records_equal(rec, &bak)) {
                    rec->valid = 0;
                    rec->file_exists = 1;
                    rec->parse_err = 1;
                }
            } else if (bak.file_exists && !bak.clean_truncated) {
                rec->valid = 0;
                rec->file_exists = 1;
                if (!bak.identity_confirmed || bak.identity_mismatch) {
                    rec->identity_mismatch = 1;
                }
                rec->parse_err = 1;
            }
            own_free(&bak);
        }
        return;
    }
    /* Allow fallback ONLY on absent, 0-byte empty, unreadable (without */
    /* identity_mismatch), or cleanly truncated (missing OWN_END) primary. */
    {
        int can_fallback = 0;
        if (!rec->file_exists) {
            can_fallback = 1;
        } else if (!rec->has_content && !rec->read_error &&
                   !rec->parse_err && !rec->identity_mismatch) {
            can_fallback = 1;
        } else if (rec->read_error && !rec->identity_mismatch) {
            can_fallback = 1;
        } else if (rec->clean_truncated) {
            can_fallback = 1;
        }
        if (!can_fallback) {
            return;
        }
    }
    if (bak_path[0] != '\0') {
        struct own_record bak;
        own_init(&bak);
        load_own_single(bak_path, want_lib, want_sbs, &bak);
        if (bak.valid && bak.identity_confirmed && !bak.identity_mismatch) {
            own_free(rec);
            *rec = bak;
            rec->recovered_from_bak = 1;
            return;
        }
        if (bak.file_exists) {
            rec->file_exists = 1;
            rec->valid = 0;
            if (!bak.identity_confirmed || bak.identity_mismatch) {
                rec->identity_mismatch = 1;
            }
        }
        own_free(&bak);
    }
}

static int write_own_file(const char *path, const struct own_record *rec,
                          int simulate_crash)
{
    FILE *fp;
    size_t i;
    char prev_kb_buf[32];

    if (path == NULL || path[0] == '\0') {
        return 0;
    }
#ifndef __OS400__
    if (is_symlink_path(path)) {
        return 0;
    }
#endif
    fp = fopen(path, "w");
    if (fp == NULL) {
        return 0;
    }
    if (fprintf(fp, "OWN_MAGIC=%s\n", OWN_MAGIC_STR) < 0 ||
        fprintf(fp, "OWN_LIB=%s\n", rec->lib) < 0 ||
        fprintf(fp, "OWN_SBS=%s\n", rec->sbs) < 0 ||
        fprintf(fp, "OWN_GEN=%lu\n", rec->gen ? rec->gen : 1UL) < 0) {
        (void)fclose(fp);
        return 0;
    }
    if (simulate_crash) {
        (void)fflush(fp);
        (void)fclose(fp);
        return 0;
    }
    u64_to_dec(rec->prev_kb, prev_kb_buf, sizeof(prev_kb_buf));
    if (fprintf(fp, "OWN_JOBQ=%d\n", rec->jobq) < 0 ||
        fprintf(fp, "OWN_CLS=%d\n", rec->cls) < 0 ||
        fprintf(fp, "OWN_JOBD=%d\n", rec->jobd) < 0 ||
        fprintf(fp, "OWN_SBSD=%d\n", rec->sbsd) < 0 ||
        fprintf(fp, "OWN_STARTED=%d\n", rec->started) < 0 ||
        fprintf(fp, "OWN_CHGD=%d\n", rec->chgd) < 0 ||
        fprintf(fp, "OWN_STARTING=%d\n", rec->starting) < 0 ||
        fprintf(fp, "OWN_CHANGING=%d\n", rec->changing) < 0 ||
        fprintf(fp, "OWN_PREV_KB=%s\n", prev_kb_buf) < 0 ||
        fprintf(fp, "OWN_PREV_ACT=%lu\n", rec->prev_act) < 0 ||
        fprintf(fp, "OWN_CRT_JOBQ=%s\n",
                rec->crt_jobq[0] ? rec->crt_jobq : "NONE") < 0 ||
        fprintf(fp, "OWN_CRT_CLS=%s\n",
                rec->crt_cls[0] ? rec->crt_cls : "NONE") < 0 ||
        fprintf(fp, "OWN_CRT_JOBD=%s\n",
                rec->crt_jobd[0] ? rec->crt_jobd : "NONE") < 0 ||
        fprintf(fp, "OWN_CRT_SBSD=%s\n",
                rec->crt_sbsd[0] ? rec->crt_sbsd : "NONE") < 0 ||
        fprintf(fp, "OWN_UNRESOLVED=%s\n",
                rec->unresolved_sbm[0] ? rec->unresolved_sbm : "NONE") < 0 ||
        fprintf(fp, "OWN_RTAG=%s\n",
                rec->reserved_rtag[0] ? rec->reserved_rtag : "NONE") < 0 ||
        fprintf(fp, "OWN_CREATING=%s\n",
                rec->creating_obj[0] ? rec->creating_obj : "NONE") < 0 ||
        fprintf(fp, "OWN_PJOB_LOG_CNT=%lu\n", rec->pjob_log_count) < 0) {
        (void)fclose(fp);
        return 0;
    }
    for (i = 0; i < rec->pjobs.count; i++) {
        if (fprintf(fp, "OWN_PJOB=%s\n", rec->pjobs.items[i]) < 0) {
            (void)fclose(fp);
            return 0;
        }
    }
    if (fprintf(fp, "OWN_END=1\n") < 0) {
        (void)fclose(fp);
        return 0;
    }
    if (fflush(fp) == EOF || ferror(fp)) {
        (void)fclose(fp);
        return 0;
    }
    if (fclose(fp) == EOF) {
        return 0;
    }
    return 1;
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

static void pad10_copy(const char *src, char *dst10)
{
    size_t i;
    size_t len = strlen(src);
    for (i = 0; i < 10; i++) {
        dst10[i] = (i < len) ? src[i] : ' ';
    }
}

static void format_qual_job26(const char *qjob, char *dst26)
{
    const char *s1;
    const char *s2;
    char jnum[8];
    char usr[12];
    char jnam[12];
    size_t i;

    memset(dst26, ' ', 26);
    s1 = strchr(qjob, '/');
    if (s1 == NULL) {
        dst26[0] = '*';
        return;
    }
    s2 = strchr(s1 + 1, '/');
    if (s2 == NULL) {
        dst26[0] = '*';
        return;
    }
    copy_trim_exact(qjob, (size_t)(s1 - qjob), jnum, sizeof(jnum));
    copy_trim_exact(s1 + 1, (size_t)(s2 - s1 - 1), usr, sizeof(usr));
    copy_trim_exact(s2 + 1, strlen(s2 + 1), jnam, sizeof(jnam));
    pad10_copy(jnam, dst26);
    pad10_copy(usr, dst26 + 10);
    for (i = 0; i < 6 && jnum[i] != '\0'; i++) {
        dst26[20 + i] = jnum[i];
    }
}

static int call_os400_qwcrssts(unsigned char *buf, int buf_len,
                               char *err_id, size_t err_sz)
{
    unsigned char err[16];
    char fmt_buf[8];
    char reset_buf[10];
    int len = buf_len;
    unsigned long bytes_avail;

    memset(err, 0, sizeof(err));
    write_be32(err, 0, (unsigned long)sizeof(err));
    memcpy(fmt_buf, "SSTS0300", 8);
    memcpy(reset_buf, "*NO       ", 10);

    QWCRSSTS(buf, &len, fmt_buf, reset_buf, err);
    bytes_avail = read_be32(err, 4);
    if (bytes_avail != 0UL) {
        copy_trim_fixed(err, 8, 7, err_id, err_sz);
        return 0;
    }
    return 1;
}

static int call_os400_qwcrsval(struct sysval_info *sv)
{
    unsigned char buf[SYSVAL_BUF_SZ];
    unsigned char err[16];
    char names[30];
    int len = (int)sizeof(buf);
    int cnt = 3;
    unsigned long bytes_avail;

    memset(buf, 0, sizeof(buf));
    memset(err, 0, sizeof(err));
    write_be32(err, 0, (unsigned long)sizeof(err));
    memcpy(names,      "QPFRADJ   ", 10);
    memcpy(names + 10, "QMAXACTLVL", 10);
    memcpy(names + 20, "QBASPOOL  ", 10);

    QWCRSVAL(buf, &len, &cnt, names, err);
    bytes_avail = read_be32(err, 4);
    if (bytes_avail != 0UL) {
        return 0;
    }
    return decode_qwcrsval(buf, sizeof(buf), sv, SRC_QWCRSVAL);
}

static int call_os400_qwdrsbsd(const char *sbs, const char *sbslib,
                               unsigned char *buf, int buf_len,
                               char *err_id, size_t err_sz)
{
    unsigned char err[16];
    char fmt_buf[8];
    char qual[20];
    int len = buf_len;
    unsigned long bytes_avail;

    memset(err, 0, sizeof(err));
    write_be32(err, 0, (unsigned long)sizeof(err));
    memcpy(fmt_buf, "SBSI0100", 8);
    pad10_copy(sbs, qual);
    pad10_copy(sbslib, qual + 10);

    QWDRSBSD(buf, &len, fmt_buf, qual, err);
    bytes_avail = read_be32(err, 4);
    if (bytes_avail != 0UL) {
        copy_trim_fixed(err, 8, 7, err_id, err_sz);
        return 0;
    }
    return 1;
}

static int call_os400_qusrjobi(const char *fmt8, const char *qjob,
                               unsigned char *buf, int buf_len,
                               char *err_id, size_t err_sz)
{
    unsigned char err[16];
    char fmt_buf[8];
    char job_qual[26];
    char int_id[16];
    int len = buf_len;
    unsigned long bytes_avail;

    memset(err, 0, sizeof(err));
    write_be32(err, 0, (unsigned long)sizeof(err));
    memcpy(fmt_buf, fmt8, 8);
    if (qjob != NULL && qjob[0] != '\0') {
        format_qual_job26(qjob, job_qual);
    } else {
        memset(job_qual, ' ', sizeof(job_qual));
        job_qual[0] = '*';
    }
    memset(int_id, ' ', sizeof(int_id));

    QUSRJOBI(buf, &len, fmt_buf, job_qual, int_id, err);
    bytes_avail = read_be32(err, 4);
    if (bytes_avail != 0UL) {
        copy_trim_fixed(err, 8, 7, err_id, err_sz);
        return 0;
    }
    return 1;
}

static int call_os400_qusrobjd(const char *obj, const char *lib,
                               const char *otype, unsigned char *buf,
                               int buf_len, char *err_id, size_t err_sz)
{
    unsigned char err[16];
    char fmt_buf[8];
    char qual[20];
    char typ[10];
    int len = buf_len;
    unsigned long bytes_avail;

    memset(err, 0, sizeof(err));
    write_be32(err, 0, (unsigned long)sizeof(err));
    memcpy(fmt_buf, "OBJD0200", 8);
    pad10_copy(obj, qual);
    pad10_copy(lib, qual + 10);
    pad10_copy(otype, typ);

    QUSROBJD(buf, &len, fmt_buf, qual, typ, err);
    bytes_avail = read_be32(err, 4);
    if (bytes_avail != 0UL) {
        copy_trim_fixed(err, 8, 7, err_id, err_sz);
        return 0;
    }
    return 1;
}

static int call_os400_qusrmbrd_ovr(const char *file, const char *lib,
                                   const char *mbr, char ovr,
                                   unsigned char *buf, int buf_len,
                                   char *err_id, size_t err_sz)
{
    unsigned char err[16];
    char fmt_buf[8];
    char qual[20];
    char mbr10[10];
    unsigned long bytes_avail;

    memset(err, 0, sizeof(err));
    write_be32(err, 0, (unsigned long)sizeof(err));
    memcpy(fmt_buf, "MBRD0100", 8);
    pad10_copy(file, qual);
    pad10_copy(lib, qual + 10);
    pad10_copy(mbr, mbr10);

    QUSRMBRD(buf, &buf_len, fmt_buf, qual, mbr10, &ovr, err);
    bytes_avail = read_be32(err, 4);
    if (bytes_avail != 0UL) {
        copy_trim_fixed(err, 8, 7, err_id, err_sz);
        return 0;
    }
    return 1;
}

static int mbrd_matches_target(const struct mbrd0100_info *m,
                               const char *file, const char *lib,
                               const char *mbr)
{
    return (m != NULL && m->status == LAY_OK &&
            str_eq_upper(m->db_file, file) &&
            str_eq_upper(m->db_lib, lib) &&
            str_eq_upper(m->db_mbr, mbr));
}

static int verify_os400_mbr_no_ovr(const char *file, const char *lib,
                                   const char *mbr, int allow_missing)
{
    unsigned char mbuf[MBRD0100_BUF_SZ];
    struct mbrd0100_info m_info;
    char err_id[16];
    if (file == NULL || lib == NULL || mbr == NULL ||
        file[0] == '\0' || lib[0] == '\0' || mbr[0] == '\0') {
        return 0;
    }
    memset(mbuf, 0, sizeof(mbuf));
    memset(&m_info, 0, sizeof(m_info));
    m_info.status = LAY_UNAVAIL;
    err_id[0] = '\0';
    if (call_os400_qusrmbrd_ovr(file, lib, mbr, '1', mbuf, (int)sizeof(mbuf),
                                err_id, sizeof(err_id))) {
        decode_mbrd0100(mbuf, sizeof(mbuf), &m_info);
        return mbrd_matches_target(&m_info, file, lib, mbr);
    }
    if (allow_missing &&
        (str_eq_upper(err_id, "CPF9815") || str_eq_upper(err_id, "CPF9812"))) {
        memset(mbuf, 0, sizeof(mbuf));
        err_id[0] = '\0';
        if (!call_os400_qusrmbrd_ovr(file, lib, mbr, '0',
                                     mbuf, (int)sizeof(mbuf),
                                     err_id, sizeof(err_id)) &&
            (str_eq_upper(err_id, "CPF9815") ||
             str_eq_upper(err_id, "CPF9812"))) {
            return 1;
        }
    }
    return 0;
}

static int call_os400_qsyrusra(const char *obj, const char *lib,
                               const char *obj_type, unsigned char *buf,
                               int buf_len, char *err_id, size_t err_sz)
{
    unsigned char err[16];
    char fmt_buf[8];
    char usr_prf[10];
    char qual[20];
    char otype[10];
    unsigned long bytes_avail;

    memset(err, 0, sizeof(err));
    write_be32(err, 0, (unsigned long)sizeof(err));
    memcpy(fmt_buf, "USRA0100", 8);
    memcpy(usr_prf, "*PUBLIC   ", 10);
    pad10_copy(obj, qual);
    pad10_copy(lib, qual + 10);
    pad10_copy(obj_type, otype);

    QSYRUSRA(buf, &buf_len, fmt_buf, usr_prf, qual, otype, err);
    bytes_avail = read_be32(err, 4);
    if (bytes_avail != 0UL) {
        copy_trim_fixed(err, 8, 7, err_id, err_sz);
        return 0;
    }
    return 1;
}

static int call_os400_qsprjobq(const char *jobq, const char *lib,
                               unsigned char *buf, int buf_len,
                               char *err_id, size_t err_sz)
{
    unsigned char err[16];
    char fmt_buf[8];
    char qual[20];
    int len = buf_len;
    unsigned long bytes_avail;

    memset(err, 0, sizeof(err));
    write_be32(err, 0, (unsigned long)sizeof(err));
    memcpy(fmt_buf, "JOBQ0100", 8);
    pad10_copy(jobq, qual);
    pad10_copy(lib, qual + 10);

    QSPRJOBQ(buf, &len, fmt_buf, qual, err);
    bytes_avail = read_be32(err, 4);
    if (bytes_avail != 0UL) {
        copy_trim_fixed(err, 8, 7, err_id, err_sz);
        return 0;
    }
    return 1;
}

static int append_pjob_log_file(const char *path, const char *qjob);

static int call_os400_submit_and_capture(const struct pool_args *args,
                                         const char *pjob_path,
                                         char *out_qjob, size_t out_sz)
{
    char cmd[512];
    char kb_buf[32];
    unsigned char buf[256];
    unsigned char err[16];
    unsigned char opt[20];
    char opt_fmt[8];
    char chg_cmd[1];
    int src_len;
    int opt_len = 20;
    int chg_prov = 0;
    int chg_avail = 0;
    char exc_id[8];
    char fmt[8];
    char stack_ent[10];
    char mtype[10];
    char mkey[4];
    char mact[10];
    int len = (int)sizeof(buf);
    int scnt = 0;
    int wait_t = 0;
    unsigned long bytes_avail;
    char mid[8];
    char jnam[12];
    char usr[12];
    char jnum[8];
    char cand[QJOB_STR_SZ];

    if (args->pool_sbslib[0] == '\0' || args->pool_sbs[0] == '\0' ||
        args->release[0] == '\0' || args->worker_pgm[0] == '\0' ||
        args->run_tag[0] == '\0' || args->expect_job[0] == '\0' ||
        args->wrk_idx == 0UL || !args->has_pool_req || !args->has_actlvl_req) {
        return 0;
    }
    u64_to_dec(args->pool_req_kb, kb_buf, sizeof(kb_buf));
    sprintf(cmd,
            "SBMJOB CMD(STRREXPRC SRCMBR(BMPOOL) SRCFILE(%s/QREXSRC) "
            "PARM('%s %s WORKER_RUN %s %s %lu %s %s %05lu')) "
            "JOB(%s) JOBD(%s/%s) JOBQ(%s/%s) RTGDTA(QCMDB) JOBPTY(5) HOLD(*NO)",
            args->pool_sbslib, args->pool_sbslib, args->release,
            args->pool_sbs, kb_buf, args->actlvl_req, args->worker_pgm,
            args->run_tag, args->wrk_idx, args->expect_job,
            args->pool_sbslib, args->pool_sbs,
            args->pool_sbslib, args->pool_sbs);
    memset(opt, 0, sizeof(opt));
    write_be32(opt, 0, 0UL);
    opt[4] = '0';
    opt[5] = '0';
    opt[6] = '0';
    memcpy(opt_fmt, "CPOP0100", 8);
    chg_cmd[0] = '\0';
    src_len = (int)strlen(cmd);
    memset(err, 0, sizeof(err));
    write_be32(err, 0, (unsigned long)sizeof(err));
    /* QCAPCMD Type=0 posts CPC1221 directly to THIS procedure frame ("*" 0). */
    /* Call QMHRCVPM inline in this same C procedure frame (no helper!). */
    QCAPCMD(cmd, &src_len, opt, &opt_len, opt_fmt,
            chg_cmd, &chg_prov, &chg_avail, err);
    if (read_be32(err, 4) != 0UL) {
        copy_trim_fixed(err, 8, 7, exc_id, sizeof(exc_id));
        if (strcmp(exc_id, "CPF1338") == 0) {
            return -2;
        }
        return 0;
    }

    memset(buf, 0, sizeof(buf));
    memset(err, 0, sizeof(err));
    write_be32(err, 0, (unsigned long)sizeof(err));
    memcpy(fmt, "RCVM0100", 8);
    memcpy(stack_ent, "*         ", 10);
    memcpy(mtype, "*LAST     ", 10);
    memset(mkey, ' ', 4);
    memcpy(mact, "*SAME     ", 10);

    QMHRCVPM(buf, &len, fmt, stack_ent, &scnt, mtype, mkey, &wait_t, mact, err);
    bytes_avail = read_be32(err, 4);
    if (bytes_avail != 0UL || read_be32(buf, 0) < 74UL) {
        return 0;
    }
    copy_trim_fixed(buf, 12, 7, mid, sizeof(mid));
    if (strcmp(mid, "CPC1221") != 0) {
        return 0;
    }
    copy_trim_fixed(buf, 48, 10, jnam, sizeof(jnam));
    copy_trim_fixed(buf, 58, 10, usr, sizeof(usr));
    copy_trim_fixed(buf, 68, 6, jnum, sizeof(jnum));
    if (jnam[0] == '\0' || usr[0] == '\0' || jnum[0] == '\0' ||
        strlen(jnum) + strlen(usr) + strlen(jnam) + 3 > sizeof(cand) ||
        strlen(jnum) + strlen(usr) + strlen(jnam) + 3 > out_sz ||
        !str_eq_upper(jnam, args->expect_job)) {
        return 0;
    }
    sprintf(cand, "%s/%s/%s", jnum, usr, jnam);
    /* Validate AND durably append BEFORE *REMOVE so CPC1221 is never lost! */
    if (!is_valid_qual_job(cand)) {
        return 0;
    }
    if (pjob_path != NULL && pjob_path[0] != '\0' &&
        !append_pjob_log_file(pjob_path, cand)) {
        return 0;
    }
    memcpy(mkey, buf + 21, 4);
    memset(buf, 0, sizeof(buf));
    memset(err, 0, sizeof(err));
    write_be32(err, 0, (unsigned long)sizeof(err));
    len = (int)sizeof(buf);
    memcpy(mtype, "*COMP     ", 10);
    memcpy(mact, "*REMOVE   ", 10);
    QMHRCVPM(buf, &len, fmt, stack_ent, &scnt, mtype, mkey, &wait_t, mact, err);
    bytes_avail = read_be32(err, 4);
    if (bytes_avail != 0UL || read_be32(buf, 0) < 74UL) {
        return 0;
    }
    copy_trim_fixed(buf, 12, 7, mid, sizeof(mid));
    if (strcmp(mid, "CPC1221") != 0) {
        return 0;
    }
    copy_trim_fixed(buf, 48, 10, jnam, sizeof(jnam));
    copy_trim_fixed(buf, 58, 10, usr, sizeof(usr));
    copy_trim_fixed(buf, 68, 6, jnum, sizeof(jnum));
    if (jnam[0] == '\0' || usr[0] == '\0' || jnum[0] == '\0' ||
        strlen(jnum) + strlen(usr) + strlen(jnam) + 3 > out_sz ||
        !str_eq_upper(jnam, args->expect_job)) {
        return 0;
    }
    sprintf(out_qjob, "%s/%s/%s", jnum, usr, jnam);
    if (!is_valid_qual_job(out_qjob)) {
        out_qjob[0] = '\0';
        return 0;
    }
    return 1;
}
#endif

static int parse_args(int argc, char *argv[], struct pool_args *args)
{
    int i;
    memset(args, 0, sizeof(*args));
    args->action = ACT_PLAN;
    args->pool_req_auto = 1;
    args->actlvl_req = 1UL;

    for (i = 1; i < argc; i++) {
        size_t arg_len = strlen(argv[i]);
        const char *eq;
        char key[40];
        char val[256];

        if (arg_len == 0) {
            continue;
        }
        eq = strchr(argv[i], '=');
        if (eq == NULL || eq == argv[i]) {
            fprintf(stderr, "BMPOOL ERROR: INVALID ARG\n");
            return 0;
        }
        if (!copy_trim_exact(argv[i], (size_t)(eq - argv[i]),
                             key, sizeof(key))) {
            fprintf(stderr, "BMPOOL ERROR: OVERLENGTH OR INVALID KEY\n");
            return 0;
        }
        if (str_eq_upper(key, "RELEASE")) {
            if (args->release_set || args->release_invalid ||
                !copy_trim_exact(eq + 1, strlen(eq + 1), val, sizeof(val)) ||
                val[0] == '\0' || strlen(val) >= sizeof(args->release)) {
                args->release_invalid = 1;
                args->release[0] = '\0';
            } else {
                to_upper_copy(val, args->release, sizeof(args->release));
            }
            args->release_set = 1;
            continue;
        }
#ifndef __OS400__
        if (str_eq_upper(key, "CPC1221_FILE")) {
            if (args->cpc1221_file_set || args->cpc1221_file_invalid ||
                !copy_trim_exact(eq + 1, strlen(eq + 1),
                                 args->cpc1221_file,
                                 sizeof(args->cpc1221_file)) ||
                args->cpc1221_file[0] == '\0') {
                args->cpc1221_file_invalid = 1;
                args->cpc1221_file[0] = '\0';
            }
            args->cpc1221_file_set = 1;
            continue;
        }
#endif
        if (!copy_trim_exact(eq + 1, strlen(eq + 1), val, sizeof(val))) {
            fprintf(stderr, "BMPOOL ERROR: OVERLENGTH OR INVALID VAL\n");
            return 0;
        }

        if (str_eq_upper(key, "ACTION")) {
            if (str_eq_upper(val, "PLAN")) {
                args->action = ACT_PLAN;
            } else if (str_eq_upper(val, "INSPECT_SBS")) {
                args->action = ACT_INSPECT_SBS;
            } else if (str_eq_upper(val, "VERIFY_ALLOC")) {
                args->action = ACT_VERIFY_ALLOC;
            } else if (str_eq_upper(val, "VERIFY_WORKER") ||
                       str_eq_upper(val, "VERIFY")) {
                args->action = ACT_VERIFY_WORKER;
            } else if (str_eq_upper(val, "CHECK_STOP_ID")) {
                args->action = ACT_CHECK_STOP_ID;
            } else if (str_eq_upper(val, "CHECK_INACTIVE")) {
                args->action = ACT_CHECK_INACTIVE;
            } else if (str_eq_upper(val, "OWN_READ")) {
                args->action = ACT_OWN_READ;
            } else if (str_eq_upper(val, "OWN_SAVE")) {
                args->action = ACT_OWN_SAVE;
            } else if (str_eq_upper(val, "VERIFY_OBJ")) {
                args->action = ACT_VERIFY_OBJ;
            } else if (str_eq_upper(val, "CHECK_JOB_END")) {
                args->action = ACT_CHECK_JOB_END;
            } else if (str_eq_upper(val, "PREPARE")) {
                args->action = ACT_PREPARE;
            } else if (str_eq_upper(val, "VERIFY_PF")) {
                args->action = ACT_VERIFY_PF;
            } else if (str_eq_upper(val, "WRITE_RTAG")) {
                args->action = ACT_WRITE_RTAG;
            } else if (str_eq_upper(val, "CHECK_RTAG")) {
                args->action = ACT_CHECK_RTAG;
            } else if (str_eq_upper(val, "PRINT_WRK")) {
                args->action = ACT_PRINT_WRK;
            } else if (str_eq_upper(val, "SUBMIT_WORKER")) {
                args->action = ACT_SUBMIT_WORKER;
            } else if (str_eq_upper(val, "APPEND_PJOB")) {
                args->action = ACT_APPEND_PJOB;
            } else if (str_eq_upper(val, "LOAD_PJOB_LOG")) {
                args->action = ACT_LOAD_PJOB_LOG;
            } else if (str_eq_upper(val, "SYNC_PJOB_LOG")) {
                args->action = ACT_SYNC_PJOB_LOG;
            } else if (str_eq_upper(val, "PRINT_WRK_ALL")) {
                args->action = ACT_PRINT_WRK_ALL;
            } else if (str_eq_upper(val, "CHECK_PLOG")) {
                args->action = ACT_CHECK_PLOG;
            } else if (str_eq_upper(val, "VERIFY_LOCK")) {
                args->action = ACT_VERIFY_LOCK;
            } else {
                fprintf(stderr, "BMPOOL ERROR: UNKNOWN ACTION %s\n", val);
                return 0;
            }
        } else if (str_eq_upper(key, "POOL_SBS")) {
            if (!is_valid_obj10(val)) {
                fprintf(stderr, "BMPOOL ERROR: INVALID POOL_SBS\n");
                return 0;
            }
            to_upper_copy(val, args->pool_sbs, sizeof(args->pool_sbs));
        } else if (str_eq_upper(key, "POOL_SBSLIB")) {
            if (!is_valid_obj10(val)) {
                fprintf(stderr, "BMPOOL ERROR: INVALID POOL_SBSLIB\n");
                return 0;
            }
            to_upper_copy(val, args->pool_sbslib, sizeof(args->pool_sbslib));
        } else if (str_eq_upper(key, "OBJ_TYPE")) {
            if (strlen(val) >= sizeof(args->obj_type)) {
                return 0;
            }
            to_upper_copy(val, args->obj_type, sizeof(args->obj_type));
        } else if (str_eq_upper(key, "QUAL_JOB")) {
            if (!is_valid_qual_job(val)) {
                return 0;
            }
            to_upper_copy(val, args->qual_job, sizeof(args->qual_job));
        } else if (str_eq_upper(key, "EXPECT_JOB")) {
            if (strlen(val) >= sizeof(args->expect_job)) {
                return 0;
            }
            strcpy(args->expect_job, val);
        } else if (str_eq_upper(key, "WORKER_PGM")) {
            if (!is_valid_obj10(val)) {
                return 0;
            }
            to_upper_copy(val, args->worker_pgm, sizeof(args->worker_pgm));
        } else if (str_eq_upper(key, "RUN_TAG")) {
            if (strlen(val) >= sizeof(args->run_tag) ||
                !is_valid_rtag_val(val) || strcmp(val, "NONE") == 0) {
                return 0;
            }
            to_upper_copy(val, args->run_tag, sizeof(args->run_tag));
        } else if (str_eq_upper(key, "SET_UNRESOLVED")) {
            if (strlen(val) >= sizeof(args->val_unresolved)) {
                return 0;
            }
            args->set_unresolved = 1;
            to_upper_copy(val, args->val_unresolved,
                          sizeof(args->val_unresolved));
        } else if (str_eq_upper(key, "SET_RTAG")) {
            if (strlen(val) >= sizeof(args->val_rtag) ||
                !is_valid_rtag_val(val)) {
                return 0;
            }
            args->set_rtag = 1;
            to_upper_copy(val, args->val_rtag, sizeof(args->val_rtag));
        } else if (str_eq_upper(key, "SET_CREATING")) {
            if (strlen(val) >= sizeof(args->val_creating) ||
                !is_valid_creating_val(val)) {
                return 0;
            }
            args->set_creating = 1;
            to_upper_copy(val, args->val_creating,
                          sizeof(args->val_creating));
        } else if (str_eq_upper(key, "PF_NAME")) {
            if (!is_valid_obj10(val)) {
                return 0;
            }
            to_upper_copy(val, args->pf_name, sizeof(args->pf_name));
        } else if (str_eq_upper(key, "RTAG_FILE")) {
            strcpy(args->rtag_file, val);
        } else if (str_eq_upper(key, "RTAG_MBR")) {
            if (!is_valid_obj10(val)) {
                return 0;
            }
            to_upper_copy(val, args->rtag_mbr, sizeof(args->rtag_mbr));
        } else if (str_eq_upper(key, "PJOB_LOG")) {
            strcpy(args->pjob_log, val);
        } else if (str_eq_upper(key, "PJOB_MBR")) {
            if (!is_valid_obj10(val)) {
                return 0;
            }
            to_upper_copy(val, args->pjob_mbr, sizeof(args->pjob_mbr));
        } else if (str_eq_upper(key, "WRK_FILE")) {
            strcpy(args->wrk_file, val);
        } else if (str_eq_upper(key, "WRK_MBR")) {
            if (!is_valid_obj10(val)) {
                return 0;
            }
            to_upper_copy(val, args->wrk_mbr, sizeof(args->wrk_mbr));
        } else if (str_eq_upper(key, "WRK_IDX")) {
            if (!parse_u32_dec(val, &args->wrk_idx) ||
                args->wrk_idx == 0UL || args->wrk_idx > 32767UL) {
                args->wrk_idx_invalid = 1;
            }
        } else if (str_eq_upper(key, "EXPECT_COUNT")) {
            if (!parse_u32_dec(val, &args->expect_count) ||
                args->expect_count == 0UL || args->expect_count > 32767UL) {
                return 0;
            }
        } else if (str_eq_upper(key, "EXPECT_OWNER")) {
            if (str_eq_upper(val, "YES")) {
                args->expect_owner = 1;
            } else if (str_eq_upper(val, "NO")) {
                args->expect_owner = 0;
            } else {
                return 0;
            }
        } else if (str_eq_upper(key, "ALLOW_FAILED")) {
            if (str_eq_upper(val, "YES")) {
                args->allow_failed = 1;
            } else if (str_eq_upper(val, "NO")) {
                args->allow_failed = 0;
            } else {
                return 0;
            }
        } else if (str_eq_upper(key, "POOL_REQ_KB")) {
            if (str_eq_upper(val, "*AUTO") || str_eq_upper(val, "*NONE")) {
                args->pool_req_auto = 1;
                args->has_pool_req = 0;
            } else {
                args->pool_req_auto = 0;
                args->has_pool_req = 1;
                if (!parse_u64_dec(val, &args->pool_req_kb)) {
                    args->pool_req_invalid = 1;
                }
            }
        } else if (str_eq_upper(key, "ACTLVL_REQ")) {
            args->has_actlvl_req = 1;
            if (!parse_u32_dec(val, &args->actlvl_req) ||
                args->actlvl_req == 0UL) {
                args->actlvl_req_invalid = 1;
            }
        } else if (str_eq_upper(key, "STRICT_MATCH")) {
            if (str_eq_upper(val, "YES")) {
                args->strict_match = 1;
            } else if (str_eq_upper(val, "NO")) {
                args->strict_match = 0;
            } else {
                fprintf(stderr, "BMPOOL ERROR: INVALID STRICT_MATCH\n");
                return 0;
            }
        } else if (str_eq_upper(key, "OWNER_VERIFIED")) {
            if (str_eq_upper(val, "YES")) {
                args->owner_verified = 1;
            } else if (str_eq_upper(val, "NO")) {
                args->owner_verified = 0;
            } else {
                fprintf(stderr, "BMPOOL ERROR: INVALID OWNER_VERIFIED\n");
                return 0;
            }
        } else if (str_eq_upper(key, "SBS_EXISTS")) {
            if (str_eq_upper(val, "YES")) {
                args->sbs_exists = 1;
            } else if (str_eq_upper(val, "NO")) {
                args->sbs_exists = 0;
            } else {
                fprintf(stderr, "BMPOOL ERROR: INVALID SBS_EXISTS\n");
                return 0;
            }
        } else if (str_eq_upper(key, "JOBQE_ATTACHED")) {
            args->has_jobqe_attached = 1;
            if (str_eq_upper(val, "YES")) {
                args->jobqe_attached = 1;
            } else if (str_eq_upper(val, "NO")) {
                args->jobqe_attached = 0;
            } else {
                fprintf(stderr, "BMPOOL ERROR: INVALID JOBQE_ATTACHED\n");
                return 0;
            }
        } else if (str_eq_upper(key, "JOBQE_MAXACT")) {
            args->has_jobqe_maxact = 1;
            if (str_eq_upper(val, "*NOMAX")) {
                args->jobqe_maxact_nomax = 1;
                args->jobqe_maxact = 0UL;
            } else if (parse_u32_dec(val, &args->jobqe_maxact)) {
                args->jobqe_maxact_nomax = 0;
            } else {
                fprintf(stderr, "BMPOOL ERROR: INVALID JOBQE_MAXACT\n");
                return 0;
            }
        } else if (str_eq_upper(key, "JOBQE_MAXPTY5")) {
            args->has_jobqe_maxpty5 = 1;
            if (str_eq_upper(val, "*NOMAX")) {
                args->jobqe_maxpty5_nomax = 1;
                args->jobqe_maxpty5 = 0UL;
            } else if (parse_u32_dec(val, &args->jobqe_maxpty5)) {
                args->jobqe_maxpty5_nomax = 0;
            } else {
                fprintf(stderr, "BMPOOL ERROR: INVALID JOBQE_MAXPTY5\n");
                return 0;
            }
        } else if (str_eq_upper(key, "RTGE_POOLID")) {
            args->has_rtge_poolid = 1;
            if (!parse_u32_dec(val, &args->rtge_poolid)) {
                fprintf(stderr, "BMPOOL ERROR: INVALID RTGE_POOLID\n");
                return 0;
            }
        } else if (str_eq_upper(key, "RTGE_CLS")) {
            if (strlen(val) >= sizeof(args->rtge_cls)) {
                fprintf(stderr, "BMPOOL ERROR: INVALID RTGE_CLS\n");
                return 0;
            }
            to_upper_copy(val, args->rtge_cls, sizeof(args->rtge_cls));
        } else if (str_eq_upper(key, "RTGE_MAXACT")) {
            args->has_rtge_maxact = 1;
            if (str_eq_upper(val, "*NOMAX")) {
                args->rtge_maxact_nomax = 1;
                args->rtge_maxact = 0UL;
            } else if (parse_u32_dec(val, &args->rtge_maxact)) {
                args->rtge_maxact_nomax = 0;
            } else {
                fprintf(stderr, "BMPOOL ERROR: INVALID RTGE_MAXACT\n");
                return 0;
            }
        } else if (str_eq_upper(key, "SBS_ENTRIES_FILE")) {
            strcpy(args->sbs_entries_file, val);
        } else if (str_eq_upper(key, "OWN_FILE")) {
            strcpy(args->own_file, val);
        } else if (str_eq_upper(key, "OWN_BAK")) {
            strcpy(args->own_bak, val);
        } else if (str_eq_upper(key, "OUT_FILE")) {
            strcpy(args->out_file, val);
        } else if (str_eq_upper(key, "QUIET")) {
            if (strcmp(val, "1") == 0 || str_eq_upper(val, "YES")) {
                args->quiet = 1;
            } else if (strcmp(val, "0") == 0 || str_eq_upper(val, "NO")) {
                args->quiet = 0;
            } else {
                return 0;
            }
        } else if (str_eq_upper(key, "CAPTURE_OBJ")) {
            args->capture_obj = str_eq_upper(val, "YES") ? 1 : 0;
        } else if (str_eq_upper(key, "SET_JOBQ")) {
            if (!parse_bit01(val, &args->val_jobq)) {
                return 0;
            }
            args->set_jobq = 1;
        } else if (str_eq_upper(key, "SET_CLS")) {
            if (!parse_bit01(val, &args->val_cls)) {
                return 0;
            }
            args->set_cls = 1;
        } else if (str_eq_upper(key, "SET_JOBD")) {
            if (!parse_bit01(val, &args->val_jobd)) {
                return 0;
            }
            args->set_jobd = 1;
        } else if (str_eq_upper(key, "SET_SBSD")) {
            if (!parse_bit01(val, &args->val_sbsd)) {
                return 0;
            }
            args->set_sbsd = 1;
        } else if (str_eq_upper(key, "SET_STARTED")) {
            if (!parse_bit01(val, &args->val_started)) {
                return 0;
            }
            args->set_started = 1;
        } else if (str_eq_upper(key, "SET_CHGD")) {
            if (!parse_bit01(val, &args->val_chgd)) {
                return 0;
            }
            args->set_chgd = 1;
        } else if (str_eq_upper(key, "SET_STARTING")) {
            if (!parse_bit01(val, &args->val_starting)) {
                return 0;
            }
            args->set_starting = 1;
        } else if (str_eq_upper(key, "SET_CHANGING")) {
            if (!parse_bit01(val, &args->val_changing)) {
                return 0;
            }
            args->set_changing = 1;
        } else if (str_eq_upper(key, "SET_PREV_KB")) {
            if (!parse_u64_dec(val, &args->val_prev_kb)) {
                return 0;
            }
            args->set_prev_kb = 1;
        } else if (str_eq_upper(key, "SET_PREV_ACT")) {
            if (!parse_u32_dec(val, &args->val_prev_act)) {
                return 0;
            }
            args->set_prev_act = 1;
        } else if (str_eq_upper(key, "ADD_PJOB")) {
            if (!is_valid_qual_job(val)) {
                return 0;
            }
            to_upper_copy(val, args->val_add_pjob, sizeof(args->val_add_pjob));
            args->add_pjob = 1;
        } else if (str_eq_upper(key, "DEL_PJOB")) {
            if (!is_valid_qual_job(val)) {
                return 0;
            }
            to_upper_copy(val, args->val_del_pjob, sizeof(args->val_del_pjob));
            args->del_pjob = 1;
        } else if (str_eq_upper(key, "CLEAR_PJOBS")) {
            args->clear_pjobs = str_eq_upper(val, "YES") ? 1 : 0;
        }
#ifndef __OS400__
        else if (str_eq_upper(key, "QPFRADJ")) {
            set_qpfradj(&args->sv, val, "PARAM");
            args->sv_from_param = 1;
        } else if (str_eq_upper(key, "QMAXACTLVL")) {
            set_qmaxact_str(&args->sv, val, "PARAM");
            args->sv_from_param = 1;
        } else if (str_eq_upper(key, "QBASPOOL")) {
            set_qbaspool_str(&args->sv, val, "PARAM");
            args->sv_from_param = 1;
        } else if (str_eq_upper(key, "SSTS0300_FILE")) {
            strcpy(args->ssts0300_file, val);
        } else if (str_eq_upper(key, "SYSVAL_FILE")) {
            strcpy(args->sysval_file, val);
        } else if (str_eq_upper(key, "SBSI0100_FILE")) {
            strcpy(args->sbsi0100_file, val);
        } else if (str_eq_upper(key, "JOBI0150_FILE")) {
            strcpy(args->jobi0150_file, val);
        } else if (str_eq_upper(key, "JOBI0200_FILE")) {
            strcpy(args->jobi0200_file, val);
        } else if (str_eq_upper(key, "OBJD0200_FILE")) {
            strcpy(args->objd0200_file, val);
        } else if (str_eq_upper(key, "OBJD_JOBD_FILE")) {
            strcpy(args->objd_jobd_file, val);
        } else if (str_eq_upper(key, "OBJD_JOBQ_FILE")) {
            strcpy(args->objd_jobq_file, val);
        } else if (str_eq_upper(key, "OBJD_CLS_FILE")) {
            strcpy(args->objd_cls_file, val);
        } else if (str_eq_upper(key, "MBRD0100_FILE")) {
            strcpy(args->mbrd0100_file, val);
        } else if (str_eq_upper(key, "WRK_MBRD_FILE")) {
            strcpy(args->wrk_mbrd_file, val);
        } else if (str_eq_upper(key, "USRA0100_FILE")) {
            strcpy(args->usra0100_file, val);
        } else if (str_eq_upper(key, "JOBQ0100_FILE")) {
            strcpy(args->jobq0100_file, val);
        } else if (str_eq_upper(key, "SSTS0300_ERR")) {
            to_upper_copy(val, args->ssts0300_err, sizeof(args->ssts0300_err));
        } else if (str_eq_upper(key, "SBSI0100_ERR")) {
            to_upper_copy(val, args->sbsi0100_err, sizeof(args->sbsi0100_err));
        } else if (str_eq_upper(key, "JOBI0150_ERR")) {
            to_upper_copy(val, args->jobi0150_err, sizeof(args->jobi0150_err));
        } else if (str_eq_upper(key, "JOBI0200_ERR")) {
            to_upper_copy(val, args->jobi0200_err, sizeof(args->jobi0200_err));
        } else if (str_eq_upper(key, "OBJD0200_ERR")) {
            to_upper_copy(val, args->objd0200_err, sizeof(args->objd0200_err));
        } else if (str_eq_upper(key, "JOBQ0100_ERR")) {
            to_upper_copy(val, args->jobq0100_err, sizeof(args->jobq0100_err));
        } else if (str_eq_upper(key, "SUBMIT_ERR")) {
            to_upper_copy(val, args->submit_err, sizeof(args->submit_err));
        } else if (str_eq_upper(key, "FAIL_OWN_WRITE")) {
            args->fail_own_write = str_eq_upper(val, "YES") ? 1 : 0;
        } else if (str_eq_upper(key, "FAIL_CLEAR_OWN_WRITE")) {
            args->fail_clear_own_write = str_eq_upper(val, "YES") ? 1 : 0;
        } else if (str_eq_upper(key, "FAIL_BAK_WRITE")) {
            args->fail_bak_write = str_eq_upper(val, "YES") ? 1 : 0;
        } else if (str_eq_upper(key, "FAIL_REMOVE_CPC")) {
            args->fail_remove_cpc = str_eq_upper(val, "YES") ? 1 : 0;
        }
#endif
        else {
            fprintf(stderr, "BMPOOL ERROR: UNKNOWN ARG %s\n", key);
            return 0;
        }
    }
    return 1;
}

static void print_qpfradj_section(FILE *out, const struct sysval_info *sv)
{
    emit_out(out, "QPFRADJ_ALTERED=NO\n");
    if (sv->qpfradj_avail) {
        emit_out(out, "QPFRADJ=%d\n", sv->qpfradj_val);
        emit_out(out, "QPFRADJ_SRC=%s\n", sv->qpfradj_src);
        emit_out(out, "QPFRADJ_AVAIL=AVAILABLE\n");
        emit_out(out, "QPFRADJ_NOTE=%s\n", qpfradj_note(sv->qpfradj_val));
    } else {
        emit_out(out, "QPFRADJ=UNAVAILABLE\n");
        emit_out(out, "QPFRADJ_SRC=UNAVAILABLE\n");
        emit_out(out, "QPFRADJ_AVAIL=UNAVAILABLE\n");
    }
    if (sv->qmaxact_avail) {
        if (sv->qmaxact_nomax) {
            emit_out(out, "QMAXACTLVL=*NOMAX\n");
        } else {
            emit_out(out, "QMAXACTLVL=%lu\n", sv->qmaxact_val);
        }
        emit_out(out, "QMAXACTLVL_AVAIL=AVAILABLE\n");
    } else {
        emit_out(out, "QMAXACTLVL=UNAVAILABLE\n");
        emit_out(out, "QMAXACTLVL_AVAIL=UNAVAILABLE\n");
    }
    if (sv->qbaspool_avail) {
        emit_out(out, "QBASPOOL=%lu\n", sv->qbaspool_val);
        emit_out(out, "QBASPOOL_AVAIL=AVAILABLE\n");
        emit_out(out, "QBASPOOL_EXACT=%s\n", sv->qbaspool_exact ? "YES" : "NO");
    } else {
        emit_out(out, "QBASPOOL=UNAVAILABLE\n");
        emit_out(out, "QBASPOOL_AVAIL=UNAVAILABLE\n");
        emit_out(out, "QBASPOOL_EXACT=NO\n");
    }
}

static int validate_explicit_bounds(const struct pool_args *args,
                                    const struct rel_bounds *rb,
                                    const char **err_reason)
{
    if (!rb->valid) {
        *err_reason = "UNSUPPORTED_RELEASE";
        return 0;
    }
    if (args->pool_req_invalid) {
        *err_reason = "INVALID_OR_OVERFLOW_POOL_REQ";
        return 0;
    }
    if (args->actlvl_req_invalid) {
        *err_reason = "INVALID_OR_OVERFLOW_ACTLVL_REQ";
        return 0;
    }
    if (args->has_pool_req) {
        if (u64_cmp(args->pool_req_kb, u64_from_u32(rb->min_pool_kb)) < 0) {
            *err_reason = "BELOW_MIN_POOL_KB";
            return 0;
        }
        if (u64_cmp(args->pool_req_kb, rb->max_pool_kb) > 0) {
            *err_reason = "EXCEEDS_RELEASE_MAX_POOL_KB";
            return 0;
        }
    }
    if (args->has_actlvl_req) {
        if (args->actlvl_req == 0UL || args->actlvl_req > rb->max_actlvl) {
            *err_reason = "ACTLVL_EXCEEDS_RELEASE_BOUND";
            return 0;
        }
    }
    *err_reason = "NONE";
    return 1;
}

static int text_matches_own_prefix(const char *actual, const char *prefix)
{
    size_t plen = strlen(prefix);
    if (strcmp(actual, prefix) == 0) {
        return 1;
    }
    if (strncmp(actual, prefix, plen) == 0 && actual[plen] == ' ' &&
        is_valid_crt_token(actual + plen + 1)) {
        return 1;
    }
    return 0;
}

static int verify_obj_identity(const struct pool_args *args,
                               const char *otype,
                               const struct own_record *own,
                               const struct objd0200_info *objd,
                               const char **status_out)
{
    char want_text[56];
    const char *want_ts = NULL;
    const char *tag_suffix = NULL;
    int owned_bit = 0;

    if (!own->valid || objd->status != LAY_OK) {
        *status_out = "UNAVAILABLE";
        return 0;
    }
    if (str_eq_upper(otype, "*JOBQ")) {
        owned_bit = own->jobq;
        want_ts = own->crt_jobq;
        tag_suffix = "JOBQ";
    } else if (str_eq_upper(otype, "*CLS")) {
        owned_bit = own->cls;
        want_ts = own->crt_cls;
        tag_suffix = "CLS";
    } else if (str_eq_upper(otype, "*JOBD")) {
        owned_bit = own->jobd;
        want_ts = own->crt_jobd;
        tag_suffix = "JOBD";
    } else if (str_eq_upper(otype, "*SBSD")) {
        owned_bit = own->sbsd;
        want_ts = own->crt_sbsd;
        tag_suffix = "SBSD";
    } else {
        *status_out = "UNSUPPORTED_TYPE";
        return 0;
    }
    sprintf(want_text, "BMSUITE_OWN:%s/%s %s",
            args->pool_sbslib, args->pool_sbs, tag_suffix);
    if (!owned_bit &&
        !(str_eq_upper(otype, "*SBSD") && (own->chgd || own->changing))) {
        char tok[16];
        char want_exact[80];
        if (parse_creating_parts(own->creating_obj, otype,
                                 args->pool_sbs, tok, sizeof(tok))) {
            sprintf(want_exact, "%s %s", want_text, tok);
            if (strcmp(objd->text_desc, want_exact) == 0) {
                *status_out = "CREATING_INTENT_MATCH";
                return 1;
            }
        }
        *status_out = "NOT_OWNED_BIT";
        return 0;
    }
    if (want_ts == NULL || want_ts[0] == '\0' ||
        strcmp(want_ts, "NONE") == 0) {
        *status_out = "MISSING_SAVED_TIMESTAMP";
        return 0;
    }
    if (!text_matches_own_prefix(objd->text_desc, want_text)) {
        *status_out = "REPLACED_TEXT_MISMATCH";
        return 0;
    }
    if (strcmp(want_ts, objd->crt_ts) != 0) {
        *status_out = "REPLACED_TIMESTAMP_MISMATCH";
        return 0;
    }
    *status_out = "MATCH";
    return 1;
}

static int run_plan_body(FILE *out, const struct pool_args *args,
                         const struct rel_bounds *rb,
                         const struct ssts0300_info *s3,
                         u64_t *eff_pool_out, unsigned long *eff_act_out)
{
    u64_t base_floor;
    u64_t avail_base_kb;
    u64_t existing_kb = u64_zero();
    u64_t avail_total_kb;
    u64_t incremental_kb = u64_zero();
    u64_t target_kb = u64_zero();
    unsigned long eff_actlvl = args->actlvl_req;
    int pool_clamped = 0;
    int act_clamped = 0;
    const char *pool_clamp_reason = "NONE";
    const char *act_clamp_reason = "NONE";
    const char *plan_status = "OK";
    const char *reject_reason = "NONE";
    char dec_buf[32];
    int ovf = 0;

    /* Suite v1 A3 default policy: 25% of discovered main storage bounded by */
    /* available *BASE above QBASPOOL+1024 KiB; overridable via POOL_REQ_KB. */
    emit_out(out, "POLICY_SOURCE=SUITE_V1_A3_POLICY\n");
    emit_out(out, "POLICY_FORMULA=QUARTER_MAIN_STG_BASE_RESERVE_1024K\n");
    emit_out(out, "OS_RELEASE=%s\n", rb->release);
    emit_out(out, "ARCH=%s\n", rb->arch);
    emit_out(out, "REL_MIN_POOL_KB=%lu\n", rb->min_pool_kb);
    u64_to_dec(rb->max_pool_kb, dec_buf, sizeof(dec_buf));
    emit_out(out, "REL_MAX_POOL_KB=%s\n", dec_buf);
    emit_out(out, "REL_MAX_ACTLVL=%lu\n", rb->max_actlvl);
    print_qpfradj_section(out, &args->sv);

    if (!validate_explicit_bounds(args, rb, &reject_reason)) {
        emit_out(out, "POOL_PLAN_STATUS=REJECTED\n");
        emit_out(out, "REJECT_REASON=%s\n", reject_reason);
        return EXIT_FAILURE;
    }
    if (args->pool_sbs[0] != '\0' && is_reserved_system_name(args->pool_sbs)) {
        emit_out(out, "POOL_PLAN_STATUS=REJECTED\n");
        emit_out(out, "REJECT_REASON=RESERVED_SUBSYSTEM_NAME\n");
        return EXIT_FAILURE;
    }
    if (args->pool_sbslib[0] != '\0' &&
        is_reserved_system_name(args->pool_sbslib)) {
        emit_out(out, "POOL_PLAN_STATUS=REJECTED\n");
        emit_out(out, "REJECT_REASON=RESERVED_LIBRARY_NAME\n");
        return EXIT_FAILURE;
    }
    if (s3->status != LAY_OK || s3->total_stg_ovf ||
        !s3->base_pool.found || u64_is_zero(s3->total_stg_kb)) {
        emit_out(out, "POOL_PLAN_STATUS=FAILED\n");
        emit_out(out, "REJECT_REASON=SSTS0300_UNAVAILABLE\n");
        return EXIT_FAILURE;
    }
    if (!s3->total_stg_exact || !s3->base_pool.size_exact) {
        emit_out(out, "POOL_PLAN_STATUS=REJECTED\n");
        emit_out(out, "REJECT_REASON=STORAGE_INEXACT_SATURATED\n");
        return EXIT_FAILURE;
    }
    if (!args->sv.qbaspool_avail) {
        emit_out(out, "POOL_PLAN_STATUS=FAILED\n");
        emit_out(out, "REJECT_REASON=QBASPOOL_UNAVAILABLE\n");
        return EXIT_FAILURE;
    }
    if (!args->sv.qbaspool_exact) {
        emit_out(out, "POOL_PLAN_STATUS=REJECTED\n");
        emit_out(out, "REJECT_REASON=QBASPOOL_INEXACT_SATURATED\n");
        return EXIT_FAILURE;
    }
    if (!args->sv.qmaxact_avail) {
        emit_out(out, "POOL_PLAN_STATUS=INDETERMINATE\n");
        emit_out(out, "REJECT_REASON=QMAXACTLVL_UNAVAILABLE\n");
        return EXIT_FAILURE;
    }

    base_floor = u64_from_u32(args->sv.qbaspool_val);
    u64_add_u32(&base_floor, BASE_HEADROOM_KB, &ovf);
    if (ovf) {
        emit_out(out, "POOL_PLAN_STATUS=FAILED\n");
        emit_out(out, "REJECT_REASON=FLOOR_ARITHMETIC_OVERFLOW\n");
        return EXIT_FAILURE;
    }
    if (s3->sbs_match_count == 1UL && s3->target_by_sbs.found &&
        s3->target_by_sbs.pool_id > 2UL && s3->target_by_sbs.size_exact) {
        existing_kb = s3->target_by_sbs.size_kb;
    }
    avail_base_kb = s3->base_pool.size_kb;
    u64_add(&avail_base_kb, existing_kb, &ovf);
    if (ovf) {
        emit_out(out, "POOL_PLAN_STATUS=FAILED\n");
        emit_out(out, "REJECT_REASON=AVAIL_ARITHMETIC_OVERFLOW\n");
        return EXIT_FAILURE;
    }
    avail_total_kb = u64_sub_clamped(avail_base_kb, base_floor);

    u64_to_dec(s3->total_stg_kb, dec_buf, sizeof(dec_buf));
    emit_out(out, "MAIN_STG_KB=%s\n", dec_buf);
    u64_to_dec(s3->base_pool.size_kb, dec_buf, sizeof(dec_buf));
    emit_out(out, "BASE_POOL_KB=%s\n", dec_buf);
    u64_to_dec(base_floor, dec_buf, sizeof(dec_buf));
    emit_out(out, "BASE_FLOOR_KB=%s\n", dec_buf);
    u64_to_dec(existing_kb, dec_buf, sizeof(dec_buf));
    emit_out(out, "EXISTING_POOL_KB=%s\n", dec_buf);
    u64_to_dec(avail_total_kb, dec_buf, sizeof(dec_buf));
    emit_out(out, "AVAIL_FOR_POOL_KB=%s\n", dec_buf);

    if (args->pool_req_auto) {
        u64_t quarter = u64_shr2(s3->total_stg_kb);
        target_kb = quarter;
        if (u64_cmp(target_kb, rb->max_pool_kb) > 0) {
            target_kb = rb->max_pool_kb;
            pool_clamped = 1;
            pool_clamp_reason = "RELEASE_MAX_LIMIT";
        }
        if (u64_cmp(target_kb, avail_total_kb) > 0) {
            target_kb = avail_total_kb;
            pool_clamped = 1;
            pool_clamp_reason = "BASE_HEADROOM_LIMIT";
        }
        target_kb = u64_align4_down(target_kb);
        if (u64_cmp(target_kb, u64_from_u32(rb->min_pool_kb)) < 0) {
            emit_out(out, "POOL_REQ_KB=*AUTO\n");
            emit_out(out, "POOL_PLAN_STATUS=REJECTED\n");
            emit_out(out, "REJECT_REASON=INSUFFICIENT_MEMORY_FOR_MIN_POOL\n");
            return EXIT_FAILURE;
        }
        emit_out(out, "POOL_REQ_KB=*AUTO\n");
    } else {
        u64_to_dec(args->pool_req_kb, dec_buf, sizeof(dec_buf));
        emit_out(out, "POOL_REQ_KB=%s\n", dec_buf);
        if (u64_cmp(args->pool_req_kb, s3->total_stg_kb) >= 0) {
            emit_out(out, "POOL_PLAN_STATUS=REJECTED\n");
            emit_out(out, "REJECT_REASON=EXCEEDS_MAIN_STORAGE\n");
            return EXIT_FAILURE;
        }
        if (u64_cmp(args->pool_req_kb, avail_total_kb) > 0) {
            emit_out(out, "POOL_PLAN_STATUS=REJECTED\n");
            emit_out(out, "REJECT_REASON=INSUFFICIENT_BASE_HEADROOM\n");
            return EXIT_FAILURE;
        }
        target_kb = args->pool_req_kb;
    }

    incremental_kb = u64_sub_clamped(target_kb, existing_kb);
    u64_to_dec(incremental_kb, dec_buf, sizeof(dec_buf));
    emit_out(out, "INCREMENTAL_KB=%s\n", dec_buf);

    if (!args->sv.qmaxact_nomax && eff_actlvl > args->sv.qmaxact_val) {
        eff_actlvl = args->sv.qmaxact_val;
        act_clamped = 1;
        act_clamp_reason = "QMAXACTLVL_LIMIT";
    }

    if (!args->sv.qpfradj_avail) {
        plan_status = "DEGRADED";
    } else if (pool_clamped || act_clamped) {
        plan_status = "CLAMPED";
    }

    u64_to_dec(target_kb, dec_buf, sizeof(dec_buf));
    emit_out(out, "POOL_EFF_TARGET_KB=%s\n", dec_buf);
    emit_out(out, "POOL_POLICY_CLAMPED=%s\n", pool_clamped ? "YES" : "NO");
    emit_out(out, "POOL_CLAMP_REASON=%s\n", pool_clamp_reason);
    emit_out(out, "ACTLVL_REQ=%lu\n", args->actlvl_req);
    emit_out(out, "ACTLVL_EFF_TARGET=%lu\n", eff_actlvl);
    emit_out(out, "ACTLVL_POLICY_CLAMPED=%s\n", act_clamped ? "YES" : "NO");
    emit_out(out, "ACTLVL_CLAMP_REASON=%s\n", act_clamp_reason);
    emit_out(out, "POOL_PLAN_STATUS=%s\n", plan_status);
    emit_out(out, "REJECT_REASON=%s\n", reject_reason);

    if (eff_pool_out != NULL) {
        *eff_pool_out = target_kb;
    }
    if (eff_act_out != NULL) {
        *eff_act_out = eff_actlvl;
    }
    return 0;
}

static int run_inspect_body(FILE *out, const struct pool_args *args,
                            const struct rel_bounds *rb,
                            const struct sbsi0100_info *sbs,
                            const struct jobq0100_info *jobq,
                            int owner_ok, int own_chgd,
                            int has_target_kb, u64_t target_kb,
                            int has_target_act, unsigned long target_act)
{
    int reuse_safe = 0;
    int needs_chg = 0;
    const char *reason = "UNAVAILABLE";
    const char *bnd_err = "NONE";
    char expected_cls[24];
    int rc = 0;

    emit_out(out, "POOL_SBS=%s\n",
            args->pool_sbs[0] ? args->pool_sbs : "UNSPECIFIED");
    emit_out(out, "POOL_SBSLIB=%s\n",
            args->pool_sbslib[0] ? args->pool_sbslib : "UNSPECIFIED");

    if (!validate_explicit_bounds(args, rb, &bnd_err)) {
        emit_out(out, "SBS_REUSE_SAFE=NO\n");
        emit_out(out, "SBS_REUSE_REASON=%s\n", bnd_err);
        return EXIT_FAILURE;
    }
    if (args->pool_sbs[0] == '\0' || args->pool_sbslib[0] == '\0') {
        emit_out(out, "SBS_REUSE_SAFE=NO\n");
        emit_out(out, "SBS_REUSE_REASON=MISSING_SBS_IDENTITY\n");
        return EXIT_FAILURE;
    }
    if (is_reserved_system_name(args->pool_sbs) ||
        is_reserved_system_name(args->pool_sbslib)) {
        emit_out(out, "SBS_REUSE_SAFE=NO\n");
        emit_out(out, "SBS_REUSE_REASON=RESERVED_SYSTEM_OBJECT_DO_NOT_STEAL\n");
        return EXIT_FAILURE;
    }
    if (sbs->status != LAY_OK) {
        emit_out(out, "SBS_STATUS=UNAVAILABLE\n");
        if (sbs->err_id[0] != '\0') {
            emit_out(out, "SBS_API_ERR=%s\n", sbs->err_id);
        }
        emit_out(out, "SBS_REUSE_SAFE=NO\n");
        emit_out(out, "SBS_REUSE_REASON=QWDRSBSD_UNAVAILABLE\n");
        return EXIT_FAILURE;
    }

    sprintf(expected_cls, "%s/%s", args->pool_sbslib, args->pool_sbs);

    emit_out(out, "SBS_STATUS=%s\n", sbs->sbs_status);
    if (sbs->max_jobs_nomax) {
        emit_out(out, "SBS_MAX_JOBS=*NOMAX\n");
    } else {
        emit_out(out, "SBS_MAX_JOBS=%lu\n", sbs->max_jobs);
    }
    emit_out(out, "SBS_ACTIVE_JOBS=%lu\n", sbs->active_jobs);
    emit_out(out, "SBS_NUM_POOLS=%lu\n", sbs->num_pools);
    emit_out(out, "SBS_POOL2_NAME=%s\n", sbs->pool2_name);
    {
        char p2_buf[32];
        u64_to_dec(sbs->pool2_size_kb, p2_buf, sizeof(p2_buf));
        emit_out(out, "SBS_POOL2_KB=%s\n", p2_buf);
    }
    emit_out(out, "SBS_POOL2_ACTLVL=%lu\n", sbs->pool2_actlvl);

    if (!owner_ok) {
        reuse_safe = 0;
        reason = "OWNERSHIP_NOT_VERIFIED_DO_NOT_STEAL";
        rc = EXIT_FAILURE;
    } else if (sbs->num_pools != 2UL || sbs->pool1_id != 1UL ||
               !str_eq_upper(sbs->pool1_name, "*BASE") ||
               sbs->pool2_id != 2UL) {
        reuse_safe = 0;
        reason = "INCOMPATIBLE_POOL_LAYOUT_DO_NOT_STEAL";
        rc = EXIT_FAILURE;
    } else if (!str_eq_upper(sbs->pool2_name, "*USERPOOL")) {
        reuse_safe = 0;
        reason = "POOL2_NOT_PRIVATE_USERPOOL";
        rc = EXIT_FAILURE;
    } else if (args->sbs_entries_err) {
        reuse_safe = 0;
        reason = "SBS_ENTRIES_READ_ERROR";
        rc = EXIT_FAILURE;
    } else if (!args->has_jobqe_attached || !args->has_jobqe_maxact ||
               !args->has_jobqe_maxpty5 || !args->has_rtge_poolid ||
               !args->has_rtge_maxact || args->rtge_cls[0] == '\0') {
        /* Require ALL SIX observed JOBQE/RTGE fields (no defaults!). */
        reuse_safe = 0;
        reason = "ROUTING_OR_QUEUE_UNVERIFIED";
        rc = EXIT_FAILURE;
    } else if (!args->jobqe_attached) {
        reuse_safe = 0;
        reason = "JOBQE_DETACHED_DRIFT_REJECTED";
        rc = EXIT_FAILURE;
    } else if (args->jobqe_foreign) {
        reuse_safe = 0;
        reason = "FOREIGN_JOBQE_ATTACHED_REJECTED";
        rc = EXIT_FAILURE;
    } else if (!args->jobqe_maxact_nomax && has_target_act &&
               args->jobqe_maxact < (args->has_actlvl_req
                                     ? args->actlvl_req : target_act)) {
        reuse_safe = 0;
        reason = "JOBQE_MAXACT_BELOW_ACTLVL_REQ";
        rc = EXIT_FAILURE;
    } else if (args->has_jobqe_maxpty5 && !args->jobqe_maxpty5_nomax &&
               has_target_act &&
               args->jobqe_maxpty5 < (args->has_actlvl_req
                                      ? args->actlvl_req : target_act)) {
        reuse_safe = 0;
        reason = "JOBQE_MAXPTY5_BELOW_ACTLVL_REQ";
        rc = EXIT_FAILURE;
    } else if (args->rtge_ambiguous) {
        reuse_safe = 0;
        reason = "RTGE_AMBIGUOUS_OR_SHADOWED";
        rc = EXIT_FAILURE;
    } else if (args->rtge_bad_pgm) {
        reuse_safe = 0;
        reason = "RTGE_PROGRAM_DRIFT_REJECTED";
        rc = EXIT_FAILURE;
    } else if (args->rtge_poolid != 2UL) {
        reuse_safe = 0;
        reason = "RTGE_POOLID_DRIFT_REJECTED";
        rc = EXIT_FAILURE;
    } else if (!str_eq_upper(args->rtge_cls, expected_cls)) {
        reuse_safe = 0;
        reason = "RTGE_CLS_DRIFT_REJECTED";
        rc = EXIT_FAILURE;
    } else if (args->has_rtge_maxact && !args->rtge_maxact_nomax &&
               has_target_act &&
               args->rtge_maxact < (args->has_actlvl_req
                                    ? args->actlvl_req : target_act)) {
        reuse_safe = 0;
        reason = "RTGE_MAXACT_BELOW_ACTLVL_REQ";
        rc = EXIT_FAILURE;
    } else if (jobq != NULL && jobq->status != LAY_OK) {
        reuse_safe = 0;
        reason = "JOBQ_STATUS_UNAVAILABLE";
        rc = EXIT_FAILURE;
    } else if (jobq != NULL && jobq->num_jobs > 0UL) {
        emit_out(out, "JOBQ_NUM_JOBS=%lu\n", jobq->num_jobs);
        reuse_safe = 0;
        reason = "JOBQ_NOT_EMPTY";
        rc = EXIT_FAILURE;
    } else if (jobq != NULL && !str_eq_upper(jobq->jq_status, "RELEASED")) {
        emit_out(out, "JOBQ_STATUS=%s\n",
                jobq->jq_status[0] ? jobq->jq_status : "UNAVAILABLE");
        reuse_safe = 0;
        reason = "JOBQ_NOT_RELEASED";
        rc = EXIT_FAILURE;
    } else if (jobq != NULL && str_eq_upper(sbs->sbs_status, "*INACTIVE") &&
               !(jobq->sbs_name[0] == '\0' &&
                 (!jobq->has_sbs_lib || jobq->sbs_lib[0] == '\0'))) {
        reuse_safe = 0;
        reason = "JOBQ_ALLOCATED_OTHER_SBS";
        rc = EXIT_FAILURE;
    } else if (jobq != NULL && str_eq_upper(sbs->sbs_status, "*ACTIVE") &&
               !(str_eq_upper(jobq->sbs_name, args->pool_sbs) &&
                 (!jobq->has_sbs_lib ||
                  str_eq_upper(jobq->sbs_lib, args->pool_sbslib)))) {
        reuse_safe = 0;
        reason = "JOBQ_ALLOCATED_OTHER_SBS";
        rc = EXIT_FAILURE;
    } else if (!sbs->max_jobs_nomax && has_target_act &&
               sbs->max_jobs < (args->has_actlvl_req
                                ? args->actlvl_req : target_act)) {
        reuse_safe = 0;
        reason = "MAXJOBS_BELOW_ACTLVL_REQ";
        rc = EXIT_FAILURE;
    } else if (str_eq_upper(sbs->sbs_status, "*ACTIVE")) {
        if (sbs->active_jobs > 0UL) {
            reuse_safe = 0;
            reason = "SUBSYSTEM_BUSY_DO_NOT_STEAL";
            rc = EXIT_FAILURE;
        } else {
            int sz_ok = (!has_target_kb ||
                         u64_cmp(target_kb, sbs->pool2_size_kb) == 0);
            int act_ok = (!has_target_act ||
                          target_act == sbs->pool2_actlvl);
            if (sz_ok && act_ok) {
                reuse_safe = 1;
                needs_chg = 0;
                reason = "ACTIVE_IDLE_MATCH";
            } else {
                reuse_safe = 0;
                reason = "ACTIVE_CONFIG_MISMATCH";
                rc = EXIT_FAILURE;
            }
        }
    } else if (str_eq_upper(sbs->sbs_status, "*INACTIVE")) {
        int sz_same = (!has_target_kb ||
                       u64_cmp(target_kb, sbs->pool2_size_kb) == 0);
        int act_same = (!has_target_act ||
                        target_act == sbs->pool2_actlvl);
        needs_chg = (sz_same && act_same) ? 0 : 1;
        if (needs_chg && own_chgd) {
            reuse_safe = 0;
            needs_chg = 0;
            reason = "UNRESTORED_POOL_CHANGE_PENDING";
            rc = EXIT_FAILURE;
        } else if (needs_chg &&
                   u64_cmp(sbs->pool2_size_kb,
                           u64_from_u32(REL_MAX_POOL_KB_32)) > 0) {
            reuse_safe = 0;
            needs_chg = 0;
            reason = "EXISTING_POOL_EXCEEDS_CHGSBSD_MAX";
            rc = EXIT_FAILURE;
        } else {
            reuse_safe = 1;
            reason = needs_chg ? "INACTIVE_RECONFIGURE_SAFE"
                               : "INACTIVE_MATCH_SAFE";
        }
    } else {
        reuse_safe = 0;
        reason = "UNEXPECTED_SBS_STATE";
        rc = EXIT_FAILURE;
    }

    emit_out(out, "SBS_REUSE_SAFE=%s\n", reuse_safe ? "YES" : "NO");
    emit_out(out, "SBS_NEEDS_CHG=%s\n", needs_chg ? "YES" : "NO");
    emit_out(out, "SBS_REUSE_REASON=%s\n", reason);
    return rc;
}

static int run_check_stop_id(FILE *out, const struct pool_args *args,
                             const struct sbsi0100_info *sbs)
{
    emit_out(out, "BENCH_VER=1.0\n");
    emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
    emit_out(out, "ACTION=CHECK_STOP_ID\n");

    if (args->pool_sbs[0] == '\0' || args->pool_sbslib[0] == '\0' ||
        is_reserved_system_name(args->pool_sbs) ||
        is_reserved_system_name(args->pool_sbslib)) {
        emit_out(out, "STOP_SAFE=NO\n");
        emit_out(out, "STOP_REASON=MISSING_OR_RESERVED_SBS\n");
        return EXIT_FAILURE;
    }
    if (sbs->status != LAY_OK) {
        emit_out(out, "SBS_STATUS=UNAVAILABLE\n");
        if (sbs->err_id[0] != '\0') {
            emit_out(out, "SBS_API_ERR=%s\n", sbs->err_id);
        }
        emit_out(out, "STOP_SAFE=NO\n");
        emit_out(out, "STOP_REASON=QWDRSBSD_UNAVAILABLE\n");
        return EXIT_FAILURE;
    }

    emit_out(out, "SBS_STATUS=%s\n", sbs->sbs_status);
    emit_out(out, "SBS_ACTIVE_JOBS=%lu\n", sbs->active_jobs);

    if (str_eq_upper(sbs->sbs_status, "*INACTIVE")) {
        emit_out(out, "STOP_SAFE=ALREADY_INACTIVE\n");
        emit_out(out, "STOP_REASON=ALREADY_INACTIVE\n");
        return EXIT_FAILURE;
    }
    if (!str_eq_upper(sbs->sbs_status, "*ACTIVE")) {
        emit_out(out, "STOP_SAFE=NO\n");
        emit_out(out, "STOP_REASON=UNEXPECTED_SBS_STATE\n");
        return EXIT_FAILURE;
    }
    if (sbs->active_jobs > 0UL) {
        emit_out(out, "STOP_SAFE=NO\n");
        emit_out(out, "STOP_REASON=SUBSYSTEM_BUSY_DO_NOT_STEAL\n");
        return EXIT_FAILURE;
    }

    emit_out(out, "STOP_SAFE=VERIFIED_ACTIVE\n");
    emit_out(out, "STOP_REASON=QUALIFIED_ACTIVE_IDLE\n");
    return 0;
}

static int run_verify_action(FILE *out, const struct pool_args *args,
                             const struct rel_bounds *rb,
                             const struct ssts0300_info *s3,
                             const struct jobi0150_info *job,
                             int require_worker)
{
    const struct pool_entry *pe = NULL;
    const char *routing_status = "UNAVAILABLE";
    const char *alloc_status = "FAILED";
    const char *size_status = "UNAVAILABLE";
    const char *act_status = "UNAVAILABLE";
    const char *verify_status = "FAILED";
    const char *bnd_err = "NONE";
    char dec_buf[32];
    int rc = EXIT_FAILURE;

    emit_out(out, "BENCH_VER=1.0\n");
    emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
    emit_out(out, "ACTION=%s\n",
            require_worker ? "VERIFY_WORKER" : "VERIFY_ALLOC");
    print_qpfradj_section(out, &args->sv);

    if (!validate_explicit_bounds(args, rb, &bnd_err)) {
        emit_out(out, "ROUTING_STATUS=%s\n", bnd_err);
        emit_out(out, "ALLOC_STATUS=FAILED\n");
        emit_out(out, "POOL_SIZE_STATUS=INVALID\n");
        emit_out(out, "ACTLVL_STATUS=INVALID\n");
        emit_out(out, "VERIFY_STATUS=FAILED\n");
        return EXIT_FAILURE;
    }
    if (args->pool_sbs[0] == '\0' || args->pool_sbslib[0] == '\0' ||
        is_reserved_system_name(args->pool_sbs) ||
        is_reserved_system_name(args->pool_sbslib)) {
        emit_out(out, "ROUTING_STATUS=MISSING_OR_RESERVED_SBS\n");
        emit_out(out, "ALLOC_STATUS=FAILED\n");
        emit_out(out, "POOL_SIZE_STATUS=UNAVAILABLE\n");
        emit_out(out, "ACTLVL_STATUS=UNAVAILABLE\n");
        emit_out(out, "VERIFY_STATUS=FAILED\n");
        return EXIT_FAILURE;
    }

    if (args->has_pool_req) {
        u64_to_dec(args->pool_req_kb, dec_buf, sizeof(dec_buf));
        emit_out(out, "POOL_REQ_KB=%s\n", dec_buf);
    } else {
        emit_out(out, "POOL_REQ_KB=UNSPECIFIED\n");
    }
    if (args->has_actlvl_req) {
        emit_out(out, "ACTLVL_REQ=%lu\n", args->actlvl_req);
    } else {
        emit_out(out, "ACTLVL_REQ=UNSPECIFIED\n");
    }

    if (require_worker) {
        if (args->expect_job[0] != '\0') {
            emit_out(out, "WORKER_NAME=%s\n", args->expect_job);
        }
        if (job->status == LAY_OK) {
            emit_out(out, "WORKER_JOB=%s/%s/%s\n",
                    job->job_num, job->user_name, job->job_name);
            emit_out(out, "WORKER_JOB_TYPE=%c\n", job->job_type);
            emit_out(out, "WORKER_RUNPTY=%lu\n", job->run_pty);
            emit_out(out, "WORKER_TIMESLICE=%lu\n", job->time_slice);
            emit_out(out, "WORKER_SYS_POOL_ID=%lu\n", job->sys_pool_id);
        } else {
            emit_out(out, "WORKER_JOB=UNAVAILABLE\n");
            if (job->err_id[0] != '\0') {
                emit_out(out, "JOBI0150_ERR=%s\n", job->err_id);
            }
            emit_out(out, "ROUTING_STATUS=JOBI0150_UNAVAILABLE\n");
            emit_out(out, "ALLOC_STATUS=FAILED\n");
            emit_out(out, "POOL_SIZE_STATUS=UNAVAILABLE\n");
            emit_out(out, "ACTLVL_STATUS=UNAVAILABLE\n");
            emit_out(out, "VERIFY_STATUS=FAILED\n");
            return EXIT_FAILURE;
        }
    }

    if (s3->status != LAY_OK) {
        emit_out(out, "ROUTING_STATUS=UNAVAILABLE\n");
        emit_out(out, "ALLOC_STATUS=FAILED\n");
        emit_out(out, "POOL_SIZE_STATUS=UNAVAILABLE\n");
        emit_out(out, "ACTLVL_STATUS=UNAVAILABLE\n");
        emit_out(out, "VERIFY_STATUS=FAILED\n");
        return EXIT_FAILURE;
    }

    if (require_worker) {
        if (job->job_type != 'B') {
            routing_status = "WRONG_JOB_TYPE";
            alloc_status = "FAILED";
        } else if (args->expect_job[0] != '\0' &&
                   !str_eq_upper(job->job_name, args->expect_job)) {
            routing_status = "WRONG_WORKER_JOB";
            alloc_status = "FAILED";
        } else if (job->run_pty != 50UL) {
            routing_status = "PRIORITY_MISMATCH";
            alloc_status = "FAILED";
        } else if (job->time_slice != 2000UL) {
            routing_status = "TIMESLICE_MISMATCH";
            alloc_status = "FAILED";
        } else if (job->sys_pool_id <= 2UL) {
            routing_status = "FALLBACK_TO_BASE_REJECTED";
            alloc_status = "FALLBACK_BASE";
        } else if (!s3->target_by_id.found) {
            routing_status = "POOL_ID_NOT_FOUND";
            alloc_status = "FAILED";
        } else {
            pe = &s3->target_by_id;
        }
    } else {
        if (s3->sbs_match_count != 1UL || !s3->target_by_sbs.found) {
            routing_status = "NOT_CHECKED_ALLOC_ONLY";
            alloc_status = (s3->sbs_match_count > 1UL) ? "AMBIGUOUS"
                                                       : "NOT_ALLOCATED";
        } else if (s3->target_by_sbs.pool_id <= 2UL) {
            routing_status = "FALLBACK_TO_BASE_REJECTED";
            alloc_status = "FALLBACK_BASE";
        } else {
            pe = &s3->target_by_sbs;
        }
    }

    if (pe != NULL) {
        int sbs_ok = 1;
        int paging_ok = str_eq_upper(pe->paging_opt, "*FIXED");
        int base_floor_breached = 0;
        int base_floor_unverified = 0;

        u64_to_dec(pe->size_kb, dec_buf, sizeof(dec_buf));
        emit_out(out, "POOL_ID=%lu\n", pe->pool_id);
        emit_out(out, "POOL_NAME=%s\n",
                pe->pool_name[0] ? pe->pool_name : "NONE");
        emit_out(out, "POOL_SBS=%s\n", pe->sbs_name[0] ? pe->sbs_name : "NONE");
        emit_out(out, "POOL_SBSLIB=%s\n",
                pe->sbs_lib[0] ? pe->sbs_lib : "NONE");
        emit_out(out, "POOL_PAGING=%s\n",
                pe->paging_opt[0] ? pe->paging_opt : "NONE");
        emit_out(out, "POOL_GRANT_KB=%s\n", dec_buf);
        emit_out(out, "POOL_GRANT_EXACT=%s\n", pe->size_exact ? "YES" : "NO");
        if (pe->actlvl_valid) {
            emit_out(out, "ACTLVL_GRANT=%lu\n", pe->max_actlvl);
        } else {
            emit_out(out, "ACTLVL_GRANT=UNAVAILABLE\n");
        }
        if (pe->rates_valid) {
            emit_out(out, "POOL_DB_FAULTS_SEC=%lu.%lu\n",
                    pe->db_fault_tenths / 10UL, pe->db_fault_tenths % 10UL);
            emit_out(out, "POOL_NONDB_FAULTS_SEC=%lu.%lu\n",
                    pe->nondb_fault_tenths / 10UL,
                    pe->nondb_fault_tenths % 10UL);
        }

        if (!s3->base_pool.found || !s3->base_pool.size_exact ||
            !args->sv.qbaspool_avail || !args->sv.qbaspool_exact) {
            base_floor_unverified = 1;
            emit_out(out, "BASE_FLOOR_STATUS=UNVERIFIED\n");
        } else {
            int fovf = 0;
            u64_t floor = u64_from_u32(args->sv.qbaspool_val);
            u64_add_u32(&floor, BASE_HEADROOM_KB, &fovf);
            if (fovf) {
                base_floor_unverified = 1;
                emit_out(out, "BASE_FLOOR_STATUS=UNVERIFIED\n");
            } else if (u64_cmp(s3->base_pool.size_kb, floor) < 0) {
                base_floor_breached = 1;
                emit_out(out, "BASE_FLOOR_STATUS=BREACHED\n");
            } else {
                emit_out(out, "BASE_FLOOR_STATUS=OK\n");
            }
        }

        if (is_shared_pool_name(pe->pool_name)) {
            routing_status = "SHARED_POOL_REJECTED";
            alloc_status = "FALLBACK_SHARED";
            sbs_ok = 0;
        }
        if (sbs_ok && !str_eq_upper(pe->sbs_name, args->pool_sbs)) {
            routing_status = "WRONG_SUBSYSTEM";
            alloc_status = "FAILED";
            sbs_ok = 0;
        }
        if (sbs_ok && !str_eq_upper(pe->sbs_lib, args->pool_sbslib)) {
            routing_status = "WRONG_SUBSYSTEM_LIB";
            alloc_status = "FAILED";
            sbs_ok = 0;
        }
        if (sbs_ok && !paging_ok) {
            routing_status = "UNEXPECTED_PAGING_OPTION";
            alloc_status = "FAILED";
            sbs_ok = 0;
        }

        if (sbs_ok) {
            int clamped = 0;
            int mismatched = 0;
            int indeterminate = 0;
            int zero_grant = 0;

            routing_status = require_worker ? "VERIFIED_PRIVATE_POOL"
                                            : "NOT_CHECKED_ALLOC_ONLY";

            if (u64_is_zero(pe->size_kb)) {
                size_status = "UNUSABLE_ZERO_GRANT";
                zero_grant = 1;
            } else if (args->has_pool_req) {
                int cmp = u64_cmp(pe->size_kb, args->pool_req_kb);
                if (!pe->size_exact) {
                    if (cmp > 0) {
                        size_status = "MISMATCH";
                        mismatched = 1;
                    } else {
                        size_status = "INDETERMINATE";
                        indeterminate = 1;
                    }
                } else if (cmp == 0) {
                    size_status = "MATCH";
                } else if (cmp < 0) {
                    size_status = "CLAMPED";
                    clamped = 1;
                } else {
                    size_status = "MISMATCH";
                    mismatched = 1;
                }
            } else {
                size_status = "UNSPECIFIED";
            }

            if (pe->actlvl_valid && pe->max_actlvl == 0UL) {
                act_status = "UNUSABLE_ZERO_GRANT";
                zero_grant = 1;
            } else if (args->has_actlvl_req) {
                if (!pe->actlvl_valid) {
                    act_status = "UNAVAILABLE";
                    mismatched = 1;
                } else if (pe->max_actlvl == args->actlvl_req) {
                    act_status = "MATCH";
                } else if (pe->max_actlvl < args->actlvl_req) {
                    act_status = "CLAMPED";
                    clamped = 1;
                } else {
                    act_status = "MISMATCH";
                    mismatched = 1;
                }
            } else {
                act_status = "UNSPECIFIED";
            }

            if (zero_grant) {
                alloc_status = "UNUSABLE_ZERO_GRANT";
                verify_status = "FAILED";
                rc = EXIT_FAILURE;
            } else if (base_floor_unverified) {
                alloc_status = "BASE_FLOOR_UNVERIFIED";
                verify_status = "FAILED";
                rc = EXIT_FAILURE;
            } else if (base_floor_breached) {
                alloc_status = "BASE_FLOOR_BREACHED";
                verify_status = "FAILED";
                rc = EXIT_FAILURE;
            } else if (mismatched) {
                alloc_status = "MISMATCH";
                verify_status = "FAILED";
                rc = EXIT_FAILURE;
            } else if (clamped) {
                alloc_status = "CLAMPED";
                verify_status = "CLAMPED";
                rc = args->strict_match ? EXIT_FAILURE : 0;
            } else if (indeterminate) {
                alloc_status = "INDETERMINATE";
                verify_status = "INDETERMINATE";
                rc = args->strict_match ? EXIT_FAILURE : 0;
            } else if (!args->sv.qpfradj_avail) {
                alloc_status = "GRANTED";
                verify_status = "DEGRADED";
                rc = 0;
            } else {
                alloc_status = "GRANTED";
                verify_status = "VERIFIED";
                rc = 0;
            }
        }
    }

    emit_out(out, "ROUTING_STATUS=%s\n", routing_status);
    emit_out(out, "ALLOC_STATUS=%s\n", alloc_status);
    emit_out(out, "POOL_SIZE_STATUS=%s\n", size_status);
    emit_out(out, "ACTLVL_STATUS=%s\n", act_status);
    emit_out(out, "VERIFY_STATUS=%s\n", verify_status);
    return rc;
}

static void print_own_record(FILE *out, const struct own_record *rec)
{
    size_t i;

    emit_out(out, "OWN_VALID=%s\n", rec->valid ? "YES" : "NO");
    emit_out(out, "OWN_COLLISION=%s\n",
            (rec->file_exists && !rec->valid &&
             (!rec->has_own_magic || rec->identity_mismatch))
            ? "YES" : "NO");
    if (rec->recovered_from_bak) {
        emit_out(out, "OWN_RECOVERED_FROM_BAK=YES\n");
    }
    if (rec->valid) {
        emit_out(out, "OWN_LIB=%s\n", rec->lib);
        emit_out(out, "OWN_SBS=%s\n", rec->sbs);
        emit_out(out, "OWN_GEN=%lu\n", rec->gen);
        emit_out(out, "OWN_JOBQ=%d\n", rec->jobq);
        emit_out(out, "OWN_CLS=%d\n", rec->cls);
        emit_out(out, "OWN_JOBD=%d\n", rec->jobd);
        emit_out(out, "OWN_SBSD=%d\n", rec->sbsd);
        emit_out(out, "OWN_STARTED=%d\n", rec->started);
        emit_out(out, "OWN_CHGD=%d\n", rec->chgd);
        emit_out(out, "OWN_STARTING=%d\n", rec->starting);
        emit_out(out, "OWN_CHANGING=%d\n", rec->changing);
        {
            char pkb_buf[32];
            u64_to_dec(rec->prev_kb, pkb_buf, sizeof(pkb_buf));
            emit_out(out, "OWN_PREV_KB=%s\n", pkb_buf);
        }
        emit_out(out, "OWN_PREV_ACT=%lu\n", rec->prev_act);
        emit_out(out, "OWN_UNRESOLVED=%s\n",
                rec->unresolved_sbm[0] ? rec->unresolved_sbm : "NONE");
        emit_out(out, "OWN_RTAG=%s\n",
                rec->reserved_rtag[0] ? rec->reserved_rtag : "NONE");
        emit_out(out, "OWN_CREATING=%s\n",
                rec->creating_obj[0] ? rec->creating_obj : "NONE");
        emit_out(out, "OWN_PJOB_COUNT=%lu\n", (unsigned long)rec->pjobs.count);
        for (i = 0; i < rec->pjobs.count; i++) {
            emit_out(out, "OWN_PJOB_%lu=%s\n",
                    (unsigned long)(i + 1), rec->pjobs.items[i]);
        }
    }
}

static int validate_own_record_invariants(const struct own_record *rec)
{
    if (rec->gen == 0UL || !is_valid_obj10(rec->lib) ||
        !is_valid_obj10(rec->sbs)) {
        return 0;
    }
    if (u64_cmp(rec->prev_kb, u64_from_u32(REL_MAX_POOL_KB_32)) > 0 ||
        rec->prev_act > REL_MAX_POOL_ACTLVL) {
        return 0;
    }
    if ((rec->chgd || rec->changing) &&
        (u64_cmp(rec->prev_kb, u64_from_u32(MIN_POOL_KB)) < 0 ||
         rec->prev_act == 0UL ||
         rec->prev_act > REL_MAX_POOL_ACTLVL)) {
        return 0;
    }
    if (rec->pjob_log_count > 32767UL) {
        return 0;
    }
    if (rec->pjobs.count > 0 && strcmp(rec->reserved_rtag, "NONE") == 0) {
        return 0;
    }
    if (rec->pjob_log_count > 0UL && strcmp(rec->reserved_rtag, "NONE") == 0) {
        return 0;
    }
    if (rec->pjobs.count > 0 && rec->pjob_log_count > 0UL) {
        return 0;
    }
    if (strcmp(rec->unresolved_sbm, "NONE") != 0 &&
        !is_valid_obj10(rec->unresolved_sbm)) {
        return 0;
    }
    if (!is_valid_rtag_val(rec->reserved_rtag) ||
        !is_valid_creating_val(rec->creating_obj)) {
        return 0;
    }
    if ((rec->jobq && !is_valid_crt_ts(rec->crt_jobq)) ||
        (!rec->jobq && rec->crt_jobq[0] != '\0' &&
         strcmp(rec->crt_jobq, "NONE") != 0 &&
         !is_valid_crt_ts(rec->crt_jobq)) ||
        (rec->cls && !is_valid_crt_ts(rec->crt_cls)) ||
        (!rec->cls && rec->crt_cls[0] != '\0' &&
         strcmp(rec->crt_cls, "NONE") != 0 &&
         !is_valid_crt_ts(rec->crt_cls)) ||
        (rec->jobd && !is_valid_crt_ts(rec->crt_jobd)) ||
        (!rec->jobd && rec->crt_jobd[0] != '\0' &&
         strcmp(rec->crt_jobd, "NONE") != 0 &&
         !is_valid_crt_ts(rec->crt_jobd)) ||
        (rec->sbsd && !is_valid_crt_ts(rec->crt_sbsd)) ||
        (!rec->sbsd && rec->crt_sbsd[0] != '\0' &&
         strcmp(rec->crt_sbsd, "NONE") != 0 &&
         !is_valid_crt_ts(rec->crt_sbsd))) {
        return 0;
    }
    return 1;
}

static int run_own_save_action(FILE *out, const struct pool_args *args,
                               const struct objd0200_info *objd)
{
    struct own_record rec;
    struct own_record bak_chk;
    struct own_record verify_rec;
    char bak_path[OWN_BAK_PATH_SZ];
    int sim_crash = 0;
    int sim_bak_crash = 0;
    int was_recovered = 0;

    own_init(&rec);
    own_init(&bak_chk);
    own_init(&verify_rec);

    emit_out(out, "BENCH_VER=1.0\n");
    emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
    emit_out(out, "ACTION=OWN_SAVE\n");

    if (args->own_file[0] == '\0' || args->pool_sbs[0] == '\0' ||
        args->pool_sbslib[0] == '\0') {
        emit_out(out, "OWN_SAVE_STATUS=FAILED\n");
        return EXIT_FAILURE;
    }

    /* Validate backup member before writing: allow absent, 0-byte empty, */
    /* valid owned, or clean_truncated (zero parse_err/identity_mismatch). */
    resolve_bak_path(args->own_file, args->own_bak, bak_path, sizeof(bak_path));
    if (bak_path[0] != '\0') {
        int bak_ok = 0;
        load_own_single(bak_path, args->pool_sbslib, args->pool_sbs, &bak_chk);
        if (!bak_chk.file_exists) {
            bak_ok = 1;
        } else if (bak_chk.valid && bak_chk.identity_confirmed &&
                   !bak_chk.identity_mismatch) {
            bak_ok = 1;
        } else if (bak_chk.clean_truncated) {
            bak_ok = 1;
        }
        own_free(&bak_chk);
        if (!bak_ok) {
            emit_out(out, "OWN_SAVE_STATUS=BACKUP_COLLISION_REJECTED\n");
            return EXIT_FAILURE;
        }
    }

    load_own_manifest(args->own_file, args->own_bak,
                      args->pool_sbslib, args->pool_sbs, &rec);
    if ((rec.file_exists || rec.parse_err) && !rec.valid) {
        own_free(&rec);
        emit_out(out, "OWN_SAVE_STATUS=COLLISION_REJECTED\n");
        return EXIT_FAILURE;
    }

    was_recovered = rec.recovered_from_bak;
#ifndef __OS400__
    sim_crash = args->fail_own_write;
    sim_bak_crash = args->fail_bak_write;
#endif

    if (!rec.valid) {
        own_free(&rec);
        own_init(&rec);
        strcpy(rec.lib, args->pool_sbslib);
        strcpy(rec.sbs, args->pool_sbs);
        rec.gen = 1UL;
    } else {
        if (rec.gen >= 0xFFFFFFFEUL) {
            own_free(&rec);
            emit_out(out, "OWN_SAVE_STATUS=GEN_OVERFLOW\n");
            return EXIT_FAILURE;
        }
        rec.gen = rec.gen + 1UL;
    }

    if (args->capture_obj) {
        char want_text[56];
        char tok[16];
        int tok_ok = 0;
        const char *suf = "";
        if (str_eq_upper(args->obj_type, "*JOBQ")) {
            suf = "JOBQ";
        } else if (str_eq_upper(args->obj_type, "*CLS")) {
            suf = "CLS";
        } else if (str_eq_upper(args->obj_type, "*JOBD")) {
            suf = "JOBD";
        } else if (str_eq_upper(args->obj_type, "*SBSD")) {
            suf = "SBSD";
        }
        sprintf(want_text, "BMSUITE_OWN:%s/%s %s",
                args->pool_sbslib, args->pool_sbs, suf);
        if (parse_creating_parts(rec.creating_obj, args->obj_type,
                                 args->pool_sbs, tok, sizeof(tok))) {
            char want_exact[80];
            sprintf(want_exact, "%s %s", want_text, tok);
            tok_ok = (strcmp(objd->text_desc, want_exact) == 0);
        } else {
            tok_ok = text_matches_own_prefix(objd->text_desc, want_text);
        }
        if (objd->status != LAY_OK || objd->crt_ts[0] == '\0' || !tok_ok) {
            own_free(&rec);
            emit_out(out, "OWN_SAVE_STATUS=CAPTURE_OBJ_FAILED\n");
            return EXIT_FAILURE;
        }
    }

    if (args->set_jobq) {
        if (args->val_jobq) {
            int had_ts = (rec.crt_jobq[0] != '\0' &&
                          strcmp(rec.crt_jobq, "NONE") != 0);
            if (args->capture_obj && str_eq_upper(args->obj_type, "*JOBQ")) {
                if (had_ts && strcmp(rec.crt_jobq, objd->crt_ts) != 0) {
                    own_free(&rec);
                    emit_out(out, "OWN_SAVE_STATUS=JOBQ_TS_MISMATCH\n");
                    return EXIT_FAILURE;
                }
                strcpy(rec.crt_jobq, objd->crt_ts);
            } else if (!(rec.jobq && had_ts)) {
                own_free(&rec);
                emit_out(out, "OWN_SAVE_STATUS=INVALID_STATE_REJECTED\n");
                return EXIT_FAILURE;
            }
            rec.jobq = 1;
        } else {
            rec.jobq = 0;
            strcpy(rec.crt_jobq, "NONE");
        }
    }
    if (args->set_cls) {
        if (args->val_cls) {
            int had_ts = (rec.crt_cls[0] != '\0' &&
                          strcmp(rec.crt_cls, "NONE") != 0);
            if (args->capture_obj && str_eq_upper(args->obj_type, "*CLS")) {
                if (had_ts && strcmp(rec.crt_cls, objd->crt_ts) != 0) {
                    own_free(&rec);
                    emit_out(out, "OWN_SAVE_STATUS=CLS_TS_MISMATCH\n");
                    return EXIT_FAILURE;
                }
                strcpy(rec.crt_cls, objd->crt_ts);
            } else if (!(rec.cls && had_ts)) {
                own_free(&rec);
                emit_out(out, "OWN_SAVE_STATUS=INVALID_STATE_REJECTED\n");
                return EXIT_FAILURE;
            }
            rec.cls = 1;
        } else {
            rec.cls = 0;
            strcpy(rec.crt_cls, "NONE");
        }
    }
    if (args->set_jobd) {
        if (args->val_jobd) {
            int had_ts = (rec.crt_jobd[0] != '\0' &&
                          strcmp(rec.crt_jobd, "NONE") != 0);
            if (args->capture_obj && str_eq_upper(args->obj_type, "*JOBD")) {
                if (had_ts && strcmp(rec.crt_jobd, objd->crt_ts) != 0) {
                    own_free(&rec);
                    emit_out(out, "OWN_SAVE_STATUS=JOBD_TS_MISMATCH\n");
                    return EXIT_FAILURE;
                }
                strcpy(rec.crt_jobd, objd->crt_ts);
            } else if (!(rec.jobd && had_ts)) {
                own_free(&rec);
                emit_out(out, "OWN_SAVE_STATUS=INVALID_STATE_REJECTED\n");
                return EXIT_FAILURE;
            }
            rec.jobd = 1;
        } else {
            rec.jobd = 0;
            strcpy(rec.crt_jobd, "NONE");
        }
    }
    if (args->set_sbsd) {
        if (args->val_sbsd) {
            int had_ts = (rec.crt_sbsd[0] != '\0' &&
                          strcmp(rec.crt_sbsd, "NONE") != 0);
            if (args->capture_obj && str_eq_upper(args->obj_type, "*SBSD")) {
                if (had_ts && strcmp(rec.crt_sbsd, objd->crt_ts) != 0) {
                    own_free(&rec);
                    emit_out(out, "OWN_SAVE_STATUS=SBSD_TS_MISMATCH\n");
                    return EXIT_FAILURE;
                }
                strcpy(rec.crt_sbsd, objd->crt_ts);
            } else if (!(rec.sbsd && had_ts)) {
                own_free(&rec);
                emit_out(out, "OWN_SAVE_STATUS=INVALID_STATE_REJECTED\n");
                return EXIT_FAILURE;
            }
            rec.sbsd = 1;
        } else {
            rec.sbsd = 0;
            strcpy(rec.crt_sbsd, "NONE");
        }
    }
    if (args->set_started) {
        rec.started = args->val_started;
    }
    if (args->set_chgd) {
        rec.chgd = args->val_chgd;
    }
    if (args->set_starting) {
        rec.starting = args->val_starting;
    }
    if (args->set_changing) {
        rec.changing = args->val_changing;
        if (args->val_changing && args->capture_obj &&
            str_eq_upper(args->obj_type, "*SBSD")) {
            if (rec.crt_sbsd[0] != '\0' &&
                strcmp(rec.crt_sbsd, "NONE") != 0) {
                if (strcmp(rec.crt_sbsd, objd->crt_ts) != 0) {
                    own_free(&rec);
                    emit_out(out, "OWN_SAVE_STATUS=SBSD_TS_MISMATCH\n");
                    return EXIT_FAILURE;
                }
            } else {
                strcpy(rec.crt_sbsd, objd->crt_ts);
            }
        }
    }
    if (args->set_prev_kb) {
        rec.prev_kb = args->val_prev_kb;
    }
    if (args->set_prev_act) {
        rec.prev_act = args->val_prev_act;
    }
    if (args->set_unresolved) {
        strcpy(rec.unresolved_sbm, args->val_unresolved);
    }
    if (args->set_rtag) {
        strcpy(rec.reserved_rtag, args->val_rtag);
    }
    if (args->set_creating) {
        strcpy(rec.creating_obj, args->val_creating);
    } else if (args->capture_obj) {
        strcpy(rec.creating_obj, "NONE");
    }
    if (args->clear_pjobs) {
        pjob_free(&rec.pjobs);
        rec.pjob_log_count = 0UL;
    }
    if (args->inc_pjob_log_cnt) {
        if (rec.pjob_log_count >= 32767UL) {
            own_free(&rec);
            emit_out(out, "OWN_SAVE_STATUS=PJOB_COUNT_OVERFLOW\n");
            return EXIT_FAILURE;
        }
        rec.pjob_log_count++;
    }
    if (args->del_pjob) {
        pjob_remove(&rec.pjobs, args->val_del_pjob);
    }
    if (args->add_pjob) {
        if (pjob_contains(&rec.pjobs, args->val_add_pjob)) {
            own_free(&rec);
            emit_out(out, "OWN_SAVE_STATUS=DUPLICATE_PJOB_REJECTED\n");
            return EXIT_FAILURE;
        }
        if (!pjob_add(&rec.pjobs, args->val_add_pjob)) {
            own_free(&rec);
            emit_out(out, "OWN_SAVE_STATUS=PJOB_ALLOC_FAILED\n");
            return EXIT_FAILURE;
        }
    }

    /* Validate ALL manifest invariants BEFORE writing either copy! */
    if (!validate_own_record_invariants(&rec)) {
        own_free(&rec);
        emit_out(out, "OWN_SAVE_STATUS=INVALID_STATE_REJECTED\n");
        return EXIT_FAILURE;
    }

    /* Sole-surviving-generation + monotonicity write ordering: */
    /* 1. If ONLY primary is valid at cur_gen, write+verify backup FIRST. */
    /* 2. If ONLY backup is valid at cur_gen, write+verify primary FIRST. */
    /* 3. Otherwise, tightening writes backup FIRST; relaxing writes primary FIRST. */
    {
        unsigned long cur_gen = (rec.gen > 1UL) ? (rec.gen - 1UL) : 0UL;
        int pri_at_cur = 0;
        int bak_at_cur = 0;
        int write_bak_first = 0;
        int is_tight = ((args->set_unresolved &&
                         strcmp(args->val_unresolved, "NONE") != 0) ||
                        (args->set_rtag &&
                         strcmp(args->val_rtag, "NONE") != 0) ||
                        (args->set_creating &&
                         strcmp(args->val_creating, "NONE") != 0) ||
                        args->add_pjob || args->inc_pjob_log_cnt ||
                        (args->set_jobq && args->val_jobq) ||
                        (args->set_cls && args->val_cls) ||
                        (args->set_jobd && args->val_jobd) ||
                        (args->set_sbsd && args->val_sbsd) ||
                        (args->set_started && args->val_started) ||
                        (args->set_chgd && args->val_chgd) ||
                        (args->set_starting && args->val_starting) ||
                        (args->set_changing && args->val_changing));

        if (cur_gen >= 1UL) {
            struct own_record pchk;
            struct own_record bchk;
            own_init(&pchk);
            own_init(&bchk);
            load_own_single(args->own_file, args->pool_sbslib,
                            args->pool_sbs, &pchk);
            if (pchk.valid && pchk.gen == cur_gen) {
                pri_at_cur = 1;
            }
            if (bak_path[0] != '\0') {
                load_own_single(bak_path, args->pool_sbslib,
                                args->pool_sbs, &bchk);
                if (bchk.valid && bchk.gen == cur_gen) {
                    bak_at_cur = 1;
                }
            }
            own_free(&pchk);
            own_free(&bchk);
        }

        if (pri_at_cur && !bak_at_cur) {
            write_bak_first = 1;
        } else if (!pri_at_cur && bak_at_cur) {
            write_bak_first = 0;
        } else {
            write_bak_first = (!was_recovered && is_tight) ? 1 : 0;
        }

        if (write_bak_first && bak_path[0] != '\0') {
            struct own_record vbak;
            own_init(&vbak);
            if (!write_own_file(bak_path, &rec, sim_bak_crash)) {
                own_free(&rec);
                emit_out(out, "OWN_SAVE_STATUS=BACKUP_WRITE_FAILED\n");
                return EXIT_FAILURE;
            }
            load_own_single(bak_path, args->pool_sbslib, args->pool_sbs, &vbak);
            if (!vbak.valid) {
                own_free(&rec);
                own_free(&vbak);
                emit_out(out, "OWN_SAVE_STATUS=BACKUP_VERIFY_FAILED\n");
                return EXIT_FAILURE;
            }
            own_free(&vbak);
        }

        if (!write_own_file(args->own_file, &rec, sim_crash)) {
            own_free(&rec);
            emit_out(out, "OWN_SAVE_STATUS=WRITE_FAILED\n");
            return EXIT_FAILURE;
        }
        load_own_single(args->own_file, args->pool_sbslib, args->pool_sbs,
                        &verify_rec);
        if (!verify_rec.valid) {
            own_free(&rec);
            own_free(&verify_rec);
            emit_out(out, "OWN_SAVE_STATUS=VERIFY_FAILED\n");
            return EXIT_FAILURE;
        }

        if (!write_bak_first && bak_path[0] != '\0') {
            struct own_record vbak;
            own_init(&vbak);
            if (!write_own_file(bak_path, &verify_rec, sim_bak_crash)) {
                own_free(&rec);
                own_free(&verify_rec);
                emit_out(out, "OWN_SAVE_STATUS=POST_RECOVERY_BAK_FAILED\n");
                return EXIT_FAILURE;
            }
            load_own_single(bak_path, args->pool_sbslib, args->pool_sbs, &vbak);
            if (!vbak.valid) {
                own_free(&rec);
                own_free(&verify_rec);
                own_free(&vbak);
                emit_out(out, "OWN_SAVE_STATUS=BACKUP_VERIFY_FAILED\n");
                return EXIT_FAILURE;
            }
            own_free(&vbak);
        }
    }

    print_own_record(out, &verify_rec);
    emit_out(out, "OWN_SAVE_STATUS=OK\n");
    own_free(&rec);
    own_free(&verify_rec);
    return 0;
}

static int is_known_worker_fail_status(const char *st)
{
    static const char *const kfails[] = {
        "WRONG_SUBSYSTEM", "WRONG_SUBSYSTEM_LIB",
        "FALLBACK_TO_BASE_REJECTED", "VERIFY_WORKER_FAILED",
        "SHARED_POOL_REJECTED", "UNEXPECTED_PAGING_OPTION",
        "POOL_ID_NOT_FOUND", "POOL_SIZE_MISMATCH", "ACTLVL_MISMATCH",
        "PRIORITY_MISMATCH", "TIMESLICE_MISMATCH", "WRONG_WORKER_JOB",
        "PAGING_MISMATCH", "NOT_BATCH_JOB", "WRONG_JOB_TYPE",
        "PRIVATE_POOL_NOT_FOUND", "UNVERIFIED_MISSING_JOBI0150",
        "JOBI0150_UNAVAILABLE", "API_UNAVAILABLE", "UNAVAILABLE"
    };
    size_t i;
    if (st == NULL || st[0] == '\0') {
        return 0;
    }
    for (i = 0; i < sizeof(kfails) / sizeof(kfails[0]); i++) {
        if (strcmp(st, kfails[i]) == 0) {
            return 1;
        }
    }
    return 0;
}

static int verify_pjob_mbr_text(const struct mbrd0100_info *mbrd,
                                const char *lib, const char *sbs)
{
    char want_txt[56];
    if (mbrd->status != LAY_OK || lib[0] == '\0' || sbs[0] == '\0') {
        return 0;
    }
    sprintf(want_txt, "BMPOOL PJOB %s/%s", lib, sbs);
    return (strcmp(mbrd->text_desc, want_txt) == 0);
}

static int verify_rtag_mbr_text(const struct mbrd0100_info *mbrd,
                                const char *lib, const char *sbs)
{
    char want_txt[56];
    if (mbrd->status != LAY_OK || lib[0] == '\0' || sbs[0] == '\0') {
        return 0;
    }
    sprintf(want_txt, "BMPOOL RTAG %s/%s", lib, sbs);
    return (strcmp(mbrd->text_desc, want_txt) == 0);
}

static int verify_wrkw_mbr_text(const struct mbrd0100_info *mbrd,
                                const char *lib, const char *sbs,
                                const char *exp_qjob)
{
    const char *sl;
    char want_txt[64];
    if (mbrd == NULL || mbrd->status != LAY_OK ||
        lib[0] == '\0' || sbs[0] == '\0' ||
        exp_qjob == NULL || exp_qjob[0] == '\0') {
        return 0;
    }
    sl = strrchr(exp_qjob, '/');
    if (sl == NULL || sl[1] == '\0' || strlen(sl + 1) > 10) {
        return 0;
    }
    sprintf(want_txt, "BMPOOL WRKW %s/%s %s", lib, sbs, sl + 1);
    return (strcmp(mbrd->text_desc, want_txt) == 0);
}

/* Return 0 if clean (exact 1..pjob_log_count, none == expect_job), */
/* 1 if expect_job already logged, -1 if unreadable/corrupt/count-mismatch. */
static int validate_pjob_log_for_submit(const char *path,
                                        const struct own_record *own,
                                        const char *expect_job)
{
    FILE *fp;
    char line[128];
    unsigned char seen_bits[4096];
    unsigned long prior_cnt = 0UL;
    unsigned long expect_hits = 0UL;
    unsigned long expect_idx = 0UL;
    unsigned long wi;
    int saw_bad = 0;
    int s_nul = 0;
    int s_tr = 0;

    if (path == NULL || path[0] == '\0' || own == NULL || !own->valid ||
        strlen(own->reserved_rtag) != 4 || own->pjob_log_count > 32767UL ||
        expect_job == NULL || strlen(expect_job) != 10 ||
        expect_job[0] != 'B' ||
        strncmp(expect_job + 1, own->reserved_rtag, 4) != 0 ||
        !parse_u32_dec(expect_job + 5, &expect_idx) ||
        expect_idx < 1UL || expect_idx > 32767UL) {
        return -1;
    }
    memset(seen_bits, 0, sizeof(seen_bits));
    fp = fopen(path, "r");
    if (fp == NULL) {
        return -1;
    }
    while (read_line_no_nul(fp, line, sizeof(line), &s_nul, &s_tr)) {
        char clean[128];
        const char *sl;
        unsigned long widx = 0UL;
        if (s_nul || s_tr ||
            !copy_trim_exact(line, strlen(line), clean, sizeof(clean))) {
            saw_bad = 1;
            break;
        }
        if (clean[0] == '\0') {
            continue;
        }
        if (strncmp(clean, "PJOB=", 5) != 0 || !is_valid_qual_job(clean + 5)) {
            saw_bad = 1;
            break;
        }
        sl = strrchr(clean + 5, '/');
        if (sl == NULL || strlen(sl + 1) != 10 || sl[1] != 'B' ||
            strncmp(sl + 2, own->reserved_rtag, 4) != 0 ||
            !parse_u32_dec(sl + 6, &widx) ||
            widx < 1UL || widx > 32767UL) {
            saw_bad = 1;
            break;
        }
        if (strcmp(sl + 1, expect_job) == 0) {
            expect_hits++;
            if (expect_hits > 1UL) {
                saw_bad = 1;
                break;
            }
            continue;
        }
        if (widx > own->pjob_log_count) {
            saw_bad = 1;
            break;
        }
        if ((seen_bits[widx >> 3] & (unsigned char)(1U << (widx & 7UL))) != 0) {
            saw_bad = 1;
            break;
        }
        seen_bits[widx >> 3] |= (unsigned char)(1U << (widx & 7UL));
        prior_cnt++;
    }
    if (ferror(fp)) {
        saw_bad = 1;
    }
    fclose(fp);
    if (saw_bad || prior_cnt != own->pjob_log_count) {
        return -1;
    }
    for (wi = 1UL; wi <= own->pjob_log_count; wi++) {
        if ((seen_bits[wi >> 3] & (unsigned char)(1U << (wi & 7UL))) == 0) {
            return -1;
        }
    }
    if (expect_hits == 1UL) {
        return 1;
    }
    return (expect_hits == 0UL) ? 0 : -1;
}

#ifndef __OS400__
static int is_symlink_path(const char *p)
{
    struct stat lst;
    if (p == NULL || p[0] == '\0') {
        return 0;
    }
    return (lstat(p, &lst) == 0 && S_ISLNK(lst.st_mode));
}

static int split_parent_base(const char *p, char *dir_out, size_t dir_sz,
                             char *base_out, size_t base_sz)
{
    size_t len;
    size_t sl;
    if (p == NULL || p[0] == '\0' || dir_out == NULL || base_out == NULL) {
        return 0;
    }
    len = strlen(p);
    while (len > 1 && p[len - 1] == '/') {
        len--;
    }
    sl = len;
    while (sl > 0 && p[sl - 1] != '/') {
        sl--;
    }
    if (len - sl == 0 || len - sl >= base_sz) {
        return 0;
    }
    memcpy(base_out, p + sl, len - sl);
    base_out[len - sl] = '\0';
    if (sl == 0) {
        if (dir_sz < 2) {
            return 0;
        }
        strcpy(dir_out, ".");
    } else if (sl == 1) {
        if (dir_sz < 2) {
            return 0;
        }
        strcpy(dir_out, "/");
    } else {
        size_t dlen = sl - 1;
        while (dlen > 1 && p[dlen - 1] == '/') {
            dlen--;
        }
        if (dlen >= dir_sz) {
            return 0;
        }
        memcpy(dir_out, p, dlen);
        dir_out[dlen] = '\0';
    }
    return 1;
}
#endif

static int paths_alias(const char *a, const char *b)
{
    if (a == NULL || b == NULL || a[0] == '\0' || b[0] == '\0') {
        return 0;
    }
    if (str_eq_upper(a, b)) {
        return 1;
    }
#ifndef __OS400__
    {
        struct stat sa;
        struct stat sb;
        char dir_a[OWN_BAK_PATH_SZ];
        char dir_b[OWN_BAK_PATH_SZ];
        char base_a[OWN_BAK_PATH_SZ];
        char base_b[OWN_BAK_PATH_SZ];
        if (stat(a, &sa) == 0 && stat(b, &sb) == 0 &&
            sa.st_dev == sb.st_dev && sa.st_ino == sb.st_ino) {
            return 1;
        }
        if (split_parent_base(a, dir_a, sizeof(dir_a), base_a, sizeof(base_a)) &&
            split_parent_base(b, dir_b, sizeof(dir_b), base_b, sizeof(base_b)) &&
            strcmp(base_a, base_b) == 0 &&
            stat(dir_a, &sa) == 0 && stat(dir_b, &sb) == 0 &&
            sa.st_dev == sb.st_dev && sa.st_ino == sb.st_ino) {
            return 1;
        }
    }
#endif
    return 0;
}

static int resolve_eff_bak_path(const struct pool_args *args,
                                int require_bak,
                                char *out_bak, size_t out_sz)
{
    if (args == NULL || out_bak == NULL || out_sz < 8) {
        return 0;
    }
    out_bak[0] = '\0';
    if (args->own_bak[0] != '\0') {
        if (strlen(args->own_bak) >= out_sz) {
            return 0;
        }
        strcpy(out_bak, args->own_bak);
        return 1;
    }
#ifdef __OS400__
    (void)require_bak;
    return 0;
#else
    if (require_bak || args->own_file[0] == '\0' ||
        strlen(args->own_file) + 4 >= out_sz) {
        return 0;
    }
    sprintf(out_bak, "%s.bak", args->own_file);
    return 1;
#endif
}

static int validate_own_paths(const struct pool_args *args,
                              const char *extra_path, int require_bak)
{
    char eff_bak[OWN_BAK_PATH_SZ];

    if (args == NULL || args->own_file[0] == '\0' ||
        args->pool_sbslib[0] == '\0' || args->pool_sbs[0] == '\0') {
        return 0;
    }
    if (!resolve_eff_bak_path(args, require_bak, eff_bak, sizeof(eff_bak))) {
        return 0;
    }
#ifdef __OS400__
    {
        char exp_own[64];
        char exp_bak[64];
        sprintf(exp_own, "%s/BMOWN(%s)", args->pool_sbslib, args->pool_sbs);
        sprintf(exp_bak, "%s/BMOWNB(%s)", args->pool_sbslib, args->pool_sbs);
        if (!str_eq_upper(args->own_file, exp_own) ||
            !str_eq_upper(eff_bak, exp_bak) ||
            !verify_os400_mbr_no_ovr("BMOWN", args->pool_sbslib,
                                     args->pool_sbs, 0) ||
            !verify_os400_mbr_no_ovr("BMOWNB", args->pool_sbslib,
                                     args->pool_sbs, 0)) {
            return 0;
        }
    }
#endif
#ifndef __OS400__
    if (is_symlink_path(args->own_file) || is_symlink_path(eff_bak) ||
        is_symlink_path(args->pjob_log) || is_symlink_path(extra_path)) {
        return 0;
    }
#endif
    if (paths_alias(args->own_file, eff_bak)) {
        return 0;
    }
    if (args->pjob_log[0] != '\0' &&
        (paths_alias(args->own_file, args->pjob_log) ||
         paths_alias(eff_bak, args->pjob_log))) {
        return 0;
    }
    if (extra_path != NULL && extra_path[0] != '\0' &&
        (paths_alias(args->own_file, extra_path) ||
         paths_alias(eff_bak, extra_path))) {
        return 0;
    }
    return 1;
}

#ifdef __OS400__
static int is_allowed_os400_out_file(const struct pool_args *args)
{
    if (args == NULL || args->out_file[0] == '\0') {
        return 0;
    }
    if (str_starts_upper(args->out_file, "QTEMP/") &&
        is_valid_obj10(args->out_file + 6)) {
        unsigned char mbuf[MBRD0100_BUF_SZ];
        struct mbrd0100_info m_info;
        char err_id[16];
        memset(mbuf, 0, sizeof(mbuf));
        memset(&m_info, 0, sizeof(m_info));
        m_info.status = LAY_UNAVAIL;
        if (!call_os400_qusrmbrd_ovr(args->out_file + 6, "QTEMP", "*FIRST",
                                     '1', mbuf, (int)sizeof(mbuf),
                                     err_id, sizeof(err_id))) {
            return 0;
        }
        decode_mbrd0100(mbuf, sizeof(mbuf), &m_info);
        if (!mbrd_matches_target(&m_info, args->out_file + 6, "QTEMP",
                                 args->out_file + 6)) {
            return 0;
        }
        return 1;
    }
    if (args->action == ACT_VERIFY_WORKER &&
        args->pool_sbslib[0] != '\0' && args->pool_sbs[0] != '\0') {
        char pfx[32];
        size_t plen;
        size_t olen;
        const char *mbr;
        char mbr_buf[12];
        unsigned char jbuf[JOBI0150_BUF_SZ];
        unsigned char obuf[OBJD0200_BUF_SZ];
        unsigned char ubuf[128];
        unsigned char mbuf[MBRD0100_BUF_SZ];
        struct jobi0150_info j_info;
        struct objd0200_info o_info;
        struct usra0100_info u_info;
        struct mbrd0100_info m_info;
        char err_id[16];
        char want_txt[64];
        size_t i;
        sprintf(pfx, "%s/BMWRKW(", args->pool_sbslib);
        plen = strlen(pfx);
        olen = strlen(args->out_file);
        if (olen == plen + 11 &&
            str_starts_upper(args->out_file, pfx) &&
            args->out_file[olen - 1] == ')') {
            mbr = args->out_file + plen;
            if ((mbr[0] == 'W' || mbr[0] == 'w') &&
                strlen(args->expect_job) == 10 &&
                args->expect_job[0] == 'B' &&
                memcmp(args->expect_job + 1, mbr + 1, 9) == 0) {
                for (i = 1; i < 10; i++) {
                    if (!isdigit((unsigned char)mbr[i])) {
                        return 0;
                    }
                }
                memcpy(mbr_buf, mbr, 10);
                mbr_buf[0] = 'W';
                mbr_buf[10] = '\0';
                /* Verify current job matches EXPECT_JOB before opening! */
                memset(jbuf, 0, sizeof(jbuf));
                memset(&j_info, 0, sizeof(j_info));
                j_info.status = LAY_UNAVAIL;
                if (!call_os400_qusrjobi("JOBI0150", NULL,
                                         jbuf, (int)sizeof(jbuf),
                                         err_id, sizeof(err_id))) {
                    return 0;
                }
                decode_jobi0150(jbuf, sizeof(jbuf), &j_info);
                if (j_info.status != LAY_OK ||
                    strcmp(j_info.job_name, args->expect_job) != 0) {
                    return 0;
                }
                /* Verify BMWRKW *FILE PF attribute, text, and *PUBLIC! */
                memset(obuf, 0, sizeof(obuf));
                memset(&o_info, 0, sizeof(o_info));
                o_info.status = LAY_UNAVAIL;
                if (!call_os400_qusrobjd("BMWRKW", args->pool_sbslib, "*FILE",
                                         obuf, (int)sizeof(obuf),
                                         err_id, sizeof(err_id))) {
                    return 0;
                }
                decode_objd0200(obuf, sizeof(obuf), &o_info);
                if (o_info.status != LAY_OK ||
                    !str_eq_upper(o_info.obj_type, "*FILE") ||
                    !str_eq_upper(o_info.obj_attr, "PF") ||
                    strcmp(o_info.text_desc, "BMSUITE_PF:BMWRKW") != 0) {
                    return 0;
                }
                memset(ubuf, 0, sizeof(ubuf));
                memset(&u_info, 0, sizeof(u_info));
                u_info.status = LAY_UNAVAIL;
                if (!call_os400_qsyrusra("BMWRKW", args->pool_sbslib, "*FILE",
                                         ubuf, (int)sizeof(ubuf),
                                         err_id, sizeof(err_id))) {
                    return 0;
                }
                decode_usra0100(ubuf, sizeof(ubuf), &u_info);
                if (u_info.status != LAY_OK || !u_info.is_public_exclude) {
                    return 0;
                }
                /* Verify member with Override_Processing='1' against OVRDBF! */
                memset(mbuf, 0, sizeof(mbuf));
                memset(&m_info, 0, sizeof(m_info));
                m_info.status = LAY_UNAVAIL;
                if (!call_os400_qusrmbrd_ovr("BMWRKW", args->pool_sbslib,
                                             mbr_buf, '1',
                                             mbuf, (int)sizeof(mbuf),
                                             err_id, sizeof(err_id))) {
                    return 0;
                }
                decode_mbrd0100(mbuf, sizeof(mbuf), &m_info);
                sprintf(want_txt, "BMPOOL WRKW %s/%s %s",
                        args->pool_sbslib, args->pool_sbs, args->expect_job);
                if (m_info.status != LAY_OK ||
                    !str_eq_upper(m_info.db_file, "BMWRKW") ||
                    !str_eq_upper(m_info.db_lib, args->pool_sbslib) ||
                    !str_eq_upper(m_info.db_mbr, mbr_buf) ||
                    !str_eq_upper(m_info.text_desc, want_txt)) {
                    return 0;
                }
                return 1;
            }
        }
    }
    return 0;
}
#endif

static int has_caller_own_mutation_args(const struct pool_args *args)
{
    return (args->set_jobq || args->set_cls || args->set_jobd ||
            args->set_sbsd || args->set_started || args->set_chgd ||
            args->set_starting || args->set_changing ||
            args->set_prev_kb || args->set_prev_act ||
            args->set_unresolved || args->set_rtag ||
            args->set_creating || args->add_pjob || args->del_pjob ||
            args->clear_pjobs || args->inc_pjob_log_cnt ||
            args->capture_obj);
}

static int save_submit_manifest_state(FILE *out,
                                      const struct pool_args *src,
                                      const struct objd0200_info *objd,
                                      const char *unresolved_val,
                                      int inc_plog_cnt, int is_clear)
{
    struct pool_args sa;
    memset(&sa, 0, sizeof(sa));
    sa.action = ACT_OWN_SAVE;
    strcpy(sa.release, src->release);
    strcpy(sa.pool_sbslib, src->pool_sbslib);
    strcpy(sa.pool_sbs, src->pool_sbs);
    strcpy(sa.own_file, src->own_file);
    strcpy(sa.own_bak, src->own_bak);
    sa.quiet = (out == NULL) ? 1 : 0;
    sa.set_unresolved = 1;
    strcpy(sa.val_unresolved, unresolved_val);
    sa.inc_pjob_log_cnt = inc_plog_cnt ? 1 : 0;
#ifndef __OS400__
    sa.fail_own_write = is_clear
        ? (src->fail_own_write || src->fail_clear_own_write)
        : src->fail_own_write;
    sa.fail_bak_write = src->fail_bak_write;
#else
    (void)is_clear;
#endif
    return run_own_save_action(out, &sa, objd);
}

static int append_pjob_log_file(const char *path, const char *qjob)
{
    FILE *fp;
    int wok;
    int cok;
    if (path == NULL || path[0] == '\0' || !is_valid_qual_job(qjob)) {
        return 0;
    }
#ifndef __OS400__
    if (is_symlink_path(path)) {
        return 0;
    }
#endif
    fp = fopen(path, "a");
    if (fp == NULL) {
        return 0;
    }
    wok = (fprintf(fp, "PJOB=%s\n", qjob) >= 0 && fflush(fp) == 0 &&
           !ferror(fp));
    cok = (fclose(fp) == 0);
    return (wok && cok);
}

static int load_pjob_log_file(const char *path, struct pjob_list *pl)
{
    FILE *fp;
    char line[128];
    int saw_nul = 0;
    int saw_trunc = 0;

    pjob_free(pl);
    pjob_init(pl);
    if (path == NULL || path[0] == '\0') {
        return 0;
    }
    fp = fopen(path, "r");
    if (fp == NULL) {
        return 0;
    }
    while (read_line_no_nul(fp, line, sizeof(line), &saw_nul, &saw_trunc)) {
        char clean[128];
        if (saw_nul || saw_trunc ||
            !copy_trim_exact(line, strlen(line), clean, sizeof(clean))) {
            fclose(fp);
            pjob_free(pl);
            return 0;
        }
        if (clean[0] == '\0') {
            continue;
        }
        if (strncmp(clean, "PJOB=", 5) != 0 ||
            !pjob_add(pl, clean + 5)) {
            fclose(fp);
            pjob_free(pl);
            return 0;
        }
    }
    if (ferror(fp)) {
        fclose(fp);
        pjob_free(pl);
        return 0;
    }
    fclose(fp);
    return 1;
}

static int write_pjob_log_file(const char *path, const struct pjob_list *pl)
{
    FILE *fp;
    size_t i;
    int wok = 1;
    int cok;

    if (path == NULL || path[0] == '\0') {
        return 0;
    }
#ifndef __OS400__
    if (is_symlink_path(path)) {
        return 0;
    }
#endif
    fp = fopen(path, "w");
    if (fp == NULL) {
        return 0;
    }
    for (i = 0; i < pl->count; i++) {
        if (fprintf(fp, "PJOB=%s\n", pl->items[i]) < 0) {
            wok = 0;
            break;
        }
    }
    if (fflush(fp) == EOF || ferror(fp)) {
        wok = 0;
    }
    cok = (fclose(fp) == 0);
    return (wok && cok);
}

static int resolve_bmwrkt_path(const struct pool_args *args,
                               const char *mbr, const char *arg_path,
                               char *out_path, size_t out_sz)
{
    char expected[64];

    if (out_path == NULL || out_sz < 32) {
        return 0;
    }
    out_path[0] = '\0';
#ifdef __OS400__
    if (args->pool_sbslib[0] == '\0' || mbr == NULL || !is_valid_obj10(mbr)) {
        return 0;
    }
    sprintf(expected, "%s/BMWRKT(%s)", args->pool_sbslib, mbr);
    if (arg_path != NULL && arg_path[0] != '\0' &&
        !str_eq_upper(arg_path, expected)) {
        return 0;
    }
    if (strlen(expected) >= out_sz) {
        return 0;
    }
    strcpy(out_path, expected);
    return 1;
#else
    if (arg_path == NULL || arg_path[0] == '\0' ||
        strlen(arg_path) >= out_sz) {
        return 0;
    }
    if (mbr != NULL && mbr[0] != '\0' && strchr(arg_path, '(') != NULL) {
        if (args->pool_sbslib[0] == '\0' || !is_valid_obj10(mbr)) {
            return 0;
        }
        sprintf(expected, "%s/BMWRKT(%s)", args->pool_sbslib, mbr);
        if (!str_eq_upper(arg_path, expected)) {
            return 0;
        }
    }
    if (is_symlink_path(arg_path)) {
        return 0;
    }
    strcpy(out_path, arg_path);
    return 1;
#endif
}

static int verify_pjob_log_complete_ex(const struct pjob_list *pl,
                                       unsigned long expect_count,
                                       const char *run_tag,
                                       const char *unres_jname,
                                       int *recovered_unres)
{
    unsigned char *seen;
    unsigned long target_cnt;
    size_t i;
    int ok = 1;
    int matched_extra = 0;

    if (recovered_unres != NULL) {
        *recovered_unres = 0;
    }
    if (pl == NULL || pl->count == 0 ||
        run_tag == NULL || run_tag[0] == '\0' ||
        expect_count > 32767UL) {
        return 0;
    }
    if ((unsigned long)pl->count == expect_count) {
        if (expect_count == 0UL) {
            return 0;
        }
        target_cnt = expect_count;
    } else if (unres_jname != NULL && unres_jname[0] != '\0' &&
               strcmp(unres_jname, "NONE") != 0 &&
               expect_count < 32767UL &&
               (unsigned long)pl->count == expect_count + 1UL) {
        target_cnt = expect_count + 1UL;
    } else {
        return 0;
    }
    seen = (unsigned char *)calloc((size_t)target_cnt, 1);
    if (seen == NULL) {
        return 0;
    }
    for (i = 0; i < pl->count; i++) {
        const char *sl = strrchr(pl->items[i], '/');
        unsigned long idx = 0UL;
        if (sl == NULL || strlen(sl + 1) != 10 || sl[1] != 'B' ||
            strncmp(sl + 2, run_tag, 4) != 0 ||
            !parse_u32_dec(sl + 6, &idx) ||
            idx < 1UL || idx > target_cnt || seen[idx - 1]) {
            ok = 0;
            break;
        }
        seen[idx - 1] = 1;
        if (target_cnt == expect_count + 1UL && idx == target_cnt &&
            str_eq_upper(sl + 1, unres_jname)) {
            matched_extra = 1;
        }
    }
    if (ok) {
        for (i = 0; i < (size_t)target_cnt; i++) {
            if (!seen[i]) {
                ok = 0;
                break;
            }
        }
    }
    free(seen);
    if (!ok) {
        return 0;
    }
    if (target_cnt == expect_count + 1UL) {
        if (!matched_extra) {
            return 0;
        }
        if (recovered_unres != NULL) {
            *recovered_unres = 1;
        }
    }
    return 1;
}

static int verify_pjob_log_complete(const struct pjob_list *pl,
                                    unsigned long expect_count,
                                    const char *run_tag)
{
    if (expect_count == 0UL || run_tag == NULL || run_tag[0] == '\0') {
        return 0;
    }
    return verify_pjob_log_complete_ex(pl, expect_count, run_tag, NULL, NULL);
}

static int print_one_wrk_file(FILE *out, const struct pool_args *args,
                              unsigned long wrk_idx, const char *wrk_path,
                              const char *exp_qjob,
                              const struct mbrd0100_info *wrk_mbrd)
{
    FILE *wfp = NULL;
    int file_opened = 0;
    char wjob[40];
    char wname[24];
    char wpool[24];
    char wsbs[24];
    char wsbslib[24];
    char wrout[40];
    char wpkb[32];
    char wact[24];
    char wvst[24];
    unsigned long parsed_pid = 0UL;
    u64_t parsed_pkb;
    unsigned long parsed_act = 0UL;
    int seen_ver = 0;
    int seen_job = 0;
    int seen_wname = 0;
    int job_unavail = 0;
    int pool_unavail = 0;
    int seen_pool = 0;
    int seen_sbs = 0;
    int seen_sbslib = 0;
    int seen_rout = 0;
    int seen_pkb = 0;
    int seen_act = 0;
    int seen_vst = 0;
    int pkb_unavail = 0;
    int act_unavail = 0;
    int seen_end = 0;
    int bad_rec = 0;
    int wrk_err = 0;
    int job_match = 1;
    int is_verified;
    int is_jobi_unavail;
    int sbs_ok;
    int cond_ok;

    strcpy(wjob, "UNAVAILABLE");
    wname[0] = '\0';
    strcpy(wpool, "UNAVAILABLE");
    strcpy(wsbs, "UNAVAILABLE");
    strcpy(wsbslib, "UNAVAILABLE");
    strcpy(wrout, "UNAVAILABLE");
    strcpy(wpkb, "UNAVAILABLE");
    strcpy(wact, "UNAVAILABLE");
    strcpy(wvst, "UNAVAILABLE");
    parsed_pkb = u64_zero();

    if (wrk_path != NULL && wrk_path[0] != '\0') {
#ifdef __OS400__
        int wrk_ovr_ok = 0;
        if (args->pool_sbslib[0] != '\0') {
            char pfx[32];
            size_t plen;
            size_t wlen;
            sprintf(pfx, "%s/BMWRKW(", args->pool_sbslib);
            plen = strlen(pfx);
            wlen = strlen(wrk_path);
            if (wlen > plen + 1 && wlen - plen - 1 <= 10 &&
                str_starts_upper(wrk_path, pfx) &&
                wrk_path[wlen - 1] == ')') {
                char wmb[12];
                size_t mlen = wlen - plen - 1;
                memcpy(wmb, wrk_path + plen, mlen);
                wmb[mlen] = '\0';
                wrk_ovr_ok = verify_os400_mbr_no_ovr("BMWRKW",
                                                     args->pool_sbslib,
                                                     wmb, 0);
            }
        }
        if (wrk_ovr_ok) {
            wfp = fopen(wrk_path, "r");
        }
#else
        wfp = fopen(wrk_path, "r");
#endif
        if (wfp != NULL) {
            char wln[256];
            int w_nul = 0;
            int w_tr = 0;
            file_opened = 1;
            while (read_line_no_nul(wfp, wln, sizeof(wln), &w_nul, &w_tr)) {
                char cl[256];
                char *eq;
                if (w_nul || w_tr ||
                    !copy_trim_exact(wln, strlen(wln), cl, sizeof(cl))) {
                    bad_rec = 1;
                    continue;
                }
                if (cl[0] == '\0') {
                    continue;
                }
                if (seen_end) {
                    bad_rec = 1;
                    continue;
                }
                eq = strchr(cl, '=');
                if (eq == NULL || eq == cl) {
                    continue;
                }
                *eq = '\0';
                if (strcmp(cl, "BENCH_VER") == 0) {
                    if (seen_ver || strcmp(eq + 1, "1.0") != 0) {
                        bad_rec = 1;
                    } else {
                        seen_ver = 1;
                    }
                } else if (strcmp(cl, "WORKER_NAME") == 0) {
                    if (seen_wname ||
                        !copy_trim_exact(eq + 1, strlen(eq + 1),
                                         wname, sizeof(wname)) ||
                        !is_valid_obj10(wname)) {
                        bad_rec = 1;
                    } else {
                        seen_wname = 1;
                    }
                } else if (strcmp(cl, "WORKER_JOB") == 0) {
                    if (seen_job ||
                        !copy_trim_exact(eq + 1, strlen(eq + 1),
                                         wjob, sizeof(wjob))) {
                        bad_rec = 1;
                    } else if (args->allow_failed &&
                               strcmp(wjob, "UNAVAILABLE") == 0) {
                        seen_job = 1;
                        job_unavail = 1;
                    } else if (!is_valid_qual_job(wjob)) {
                        bad_rec = 1;
                    } else {
                        seen_job = 1;
                    }
                } else if (strcmp(cl, "WORKER_SYS_POOL_ID") == 0) {
                    unsigned long pid = 0UL;
                    if (seen_pool ||
                        !copy_trim_exact(eq + 1, strlen(eq + 1),
                                         wpool, sizeof(wpool))) {
                        bad_rec = 1;
                    } else if (args->allow_failed &&
                               strcmp(wpool, "UNAVAILABLE") == 0) {
                        seen_pool = 1;
                        pool_unavail = 1;
                    } else if (!parse_u32_dec(wpool, &pid) || pid == 0UL) {
                        bad_rec = 1;
                    } else {
                        parsed_pid = pid;
                        seen_pool = 1;
                    }
                } else if (strcmp(cl, "POOL_SBS") == 0) {
                    if (seen_sbs ||
                        !copy_trim_exact(eq + 1, strlen(eq + 1),
                                         wsbs, sizeof(wsbs)) ||
                        wsbs[0] == '\0') {
                        bad_rec = 1;
                    } else {
                        seen_sbs = 1;
                    }
                } else if (strcmp(cl, "POOL_SBSLIB") == 0) {
                    if (seen_sbslib ||
                        !copy_trim_exact(eq + 1, strlen(eq + 1),
                                         wsbslib, sizeof(wsbslib)) ||
                        wsbslib[0] == '\0') {
                        bad_rec = 1;
                    } else {
                        seen_sbslib = 1;
                    }
                } else if (strcmp(cl, "POOL_GRANT_KB") == 0) {
                    u64_t tmp_kb;
                    if (seen_pkb ||
                        !copy_trim_exact(eq + 1, strlen(eq + 1),
                                         wpkb, sizeof(wpkb))) {
                        bad_rec = 1;
                    } else if (args->allow_failed &&
                               strcmp(wpkb, "UNAVAILABLE") == 0) {
                        seen_pkb = 1;
                        pkb_unavail = 1;
                    } else if (!parse_u64_dec(wpkb, &tmp_kb)) {
                        bad_rec = 1;
                    } else {
                        parsed_pkb = tmp_kb;
                        seen_pkb = 1;
                    }
                } else if (strcmp(cl, "ACTLVL_GRANT") == 0) {
                    unsigned long tmp_act = 0UL;
                    if (seen_act ||
                        !copy_trim_exact(eq + 1, strlen(eq + 1),
                                         wact, sizeof(wact))) {
                        bad_rec = 1;
                    } else if (args->allow_failed &&
                               strcmp(wact, "UNAVAILABLE") == 0) {
                        seen_act = 1;
                        act_unavail = 1;
                    } else if (!parse_u32_dec(wact, &tmp_act)) {
                        bad_rec = 1;
                    } else {
                        parsed_act = tmp_act;
                        seen_act = 1;
                    }
                } else if (strcmp(cl, "VERIFY_STATUS") == 0) {
                    if (seen_vst ||
                        !copy_trim_exact(eq + 1, strlen(eq + 1),
                                         wvst, sizeof(wvst))) {
                        bad_rec = 1;
                    } else if (strcmp(wvst, "VERIFIED") == 0 ||
                               strcmp(wvst, "CLAMPED") == 0 ||
                               strcmp(wvst, "DEGRADED") == 0 ||
                               strcmp(wvst, "INDETERMINATE") == 0 ||
                               (args->allow_failed &&
                                strcmp(wvst, "FAILED") == 0)) {
                        seen_vst = 1;
                    } else {
                        bad_rec = 1;
                    }
                } else if (strcmp(cl, "ROUTING_STATUS") == 0) {
                    if (seen_rout ||
                        !copy_trim_exact(eq + 1, strlen(eq + 1),
                                         wrout, sizeof(wrout))) {
                        bad_rec = 1;
                    } else if (strcmp(wrout, "VERIFIED_PRIVATE_POOL") == 0) {
                        seen_rout = 1;
                    } else if (args->allow_failed &&
                               is_known_worker_fail_status(wrout)) {
                        seen_rout = 1;
                    } else {
                        bad_rec = 1;
                    }
                } else if (strcmp(cl, "BMPOOL_END") == 0) {
                    if (seen_end || strcmp(eq + 1, "1") != 0) {
                        bad_rec = 1;
                    } else {
                        seen_end = 1;
                    }
                }
            }
            if (ferror(wfp)) {
                wrk_err = 1;
            }
            fclose(wfp);
            if (seen_rout && seen_pool &&
                strcmp(wrout, "VERIFIED_PRIVATE_POOL") == 0 &&
                parsed_pid <= 2UL) {
                bad_rec = 1;
            }
        }
    }
    if (args->allow_failed && file_opened && !wrk_err && !bad_rec &&
        !seen_end && exp_qjob != NULL && exp_qjob[0] != '\0' &&
        verify_wrkw_mbr_text(wrk_mbrd, args->pool_sbslib, args->pool_sbs,
                             exp_qjob)) {
        int no_conflict = 1;
        const char *sl = strrchr(exp_qjob, '/');
        if (seen_job && !job_unavail && !str_eq_upper(wjob, exp_qjob)) {
            no_conflict = 0;
        }
        if (seen_wname && (sl == NULL || !str_eq_upper(wname, sl + 1))) {
            no_conflict = 0;
        }
        if (no_conflict) {
            emit_out(out, "WORKER_%lu_JOB=%s\n", wrk_idx, exp_qjob);
            emit_out(out, "WORKER_%lu_POOL_ID=%s\n", wrk_idx, wpool);
            emit_out(out, "WORKER_%lu_SBS=%s\n", wrk_idx, wsbs);
            emit_out(out, "WORKER_%lu_SBSLIB=%s\n", wrk_idx, wsbslib);
            emit_out(out, "WORKER_%lu_POOL_KB=%s\n", wrk_idx, wpkb);
            emit_out(out, "WORKER_%lu_ACTLVL=%s\n", wrk_idx, wact);
            emit_out(out, "WORKER_%lu_VERIFY_STATUS=FAILED\n", wrk_idx);
            emit_out(out, "WORKER_%lu_ROUTING=INCOMPLETE_WORKER_RECORD\n",
                    wrk_idx);
            return 0;
        }
    }
    is_jobi_unavail = (args->allow_failed && seen_rout &&
                       strcmp(wrout, "JOBI0150_UNAVAILABLE") == 0);
    if (is_jobi_unavail) {
        if (exp_qjob != NULL && exp_qjob[0] != '\0') {
            const char *sl = strrchr(exp_qjob, '/');
            if (!seen_wname || sl == NULL || !str_eq_upper(sl + 1, wname)) {
                job_match = 0;
            }
        } else if (!seen_wname) {
            job_match = 0;
        }
    } else if (exp_qjob != NULL && exp_qjob[0] != '\0' &&
               !str_eq_upper(wjob, exp_qjob)) {
        job_match = 0;
    }
    emit_out(out, "WORKER_%lu_JOB=%s\n", wrk_idx, wjob);
    emit_out(out, "WORKER_%lu_POOL_ID=%s\n", wrk_idx, wpool);
    emit_out(out, "WORKER_%lu_SBS=%s\n", wrk_idx, wsbs);
    emit_out(out, "WORKER_%lu_SBSLIB=%s\n", wrk_idx, wsbslib);
    emit_out(out, "WORKER_%lu_POOL_KB=%s\n", wrk_idx, wpkb);
    emit_out(out, "WORKER_%lu_ACTLVL=%s\n", wrk_idx, wact);
    emit_out(out, "WORKER_%lu_VERIFY_STATUS=%s\n", wrk_idx, wvst);
    emit_out(out, "WORKER_%lu_ROUTING=%s\n", wrk_idx, wrout);
    if (is_jobi_unavail) {
        return (!wrk_err && !bad_rec && job_match && seen_ver && seen_job &&
                job_unavail && (!seen_pool || pool_unavail) &&
                seen_wname && seen_vst && strcmp(wvst, "FAILED") == 0 &&
                seen_rout && seen_end)
               ? 0 : EXIT_FAILURE;
    }
    is_verified = (seen_rout && strcmp(wrout, "VERIFIED_PRIVATE_POOL") == 0);
    sbs_ok = is_verified
             ? (seen_sbs && seen_sbslib &&
                args->pool_sbs[0] != '\0' &&
                args->pool_sbslib[0] != '\0' &&
                str_eq_upper(wsbs, args->pool_sbs) &&
                str_eq_upper(wsbslib, args->pool_sbslib))
             : 1;
    if (is_verified) {
        if (args->allow_failed && seen_vst && strcmp(wvst, "FAILED") == 0) {
            cond_ok = (seen_pkb && seen_act);
        } else {
            cond_ok = (seen_pkb && !pkb_unavail && !u64_is_zero(parsed_pkb) &&
                       seen_act && !act_unavail && parsed_act > 0UL &&
                       seen_vst && strcmp(wvst, "FAILED") != 0);
        }
    } else {
        cond_ok = (args->allow_failed && seen_vst &&
                   strcmp(wvst, "FAILED") == 0);
    }
    return (!wrk_err && !bad_rec && !job_unavail && !pool_unavail &&
            job_match && seen_ver && seen_job &&
            seen_pool && sbs_ok && cond_ok && seen_rout && seen_end)
           ? 0 : EXIT_FAILURE;
}

int main(int argc, char *argv[])
{
    struct pool_args args;
    struct rel_bounds rb;
    struct ssts0300_info s3;
    struct sbsi0100_info sbs;
    struct jobi0150_info job;
    struct objd0200_info objd;
    struct objd0200_info objd_jobd;
    struct objd0200_info objd_jobq;
    struct objd0200_info objd_cls;
    struct mbrd0100_info mbrd;
    struct mbrd0100_info wrk_mbrd;
    struct usra0100_info usra;
    struct jobq0100_info jobq;
    struct own_record own;
    unsigned char *raw_buf = NULL;
    size_t buf_sz = 0;
    FILE *out = stdout;
    int close_out = 0;
    int exit_rc = 0;
    int need_sv = 0;
    int need_s3 = 0;
    int need_sbs = 0;
    int need_job = 0;
    int need_job2 = 0;
    int need_obj = 0;
    int need_mbrd = 0;
    int need_usra = 0;
    int need_jobq = 0;
#ifndef __OS400__
    size_t raw_len = 0;
#endif

    if (CHAR_BIT != 8 || sizeof(unsigned long) < 4) {
        fprintf(stderr, "BMPOOL ERROR: UNSUPPORTED WORD SIZE\n");
        return fail_exit();
    }

    if (!parse_args(argc, argv, &args)) {
        return fail_exit();
    }

    /* Validate release profile BEFORE opening output or dispatching action! */
    resolve_release_bounds(args.release, &rb);
    if (args.release_invalid || !rb.valid ||
        (args.action == ACT_SUBMIT_WORKER &&
         !is_supported_worker_release(args.release))) {
        if (args.action == ACT_SUBMIT_WORKER) {
            FILE *pre_out = args.quiet ? NULL : stdout;
            emit_out(pre_out, "BENCH_VER=1.0\n");
            emit_out(pre_out, "ACTION=SUBMIT_WORKER\n");
            emit_out(pre_out, "SUBMIT_STAGE=PRE_SUBMIT\n");
            emit_out(pre_out, "SUBMIT_STATUS=PRE_SUBMIT_FAILED\n");
            emit_out(pre_out, "REJECT_REASON=UNSUPPORTED_RELEASE\n");
            emit_out(pre_out, "BMPOOL_END=1\n");
            return fail_exit();
        }
        fprintf(stderr, "BMPOOL ERROR: UNSUPPORTED_RELEASE\n");
        return fail_exit();
    }

    /* Reject conflicting RTAG_MBR / PJOB_MBR parameters per action! */
    if ((args.action == ACT_CHECK_RTAG || args.action == ACT_WRITE_RTAG) &&
        args.pjob_mbr[0] != '\0') {
        fprintf(stderr, "BMPOOL ERROR: CONFLICTING PJOB_MBR ON RTAG ACTION\n");
        return fail_exit();
    }
    if ((args.action == ACT_OWN_READ || args.action == ACT_APPEND_PJOB ||
         args.action == ACT_LOAD_PJOB_LOG ||
         args.action == ACT_SYNC_PJOB_LOG || args.action == ACT_CHECK_PLOG ||
         args.action == ACT_PRINT_WRK || args.action == ACT_PRINT_WRK_ALL ||
         args.action == ACT_CHECK_JOB_END ||
         args.action == ACT_SUBMIT_WORKER) && args.rtag_mbr[0] != '\0') {
        fprintf(stderr, "BMPOOL ERROR: CONFLICTING RTAG_MBR ON PJOB ACTION\n");
        return fail_exit();
    }

    if (args.sbs_entries_file[0] != '\0') {
#ifdef __OS400__
        if (!str_starts_upper(args.sbs_entries_file, "QTEMP/") ||
            !is_valid_obj10(args.sbs_entries_file + 6)) {
            args.sbs_entries_err = 1;
        } else {
            unsigned char qmbuf[MBRD0100_BUF_SZ];
            struct mbrd0100_info qm_info;
            char qerr[16];
            char qepath[48];
            const char *qef = args.sbs_entries_file + 6;
            memset(qmbuf, 0, sizeof(qmbuf));
            memset(&qm_info, 0, sizeof(qm_info));
            qm_info.status = LAY_UNAVAIL;
            qerr[0] = '\0';
            if (!call_os400_qusrmbrd_ovr(qef, "QTEMP", "*FIRST", '1',
                                         qmbuf, (int)sizeof(qmbuf),
                                         qerr, sizeof(qerr))) {
                args.sbs_entries_err = 1;
            } else {
                decode_mbrd0100(qmbuf, sizeof(qmbuf), &qm_info);
                if (!mbrd_matches_target(&qm_info, qef, "QTEMP", qef)) {
                    args.sbs_entries_err = 1;
                } else {
                    sprintf(qepath, "QTEMP/%s(%s)", qef, qef);
                    load_sbs_entries_file(qepath, &args);
                }
            }
        }
#else
        load_sbs_entries_file(args.sbs_entries_file, &args);
#endif
    }

    if ((args.action == ACT_SUBMIT_WORKER || args.action == ACT_OWN_SAVE) &&
        args.out_file[0] != '\0') {
        fprintf(stderr, "BMPOOL ERROR: OUT_FILE NOT ALLOWED ON THIS ACTION\n");
        return fail_exit();
    }
    if (args.out_file[0] != '\0') {
        char out_eff_bak[OWN_BAK_PATH_SZ];
        int has_eff_bak = 0;
#ifdef __OS400__
        if (!is_allowed_os400_out_file(&args)) {
            fprintf(stderr, "BMPOOL ERROR: OUT_FILE DESTINATION NOT ALLOWED\n");
            return fail_exit();
        }
#endif
        if (args.own_file[0] != '\0' || args.own_bak[0] != '\0') {
            has_eff_bak = resolve_eff_bak_path(&args, 0, out_eff_bak,
                                               sizeof(out_eff_bak));
            if (!has_eff_bak) {
                fprintf(stderr, "BMPOOL ERROR: INVALID BACKUP PATH\n");
                return fail_exit();
            }
        }
#ifndef __OS400__
        if (is_symlink_path(args.out_file) ||
            is_symlink_path(args.own_file) ||
            is_symlink_path(args.own_bak) ||
            (has_eff_bak && is_symlink_path(out_eff_bak)) ||
            is_symlink_path(args.pjob_log)) {
            fprintf(stderr, "BMPOOL ERROR: SYMLINK PATH NOT ALLOWED\n");
            return fail_exit();
        }
#endif
        if (paths_alias(args.out_file, args.own_file) ||
            paths_alias(args.out_file, args.own_bak) ||
            (has_eff_bak && paths_alias(args.out_file, out_eff_bak)) ||
            paths_alias(args.out_file, args.pjob_log)) {
            fprintf(stderr, "BMPOOL ERROR: OUT_FILE ALIASES PROTECTED FILE\n");
            return fail_exit();
        }
    }

    if (args.out_file[0] != '\0') {
        out = fopen(args.out_file, "w");
        if (out == NULL) {
            fprintf(stderr, "BMPOOL ERROR: CANNOT OPEN OUT_FILE\n");
            return fail_exit();
        }
        close_out = 1;
    } else if (args.quiet) {
        out = NULL;
    }

    memset(&s3, 0, sizeof(s3));
    memset(&sbs, 0, sizeof(sbs));
    memset(&job, 0, sizeof(job));
    memset(&objd, 0, sizeof(objd));
    memset(&objd_jobd, 0, sizeof(objd_jobd));
    memset(&objd_jobq, 0, sizeof(objd_jobq));
    memset(&objd_cls, 0, sizeof(objd_cls));
    memset(&mbrd, 0, sizeof(mbrd));
    own_init(&own);
    s3.status = LAY_UNAVAIL;
    sbs.status = LAY_UNAVAIL;
    job.status = LAY_UNAVAIL;
    objd.status = LAY_UNAVAIL;
    objd_jobd.status = LAY_UNAVAIL;
    objd_jobq.status = LAY_UNAVAIL;
    objd_cls.status = LAY_UNAVAIL;
    mbrd.status = LAY_UNAVAIL;
    memset(&wrk_mbrd, 0, sizeof(wrk_mbrd));
    wrk_mbrd.status = LAY_UNAVAIL;
    memset(&usra, 0, sizeof(usra));
    usra.status = LAY_UNAVAIL;
    memset(&jobq, 0, sizeof(jobq));
    jobq.status = LAY_UNAVAIL;

    need_sv = (args.action == ACT_PLAN || args.action == ACT_PREPARE ||
               args.action == ACT_VERIFY_ALLOC ||
               args.action == ACT_VERIFY_WORKER);
    need_s3 = need_sv;
    need_sbs = (args.action == ACT_INSPECT_SBS ||
                args.action == ACT_CHECK_STOP_ID ||
                args.action == ACT_CHECK_INACTIVE ||
                (args.action == ACT_PREPARE && args.sbs_exists));
    need_job = (args.action == ACT_VERIFY_WORKER);
    need_job2 = (args.action == ACT_CHECK_JOB_END);
    need_obj = (args.action == ACT_VERIFY_OBJ ||
                args.action == ACT_VERIFY_PF ||
                args.action == ACT_VERIFY_LOCK ||
                (args.action == ACT_OWN_SAVE && args.capture_obj) ||
                (args.action == ACT_PREPARE && args.sbs_exists));
    need_mbrd = (args.action == ACT_CHECK_RTAG ||
                 args.action == ACT_WRITE_RTAG ||
                 args.action == ACT_CHECK_PLOG ||
                 args.action == ACT_APPEND_PJOB ||
                 args.action == ACT_LOAD_PJOB_LOG ||
                 args.action == ACT_SYNC_PJOB_LOG ||
                 args.action == ACT_PRINT_WRK_ALL ||
                 (args.action == ACT_PRINT_WRK && args.allow_failed &&
                  args.wrk_mbr[0] != '\0') ||
                 (args.pjob_log[0] != '\0' &&
                  (args.action == ACT_SUBMIT_WORKER ||
                   args.action == ACT_OWN_SAVE ||
                   args.action == ACT_CHECK_JOB_END ||
                   args.action == ACT_PRINT_WRK ||
                   args.action == ACT_OWN_READ)));
    need_usra = (args.action == ACT_VERIFY_PF ||
                 args.action == ACT_VERIFY_LOCK);
    need_jobq = (args.action == ACT_PREPARE && args.sbs_exists);

    if (need_sv || need_s3 || need_sbs || need_job || need_job2 ||
        need_obj || need_usra || need_jobq) {
#ifdef __OS400__
        buf_sz = need_s3 ? SSTS0300_BUF_SZ : SBSI0100_BUF_SZ;
#else
        buf_sz = MAX_FIXTURE_SZ;
#endif
        raw_buf = (unsigned char *)malloc(buf_sz);
        if (raw_buf == NULL) {
            if (close_out) {
                (void)fclose(out);
            }
            fprintf(stderr, "BMPOOL ERROR: OUT OF MEMORY\n");
            return fail_exit();
        }
    }

    if (need_sv) {
#ifdef __OS400__
        if (call_os400_qwcrsval(&args.sv)) {
            args.sv.status = LAY_OK;
        } else {
            args.sv.status = LAY_FAILED;
        }
#else
        if (args.sysval_file[0] != '\0') {
            if (load_fixture_file(args.sysval_file, raw_buf, buf_sz,
                                  &raw_len) &&
                decode_qwcrsval(raw_buf, raw_len, &args.sv, SRC_QWCRSVAL)) {
                args.sv.status = LAY_OK;
            } else {
                args.sv.status = LAY_FAILED;
            }
        } else if (args.sv_from_param) {
            args.sv.status = LAY_OK;
        }
#endif
    }

    if (need_job) {
#ifdef __OS400__
        memset(raw_buf, 0, JOBI0150_BUF_SZ);
        if (call_os400_qusrjobi("JOBI0150", NULL, raw_buf, JOBI0150_BUF_SZ,
                                job.err_id, sizeof(job.err_id))) {
            decode_jobi0150(raw_buf, JOBI0150_BUF_SZ, &job);
        } else {
            job.status = LAY_FAILED;
        }
#else
        if (args.jobi0150_err[0] != '\0') {
            job.status = LAY_FAILED;
            copy_trim_exact(args.jobi0150_err, strlen(args.jobi0150_err),
                            job.err_id, sizeof(job.err_id));
        } else if (args.jobi0150_file[0] != '\0') {
            if (load_fixture_file(args.jobi0150_file, raw_buf, buf_sz,
                                  &raw_len)) {
                decode_jobi0150(raw_buf, raw_len, &job);
            } else {
                job.status = LAY_FAILED;
                strcpy(job.err_id, "READ_ERR");
            }
        }
#endif
    }

    if (need_job2) {
#ifdef __OS400__
        memset(raw_buf, 0, JOBI0150_BUF_SZ);
        if (call_os400_qusrjobi("JOBI0200", args.qual_job, raw_buf,
                                JOBI0150_BUF_SZ,
                                job.err_id, sizeof(job.err_id))) {
            decode_jobi0200(raw_buf, JOBI0150_BUF_SZ, &job);
        } else {
            job.status = LAY_FAILED;
        }
#else
        if (args.jobi0200_err[0] != '\0') {
            job.status = LAY_FAILED;
            copy_trim_exact(args.jobi0200_err, strlen(args.jobi0200_err),
                            job.err_id, sizeof(job.err_id));
        } else if (args.jobi0200_file[0] != '\0') {
            if (load_fixture_file(args.jobi0200_file, raw_buf, buf_sz,
                                  &raw_len)) {
                decode_jobi0200(raw_buf, raw_len, &job);
            } else {
                job.status = LAY_FAILED;
                strcpy(job.err_id, "READ_ERR");
            }
        }
#endif
    }

    if (need_s3) {
        unsigned long want_id = (need_job && job.status == LAY_OK)
                                ? job.sys_pool_id : 0UL;
#ifdef __OS400__
        memset(raw_buf, 0, SSTS0300_BUF_SZ);
        if (call_os400_qwcrssts(raw_buf, SSTS0300_BUF_SZ,
                                s3.err_id, sizeof(s3.err_id))) {
            decode_ssts0300(raw_buf, SSTS0300_BUF_SZ, want_id,
                            args.pool_sbs, args.pool_sbslib, &s3);
        } else {
            s3.status = LAY_FAILED;
        }
#else
        if (args.ssts0300_err[0] != '\0') {
            s3.status = LAY_FAILED;
            copy_trim_exact(args.ssts0300_err, strlen(args.ssts0300_err),
                            s3.err_id, sizeof(s3.err_id));
        } else if (args.ssts0300_file[0] != '\0') {
            if (load_fixture_file(args.ssts0300_file, raw_buf, buf_sz,
                                  &raw_len)) {
                decode_ssts0300(raw_buf, raw_len, want_id,
                                args.pool_sbs, args.pool_sbslib, &s3);
            } else {
                s3.status = LAY_FAILED;
                strcpy(s3.err_id, "READ_ERR");
            }
        }
#endif
    }

    if (need_sbs) {
#ifdef __OS400__
        if (args.pool_sbs[0] != '\0' && args.pool_sbslib[0] != '\0') {
            memset(raw_buf, 0, SBSI0100_BUF_SZ);
            if (call_os400_qwdrsbsd(args.pool_sbs, args.pool_sbslib,
                                    raw_buf, SBSI0100_BUF_SZ,
                                    sbs.err_id, sizeof(sbs.err_id))) {
                decode_sbsi0100(raw_buf, SBSI0100_BUF_SZ,
                                rb.sbsi_has_units, &sbs);
            } else {
                sbs.status = LAY_FAILED;
            }
        }
#else
        if (args.sbsi0100_err[0] != '\0') {
            sbs.status = LAY_FAILED;
            copy_trim_exact(args.sbsi0100_err, strlen(args.sbsi0100_err),
                            sbs.err_id, sizeof(sbs.err_id));
        } else if (args.sbsi0100_file[0] != '\0') {
            if (load_fixture_file(args.sbsi0100_file, raw_buf, buf_sz,
                                  &raw_len)) {
                decode_sbsi0100(raw_buf, raw_len, rb.sbsi_has_units, &sbs);
            } else {
                sbs.status = LAY_FAILED;
                strcpy(sbs.err_id, "READ_ERR");
            }
        }
#endif
    }

    if (need_obj) {
        const char *qtype = (args.action == ACT_PREPARE)
                            ? "*SBSD"
                            : ((args.action == ACT_VERIFY_PF)
                               ? "*FILE"
                               : ((args.action == ACT_VERIFY_LOCK)
                                  ? "*DTAARA" : args.obj_type));
        const char *qobj = (args.action == ACT_VERIFY_PF)
                           ? args.pf_name
                           : ((args.action == ACT_VERIFY_LOCK)
                              ? "BMLOCK" : args.pool_sbs);
#ifdef __OS400__
        if (qobj[0] != '\0' && args.pool_sbslib[0] != '\0' &&
            qtype[0] != '\0') {
            memset(raw_buf, 0, OBJD0200_BUF_SZ);
            if (call_os400_qusrobjd(qobj, args.pool_sbslib,
                                    qtype, raw_buf, OBJD0200_BUF_SZ,
                                    objd.err_id, sizeof(objd.err_id))) {
                decode_objd0200(raw_buf, OBJD0200_BUF_SZ, &objd);
            } else {
                objd.status = LAY_FAILED;
            }
        }
#else
        (void)qtype;
        (void)qobj;
        if (args.objd0200_err[0] != '\0') {
            objd.status = LAY_FAILED;
            copy_trim_exact(args.objd0200_err, strlen(args.objd0200_err),
                            objd.err_id, sizeof(objd.err_id));
        } else if (args.objd0200_file[0] != '\0') {
            if (load_fixture_file(args.objd0200_file, raw_buf, buf_sz,
                                  &raw_len)) {
                decode_objd0200(raw_buf, raw_len, &objd);
            } else {
                objd.status = LAY_FAILED;
                strcpy(objd.err_id, "READ_ERR");
            }
        }
#endif
        if (args.action == ACT_PREPARE && args.sbs_exists) {
#ifdef __OS400__
            memset(raw_buf, 0, OBJD0200_BUF_SZ);
            if (call_os400_qusrobjd(args.pool_sbs, args.pool_sbslib, "*JOBD",
                                    raw_buf, OBJD0200_BUF_SZ,
                                    objd_jobd.err_id,
                                    sizeof(objd_jobd.err_id))) {
                decode_objd0200(raw_buf, OBJD0200_BUF_SZ, &objd_jobd);
            } else {
                objd_jobd.status = LAY_FAILED;
            }
            memset(raw_buf, 0, OBJD0200_BUF_SZ);
            if (call_os400_qusrobjd(args.pool_sbs, args.pool_sbslib, "*JOBQ",
                                    raw_buf, OBJD0200_BUF_SZ,
                                    objd_jobq.err_id,
                                    sizeof(objd_jobq.err_id))) {
                decode_objd0200(raw_buf, OBJD0200_BUF_SZ, &objd_jobq);
            } else {
                objd_jobq.status = LAY_FAILED;
            }
            memset(raw_buf, 0, OBJD0200_BUF_SZ);
            if (call_os400_qusrobjd(args.pool_sbs, args.pool_sbslib, "*CLS",
                                    raw_buf, OBJD0200_BUF_SZ,
                                    objd_cls.err_id,
                                    sizeof(objd_cls.err_id))) {
                decode_objd0200(raw_buf, OBJD0200_BUF_SZ, &objd_cls);
            } else {
                objd_cls.status = LAY_FAILED;
            }
#else
            if (args.objd_jobd_file[0] != '\0' &&
                load_fixture_file(args.objd_jobd_file, raw_buf, buf_sz,
                                  &raw_len)) {
                decode_objd0200(raw_buf, raw_len, &objd_jobd);
            }
            if (args.objd_jobq_file[0] != '\0' &&
                load_fixture_file(args.objd_jobq_file, raw_buf, buf_sz,
                                  &raw_len)) {
                decode_objd0200(raw_buf, raw_len, &objd_jobq);
            }
            if (args.objd_cls_file[0] != '\0' &&
                load_fixture_file(args.objd_cls_file, raw_buf, buf_sz,
                                  &raw_len)) {
                decode_objd0200(raw_buf, raw_len, &objd_cls);
            }
#endif
        }
    }

    if (need_mbrd) {
        unsigned char mbrd_buf[MBRD0100_BUF_SZ];
#ifdef __OS400__
        {
            const char *m_use = (args.action == ACT_CHECK_RTAG ||
                                 args.action == ACT_WRITE_RTAG)
                                ? args.rtag_mbr : args.pjob_mbr;
            if (args.pool_sbslib[0] != '\0' && m_use[0] != '\0') {
                memset(mbrd_buf, 0, sizeof(mbrd_buf));
                if (call_os400_qusrmbrd_ovr("BMWRKT", args.pool_sbslib, m_use,
                                            '1', mbrd_buf,
                                            (int)sizeof(mbrd_buf),
                                            mbrd.err_id,
                                            sizeof(mbrd.err_id))) {
                    decode_mbrd0100(mbrd_buf, sizeof(mbrd_buf), &mbrd);
                    if (!mbrd_matches_target(&mbrd, "BMWRKT",
                                             args.pool_sbslib, m_use)) {
                        mbrd.status = LAY_FAILED;
                    }
                } else {
                    mbrd.status = LAY_FAILED;
                }
            }
            if (args.action == ACT_PRINT_WRK && args.allow_failed &&
                args.pool_sbslib[0] != '\0' && args.wrk_mbr[0] != '\0') {
                memset(mbrd_buf, 0, sizeof(mbrd_buf));
                if (call_os400_qusrmbrd_ovr("BMWRKW", args.pool_sbslib,
                                            args.wrk_mbr, '1', mbrd_buf,
                                            (int)sizeof(mbrd_buf),
                                            wrk_mbrd.err_id,
                                            sizeof(wrk_mbrd.err_id))) {
                    decode_mbrd0100(mbrd_buf, sizeof(mbrd_buf), &wrk_mbrd);
                    if (!mbrd_matches_target(&wrk_mbrd, "BMWRKW",
                                             args.pool_sbslib, args.wrk_mbr)) {
                        wrk_mbrd.status = LAY_FAILED;
                    }
                } else {
                    wrk_mbrd.status = LAY_FAILED;
                }
            }
        }
#else
        if (args.mbrd0100_file[0] != '\0' &&
            load_fixture_file(args.mbrd0100_file, mbrd_buf, sizeof(mbrd_buf),
                              &raw_len)) {
            decode_mbrd0100(mbrd_buf, raw_len, &mbrd);
        }
        if (args.wrk_mbrd_file[0] != '\0' &&
            load_fixture_file(args.wrk_mbrd_file, mbrd_buf, sizeof(mbrd_buf),
                              &raw_len)) {
            decode_mbrd0100(mbrd_buf, raw_len, &wrk_mbrd);
        }
#endif
    }

    if (need_usra) {
#ifdef __OS400__
        {
            const char *uobj = (args.action == ACT_VERIFY_LOCK)
                               ? "BMLOCK" : args.pf_name;
            const char *utyp = (args.action == ACT_VERIFY_LOCK)
                               ? "*DTAARA" : "*FILE";
            if (args.pool_sbslib[0] != '\0' && uobj[0] != '\0') {
                memset(raw_buf, 0, 128);
                if (call_os400_qsyrusra(uobj, args.pool_sbslib, utyp,
                                        raw_buf, 128,
                                        usra.err_id, sizeof(usra.err_id))) {
                    decode_usra0100(raw_buf, 128, &usra);
                } else {
                    usra.status = LAY_FAILED;
                }
            }
        }
#else
        if (args.usra0100_file[0] != '\0' &&
            load_fixture_file(args.usra0100_file, raw_buf, buf_sz, &raw_len)) {
            decode_usra0100(raw_buf, raw_len, &usra);
        }
#endif
    }

    if (need_jobq) {
#ifdef __OS400__
        if (args.pool_sbs[0] != '\0' && args.pool_sbslib[0] != '\0') {
            memset(raw_buf, 0, JOBQ0100_BUF_SZ);
            if (call_os400_qsprjobq(args.pool_sbs, args.pool_sbslib,
                                    raw_buf, JOBQ0100_BUF_SZ,
                                    jobq.err_id, sizeof(jobq.err_id))) {
                decode_jobq0100(raw_buf, JOBQ0100_BUF_SZ, &jobq);
            } else {
                jobq.status = LAY_FAILED;
            }
        }
#else
        if (args.jobq0100_err[0] != '\0') {
            jobq.status = LAY_FAILED;
            copy_trim_exact(args.jobq0100_err, strlen(args.jobq0100_err),
                            jobq.err_id, sizeof(jobq.err_id));
        } else if (args.jobq0100_file[0] != '\0') {
            if (load_fixture_file(args.jobq0100_file, raw_buf, buf_sz,
                                  &raw_len)) {
                decode_jobq0100(raw_buf, raw_len, &jobq);
            } else {
                jobq.status = LAY_FAILED;
                strcpy(jobq.err_id, "READ_ERR");
            }
        }
#endif
    }

    if (raw_buf != NULL) {
        free(raw_buf);
        raw_buf = NULL;
    }

    if (args.action == ACT_OWN_READ) {
        int unres_recovered = 0;
        load_own_manifest(args.own_file, args.own_bak,
                          args.pool_sbslib, args.pool_sbs, &own);
        if (own.valid && strcmp(own.reserved_rtag, "NONE") != 0 &&
            own.pjobs.count == 0 &&
            (own.pjob_log_count > 0UL ||
             strcmp(own.unresolved_sbm, "NONE") != 0)) {
            int plog_ok = 0;
            char ppath[256];
            char pmbr[12];
            sprintf(pmbr, "P%s", own.reserved_rtag);
#ifdef __OS400__
            {
                unsigned char mbuf[MBRD0100_BUF_SZ];
                struct mbrd0100_info pmbrd;
                memset(&pmbrd, 0, sizeof(pmbrd));
                if (resolve_bmwrkt_path(&args, pmbr, args.pjob_log,
                                        ppath, sizeof(ppath)) &&
                    call_os400_qusrmbrd_ovr("BMWRKT", args.pool_sbslib, pmbr,
                                            '1', mbuf, MBRD0100_BUF_SZ,
                                            pmbrd.err_id,
                                            sizeof(pmbrd.err_id))) {
                    decode_mbrd0100(mbuf, MBRD0100_BUF_SZ, &pmbrd);
                    if (mbrd_matches_target(&pmbrd, "BMWRKT",
                                            args.pool_sbslib, pmbr) &&
                        verify_pjob_mbr_text(&pmbrd, args.pool_sbslib,
                                             args.pool_sbs) &&
                        load_pjob_log_file(ppath, &own.pjobs)) {
                        if (own.pjob_log_count == 0UL &&
                            own.pjobs.count == 0) {
                            plog_ok = 1;
                        } else if (verify_pjob_log_complete_ex(
                                       &own.pjobs, own.pjob_log_count,
                                       own.reserved_rtag, own.unresolved_sbm,
                                       &unres_recovered)) {
                            plog_ok = 1;
                        }
                    }
                } else if (own.pjob_log_count == 0UL &&
                           (str_eq_upper(pmbrd.err_id, "CPF9815") ||
                            str_eq_upper(pmbrd.err_id, "CPF9801"))) {
                    plog_ok = 1;
                }
            }
#else
            if (args.pjob_log[0] != '\0') {
                if (resolve_bmwrkt_path(&args, pmbr, args.pjob_log,
                                        ppath, sizeof(ppath)) &&
                    verify_pjob_mbr_text(&mbrd, args.pool_sbslib,
                                         args.pool_sbs) &&
                    load_pjob_log_file(ppath, &own.pjobs)) {
                    if (own.pjob_log_count == 0UL && own.pjobs.count == 0) {
                        plog_ok = 1;
                    } else if (verify_pjob_log_complete_ex(
                                   &own.pjobs, own.pjob_log_count,
                                   own.reserved_rtag, own.unresolved_sbm,
                                   &unres_recovered)) {
                        plog_ok = 1;
                    }
                }
            } else if (own.pjob_log_count == 0UL) {
                plog_ok = 1;
            }
#endif
            if (!plog_ok) {
                own.valid = 0;
                own.parse_err = 1;
            }
        }
        emit_out(out, "BENCH_VER=1.0\n");
        emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
        emit_out(out, "ACTION=OWN_READ\n");
        print_own_record(out, &own);
        if (own.valid) {
            emit_out(out, "OWN_UNRESOLVED_RECOVERED=%s\n",
                    unres_recovered ? "YES" : "NO");
        }
        exit_rc = own.valid ? 0 : EXIT_FAILURE;
    } else if (args.action == ACT_OWN_SAVE) {
        int cond_ok = 1;
        if (!validate_own_paths(&args, NULL, 0)) {
            cond_ok = 0;
        } else if (args.set_unresolved &&
            strcmp(args.val_unresolved, "NONE") == 0 &&
            (args.run_tag[0] != '\0' || args.expect_job[0] != '\0' ||
             args.pjob_log[0] != '\0' || args.pjob_mbr[0] != '\0')) {
            char ppath[256];
            unsigned long ei = 0UL;
            load_own_manifest(args.own_file, args.own_bak,
                              args.pool_sbslib, args.pool_sbs, &own);
            if (!own.valid ||
                args.run_tag[0] == '\0' || strlen(args.run_tag) != 4 ||
                !str_eq_upper(own.reserved_rtag, args.run_tag) ||
                strlen(args.expect_job) != 10 ||
                args.expect_job[0] != 'B' ||
                strncmp(args.expect_job + 1, own.reserved_rtag, 4) != 0 ||
                !parse_u32_dec(args.expect_job + 5, &ei) ||
                ei < 1UL || ei > 32767UL ||
                (strcmp(own.unresolved_sbm, args.expect_job) != 0 &&
                 strcmp(own.unresolved_sbm, "NONE") != 0) ||
                args.pjob_log[0] == '\0' ||
                !is_bmwrkt_mbr(args.pjob_mbr, 'P') ||
                !str_eq_upper(args.pjob_mbr + 1, own.reserved_rtag) ||
                !resolve_bmwrkt_path(&args, args.pjob_mbr, args.pjob_log,
                                     ppath, sizeof(ppath)) ||
                !validate_own_paths(&args, ppath, 0) ||
                !verify_pjob_mbr_text(&mbrd, args.pool_sbslib,
                                      args.pool_sbs) ||
                validate_pjob_log_for_submit(ppath, &own,
                                             args.expect_job) != 0) {
                cond_ok = 0;
            }
        }
        if (!cond_ok) {
            emit_out(out, "BENCH_VER=1.0\n");
            emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
            emit_out(out, "ACTION=OWN_SAVE\n");
            emit_out(out, "OWN_SAVE_STATUS=CONDITIONAL_CLEAR_REJECTED\n");
            exit_rc = EXIT_FAILURE;
        } else {
            exit_rc = run_own_save_action(out, &args, &objd);
        }
    } else if (args.action == ACT_SUBMIT_WORKER) {
        char qjob_buf[QJOB_STR_SZ];
        char ppath[256];
        const char *bnd_err = "NONE";
        char want_jname[16];
        int own_loaded = 0;
        int pre_ok = 1;
        int unres_pending = 0;
        const char *pre_reason = NULL;
        int plog_dup = 0;
        int guard_ok = 1;
        int got_qjob = 0;
#ifndef __OS400__
        char cpc_lines[64][QJOB_STR_SZ];
        size_t cpc_lcnt = 0;
        int cpc_loaded = 0;
#endif
        qjob_buf[0] = '\0';
        ppath[0] = '\0';
        /* Stage 1: Validate ALL args + bounds + EXPECT_JOB + manifest */
        /* (OWN_UNRESOLVED==NONE, WRK_IDX==pjob_log_count+1) + P<tag> BEFORE */
        /* touching the manifest or issuing SBMJOB! */
        if (has_caller_own_mutation_args(&args) ||
            !validate_own_paths(&args, NULL, 1)) {
            pre_ok = 0;
        } else {
#ifndef __OS400__
            if (args.cpc1221_file_invalid ||
                (args.cpc1221_file[0] != '\0' &&
                 is_symlink_path(args.cpc1221_file))) {
                pre_ok = 0;
                pre_reason = "INVALID_CPC1221_FIXTURE";
            }
#endif
            if (pre_ok) {
                load_own_manifest(args.own_file, args.own_bak,
                                  args.pool_sbslib, args.pool_sbs, &own);
                own_loaded = 1;
            }
        }
        if (!pre_ok || !own_loaded || !own.valid) {
            pre_ok = 0;
        } else if (strcmp(own.unresolved_sbm, "NONE") != 0) {
            unres_pending = 1;
            pre_ok = 0;
        } else if (args.pool_sbslib[0] == '\0' ||
                   args.pool_sbs[0] == '\0' ||
                   args.release[0] == '\0' ||
                   args.worker_pgm[0] == '\0' ||
                   args.run_tag[0] == '\0' ||
                   args.expect_job[0] == '\0' ||
                   args.wrk_idx == 0UL || args.wrk_idx > 32767UL ||
                   args.wrk_idx_invalid || !args.has_pool_req ||
                   !args.has_actlvl_req || args.pool_req_invalid ||
                   args.actlvl_req_invalid ||
                   strlen(args.run_tag) != 4 ||
                   !str_eq_upper(own.reserved_rtag, args.run_tag) ||
                   !validate_explicit_bounds(&args, &rb, &bnd_err)) {
            pre_ok = 0;
        } else if (args.wrk_idx != own.pjob_log_count + 1UL) {
            pre_ok = 0;
            pre_reason = "WRK_IDX_SEQUENCE_MISMATCH";
        } else {
            sprintf(want_jname, "B%s%05lu", args.run_tag, args.wrk_idx);
            if (strcmp(args.expect_job, want_jname) != 0) {
                pre_ok = 0;
            }
        }
        if (pre_ok) {
            if (args.pjob_log[0] == '\0' ||
                !is_bmwrkt_mbr(args.pjob_mbr, 'P') ||
                !str_eq_upper(args.pjob_mbr + 1, args.run_tag) ||
                !resolve_bmwrkt_path(&args, args.pjob_mbr, args.pjob_log,
                                     ppath, sizeof(ppath)) ||
                !validate_own_paths(&args, ppath, 1) ||
                !verify_pjob_mbr_text(&mbrd, args.pool_sbslib,
                                      args.pool_sbs)) {
                pre_ok = 0;
            } else {
                plog_dup = validate_pjob_log_for_submit(ppath, &own,
                                                        args.expect_job);
            }
        }
#ifndef __OS400__
        if (pre_ok && plog_dup == 0 &&
            (args.cpc1221_file_set || args.cpc1221_file_invalid ||
             args.cpc1221_file[0] != '\0')) {
            struct stat cst;
            FILE *cfp = NULL;
            if (args.cpc1221_file_invalid || args.cpc1221_file[0] == '\0' ||
                lstat(args.cpc1221_file, &cst) != 0 ||
                !S_ISREG(cst.st_mode)) {
                pre_ok = 0;
                pre_reason = "INVALID_CPC1221_FIXTURE";
            } else {
                cfp = fopen(args.cpc1221_file, "r");
                if (cfp == NULL) {
                    pre_ok = 0;
                    pre_reason = "INVALID_CPC1221_FIXTURE";
                }
            }
            if (cfp != NULL) {
                char line[64];
                char cand[QJOB_STR_SZ];
                int s_nul = 0;
                int s_tr = 0;
                int cpc_bad = 0;
                while (read_line_no_nul(cfp, line, sizeof(line),
                                        &s_nul, &s_tr)) {
                    if (s_nul || s_tr ||
                        !copy_trim_exact(line, strlen(line),
                                         cand, sizeof(cand))) {
                        cpc_bad = 1;
                        break;
                    }
                    if (cand[0] == '\0') {
                        continue;
                    }
                    if (cpc_lcnt >= 64) {
                        cpc_bad = 1;
                        break;
                    }
                    strcpy(cpc_lines[cpc_lcnt++], cand);
                }
                if (ferror(cfp)) {
                    cpc_bad = 1;
                }
                fclose(cfp);
                if (cpc_bad) {
                    pre_ok = 0;
                    pre_reason = "INVALID_CPC1221_FIXTURE";
                } else {
                    cpc_loaded = 1;
                }
            }
        }
#endif
        if (unres_pending) {
            emit_out(out, "BENCH_VER=1.0\n");
            emit_out(out, "ACTION=SUBMIT_WORKER\n");
            emit_out(out, "SUBMIT_STAGE=PRE_SUBMIT\n");
            emit_out(out, "SUBMIT_STATUS=UNRESOLVED_PENDING\n");
            emit_out(out, "PJOB_APPEND_STATUS=FAILED\n");
            exit_rc = EXIT_FAILURE;
        } else if (plog_dup != 0) {
            emit_out(out, "BENCH_VER=1.0\n");
            emit_out(out, "ACTION=SUBMIT_WORKER\n");
            emit_out(out, "SUBMIT_STAGE=PRE_SUBMIT\n");
            emit_out(out, "SUBMIT_STATUS=%s\n",
                     (plog_dup > 0) ? "ALREADY_LOGGED" : "SUBMIT_LOG_CONFLICT");
            emit_out(out, "PJOB_APPEND_STATUS=FAILED\n");
            exit_rc = EXIT_FAILURE;
        } else if (!pre_ok) {
            emit_out(out, "BENCH_VER=1.0\n");
            emit_out(out, "ACTION=SUBMIT_WORKER\n");
            emit_out(out, "SUBMIT_STAGE=PRE_SUBMIT\n");
            emit_out(out, "SUBMIT_STATUS=PRE_SUBMIT_FAILED\n");
            if (pre_reason != NULL) {
                emit_out(out, "REJECT_REASON=%s\n", pre_reason);
            }
            emit_out(out, "PJOB_APPEND_STATUS=FAILED\n");
            exit_rc = EXIT_FAILURE;
        } else {
            /* Stage 2: Persist OWN_UNRESOLVED=EXPECT_JOB right before SBMJOB! */
            if (save_submit_manifest_state(NULL, &args, &objd,
                                           args.expect_job, 0, 0) != 0) {
                emit_out(out, "BENCH_VER=1.0\n");
                emit_out(out, "ACTION=SUBMIT_WORKER\n");
                emit_out(out, "SUBMIT_STAGE=PRE_SUBMIT\n");
                emit_out(out, "SUBMIT_STATUS=GUARD_SAVE_FAILED\n");
                emit_out(out, "PJOB_APPEND_STATUS=FAILED\n");
                exit_rc = EXIT_FAILURE;
                guard_ok = 0;
            }
            if (!guard_ok) {
                /* Do not call SBMJOB or clear OWN_UNRESOLVED. */
            } else {
#ifdef __OS400__
            got_qjob = call_os400_submit_and_capture(
                &args, ppath, qjob_buf, sizeof(qjob_buf));
#else
            if (strcmp(args.submit_err, "CPF1338") == 0) {
                got_qjob = -2;
            } else if (cpc_loaded && cpc_lcnt > 0 &&
                       is_valid_qual_job(cpc_lines[cpc_lcnt - 1])) {
                strcpy(qjob_buf, cpc_lines[cpc_lcnt - 1]);
                got_qjob = 1;
                if (args.expect_job[0] != '\0') {
                    const char *last_sl = strrchr(qjob_buf, '/');
                    if (last_sl == NULL ||
                        !str_eq_upper(last_sl + 1, args.expect_job)) {
                        got_qjob = 0;
                    }
                }
                /* Append BEFORE removing CPC1221 so failed append */
                /* preserves CPC1221 in the queue! */
                if (got_qjob && !append_pjob_log_file(ppath, qjob_buf)) {
                    got_qjob = 0;
                }
                if (got_qjob) {
                    if (args.fail_remove_cpc ||
                        is_symlink_path(args.cpc1221_file)) {
                        got_qjob = 0;
                    } else {
                        FILE *wfp = fopen(args.cpc1221_file, "w");
                        if (wfp == NULL) {
                            got_qjob = 0;
                        } else {
                            size_t wi;
                            int wok = 1;
                            for (wi = 0; wi + 1 < cpc_lcnt; wi++) {
                                if (fprintf(wfp, "%s\n",
                                            cpc_lines[wi]) < 0) {
                                    wok = 0;
                                    break;
                                }
                            }
                            if (fflush(wfp) == EOF || ferror(wfp)) {
                                wok = 0;
                            }
                            if (fclose(wfp) == EOF) {
                                wok = 0;
                            }
                            if (!wok) {
                                got_qjob = 0;
                            }
                        }
                    }
                }
            }
#endif
            if (got_qjob == -2) {
                emit_out(out, "BENCH_VER=1.0\n");
                emit_out(out, "ACTION=SUBMIT_WORKER\n");
                emit_out(out, "SUBMIT_STAGE=POST_SUBMIT\n");
                emit_out(out, "SUBMIT_STATUS=SBMJOB_REJECTED_CPF1338\n");
                if (save_submit_manifest_state(NULL, &args, &objd,
                                               "NONE", 0, 1) == 0) {
                    emit_out(out, "UNRESOLVED_CLEARED=YES\n");
                } else {
                    emit_out(out, "UNRESOLVED_CLEARED=NO\n");
                }
                exit_rc = EXIT_FAILURE;
            } else if (got_qjob <= 0) {
                emit_out(out, "BENCH_VER=1.0\n");
                emit_out(out, "ACTION=SUBMIT_WORKER\n");
                emit_out(out, "SUBMIT_STAGE=POST_SUBMIT\n");
                emit_out(out, "SUBMIT_STATUS=POST_SUBMIT_FAILED\n");
                exit_rc = EXIT_FAILURE;
            } else {
                exit_rc = save_submit_manifest_state(out, &args, &objd,
                                                     "NONE", 1, 0);
                emit_out(out, "CAPTURED_QJOB=%s\n", qjob_buf);
            }
            }
        }
    } else if (args.action == ACT_APPEND_PJOB) {
        char ppath[256];
        int aok = (resolve_bmwrkt_path(&args, args.pjob_mbr, args.pjob_log,
                                       ppath, sizeof(ppath)) &&
                   verify_pjob_mbr_text(&mbrd, args.pool_sbslib,
                                        args.pool_sbs) &&
                   args.add_pjob &&
                   append_pjob_log_file(ppath, args.val_add_pjob));
        emit_out(out, "BENCH_VER=1.0\n");
        emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
        emit_out(out, "ACTION=APPEND_PJOB\n");
        emit_out(out, "PJOB_APPEND_STATUS=%s\n", aok ? "OK" : "FAILED");
        exit_rc = aok ? 0 : EXIT_FAILURE;
    } else if (args.action == ACT_LOAD_PJOB_LOG) {
        char ppath[256];
        struct pjob_list pl;
        size_t pi;
        int lok;
        pjob_init(&pl);
        lok = (resolve_bmwrkt_path(&args, args.pjob_mbr, args.pjob_log,
                                   ppath, sizeof(ppath)) &&
               verify_pjob_mbr_text(&mbrd, args.pool_sbslib, args.pool_sbs) &&
               load_pjob_log_file(ppath, &pl));
        emit_out(out, "BENCH_VER=1.0\n");
        emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
        emit_out(out, "ACTION=LOAD_PJOB_LOG\n");
        if (lok) {
            emit_out(out, "PJOB_LOG_STATUS=OK\n");
            emit_out(out, "OWN_PJOB_COUNT=%lu\n", (unsigned long)pl.count);
            for (pi = 0; pi < pl.count; pi++) {
                emit_out(out, "OWN_PJOB_%lu=%s\n",
                        (unsigned long)(pi + 1), pl.items[pi]);
            }
            exit_rc = 0;
        } else {
            emit_out(out, "PJOB_LOG_STATUS=FAILED\n");
            exit_rc = EXIT_FAILURE;
        }
        pjob_free(&pl);
    } else if (args.action == ACT_SYNC_PJOB_LOG) {
        char ppath[256];
        struct pjob_list pl;
        int sok;
        pjob_init(&pl);
        sok = (resolve_bmwrkt_path(&args, args.pjob_mbr, args.pjob_log,
                                   ppath, sizeof(ppath)) &&
               verify_pjob_mbr_text(&mbrd, args.pool_sbslib, args.pool_sbs) &&
               load_pjob_log_file(ppath, &pl));
        if (sok && args.del_pjob) {
            pjob_remove(&pl, args.val_del_pjob);
        }
        if (sok && args.clear_pjobs) {
            pjob_free(&pl);
            pjob_init(&pl);
        }
        if (sok) {
            sok = write_pjob_log_file(ppath, &pl);
        }
        emit_out(out, "BENCH_VER=1.0\n");
        emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
        emit_out(out, "ACTION=SYNC_PJOB_LOG\n");
        emit_out(out, "PJOB_SYNC_STATUS=%s\n", sok ? "OK" : "FAILED");
        emit_out(out, "OWN_PJOB_COUNT=%lu\n", (unsigned long)pl.count);
        pjob_free(&pl);
        exit_rc = sok ? 0 : EXIT_FAILURE;
    } else if (args.action == ACT_WRITE_RTAG) {
        char rpath[256];
        FILE *rfp = NULL;
        int wok = 0;
        emit_out(out, "BENCH_VER=1.0\n");
        emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
        emit_out(out, "ACTION=WRITE_RTAG\n");
        if (args.pool_sbslib[0] != '\0' && args.pool_sbs[0] != '\0' &&
            is_bmwrkt_mbr(args.rtag_mbr, 'T') &&
            verify_rtag_mbr_text(&mbrd, args.pool_sbslib, args.pool_sbs) &&
            resolve_bmwrkt_path(&args, args.rtag_mbr, args.rtag_file,
                                rpath, sizeof(rpath))) {
            rfp = fopen(rpath, "w");
            if (rfp != NULL) {
                int w_ok = (fprintf(rfp, "RTAG_MAGIC=BMSUITE_RTAG_V1\n") >= 0 &&
                            fprintf(rfp, "RTAG_LIB=%s\n",
                                    args.pool_sbslib) >= 0 &&
                            fprintf(rfp, "RTAG_SBS=%s\n",
                                    args.pool_sbs) >= 0 &&
                            fprintf(rfp, "RTAG_END=1\n") >= 0 &&
                            fflush(rfp) == 0);
                int c_ok = (fclose(rfp) == 0);
                rfp = NULL;
                if (w_ok && c_ok) {
                    wok = 1;
                }
            }
        }
        emit_out(out, "RTAG_WRITE_STATUS=%s\n", wok ? "OK" : "FAILED");
        exit_rc = wok ? 0 : EXIT_FAILURE;
    } else if (args.action == ACT_CHECK_RTAG) {
        char rpath[256];
        FILE *rfp = NULL;
        int is_ours = 0;
        int is_not_ours = 0;
        const char *rst = "UNAVAILABLE";
        emit_out(out, "BENCH_VER=1.0\n");
        emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
        emit_out(out, "ACTION=CHECK_RTAG\n");
        if (args.pool_sbslib[0] != '\0' && args.pool_sbs[0] != '\0' &&
            resolve_bmwrkt_path(&args, args.rtag_mbr, args.rtag_file,
                                rpath, sizeof(rpath))) {
#ifdef __OS400__
            int can_open_rtag = 0;
            if (mbrd.status == LAY_OK) {
                can_open_rtag = 1;
            } else if (str_eq_upper(mbrd.err_id, "CPF9815") ||
                       str_eq_upper(mbrd.err_id, "CPF9812")) {
                unsigned char mbuf0[MBRD0100_BUF_SZ];
                char err0[16];
                memset(mbuf0, 0, sizeof(mbuf0));
                err0[0] = '\0';
                if (!call_os400_qusrmbrd_ovr("BMWRKT", args.pool_sbslib,
                                             args.rtag_mbr, '0',
                                             mbuf0, (int)sizeof(mbuf0),
                                             err0, sizeof(err0)) &&
                    (str_eq_upper(err0, "CPF9815") ||
                     str_eq_upper(err0, "CPF9812"))) {
                    is_not_ours = 1;
                    rst = "ABSENT";
                } else {
                    rst = "LOOKUP_FAILED";
                }
            } else {
                rst = "LOOKUP_FAILED";
            }
            if (can_open_rtag) {
                errno = 0;
                rfp = fopen(rpath, "r");
                if (rfp == NULL) {
                    rst = "READ_ERROR";
                }
            }
#else
            errno = 0;
            rfp = fopen(rpath, "r");
            if (rfp == NULL) {
                if (errno == ENOENT) {
                    is_not_ours = 1;
                    rst = "ABSENT";
                } else {
                    rst = "READ_ERROR";
                }
            }
#endif
            if (rfp != NULL) {
                char rln[128];
                char rlib[12];
                char rsbs[12];
                int seen_mag = 0;
                int seen_lib = 0;
                int seen_sbs = 0;
                int seen_end = 0;
                int malformed = 0;
                rlib[0] = '\0';
                rsbs[0] = '\0';
                {
                int r_nul = 0;
                int r_tr = 0;
                while (read_line_no_nul(rfp, rln, sizeof(rln),
                                        &r_nul, &r_tr)) {
                    char cl[128];
                    char *eq;
                    if (r_nul || r_tr ||
                        !copy_trim_exact(rln, strlen(rln), cl, sizeof(cl))) {
                        malformed = 1;
                        continue;
                    }
                    if (cl[0] == '\0') {
                        continue;
                    }
                    if (seen_end) {
                        malformed = 1;
                        continue;
                    }
                    eq = strchr(cl, '=');
                    if (eq == NULL || eq == cl) {
                        malformed = 1;
                        continue;
                    }
                    *eq = '\0';
                    if (strcmp(cl, "RTAG_MAGIC") == 0) {
                        if (seen_mag ||
                            strcmp(eq + 1, "BMSUITE_RTAG_V1") != 0) {
                            malformed = 1;
                        } else {
                            seen_mag = 1;
                        }
                    } else if (strcmp(cl, "RTAG_LIB") == 0) {
                        if (seen_lib || !is_valid_obj10(eq + 1)) {
                            malformed = 1;
                        } else {
                            to_upper_copy(eq + 1, rlib, sizeof(rlib));
                            seen_lib = 1;
                        }
                    } else if (strcmp(cl, "RTAG_SBS") == 0) {
                        if (seen_sbs || !is_valid_obj10(eq + 1)) {
                            malformed = 1;
                        } else {
                            to_upper_copy(eq + 1, rsbs, sizeof(rsbs));
                            seen_sbs = 1;
                        }
                    } else if (strcmp(cl, "RTAG_END") == 0) {
                        if (seen_end || strcmp(eq + 1, "1") != 0) {
                            malformed = 1;
                        } else {
                            seen_end = 1;
                        }
                    } else {
                        malformed = 1;
                    }
                }
                }
                if (mbrd.status != LAY_OK) {
                    /* Metadata lookup failure when member exists -> fail closed! */
                    rst = "INDETERMINATE";
                } else if (!ferror(rfp) && !malformed && seen_mag && seen_lib &&
                    seen_sbs && seen_end) {
                    char exp_mtxt[56];
                    int mtxt_conflict = 0;
                    sprintf(exp_mtxt, "BMPOOL RTAG %s/%s", rlib, rsbs);
                    if (strcmp(mbrd.text_desc, exp_mtxt) != 0) {
                        mtxt_conflict = 1;
                    }
                    if (mtxt_conflict) {
                        rst = "INVALID_OR_FOREIGN";
                    } else if (str_eq_upper(rlib, args.pool_sbslib) &&
                               str_eq_upper(rsbs, args.pool_sbs)) {
                        is_ours = 1;
                        rst = "MATCH";
                    } else {
                        is_not_ours = 1;
                        rst = "OTHER_SUBSYSTEM";
                    }
                } else if (!ferror(rfp) && !malformed && !seen_end &&
                           mbrd.status == LAY_OK) {
                    /* Empty or interrupted partial write: use atomic MBRD0100 */
                    /* member text ('BMPOOL RTAG <lib>/<sbs>') for recovery, */
                    /* but reject ANY conflict between partial body & text! */
                    if (strncmp(mbrd.text_desc, "BMPOOL RTAG ", 12) == 0) {
                        const char *rest = mbrd.text_desc + 12;
                        const char *sl = strchr(rest, '/');
                        char mlib[12];
                        char msbs[12];
                        int m_ok = 0;
                        if (sl != NULL && strchr(sl + 1, '/') == NULL) {
                            size_t ll = (size_t)(sl - rest);
                            size_t slen = strlen(sl + 1);
                            if (ll > 0 && ll <= 10 && slen > 0 && slen <= 10) {
                                memcpy(mlib, rest, ll);
                                mlib[ll] = '\0';
                                memcpy(msbs, sl + 1, slen);
                                msbs[slen] = '\0';
                                if (is_valid_obj10(mlib) &&
                                    is_valid_obj10(msbs)) {
                                    m_ok = 1;
                                }
                            }
                        }
                        if (!m_ok ||
                            (seen_lib && !str_eq_upper(rlib, mlib)) ||
                            (seen_sbs && !str_eq_upper(rsbs, msbs))) {
                            rst = "INVALID_OR_FOREIGN";
                        } else if (str_eq_upper(mlib, args.pool_sbslib) &&
                                   str_eq_upper(msbs, args.pool_sbs)) {
                            is_ours = 1;
                            rst = "PARTIAL_OWNER_MATCH";
                        } else {
                            is_not_ours = 1;
                            rst = "OTHER_SUBSYSTEM";
                        }
                    } else {
                        rst = "INVALID_OR_FOREIGN";
                    }
                } else {
                    rst = "INVALID_OR_FOREIGN";
                }
                fclose(rfp);
            }
        }
        emit_out(out, "RTAG_OWNER_STATUS=%s\n", rst);
        exit_rc = (args.expect_owner ? is_ours : is_not_ours)
                  ? 0 : EXIT_FAILURE;
    } else if (args.action == ACT_PRINT_WRK) {
        char exp_qjob[QJOB_STR_SZ];
        int job_match = 1;
        exp_qjob[0] = '\0';
        if (args.expect_job[0] != '\0') {
            if (strchr(args.expect_job, '/') != NULL) {
                if (is_valid_qual_job(args.expect_job)) {
                    strcpy(exp_qjob, args.expect_job);
                } else {
                    job_match = 0;
                }
            } else if (args.pjob_log[0] != '\0') {
                char ppath[256];
                struct pjob_list pl;
                size_t pi;
                int found_cnt = 0;
                pjob_init(&pl);
                if (resolve_bmwrkt_path(&args, args.pjob_mbr, args.pjob_log,
                                        ppath, sizeof(ppath)) &&
                    verify_pjob_mbr_text(&mbrd, args.pool_sbslib,
                                         args.pool_sbs) &&
                    load_pjob_log_file(ppath, &pl)) {
                    for (pi = 0; pi < pl.count; pi++) {
                        const char *sl = strrchr(pl.items[pi], '/');
                        if (sl != NULL &&
                            str_eq_upper(sl + 1, args.expect_job)) {
                            strcpy(exp_qjob, pl.items[pi]);
                            found_cnt++;
                        }
                    }
                }
                pjob_free(&pl);
                if (found_cnt != 1) {
                    job_match = 0;
                }
            } else if (args.own_file[0] != '\0') {
                size_t pi;
                int found_cnt = 0;
                load_own_manifest(args.own_file, args.own_bak,
                                  args.pool_sbslib, args.pool_sbs, &own);
                if (own.valid) {
                    for (pi = 0; pi < own.pjobs.count; pi++) {
                        const char *sl = strrchr(own.pjobs.items[pi], '/');
                        if (sl != NULL &&
                            str_eq_upper(sl + 1, args.expect_job)) {
                            strcpy(exp_qjob, own.pjobs.items[pi]);
                            found_cnt++;
                        }
                    }
                }
                if (found_cnt != 1) {
                    job_match = 0;
                }
            } else {
                job_match = 0;
            }
        }
        if (!job_match || args.wrk_idx_invalid) {
            exit_rc = EXIT_FAILURE;
        } else {
            exit_rc = print_one_wrk_file(out, &args, args.wrk_idx,
                                         args.wrk_file, exp_qjob, &wrk_mbrd);
        }
    } else if (args.action == ACT_PRINT_WRK_ALL) {
        /* Single O(N) pass: load P<tag> ONCE and verify every W<r4><i5>! */
        char ppath[256];
        struct pjob_list pl;
        size_t pi;
        pjob_init(&pl);
        if (args.expect_count == 0UL || args.run_tag[0] == '\0' ||
            !resolve_bmwrkt_path(&args, args.pjob_mbr, args.pjob_log,
                                 ppath, sizeof(ppath)) ||
            !verify_pjob_mbr_text(&mbrd, args.pool_sbslib, args.pool_sbs) ||
            !load_pjob_log_file(ppath, &pl) ||
            !verify_pjob_log_complete(&pl, args.expect_count, args.run_tag)) {
            exit_rc = EXIT_FAILURE;
        } else {
            exit_rc = 0;
            for (pi = 0; pi < pl.count; pi++) {
                char wpath[320];
                unsigned long widx = 0UL;
                const char *sl = strrchr(pl.items[pi], '/');
                if (sl == NULL || strlen(sl + 1) != 10 ||
                    !parse_u32_dec(sl + 6, &widx) || widx == 0UL) {
                    exit_rc = EXIT_FAILURE;
                    break;
                }
#ifdef __OS400__
                sprintf(wpath, "%s/BMWRKW(W%s)", args.pool_sbslib, sl + 2);
#else
                if (args.wrk_file[0] != '\0') {
                    sprintf(wpath, "%sW%s.dat", args.wrk_file, sl + 2);
                } else {
                    wpath[0] = '\0';
                }
#endif
                if (print_one_wrk_file(out, &args, widx,
                                       wpath, pl.items[pi], NULL) != 0) {
                    exit_rc = EXIT_FAILURE;
                    break;
                }
            }
        }
        pjob_free(&pl);
    } else if (args.action == ACT_CHECK_PLOG) {
        int pl_ok = verify_pjob_mbr_text(&mbrd, args.pool_sbslib,
                                         args.pool_sbs);
        emit_out(out, "BENCH_VER=1.0\n");
        emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
        emit_out(out, "ACTION=CHECK_PLOG\n");
        emit_out(out, "PLOG_OWNER_STATUS=%s\n",
                pl_ok ? "MATCH" : "INVALID_OR_FOREIGN");
        exit_rc = pl_ok ? 0 : EXIT_FAILURE;
    } else if (args.action == ACT_VERIFY_LOCK) {
        int lk_ok = (objd.status == LAY_OK &&
                     str_eq_upper(objd.obj_type, "*DTAARA") &&
                     strcmp(objd.text_desc, "BMSUITE BMLOCK") == 0 &&
                     usra.status == LAY_OK && usra.is_public_exclude);
        emit_out(out, "BENCH_VER=1.0\n");
        emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
        emit_out(out, "ACTION=VERIFY_LOCK\n");
        emit_out(out, "LOCK_VERIFY_STATUS=%s\n",
                lk_ok ? "MATCH" : "FOREIGN_LOCK_REJECTED");
        exit_rc = lk_ok ? 0 : EXIT_FAILURE;
    } else if (args.action == ACT_VERIFY_PF) {
        char want_pf[40];
        int pf_ok = 0;
        emit_out(out, "BENCH_VER=1.0\n");
        emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
        emit_out(out, "ACTION=VERIFY_PF\n");
        if (args.pf_name[0] != '\0' && objd.status == LAY_OK &&
            str_eq_upper(objd.obj_type, "*FILE") &&
            str_eq_upper(objd.obj_attr, "PF") &&
            usra.status == LAY_OK && usra.is_public_exclude) {
            sprintf(want_pf, "BMSUITE_PF:%s", args.pf_name);
            if (strcmp(objd.text_desc, want_pf) == 0) {
                pf_ok = 1;
            }
        }
        emit_out(out, "PF_VERIFY_STATUS=%s\n",
                pf_ok ? "MATCH" : "FOREIGN_PF_REJECTED");
        exit_rc = pf_ok ? 0 : EXIT_FAILURE;
    } else if (args.action == ACT_VERIFY_OBJ) {
        const char *ost = "UNAVAILABLE";
        load_own_manifest(args.own_file, args.own_bak,
                          args.pool_sbslib, args.pool_sbs, &own);
        emit_out(out, "BENCH_VER=1.0\n");
        emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
        emit_out(out, "ACTION=VERIFY_OBJ\n");
        exit_rc = verify_obj_identity(&args, args.obj_type, &own, &objd, &ost)
                  ? 0 : EXIT_FAILURE;
        emit_out(out, "OBJ_VERIFY_STATUS=%s\n", ost);
    } else if (args.action == ACT_CHECK_JOB_END) {
        emit_out(out, "BENCH_VER=1.0\n");
        emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
        emit_out(out, "ACTION=CHECK_JOB_END\n");
        if (args.qual_job[0] == '\0' &&
            (args.own_file[0] != '\0' || args.pjob_log[0] != '\0')) {
            int all_done = 1;
            struct pjob_list p_log;
            const struct pjob_list *use_pl = NULL;
            pjob_init(&p_log);
            if (args.pjob_log[0] != '\0') {
                char ppath[256];
                if (args.expect_count > 0UL && args.run_tag[0] != '\0' &&
                    resolve_bmwrkt_path(&args, args.pjob_mbr, args.pjob_log,
                                        ppath, sizeof(ppath)) &&
                    verify_pjob_mbr_text(&mbrd, args.pool_sbslib,
                                         args.pool_sbs) &&
                    load_pjob_log_file(ppath, &p_log) &&
                    verify_pjob_log_complete(&p_log, args.expect_count,
                                             args.run_tag)) {
                    use_pl = &p_log;
                } else {
                    all_done = 0;
                }
            } else {
                load_own_manifest(args.own_file, args.own_bak,
                                  args.pool_sbslib, args.pool_sbs, &own);
                if (own.valid && args.expect_count > 0UL &&
                    args.run_tag[0] != '\0' &&
                    verify_pjob_log_complete(&own.pjobs, args.expect_count,
                                             args.run_tag)) {
                    use_pl = &own.pjobs;
                } else {
                    all_done = 0;
                }
            }
            if (all_done && use_pl != NULL) {
#ifdef __OS400__
                size_t pi;
                unsigned char jbuf[JOBI0150_BUF_SZ];
                for (pi = 0; pi < use_pl->count; pi++) {
                    struct jobi0150_info pj_info;
                    memset(&pj_info, 0, sizeof(pj_info));
                    memset(jbuf, 0, sizeof(jbuf));
                    if (call_os400_qusrjobi("JOBI0200", use_pl->items[pi],
                                            jbuf, (int)sizeof(jbuf),
                                            pj_info.err_id,
                                            sizeof(pj_info.err_id))) {
                        decode_jobi0200(jbuf, sizeof(jbuf), &pj_info);
                    } else {
                        pj_info.status = LAY_FAILED;
                    }
                    if (!(pj_info.status == LAY_OK &&
                          str_eq_upper(pj_info.job_status, "*OUTQ")) &&
                        !(pj_info.status == LAY_FAILED &&
                          (str_eq_upper(pj_info.err_id, "CPF3C53") ||
                           str_eq_upper(pj_info.err_id, "CPF3C55")))) {
                        all_done = 0;
                        break;
                    }
                }
#else
                if (job.status == LAY_OK &&
                    str_eq_upper(job.job_status, "*OUTQ")) {
                    all_done = 1;
                } else if (job.status == LAY_FAILED &&
                           (str_eq_upper(job.err_id, "CPF3C53") ||
                            str_eq_upper(job.err_id, "CPF3C55"))) {
                    all_done = 1;
                } else {
                    all_done = 0;
                }
#endif
            }
            pjob_free(&p_log);
            emit_out(out, "JOB_END_STATUS=%s\n",
                    all_done ? "ALL_ENDED" : "STILL_ACTIVE_OR_PENDING");
            exit_rc = all_done ? 0 : EXIT_FAILURE;
        } else if (job.status == LAY_OK &&
                   str_eq_upper(job.job_status, "*OUTQ")) {
            emit_out(out, "JOB_END_STATUS=ENDED_OUTQ\n");
            exit_rc = 0;
        } else if (job.status == LAY_FAILED &&
                   (str_eq_upper(job.err_id, "CPF3C53") ||
                    str_eq_upper(job.err_id, "CPF3C55"))) {
            /* CPF3C54 = temporarily unavailable -> MUST stay pending! */
            emit_out(out, "JOB_END_STATUS=ENDED_ABSENT\n");
            exit_rc = 0;
        } else {
            emit_out(out, "JOB_END_STATUS=STILL_ACTIVE_OR_PENDING\n");
            exit_rc = EXIT_FAILURE;
        }
    } else if (args.action == ACT_PLAN) {
        emit_out(out, "BENCH_VER=1.0\n");
        emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
        emit_out(out, "ACTION=PLAN\n");
        exit_rc = run_plan_body(out, &args, &rb, &s3, NULL, NULL);
    } else if (args.action == ACT_INSPECT_SBS) {
        emit_out(out, "BENCH_VER=1.0\n");
        emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
        emit_out(out, "ACTION=INSPECT_SBS\n");
        exit_rc = run_inspect_body(out, &args, &rb, &sbs, NULL,
                                   args.owner_verified, 0,
                                   args.has_pool_req, args.pool_req_kb,
                                   args.has_actlvl_req, args.actlvl_req);
    } else if (args.action == ACT_PREPARE) {
        u64_t eff_kb = u64_zero();
        unsigned long eff_act = 0UL;
        int own_ok = 0;

        load_own_manifest(args.own_file, args.own_bak,
                          args.pool_sbslib, args.pool_sbs, &own);
        emit_out(out, "BENCH_VER=1.0\n");
        emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
        emit_out(out, "ACTION=PREPARE\n");
        print_own_record(out, &own);
        if ((own.file_exists || own.parse_err) && !own.valid) {
            emit_out(out, "POOL_PLAN_STATUS=REJECTED\n");
            emit_out(out, "REJECT_REASON=FOREIGN_MANIFEST_COLLISION\n");
            exit_rc = EXIT_FAILURE;
        } else if (own.valid &&
                   strcmp(own.unresolved_sbm, "NONE") != 0) {
            emit_out(out, "POOL_PLAN_STATUS=REJECTED\n");
            emit_out(out, "REJECT_REASON=UNRESOLVED_SUBMISSION_PENDING\n");
            exit_rc = EXIT_FAILURE;
        } else if (own.valid &&
                   strcmp(own.reserved_rtag, "NONE") != 0) {
            emit_out(out, "POOL_PLAN_STATUS=REJECTED\n");
            emit_out(out, "REJECT_REASON=UNRECONCILED_RUN_TAG_PENDING\n");
            exit_rc = EXIT_FAILURE;
        } else if (own.valid &&
                   strcmp(own.creating_obj, "NONE") != 0) {
            emit_out(out, "POOL_PLAN_STATUS=REJECTED\n");
            emit_out(out, "REJECT_REASON=UNRECONCILED_CREATING_OBJ\n");
            exit_rc = EXIT_FAILURE;
        } else if (own.valid &&
                   (own.changing || (own.chgd && !args.sbs_exists))) {
            emit_out(out, "POOL_PLAN_STATUS=REJECTED\n");
            emit_out(out, "REJECT_REASON=UNRESTORED_POOL_CHANGE_PENDING\n");
            exit_rc = EXIT_FAILURE;
        } else if (own.valid && own.starting) {
            emit_out(out, "POOL_PLAN_STATUS=REJECTED\n");
            emit_out(out, "REJECT_REASON=UNRECONCILED_SBS_TRANSITION\n");
            exit_rc = EXIT_FAILURE;
        } else if (own.valid && own.pjobs.count > 0) {
            emit_out(out, "POOL_PLAN_STATUS=REJECTED\n");
            emit_out(out, "REJECT_REASON=UNRECONCILED_PENDING_JOBS\n");
            exit_rc = EXIT_FAILURE;
        } else {
            exit_rc = run_plan_body(out, &args, &rb, &s3, &eff_kb, &eff_act);
            if (exit_rc == 0 && args.sbs_exists) {
                const char *ost = "UNAVAILABLE";
                const char *ost_jd = "UNAVAILABLE";
                const char *ost_jq = "UNAVAILABLE";
                const char *ost_cl = "UNAVAILABLE";
                int ok_sbs;
                int ok_jd;
                int ok_jq;
                int ok_cl;
                /* Verify ALL FOUR owned object identities before reuse! */
                ok_sbs = verify_obj_identity(&args, "*SBSD", &own, &objd, &ost);
                ok_jd = verify_obj_identity(&args, "*JOBD", &own,
                                            &objd_jobd, &ost_jd);
                ok_jq = verify_obj_identity(&args, "*JOBQ", &own,
                                            &objd_jobq, &ost_jq);
                ok_cl = verify_obj_identity(&args, "*CLS", &own,
                                            &objd_cls, &ost_cl);
                own_ok = (ok_sbs && ok_jd && ok_jq && ok_cl) ? 1 : 0;
                emit_out(out, "SBSD_IDENTITY_STATUS=%s\n", ost);
                emit_out(out, "JOBD_IDENTITY_STATUS=%s\n", ost_jd);
                emit_out(out, "JOBQ_IDENTITY_STATUS=%s\n", ost_jq);
                emit_out(out, "CLS_IDENTITY_STATUS=%s\n", ost_cl);
                exit_rc = run_inspect_body(out, &args, &rb, &sbs, &jobq,
                                           own_ok,
                                           (own.valid && own.chgd) ? 1 : 0,
                                           1, eff_kb, 1, eff_act);
            }
        }
    } else if (args.action == ACT_CHECK_STOP_ID) {
        exit_rc = run_check_stop_id(out, &args, &sbs);
    } else if (args.action == ACT_CHECK_INACTIVE) {
        emit_out(out, "BENCH_VER=1.0\n");
        emit_out(out, "INPUT_MODE=%s\n", INPUT_MODE_TAG);
        emit_out(out, "ACTION=CHECK_INACTIVE\n");
        if (sbs.status == LAY_OK && str_eq_upper(sbs.sbs_status, "*INACTIVE")) {
            emit_out(out, "SBS_STATUS=*INACTIVE\n");
            exit_rc = 0;
        } else {
            emit_out(out, "SBS_STATUS=%s\n",
                    (sbs.status == LAY_OK) ? sbs.sbs_status : "UNAVAILABLE");
            if (sbs.err_id[0] != '\0') {
                emit_out(out, "SBS_API_ERR=%s\n", sbs.err_id);
            }
            exit_rc = EXIT_FAILURE;
        }
    } else if (args.action == ACT_VERIFY_ALLOC) {
        exit_rc = run_verify_action(out, &args, &rb, &s3, &job, 0);
    } else {
        exit_rc = run_verify_action(out, &args, &rb, &s3, &job, 1);
    }

    own_free(&own);
    emit_out(out, "BMPOOL_END=1\n");
    if (out != NULL) {
        if (fflush(out) == EOF || ferror(out)) {
            if (close_out) {
                (void)fclose(out);
            }
            abort();
        }
        if (close_out && fclose(out) == EOF) {
            abort();
        }
    }
    if (exit_rc != 0) {
        return fail_exit();
    }
    return 0;
}
