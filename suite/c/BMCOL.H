/* Portable C89 versioned measurement collector interface (BMCOL). */
#ifndef BMCOL_H
#define BMCOL_H

#include <stddef.h>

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

const char *bmcol_phase_str(enum bmcol_phase phase);
const char *bmcol_status_str(enum bmcol_status st);
const char *bmcol_scope_str(enum bmcol_scope sc);

void bmcol_decode_ssts0300(const unsigned char *buf, size_t buf_len,
                           const struct bmcol_pool_selector *sel,
                           struct bmcol_pool_snap *out);
void bmcol_decode_ssts0200(const unsigned char *buf, size_t buf_len,
                           struct bmcol_sys_snap *out);
void bmcol_decode_matrmd(const unsigned char *buf, size_t buf_len,
                         struct bmcol_dev_snap *out);
void bmcol_compute_interval(enum bmcol_phase phase,
                            const struct bmcol_obs *begin_obs,
                            const struct bmcol_obs *end_obs,
                            struct bmcol_interval *out);

#endif
