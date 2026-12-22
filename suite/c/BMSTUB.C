/* Portable C89 stub worker & exchange helper for BMDRV <-> C workers. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAX_TOKEN_LEN 32
#define MAX_PATH_LEN 256
#define MAX_EXCH_LINES 256
#define DUMP_CHUNK_LEN 80
#define MIN_EXCH_RCDLEN 100
#define MIN_EXCH_MAXMBRS 16
#define FILD0100_MIN_LEN 306
#define FILD0100_BUF_LEN 400

static const char INV_UPPER[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
static const char INV_DIGIT[] = "0123456789";

#ifdef __OS400__
#pragma linkage(QDBRTVFD, OS)
void QDBRTVFD(void *rcv, int *rcv_len, char *qual_ret, char *fmt,
              char *qual_in, char *rcdfmt, char *ovr, char *sys,
              char *fmttype, void *err);
#endif

struct stub_cfg {
    char op[MAX_TOKEN_LEN + 1];
    char run_id[MAX_TOKEN_LEN + 1];
    char release[MAX_TOKEN_LEN + 1];
    char workload[MAX_TOKEN_LEN + 1];
    char pool_req[MAX_TOKEN_LEN + 1];
    char actlvl_req[MAX_TOKEN_LEN + 1];
    char threads_req[MAX_TOKEN_LEN + 1];
    char mode[MAX_TOKEN_LEN + 1];
    char exch_file[MAX_TOKEN_LEN + 1];
    char exch_mbr[MAX_TOKEN_LEN + 1];
    char seq_file[MAX_TOKEN_LEN + 1];
    unsigned long seed;
    unsigned long budget_sec;
    unsigned long cpu_budget_sec;
    unsigned long page_budget_sec;
    unsigned long tx_budget_sec;
    unsigned long dataset_mult;
    int has_run_id;
    int has_workload;
    int has_seed;
    int has_budget;
    int reserve_owner;
#ifndef __OS400__
    char exch_host_path[MAX_PATH_LEN + 1];
    char seq_host_path[MAX_PATH_LEN + 1];
    char fild0100_file[MAX_PATH_LEN + 1];
    char sim_status[MAX_TOKEN_LEN + 1];
    char sim_err[MAX_TOKEN_LEN + 1];
    char sim_bad_runid[MAX_TOKEN_LEN + 1];
    char sim_worker_name[MAX_TOKEN_LEN + 1];
    unsigned long sim_rc;
    unsigned long sim_elapsed;
    unsigned long sim_units;
    int has_sim_status;
    int has_sim_err;
    int has_sim_bad_runid;
    int has_sim_worker_name;
    int has_sim_rc;
    int has_sim_elapsed;
    int has_sim_units;
    int sim_truncate;
    int sim_abort;
    int sim_dup_status;
    int sim_float_rc;
    int sim_omit_err;
    int sim_trailing_fail;
    int sim_blank_trailing_fail;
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

static int is_inv_upper(char c)
{
    return (c != '\0' && strchr(INV_UPPER, (int)(unsigned char)c) != NULL);
}

static int is_inv_digit(char c)
{
    return (c != '\0' && strchr(INV_DIGIT, (int)(unsigned char)c) != NULL);
}

static int is_inv_os400_name(const char *s)
{
    size_t i;
    size_t len = strlen(s);

    if (len == 0 || len > 10 || !is_inv_upper(s[0])) {
        return 0;
    }
    for (i = 1; i < len; i++) {
        if (!is_inv_upper(s[i]) && !is_inv_digit(s[i]) && s[i] != '_') {
            return 0;
        }
    }
    return 1;
}

static int is_valid_qual_file(const char *s, const char *req_file)
{
    const char *slash = strchr(s, '/');
    char lib[12];
    size_t lib_len;

    if (slash == NULL) {
        return 0;
    }
    lib_len = (size_t)(slash - s);
    if (lib_len == 0 || lib_len > 10) {
        return 0;
    }
    memcpy(lib, s, lib_len);
    lib[lib_len] = '\0';
    if (!is_inv_os400_name(lib)) {
        return 0;
    }
    return (strcmp(slash + 1, req_file) == 0);
}

static int is_valid_exch_mbr(const char *s, int allow_any_prefix)
{
    size_t i;

    if (strlen(s) != 10) {
        return 0;
    }
    if (allow_any_prefix) {
        if (s[0] != 'R' && s[0] != 'D' && s[0] != 'M' && s[0] != 'S') {
            return 0;
        }
    } else if (s[0] != 'R') {
        return 0;
    }
    for (i = 1; i < 10; i++) {
        if (!is_inv_digit(s[i])) {
            return 0;
        }
    }
    return 1;
}

static int is_valid_token(const char *s, size_t max_len)
{
    size_t i;
    size_t len = strlen(s);

    if (len == 0 || len > max_len) {
        return 0;
    }
    for (i = 0; i < len; i++) {
        char c = s[i];
        if (!is_inv_upper(c) && !is_inv_digit(c) &&
            c != '_' && c != '*') {
            return 0;
        }
    }
    return 1;
}

static int parse_u32(const char *s, unsigned long lo, unsigned long hi,
                     unsigned long *out)
{
    unsigned long acc;
    size_t i;
    size_t len = strlen(s);

    if (len == 0 || len > 10) {
        return 0;
    }
    acc = 0UL;
    for (i = 0; i < len; i++) {
        unsigned long d;
        const char *p = strchr(INV_DIGIT, (int)(unsigned char)s[i]);
        if (p == NULL) {
            return 0;
        }
        d = (unsigned long)(p - INV_DIGIT);
        if (acc > (2147483647UL - d) / 10UL) {
            return 0;
        }
        acc = acc * 10UL + d;
    }
    if (acc < lo || acc > hi) {
        return 0;
    }
    *out = acc;
    return 1;
}

static int copy_str(char *dst, size_t dst_sz, const char *src)
{
    size_t len = strlen(src);
    if (len == 0 || len >= dst_sz) {
        return 0;
    }
    memcpy(dst, src, len + 1);
    return 1;
}

static int parse_args(int argc, char **argv, struct stub_cfg *cfg)
{
    int i;
    int is_helper;

    memset(cfg, 0, sizeof(*cfg));
    (void)copy_str(cfg->op, sizeof(cfg->op), "WORK");
    (void)copy_str(cfg->mode, sizeof(cfg->mode), "NONINTERACTIVE");
    (void)copy_str(cfg->pool_req, sizeof(cfg->pool_req), "*AUTO");
    (void)copy_str(cfg->actlvl_req, sizeof(cfg->actlvl_req), "*AUTO");
    (void)copy_str(cfg->threads_req, sizeof(cfg->threads_req), "*AUTO");
    cfg->dataset_mult = 2UL;

    for (i = 1; i < argc; i++) {
        const char *arg = argv[i];
        const char *eq = strchr(arg, '=');
        size_t klen;
        const char *val;

        if (eq == NULL || eq == arg) {
            return 0;
        }
        klen = (size_t)(eq - arg);
        val = eq + 1;
        if (*val == '\0') {
            return 0;
        }

        if (klen == 2 && strncmp(arg, "OP", 2) == 0) {
            if (!is_valid_token(val, MAX_TOKEN_LEN) ||
                !copy_str(cfg->op, sizeof(cfg->op), val)) {
                return 0;
            }
        } else if (klen == 6 && strncmp(arg, "RUN_ID", 6) == 0) {
            if (!is_valid_token(val, MAX_TOKEN_LEN) ||
                !copy_str(cfg->run_id, sizeof(cfg->run_id), val)) {
                return 0;
            }
            cfg->has_run_id = 1;
        } else if (klen == 7 && strncmp(arg, "RELEASE", 7) == 0) {
            if (!is_valid_token(val, MAX_TOKEN_LEN) ||
                !copy_str(cfg->release, sizeof(cfg->release), val)) {
                return 0;
            }
        } else if (klen == 8 && strncmp(arg, "WORKLOAD", 8) == 0) {
            if (!is_valid_token(val, MAX_TOKEN_LEN) ||
                !copy_str(cfg->workload, sizeof(cfg->workload), val)) {
                return 0;
            }
            cfg->has_workload = 1;
        } else if (klen == 4 && strncmp(arg, "SEED", 4) == 0) {
            if (!parse_u32(val, 1UL, 2147483647UL, &cfg->seed)) {
                return 0;
            }
            cfg->has_seed = 1;
        } else if (klen == 10 && strncmp(arg, "BUDGET_SEC", 10) == 0) {
            if (!parse_u32(val, 1UL, 1800UL, &cfg->budget_sec)) {
                return 0;
            }
            cfg->has_budget = 1;
        } else if (klen == 14 && strncmp(arg, "CPU_BUDGET_SEC", 14) == 0) {
            if (!parse_u32(val, 0UL, 1800UL, &cfg->cpu_budget_sec)) {
                return 0;
            }
        } else if (klen == 15 && strncmp(arg, "PAGE_BUDGET_SEC", 15) == 0) {
            if (!parse_u32(val, 0UL, 1800UL, &cfg->page_budget_sec)) {
                return 0;
            }
        } else if (klen == 13 && strncmp(arg, "TX_BUDGET_SEC", 13) == 0) {
            if (!parse_u32(val, 0UL, 1800UL, &cfg->tx_budget_sec)) {
                return 0;
            }
        } else if (klen == 11 && strncmp(arg, "POOL_REQ_KB", 11) == 0) {
            if (!is_valid_token(val, MAX_TOKEN_LEN) ||
                !copy_str(cfg->pool_req, sizeof(cfg->pool_req), val)) {
                return 0;
            }
        } else if (klen == 10 && strncmp(arg, "ACTLVL_REQ", 10) == 0) {
            if (!is_valid_token(val, MAX_TOKEN_LEN) ||
                !copy_str(cfg->actlvl_req, sizeof(cfg->actlvl_req), val)) {
                return 0;
            }
        } else if (klen == 7 && strncmp(arg, "THREADS", 7) == 0) {
            unsigned long tmp_thr;
            if (strcmp(val, "*AUTO") != 0 &&
                !parse_u32(val, 1UL, 2147483647UL, &tmp_thr)) {
                return 0;
            }
            if (!copy_str(cfg->threads_req, sizeof(cfg->threads_req), val)) {
                return 0;
            }
        } else if (klen == 12 && strncmp(arg, "DATASET_MULT", 12) == 0) {
            if (!parse_u32(val, 1UL, 16UL, &cfg->dataset_mult)) {
                return 0;
            }
        } else if (klen == 4 && strncmp(arg, "MODE", 4) == 0) {
            if (!is_valid_token(val, MAX_TOKEN_LEN) ||
                !copy_str(cfg->mode, sizeof(cfg->mode), val)) {
                return 0;
            }
        } else if (klen == 9 && strncmp(arg, "EXCH_FILE", 9) == 0) {
            if (!is_valid_qual_file(val, "BMEXCH") ||
                !copy_str(cfg->exch_file, sizeof(cfg->exch_file), val)) {
                return 0;
            }
        } else if (klen == 8 && strncmp(arg, "EXCH_MBR", 8) == 0) {
            if (!copy_str(cfg->exch_mbr, sizeof(cfg->exch_mbr), val)) {
                return 0;
            }
        } else if (klen == 8 && strncmp(arg, "SEQ_FILE", 8) == 0) {
            if (!is_valid_qual_file(val, "BMRUNSEQ") ||
                !copy_str(cfg->seq_file, sizeof(cfg->seq_file), val)) {
                return 0;
            }
        } else if (klen == 13 && strncmp(arg, "RESERVE_OWNER", 13) == 0) {
            if (strcmp(val, "1") != 0) {
                return 0;
            }
            cfg->reserve_owner = 1;
#ifndef __OS400__
        } else if (klen == 14 && strncmp(arg, "EXCH_HOST_PATH", 14) == 0) {
            if (!copy_str(cfg->exch_host_path,
                          sizeof(cfg->exch_host_path), val)) {
                return 0;
            }
        } else if (klen == 13 && strncmp(arg, "SEQ_HOST_PATH", 13) == 0) {
            if (!copy_str(cfg->seq_host_path,
                          sizeof(cfg->seq_host_path), val)) {
                return 0;
            }
        } else if (klen == 13 && strncmp(arg, "FILD0100_FILE", 13) == 0) {
            if (!copy_str(cfg->fild0100_file,
                          sizeof(cfg->fild0100_file), val)) {
                return 0;
            }
        } else if (klen == 10 && strncmp(arg, "SIM_STATUS", 10) == 0) {
            if (!is_valid_token(val, MAX_TOKEN_LEN) ||
                !copy_str(cfg->sim_status, sizeof(cfg->sim_status), val)) {
                return 0;
            }
            cfg->has_sim_status = 1;
        } else if (klen == 7 && strncmp(arg, "SIM_ERR", 7) == 0) {
            if (!is_valid_token(val, MAX_TOKEN_LEN) ||
                !copy_str(cfg->sim_err, sizeof(cfg->sim_err), val)) {
                return 0;
            }
            cfg->has_sim_err = 1;
        } else if (klen == 13 && strncmp(arg, "SIM_BAD_RUNID", 13) == 0) {
            if (!is_valid_token(val, MAX_TOKEN_LEN) ||
                !copy_str(cfg->sim_bad_runid,
                          sizeof(cfg->sim_bad_runid), val)) {
                return 0;
            }
            cfg->has_sim_bad_runid = 1;
        } else if (klen == 10 && strncmp(arg, "SIM_WORKER", 10) == 0) {
            if (!is_valid_token(val, MAX_TOKEN_LEN) ||
                !copy_str(cfg->sim_worker_name,
                          sizeof(cfg->sim_worker_name), val)) {
                return 0;
            }
            cfg->has_sim_worker_name = 1;
        } else if (klen == 6 && strncmp(arg, "SIM_RC", 6) == 0) {
            if (!parse_u32(val, 0UL, 999UL, &cfg->sim_rc)) {
                return 0;
            }
            cfg->has_sim_rc = 1;
        } else if (klen == 11 && strncmp(arg, "SIM_ELAPSED", 11) == 0) {
            if (!parse_u32(val, 0UL, 86400UL, &cfg->sim_elapsed)) {
                return 0;
            }
            cfg->has_sim_elapsed = 1;
        } else if (klen == 9 && strncmp(arg, "SIM_UNITS", 9) == 0) {
            if (!parse_u32(val, 0UL, 2147483647UL, &cfg->sim_units)) {
                return 0;
            }
            cfg->has_sim_units = 1;
        } else if (klen == 12 && strncmp(arg, "SIM_TRUNCATE", 12) == 0) {
            if (strcmp(val, "1") != 0) {
                return 0;
            }
            cfg->sim_truncate = 1;
        } else if (klen == 9 && strncmp(arg, "SIM_ABORT", 9) == 0) {
            if (strcmp(val, "1") != 0) {
                return 0;
            }
            cfg->sim_abort = 1;
        } else if (klen == 14 && strncmp(arg, "SIM_DUP_STATUS", 14) == 0) {
            if (strcmp(val, "1") != 0) {
                return 0;
            }
            cfg->sim_dup_status = 1;
        } else if (klen == 12 && strncmp(arg, "SIM_FLOAT_RC", 12) == 0) {
            if (strcmp(val, "1") != 0) {
                return 0;
            }
            cfg->sim_float_rc = 1;
        } else if (klen == 12 && strncmp(arg, "SIM_OMIT_ERR", 12) == 0) {
            if (strcmp(val, "1") != 0) {
                return 0;
            }
            cfg->sim_omit_err = 1;
        } else if (klen == 17 &&
                   strncmp(arg, "SIM_TRAILING_FAIL", 17) == 0) {
            if (strcmp(val, "1") != 0) {
                return 0;
            }
            cfg->sim_trailing_fail = 1;
        } else if (klen == 23 &&
                   strncmp(arg, "SIM_BLANK_TRAILING_FAIL", 23) == 0) {
            if (strcmp(val, "1") != 0) {
                return 0;
            }
            cfg->sim_blank_trailing_fail = 1;
#endif
        } else {
            return 0;
        }
    }

    is_helper = (strcmp(cfg->op, "DUMP_EXCH") == 0 ||
                 strcmp(cfg->op, "INIT_SEQ") == 0 ||
                 strcmp(cfg->op, "NEXT_SEQ") == 0 ||
                 strcmp(cfg->op, "CHECK_EXCH") == 0);
    if (!is_helper && strcmp(cfg->op, "WORK") != 0) {
        return 0;
    }

    if (strcmp(cfg->op, "DUMP_EXCH") == 0) {
        if (cfg->exch_file[0] == '\0' || cfg->exch_mbr[0] == '\0' ||
            !is_valid_exch_mbr(cfg->exch_mbr, 1)) {
            return 0;
        }
        return 1;
    }
    if (strcmp(cfg->op, "INIT_SEQ") == 0 ||
        strcmp(cfg->op, "NEXT_SEQ") == 0) {
        return (cfg->seq_file[0] != '\0');
    }
    if (strcmp(cfg->op, "CHECK_EXCH") == 0) {
        return (cfg->exch_file[0] != '\0');
    }

    if (!cfg->has_run_id || !cfg->has_workload ||
        !cfg->has_seed || !cfg->has_budget) {
        return 0;
    }
    if ((cfg->exch_file[0] != '\0') != (cfg->exch_mbr[0] != '\0')) {
        return 0;
    }
    if (cfg->exch_mbr[0] != '\0' && !is_valid_exch_mbr(cfg->exch_mbr, 0)) {
        return 0;
    }
    return 1;
}

static void trim_crlf(char *s)
{
    size_t len = strlen(s);
    while (len > 0 && (s[len - 1] == '\n' || s[len - 1] == '\r' ||
                       s[len - 1] == ' ')) {
        s[len - 1] = '\0';
        len--;
    }
}

/* OP=DUMP_EXCH: emit C:/E: chunks (<=82 chars) preserving 100-char records. */
static int run_dump_exch(const struct stub_cfg *cfg)
{
    FILE *rfp;
    char line[256];
    unsigned long cnt = 0UL;
#ifdef __OS400__
    char path[MAX_PATH_LEN + 1];
    if (strlen(cfg->exch_file) + strlen(cfg->exch_mbr) + 3 > MAX_PATH_LEN) {
        return fail_exit();
    }
    sprintf(path, "%s(%s)", cfg->exch_file, cfg->exch_mbr);
    rfp = fopen(path, "r");
#else
    if (cfg->exch_host_path[0] == '\0') {
        return fail_exit();
    }
    rfp = fopen(cfg->exch_host_path, "r");
#endif
    if (rfp == NULL) {
        (void)fprintf(stderr, "BMSTUB ERROR: CANNOT READ EXCH MEMBER\n");
        return fail_exit();
    }

    while (fgets(line, (int)sizeof(line), rfp) != NULL) {
        size_t len;
        size_t off;
        if (cnt >= MAX_EXCH_LINES) {
            (void)fclose(rfp);
            if (fprintf(stdout, "BMREAD_OVERFLOW %d\n", MAX_EXCH_LINES) < 0 ||
                fflush(stdout) == EOF || ferror(stdout)) {
                abort();
            }
            return EXIT_SUCCESS;
        }
        trim_crlf(line);
        len = strlen(line);
        off = 0;
        while (len - off > DUMP_CHUNK_LEN) {
            if (fprintf(stdout, "C:%.*s\n", DUMP_CHUNK_LEN, line + off) < 0) {
                (void)fclose(rfp);
                abort();
            }
            off += DUMP_CHUNK_LEN;
        }
        if (fprintf(stdout, "E:%s\n", line + off) < 0) {
            (void)fclose(rfp);
            abort();
        }
        cnt++;
    }
    if (ferror(rfp)) {
        (void)fclose(rfp);
        return fail_exit();
    }
    (void)fclose(rfp);

    if (fprintf(stdout, "BMREAD_EOF %lu\n", cnt) < 0 ||
        fflush(stdout) == EOF || ferror(stdout)) {
        abort();
    }
    return EXIT_SUCCESS;
}

/* OP=INIT_SEQ: initialize an empty SEQ member to 0000000000 once. */
static int run_init_seq(const struct stub_cfg *cfg)
{
    FILE *fp;
    int ch;
    int err;
    const char *path;
#ifdef __OS400__
    char os_path[MAX_PATH_LEN + 1];
    if (strlen(cfg->seq_file) + 6 > MAX_PATH_LEN) {
        return fail_exit();
    }
    sprintf(os_path, "%s(SEQ)", cfg->seq_file);
    path = os_path;
#else
    if (cfg->seq_host_path[0] == '\0') {
        return fail_exit();
    }
    path = cfg->seq_host_path;
#endif

    fp = fopen(path, "r");
    if (fp == NULL) {
        return fail_exit();
    }
    ch = fgetc(fp);
    err = ferror(fp);
    (void)fclose(fp);
    if (err != 0) {
        return fail_exit();
    }
    if (ch != EOF) {
        /* Already initialized: preserve existing committed counter. */
        return EXIT_SUCCESS;
    }

    fp = fopen(path, "r+");
    if (fp == NULL) {
        return fail_exit();
    }
    if (fprintf(fp, "0000000000\n") < 0 || fflush(fp) == EOF || ferror(fp)) {
        (void)fclose(fp);
        abort();
    }
    if (fclose(fp) != 0) {
        abort();
    }
    return EXIT_SUCCESS;
}

/* OP=NEXT_SEQ: read & update committed counter in-place via r+ (no "w"). */
static int run_next_seq(const struct stub_cfg *cfg)
{
    FILE *fp;
    unsigned char raw[64];
    char digits10[11];
    size_t nread;
    size_t i;
    int saw_nl = 0;
    unsigned long cur = 0UL;
    unsigned long next_val;
    const char *path;
#ifdef __OS400__
    char os_path[MAX_PATH_LEN + 1];
    if (strlen(cfg->seq_file) + 6 > MAX_PATH_LEN) {
        return fail_exit();
    }
    sprintf(os_path, "%s(SEQ)", cfg->seq_file);
    path = os_path;
#else
    if (cfg->seq_host_path[0] == '\0') {
        return fail_exit();
    }
    path = cfg->seq_host_path;
#endif

    fp = fopen(path, "r+");
    if (fp == NULL) {
        return fail_exit();
    }
    nread = fread(raw, 1, sizeof(raw), fp);
    if (ferror(fp) || !feof(fp) || nread < 10) {
        (void)fclose(fp);
        return fail_exit();
    }
    /* Byte-by-byte check: 10 digits, optional spaces, optional single CRLF/LF. */
    for (i = 0; i < 10; i++) {
        char c = (char)raw[i];
        if (!is_inv_digit(c)) {
            (void)fclose(fp);
            return fail_exit();
        }
        digits10[i] = c;
    }
    digits10[10] = '\0';
    for (i = 10; i < nread; i++) {
        char c = (char)raw[i];
        if (saw_nl) {
            (void)fclose(fp);
            return fail_exit();
        }
        if (c == ' ') {
            continue;
        }
        if (c == '\r') {
            if (i + 1 >= nread || (char)raw[i + 1] != '\n') {
                (void)fclose(fp);
                return fail_exit();
            }
            i++;
            saw_nl = 1;
            continue;
        }
        if (c == '\n') {
            saw_nl = 1;
            continue;
        }
        (void)fclose(fp);
        return fail_exit();
    }
    if (!parse_u32(digits10, 0UL, 999998UL, &cur)) {
        (void)fclose(fp);
        return fail_exit();
    }
    next_val = cur + 1UL;

    if (fseek(fp, 0L, SEEK_SET) != 0) {
        (void)fclose(fp);
        return fail_exit();
    }
    sprintf(digits10, "%010lu", next_val);
    /* Rewrite only the 10 digit bytes, preserving validated padding/EOL. */
    if (fwrite(digits10, 1, 10, fp) != 10 ||
        fflush(fp) == EOF || ferror(fp)) {
        (void)fclose(fp);
        abort();
    }
    if (fclose(fp) != 0) {
        abort();
    }

    if (fprintf(stdout, "NEXT_SEQ=%lu\n", next_val) < 0 ||
        fflush(stdout) == EOF || ferror(stdout)) {
        abort();
    }
    return EXIT_SUCCESS;
}

/* Decode IBM QDBRTVFD FILD0100 fixed header (bytes_ret>=306, PF, 41, 304). */
static int decode_fild0100(const unsigned char *rcv, size_t buf_len)
{
    unsigned long bytes_ret;
    unsigned int maxmbrs;
    unsigned int rcdlen;

    if (buf_len < FILD0100_MIN_LEN) {
        return 0;
    }
    bytes_ret = ((unsigned long)rcv[0] << 24) |
                ((unsigned long)rcv[1] << 16) |
                ((unsigned long)rcv[2] << 8) |
                (unsigned long)rcv[3];
    if (bytes_ret < (unsigned long)FILD0100_MIN_LEN ||
        bytes_ret > (unsigned long)buf_len) {
        return 0;
    }
    /* Byte 8 bit 0x20: 0 = Physical File, 1 = Logical File. */
    if ((rcv[8] & 0x20U) != 0U) {
        return 0;
    }
    /* Qdbfhmxm at byte offset 41 (2-byte big-endian; 0 = *NOMAX). */
    maxmbrs = ((unsigned int)rcv[41] << 8) | (unsigned int)rcv[42];
    if ((maxmbrs & 0x8000U) != 0U) {
        return 0;
    }
    if (maxmbrs != 0U && maxmbrs < MIN_EXCH_MAXMBRS) {
        return 0;
    }
    /* Qdbfmxrl at byte offset 304 (2-byte big-endian unsigned). */
    rcdlen = ((unsigned int)rcv[304] << 8) | (unsigned int)rcv[305];
    if (rcdlen < MIN_EXCH_RCDLEN) {
        return 0;
    }
    return 1;
}

/* OP=CHECK_EXCH: non-destructively verify PF type, RCDLEN>=100, MAXMBRS. */
static int run_check_exch(const struct stub_cfg *cfg)
{
    unsigned char rcv[FILD0100_BUF_LEN];
#ifdef __OS400__
    char qual_in[20];
    char qual_ret[20];
    char fmt[8];
    char rcdfmt[10];
    char ovr[1];
    char sys[10];
    char fmttype[10];
    unsigned char err[16];
    int rcv_len = (int)sizeof(rcv);
    const char *slash = strchr(cfg->exch_file, '/');
    size_t lib_len;

    if (slash == NULL) {
        return fail_exit();
    }
    lib_len = (size_t)(slash - cfg->exch_file);
    memset(rcv, 0, sizeof(rcv));
    memset(qual_in, ' ', sizeof(qual_in));
    memcpy(qual_in, "BMEXCH", 6);
    memcpy(qual_in + 10, cfg->exch_file, lib_len);
    memcpy(fmt, "FILD0100", 8);
    memset(rcdfmt, ' ', sizeof(rcdfmt));
    ovr[0] = '0';
    memcpy(sys, "*LCL      ", 10);
    memcpy(fmttype, "*EXT      ", 10);
    memset(err, 0, sizeof(err));
    err[3] = 16;

    QDBRTVFD(rcv, &rcv_len, qual_ret, fmt, qual_in, rcdfmt,
             ovr, sys, fmttype, err);
    if (err[4] != 0 || err[5] != 0 || err[6] != 0 || err[7] != 0) {
        return fail_exit();
    }
    if (!decode_fild0100(rcv, sizeof(rcv))) {
        return fail_exit();
    }
    return EXIT_SUCCESS;
#else
    FILE *fp;
    size_t nread;

    if (cfg->fild0100_file[0] == '\0') {
        return fail_exit();
    }
    fp = fopen(cfg->fild0100_file, "rb");
    if (fp == NULL) {
        return fail_exit();
    }
    memset(rcv, 0, sizeof(rcv));
    nread = fread(rcv, 1, sizeof(rcv), fp);
    if (ferror(fp)) {
        (void)fclose(fp);
        return fail_exit();
    }
    (void)fclose(fp);
    if (!decode_fild0100(rcv, nread)) {
        return fail_exit();
    }
    return EXIT_SUCCESS;
#endif
}

static int write_exchange(FILE *fp, const struct stub_cfg *cfg)
{
    const char *out_run_id = cfg->run_id;
    const char *out_worker = "BMSTUB";
    const char *out_status = "OK";
    const char *out_err = "NONE";
    unsigned long out_rc = 0UL;
    unsigned long out_elapsed = 1UL;
    unsigned long out_units = 100UL;
    int emit_end = 1;

    if (strcmp(cfg->workload, "STUB") != 0) {
        out_status = "UNAVAILABLE";
        out_err = "UNSUPPORTED_WORKLOAD";
        out_rc = 2UL;
        out_elapsed = 0UL;
        out_units = 0UL;
    }

#ifndef __OS400__
    if (cfg->has_sim_bad_runid) {
        out_run_id = cfg->sim_bad_runid;
    }
    if (cfg->has_sim_worker_name) {
        out_worker = cfg->sim_worker_name;
    }
    if (cfg->has_sim_status) {
        out_status = cfg->sim_status;
    }
    if (cfg->has_sim_err) {
        out_err = cfg->sim_err;
    }
    if (cfg->has_sim_rc) {
        out_rc = cfg->sim_rc;
    }
    if (cfg->has_sim_elapsed) {
        out_elapsed = cfg->sim_elapsed;
    }
    if (cfg->has_sim_units) {
        out_units = cfg->sim_units;
    }
    if (cfg->sim_truncate) {
        emit_end = 0;
    }
#endif

    if (fprintf(fp, "EXCH_VER=1\n") < 0 ||
        fprintf(fp, "EXCH_RUN_ID=%s\n", out_run_id) < 0 ||
        fprintf(fp, "WORKER=%s\n", out_worker) < 0 ||
        fprintf(fp, "WORKLOAD=%s\n", cfg->workload) < 0) {
        return 0;
    }
#ifndef __OS400__
    if (cfg->sim_dup_status) {
        if (fprintf(fp, "WORKER_STATUS=FAILED\n") < 0) {
            return 0;
        }
    }
#endif
    if (fprintf(fp, "WORKER_STATUS=%s\n", out_status) < 0) {
        return 0;
    }
#ifndef __OS400__
    if (cfg->sim_float_rc) {
        if (fprintf(fp, "WORKER_RC=-0.0\n") < 0) {
            return 0;
        }
    } else
#endif
    if (fprintf(fp, "WORKER_RC=%lu\n", out_rc) < 0) {
        return 0;
    }
    if (fprintf(fp, "WORKER_ELAPSED_SEC=%lu\n", out_elapsed) < 0 ||
        fprintf(fp, "WORK_UNITS=%lu\n", out_units) < 0) {
        return 0;
    }
#ifndef __OS400__
    if (!cfg->sim_omit_err)
#endif
    {
        if (fprintf(fp, "WORKER_ERR=%s\n", out_err) < 0) {
            return 0;
        }
    }
    if (emit_end) {
        if (fprintf(fp, "EXCH_END=1\n") < 0) {
            return 0;
        }
    }
#ifndef __OS400__
    if (cfg->sim_trailing_fail) {
        if (fprintf(fp, "WORKER_STATUS=FAILED\n") < 0) {
            return 0;
        }
    }
    if (cfg->sim_blank_trailing_fail) {
        if (fprintf(fp, "\nWORKER_STATUS=FAILED\n") < 0) {
            return 0;
        }
    }
#endif
    if (fflush(fp) == EOF || ferror(fp)) {
        return 0;
    }
    return 1;
}

static int verify_exch_empty(const char *path)
{
    FILE *rfp;
    int ch;
    int err;

    rfp = fopen(path, "r");
    if (rfp == NULL) {
        return 0;
    }
    ch = fgetc(rfp);
    err = ferror(rfp);
    (void)fclose(rfp);
    return (ch == EOF && err == 0);
}

static int verify_exch_ownership(const char *path, const char *run_id)
{
    FILE *rfp;
    char line[128];
    char expect[64];

    rfp = fopen(path, "r");
    if (rfp == NULL) {
        return 0;
    }
    if (fgets(line, (int)sizeof(line), rfp) == NULL) {
        (void)fclose(rfp);
        return 0;
    }
    (void)fclose(rfp);

    trim_crlf(line);
    if (line[0] == '\0') {
        return 0;
    }
    sprintf(expect, "EXCH_OWNER=%s", run_id);
    return (strcmp(line, expect) == 0);
}

static int write_owner_reservation(FILE *fp, const char *run_id)
{
    if (fprintf(fp, "EXCH_OWNER=%s\n", run_id) < 0) {
        return 0;
    }
    if (fflush(fp) == EOF || ferror(fp)) {
        return 0;
    }
    return 1;
}

int main(int argc, char **argv)
{
    struct stub_cfg cfg;
    FILE *fp = stdout;
    int close_fp = 0;

    if (!parse_args(argc, argv, &cfg)) {
        (void)fprintf(stderr, "BMSTUB ERROR: INVALID ARGUMENTS\n");
        return fail_exit();
    }

    if (strcmp(cfg.op, "DUMP_EXCH") == 0) {
        return run_dump_exch(&cfg);
    }
    if (strcmp(cfg.op, "INIT_SEQ") == 0) {
        return run_init_seq(&cfg);
    }
    if (strcmp(cfg.op, "NEXT_SEQ") == 0) {
        return run_next_seq(&cfg);
    }
    if (strcmp(cfg.op, "CHECK_EXCH") == 0) {
        return run_check_exch(&cfg);
    }

#ifndef __OS400__
    if (cfg.sim_abort) {
        abort();
    }
    if (cfg.exch_host_path[0] != '\0') {
        if (cfg.reserve_owner) {
            if (!verify_exch_empty(cfg.exch_host_path)) {
                (void)fprintf(stderr,
                              "BMSTUB ERROR: EXCH MEMBER NOT EMPTY\n");
                return fail_exit();
            }
        } else {
            if (!verify_exch_ownership(cfg.exch_host_path, cfg.run_id)) {
                (void)fprintf(stderr,
                              "BMSTUB ERROR: EXCH OWNER MISMATCH\n");
                return fail_exit();
            }
        }
        fp = fopen(cfg.exch_host_path, "w");
        if (fp == NULL) {
            (void)fprintf(stderr, "BMSTUB ERROR: CANNOT OPEN EXCH PATH\n");
            return fail_exit();
        }
        close_fp = 1;
    }
#else
    if (cfg.exch_file[0] != '\0' && cfg.exch_mbr[0] != '\0') {
        char path[MAX_PATH_LEN + 1];
        if (strlen(cfg.exch_file) + strlen(cfg.exch_mbr) + 3 > MAX_PATH_LEN) {
            return fail_exit();
        }
        sprintf(path, "%s(%s)", cfg.exch_file, cfg.exch_mbr);
        if (cfg.reserve_owner) {
            if (!verify_exch_empty(path)) {
                (void)fprintf(stderr,
                              "BMSTUB ERROR: EXCH MEMBER NOT EMPTY\n");
                return fail_exit();
            }
        } else {
            if (!verify_exch_ownership(path, cfg.run_id)) {
                (void)fprintf(stderr,
                              "BMSTUB ERROR: EXCH OWNER MISMATCH\n");
                return fail_exit();
            }
        }
        fp = fopen(path, "w");
        if (fp == NULL) {
            (void)fprintf(stderr, "BMSTUB ERROR: CANNOT OPEN %s\n", path);
            return fail_exit();
        }
        close_fp = 1;
    }
#endif

    if (cfg.reserve_owner) {
        if (!write_owner_reservation(fp, cfg.run_id)) {
            if (close_fp) {
                (void)fclose(fp);
            }
            abort();
        }
    } else if (!write_exchange(fp, &cfg)) {
        if (close_fp) {
            (void)fclose(fp);
        }
        abort();
    }

    if (close_fp) {
        if (fclose(fp) != 0) {
            abort();
        }
    }

    return EXIT_SUCCESS;
}
