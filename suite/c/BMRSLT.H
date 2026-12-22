/* Portable C89 structured result schema and persistence API (BMRSLT). */
#ifndef BMRSLT_H
#define BMRSLT_H

#include <limits.h>
#include <stddef.h>
#include <stdio.h>

/* Compile-time guards for portable C89 two-word 64-bit arithmetic. */
typedef char bm_assert_char_bit[(CHAR_BIT == 8) ? 1 : -1];
typedef char bm_assert_ulong_32[(sizeof(unsigned long) >= 4) ? 1 : -1];

#define BM_SCHEMA_VERSION "1.0"
#define BM_SCHEMA_MAJOR 1UL
#define BM_EXPORT_JSON_VERSION "1.0"
#define BM_EXPORT_CSV_VERSION "1.0"
#define BM_DEFAULT_RUN_VERSION "1.0"
#define BM_DEFAULT_WORKLOAD_VERSION "1.0"
#define BM_LEGACY_WORKLOAD_VERSION "LEGACY_V3R2_RPG"

#define BM_U32_MASK 0xFFFFFFFFUL
#define BM_STR_MAX 64
#define BM_LONG_STR_MAX 128
#define BM_MAX_PHASES 24

/*
 * Explicit quad-state tag for every recorded field.
 * PRESENT (including numeric 0) is strictly distinct from MISSING,
 * UNSUPPORTED, and INVALID so non-present states are never conflated with 0.
 */
enum bm_val_state {
    BM_VAL_MISSING = 0,
    BM_VAL_PRESENT = 1,
    BM_VAL_UNSUPPORTED = 2,
    BM_VAL_INVALID = 3
};

/* Portable C89 unsigned 64-bit integer (two 32-bit unsigned long halves). */
typedef struct {
    unsigned long hi;
    unsigned long lo;
} bm_u64_t;

typedef struct {
    enum bm_val_state state;
    bm_u64_t val;
} bm_u64_field_t;

/* Fixed-point non-negative decimal: value = scaled / (10^scale). */
typedef struct {
    enum bm_val_state state;
    bm_u64_t scaled;
    unsigned int scale;
} bm_dec_field_t;

typedef struct {
    enum bm_val_state state;
    char val[BM_STR_MAX];
} bm_str_field_t;

typedef struct {
    enum bm_val_state state;
    char val[BM_LONG_STR_MAX];
} bm_lstr_field_t;

/* Per-phase or concurrency-sweep measurement entry. */
typedef struct {
    char phase_name[32];
    char phase_kind[20];
    char workload_ver[32];
    bm_u64_field_t workers_n;
    bm_u64_field_t actlvl_req;
    bm_u64_field_t actlvl_grant;
    bm_u64_field_t setup_ms;
    bm_u64_field_t timed_work_ms;
    bm_u64_field_t verify_ms;
    bm_u64_field_t overhead_ms;
    bm_u64_field_t work_count;
    bm_u64_field_t failure_count;
    bm_u64_field_t retry_count;
    bm_u64_field_t lock_timeouts;
    bm_dec_field_t raw_rate;
    char raw_rate_unit[24];
    bm_dec_field_t secondary_rate;
    char secondary_rate_unit[24];
    bm_dec_field_t cpu_pct;
    bm_u64_field_t sample_count;
    bm_u64_field_t sample_interval_ms;
    bm_dec_field_t ci95_pct;
    bm_dec_field_t rse_pct;
    char phase_status[24];
} bm_phase_result_t;

/* Complete versioned benchmark run result record. */
typedef struct {
    /* Schema, run, and workload identity */
    char schema_version[16];
    char run_version[16];
    char workload_version[BM_STR_MAX];
    char run_id[BM_STR_MAX];
    bm_str_field_t run_timestamp_utc;
    bm_str_field_t input_mode;
    bm_str_field_t migrated_from;
    bm_u64_field_t legacy_omitted_rows;

    /* Release, architecture, and discovered processing facts */
    bm_str_field_t discovery_status;
    bm_str_field_t os_release;
    bm_str_field_t arch;
    bm_str_field_t model;
    bm_str_field_t sys_name;
    bm_str_field_t prcfeat;
    bm_u64_field_t threads;
    bm_str_field_t threads_src;
    bm_dec_field_t proc_cap;
    bm_u64_field_t main_stg_kb;
    bm_str_field_t main_stg_src;
    bm_str_field_t main_stg_exact;

    /* Compiler/build settings and RNG seed */
    bm_str_field_t compiler_name;
    bm_lstr_field_t compiler_opts;
    bm_str_field_t build_profile;
    bm_u64_field_t rng_seed;
    bm_str_field_t rng_algo;

    /* Pool, activity level, and global tuning */
    bm_str_field_t qpfradj;
    bm_str_field_t qmaxactlvl;
    bm_u64_field_t qbaspool_kb;
    bm_str_field_t qbaspool_exact;
    bm_u64_field_t pool_id;
    bm_str_field_t pool_name;
    bm_str_field_t pool_sbs;
    bm_str_field_t pool_sbslib;
    bm_str_field_t pool_paging;
    bm_u64_field_t pool_req_kb;
    bm_u64_field_t pool_grant_kb;
    bm_str_field_t pool_grant_exact;
    bm_u64_field_t actlvl_req;
    bm_u64_field_t actlvl_grant;
    bm_str_field_t pool_match_status;
    bm_str_field_t pool_effective_match;

    /* Dataset and index accounting */
    bm_dec_field_t dataset_mult;
    bm_u64_field_t dataset_kb;
    bm_u64_field_t index_kb;
    bm_u64_field_t total_storage_kb;
    bm_u64_field_t record_count;
    bm_u64_field_t record_bytes;
    bm_u64_field_t key_bytes;
    bm_u64_field_t index_count;

    /* Priming, durability, and concurrency settings */
    bm_str_field_t priming_mode;
    bm_u64_field_t priming_warmup_sec;
    bm_str_field_t durability_mode;
    bm_u64_field_t waitrcd_sec;
    bm_str_field_t concurrency_mode;
    bm_str_field_t sweep_spec;
    bm_u64_field_t wall_budget_sec;
    bm_u64_field_t cleanup_reserve_sec;

    /* Aggregate durations (milliseconds) */
    bm_u64_field_t setup_duration_ms;
    bm_u64_field_t timed_work_duration_ms;
    bm_u64_field_t verification_duration_ms;
    bm_u64_field_t collection_overhead_ms;
    bm_u64_field_t total_wall_duration_ms;

    /* Aggregate counts and terminal status */
    bm_u64_field_t total_work_count;
    bm_u64_field_t total_failure_count;
    bm_u64_field_t total_retry_count;
    char terminal_status[24];
    bm_str_field_t terminal_reason;

    /* Per-phase and sweep measurements */
    size_t phase_count;
    bm_phase_result_t phases[BM_MAX_PHASES];
} bm_result_t;

/* 64-bit unsigned helpers */
bm_u64_t bm_u64_zero(void);
bm_u64_t bm_u64_from_u32(unsigned long v);
int bm_u64_is_zero(bm_u64_t v);
int bm_u64_cmp(bm_u64_t a, bm_u64_t b);
int bm_u64_parse_dec(const char *s, bm_u64_t *out);
void bm_u64_to_dec(bm_u64_t v, char *out, size_t out_sz);

/* Tagged field helpers */
const char *bm_val_state_str(enum bm_val_state st);
void bm_u64_field_set(bm_u64_field_t *f, bm_u64_t v);
void bm_u64_field_set_state(bm_u64_field_t *f, enum bm_val_state st);
void bm_dec_field_set(bm_dec_field_t *f, bm_u64_t scaled, unsigned int scale);
void bm_dec_field_set_state(bm_dec_field_t *f, enum bm_val_state st,
                            unsigned int scale);
int bm_str_field_set(bm_str_field_t *f, const char *s);
void bm_str_field_set_state(bm_str_field_t *f, enum bm_val_state st);

/* Result lifecycle, validation, persistence, export, compatibility, legacy */
void bm_result_init(bm_result_t *res);
void bm_phase_init(bm_phase_result_t *ph);
int bm_result_validate(const bm_result_t *res, char *err, size_t err_sz);
int bm_result_write_kv(FILE *fp, const bm_result_t *res);
int bm_result_append_file(const char *path, const bm_result_t *res,
                          char *err, size_t err_sz);
int bm_result_load_file(const char *path, const char *run_id,
                        size_t target_idx, bm_result_t *out,
                        char *err, size_t err_sz);
int bm_result_ingest_disc(const char *disc_path, bm_result_t *res,
                          char *err, size_t err_sz);
int bm_result_export_json(FILE *fp, const bm_result_t *res);
int bm_result_export_csv(FILE *fp, const bm_result_t *res, int with_header);
int bm_result_check_compat(const bm_result_t *a, const bm_result_t *b,
                           char *reason, size_t reason_sz);
int bm_result_migrate_legacy(const char *legacy_path, const char *run_id,
                             bm_result_t *out, char *err, size_t err_sz);

#endif
