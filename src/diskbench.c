/* C89 baseline for native ILE C / IFS and POSIX hosts. */
#define _POSIX_C_SOURCE 200809L
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <fcntl.h>
#include <unistd.h>
#include <signal.h>
#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static volatile sig_atomic_t stopped = 0;
static unsigned long rng = 1;

static void stop_run(int sig)
{
    (void)sig;
    stopped = 1;
}

/* Fixed 32-bit sequence even when unsigned long is wider. */
static unsigned long next_random(void)
{
    rng = (rng * 1664525UL + 1013904223UL) & 0xffffffffUL;
    return rng;
}

static unsigned long random_block(unsigned long count)
{
    unsigned long value;
    unsigned long limit = 0xffffffffUL - (0xffffffffUL % count);
    do { value = next_random(); } while (value >= limit);
    return value % count;
}

static int number(const char *s, unsigned long max, unsigned long *out)
{
    char *end;
    unsigned long n;
    if (*s < '0' || *s > '9') return -1;
    errno = 0;
    n = strtoul(s, &end, 10);
    if (errno || *end || n == 0 || n > max) return -1;
    *out = n;
    return 0;
}

static double now(void)
{
    struct timeval tv;
    if (gettimeofday(&tv, NULL) != 0) return -1.0;
    return (double)tv.tv_sec + (double)tv.tv_usec / 1000000.0;
}

static int transfer(int fd, unsigned char *buf, size_t size, int writing)
{
    size_t done = 0;
    ssize_t n;
    while (done < size && !stopped) {
        if (writing) n = write(fd, buf + done, size - done);
        else n = read(fd, buf + done, size - done);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) {
            if (n == 0) errno = EIO;
            return -1;
        }
        done += (size_t)n;
    }
    if (stopped) { errno = EINTR; return -1; }
    return 0;
}

static int flush_file(int fd)
{
    int result;
    do { result = fsync(fd); } while (result < 0 && errno == EINTR && !stopped);
    return result;
}

static int phase(int fd, unsigned char *buf, unsigned long block,
                 unsigned long blocks, unsigned long ops, int writing,
                 int random_access, int sync_each, const char *name)
{
    unsigned long i, position;
    double start, end, elapsed;
    if (lseek(fd, (off_t)0, SEEK_SET) == (off_t)-1) return -1;
    start = now();
    if (start < 0) return -1;
    for (i = 0; i < ops; ++i) {
        if (stopped) { errno = EINTR; return -1; }
        if (random_access) {
            position = random_block(blocks);
            if (lseek(fd, (off_t)(position * block), SEEK_SET) == (off_t)-1)
                return -1;
        }
        /* Vary each write without timing a whole-buffer random generator. */
        if (writing) memcpy(buf, &i, sizeof(i));
        if (transfer(fd, buf, (size_t)block, writing) != 0) return -1;
        if (writing && sync_each && flush_file(fd) != 0) return -1;
    }
    /* Include final persistence request in every write phase's elapsed time. */
    if (writing && flush_file(fd) != 0) return -1;
    end = now();
    elapsed = end - start;
    if (end < 0 || elapsed <= 0) { errno = ERANGE; return -1; }
    printf("%s,%lu,%lu,%.6f,%.3f,%.3f,%.3f,%s\n", name, ops, block,
           elapsed, (double)ops / elapsed,
           (double)ops * (double)block / elapsed / 1048576.0,
           elapsed * 1000000.0 / (double)ops,
           writing ? (sync_each ? "each+end" : "end") : "none");
    return 0;
}

static void usage(const char *program)
{
    fprintf(stderr,
        "Usage: %s NEW_FILE [MiB [block_KiB [random_ops [end|each]]]]\n"
        "Defaults: 64 MiB, 64 KiB blocks, 1024 random operations, end flush.\n"
        "Limits: 1..1024 MiB, 1..1024 KiB; file size must divide into blocks.\n"
        "Scratch file is removed on normal completion or handled interruption.\n",
        program);
}

int main(int argc, char **argv)
{
    unsigned long mib = 64, kib = 64, ops = 1024;
    unsigned long bytes, block, blocks, i;
    unsigned char *buf;
    int fd, status = EXIT_FAILURE, sync_each = 0;
    if (argc == 2 && strcmp(argv[1], "--help") == 0) {
        usage(argv[0]); return EXIT_SUCCESS;
    }
    if (argc < 2 || argc > 6 ||
        (argc > 2 && number(argv[2], 1024, &mib)) ||
        (argc > 3 && number(argv[3], 1024, &kib)) ||
        (argc > 4 && number(argv[4], 1000000000UL, &ops)) ||
        (argc > 5 && strcmp(argv[5], "end") && strcmp(argv[5], "each"))) {
        usage(argv[0]); return EXIT_FAILURE;
    }
    if (argc > 5) sync_each = strcmp(argv[5], "each") == 0;
    bytes = mib * 1048576UL;
    block = kib * 1024UL;
    if (bytes % block != 0) {
        fprintf(stderr, "File size must be an exact multiple of block size.\n");
        return EXIT_FAILURE;
    }
    blocks = bytes / block;
    buf = (unsigned char *)malloc((size_t)block);
    if (!buf) { perror("buffer allocation"); return EXIT_FAILURE; }
    for (i = 0; i < block; ++i) buf[i] = (unsigned char)(next_random() >> 24);
    signal(SIGINT, stop_run);
    signal(SIGTERM, stop_run);
    /* Never truncate or follow a pre-existing final path, including symlinks. */
    fd = open(argv[1], O_CREAT | O_EXCL | O_RDWR, S_IRUSR | S_IWUSR);
    if (fd < 0) { perror("create scratch file"); free(buf); return EXIT_FAILURE; }
    fprintf(stderr, "diskbench: %lu MiB, %lu KiB blocks, %lu random ops, "
            "flush=%s, queue depth=1, seed=1\n", mib, kib, ops,
            sync_each ? "each" : "end");
    fprintf(stderr, "Buffered IFS/POSIX I/O; reads may be cached. "
            "Timing uses wall clock; keep system time stable.\n");
    printf("phase,operations,block_bytes,seconds,iops,mib_per_second,"
           "mean_operation_us,flush\n");
    /* Initialization allocates and flushes the entire dataset, outside timing. */
    for (i = 0; i < blocks; ++i) {
        memcpy(buf, &i, sizeof(i));
        if (transfer(fd, buf, (size_t)block, 1) != 0) goto failure;
    }
    if (flush_file(fd) != 0) goto failure;
    if (phase(fd, buf, block, blocks, blocks, 1, 0, sync_each,
              "sequential_write") != 0) goto failure;
    if (phase(fd, buf, block, blocks, blocks, 0, 0, 0,
              "sequential_read") != 0) goto failure;
    rng = 1;
    if (phase(fd, buf, block, blocks, ops, 1, 1, sync_each,
              "random_write") != 0) goto failure;
    rng = 1;
    if (phase(fd, buf, block, blocks, ops, 0, 1, 0,
              "random_read") != 0) goto failure;
    if (fflush(stdout) != 0) goto failure;
    status = EXIT_SUCCESS;
    goto cleanup;
failure:
    perror("benchmark incomplete");
cleanup:
    if (close(fd) != 0) { perror("close"); status = EXIT_FAILURE; }
    if (unlink(argv[1]) != 0) { perror("remove scratch file"); status = EXIT_FAILURE; }
    free(buf);
    return status;
}
