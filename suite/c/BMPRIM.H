/* Portable C89 deterministic workload primitives for the AS/400 suite. */
#ifndef BMPRIM_H
#define BMPRIM_H

#include <stddef.h>

/* Primitive contract and wire format versions. */
#define BM_PRIM_VERSION        1UL
#define BM_RECORD_VERSION      1UL
#define BM_RECORD_MAGIC        0x424D5231UL
#define BM_RECORD_HDR_LEN      32UL
#define BM_RECORD_MAX_PAYLOAD  65504UL

/* Fixed-width unsigned 32-bit mask and bounds. */
#define BM_U32_MASK            0xFFFFFFFFUL
#define BM_U32_MAX             0xFFFFFFFFUL

/* Knuth MMIX 64-bit LCG constants: X_{n+1} = (X_n * A + C) mod 2^64. */
#define BM_LCG_MULT_HI         0x5851F42DUL
#define BM_LCG_MULT_LO         0x4C957F2DUL
#define BM_LCG_INC_HI          0x14057B7EUL
#define BM_LCG_INC_LO          0xF767814FUL
#define BM_LCG_DEFAULT_SEED_LO 1UL

/*
 * Explicit fixed-width unsigned 32-bit and 64-bit types in strict ANSI C89.
 * bm_u32 holds a logical 32-bit unsigned value masked to BM_U32_MASK.
 * bm_u64 holds a logical 64-bit unsigned value as two 32-bit words (hi, lo)
 * without relying on C99 64-bit integer extensions or stdint headers.
 */
typedef unsigned long bm_u32;

typedef struct bm_u64_s {
    bm_u32 hi;
    bm_u32 lo;
} bm_u64;

/* Explicit status codes returned by checked primitives. */
typedef enum bm_status_e {
    BM_OK = 0,
    BM_ERR_INVALID_ARG = 1,
    BM_ERR_OVERFLOW = 2,
    BM_ERR_UNDERFLOW = 3,
    BM_ERR_DIV_ZERO = 4,
    BM_ERR_UNSUPPORTED_REP = 5,
    BM_ERR_CORRUPT_RECORD = 6,
    BM_ERR_VERSION_MISMATCH = 7,
    BM_ERR_IDENTITY_MISMATCH = 8,
    BM_ERR_CHECKSUM_MISMATCH = 9,
    BM_ERR_BUFFER_TOO_SMALL = 10,
    BM_ERR_SELF_TEST_FAIL = 11
} bm_status;

typedef enum bm_endian_e {
    BM_ENDIAN_UNKNOWN = 0,
    BM_ENDIAN_BIG = 1,
    BM_ENDIAN_LITTLE = 2
} bm_endian;

typedef struct bm_rep_info_s {
    unsigned long char_bits;
    unsigned long uchar_max;
    unsigned long ulong_bytes;
    unsigned long ulong_bits;
    unsigned long size_t_bytes;
    bm_endian endian;
} bm_rep_info;

/* Explicit 64-bit LCG state with recorded initial seed and step counter. */
typedef struct bm_lcg_s {
    bm_u64 initial_seed;
    bm_u64 state;
    bm_u64 steps;
    int step_overflow;
} bm_lcg;

/* Portable record identity, version, and integrity metadata. */
typedef struct bm_record_id_s {
    bm_u32 version;
    bm_u32 record_id;
    bm_u32 generation;
    bm_u32 seed_lo;
    bm_u32 worker_id;
    bm_u32 payload_len;
    bm_u32 checksum;
} bm_record_id;

/* Diagnostic detail for the built-in deterministic self-test. */
typedef struct bm_selftest_result_s {
    bm_status overall;
    int rep_ok;
    int vectors_ok;
    int arith_ok;
    int bounded_ok;
    int record_ok;
} bm_selftest_result;

/* Status name helper (EBCDIC/ASCII-safe uppercase token). */
const char *bm_status_name(bm_status st);

/* Representation validation (rejects unsupported integer/byte assumptions). */
bm_endian bm_detect_endian_bytes(const unsigned char *bytes, size_t nbytes);
bm_status bm_validate_rep_params(unsigned long char_bits,
                                 unsigned long uchar_max,
                                 unsigned long ulong_bytes,
                                 unsigned long ulong_bits,
                                 unsigned long size_t_bytes,
                                 bm_u32 u32_mask_check,
                                 bm_u32 shift31_check);
bm_status bm_check_representation(bm_rep_info *out);

/* Checked 32-bit unsigned arithmetic. */
bm_status bm_u32_add(bm_u32 a, bm_u32 b, bm_u32 *out);
bm_status bm_u32_sub(bm_u32 a, bm_u32 b, bm_u32 *out);
bm_status bm_u32_mul(bm_u32 a, bm_u32 b, bm_u32 *out);

/* Portable 64-bit unsigned constructors, comparisons, and checked math. */
bm_u64 bm_u64_zero(void);
bm_u64 bm_u64_max(void);
bm_u64 bm_u64_make(bm_u32 hi, bm_u32 lo);
bm_u64 bm_u64_from_u32(bm_u32 v);
int bm_u64_is_zero(bm_u64 v);
int bm_u64_cmp(bm_u64 a, bm_u64 b);

bm_status bm_u64_add(bm_u64 a, bm_u64 b, bm_u64 *out);
bm_status bm_u64_add_u32(bm_u64 a, bm_u32 b, bm_u64 *out);
bm_status bm_u64_sub(bm_u64 a, bm_u64 b, bm_u64 *out);
bm_status bm_u64_mul(bm_u64 a, bm_u64 b, bm_u64 *out);
bm_status bm_u64_mul_u32(bm_u64 a, bm_u32 b, bm_u64 *out);
bm_status bm_u64_divmod(bm_u64 num, bm_u64 den, bm_u64 *quot, bm_u64 *rem);
bm_status bm_u64_scale_div(bm_u64 val, bm_u64 mul_factor,
                           bm_u64 div_factor, bm_u64 *out);

/* Decimal and hex formatting/parsing for 64-bit unsigned values. */
bm_status bm_u64_to_dec(bm_u64 v, char *out, size_t out_sz);
bm_status bm_u64_to_hex(bm_u64 v, char *out, size_t out_sz);
bm_status bm_u64_parse_dec(const char *s, bm_u64 *out);

/* Endian-independent big-endian serialization helpers. */
void bm_put_be32(unsigned char *buf, bm_u32 v);
bm_u32 bm_get_be32(const unsigned char *buf);
void bm_put_be64(unsigned char *buf, bm_u64 v);
bm_u64 bm_get_be64(const unsigned char *buf);

/* Explicit 64-bit LCG (upper 32 bits output) and bounded-key selection. */
void bm_lcg_init(bm_lcg *rng, bm_u64 seed);
void bm_lcg_init_u32(bm_lcg *rng, bm_u32 seed_lo);
bm_u64 bm_lcg_derive_seed(bm_u64 base_seed, bm_u32 worker_id,
                          bm_u32 stream_id);
bm_u32 bm_lcg_next(bm_lcg *rng);
bm_status bm_lcg_next_bounded_u32(bm_lcg *rng, bm_u32 count, bm_u32 *out);
bm_status bm_lcg_next_key_1based(bm_lcg *rng, bm_u32 key_count, bm_u32 *out);
bm_status bm_lcg_next_range_u32(bm_lcg *rng, bm_u32 min_val, bm_u32 max_val,
                                bm_u32 *out);
bm_status bm_scratch_key_make(bm_u32 base_records, bm_u32 worker_id,
                              bm_u32 slots_per_worker, bm_u32 slot_idx,
                              bm_u32 *out_key);

/* Portable IEEE 802.3 CRC-32 (endian- and character-set-independent). */
bm_u32 bm_crc32_init(void);
bm_status bm_crc32_update(bm_u32 *crc, const unsigned char *data, size_t len);
bm_u32 bm_crc32_final(bm_u32 crc);

/* Portable record encode, payload generation, and verification. */
bm_status bm_record_encode(const bm_record_id *spec, unsigned char *buf,
                           size_t buf_len, bm_u32 *out_checksum);
bm_status bm_record_verify(const unsigned char *buf, size_t buf_len,
                           const bm_record_id *expected,
                           bm_record_id *out_parsed);

/* Built-in deterministic self-test suite. */
bm_status bm_prim_selftest(bm_selftest_result *out);

#endif /* BMPRIM_H */
