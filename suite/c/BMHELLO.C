/* Portable C89 smoke worker for the source-only benchmark suite. */
#include <stdio.h>
#include <stdlib.h>

int main(void)
{
    if (puts("BENCH_VER=1.0") == EOF ||
        puts("WORKER=BMHELLO") == EOF ||
        puts("WORKER_STATUS=READY") == EOF ||
        fflush(stdout) == EOF ||
        ferror(stdout)) {
        /*
         * OS/400 CALL does not treat a nonzero C main() return code as a
         * command escape message. Raising SIGABRT via ANSI C89 abort()
         * terminates the worker abnormally; exact OS/400 CALL escape-message
         * propagation remains pending live target qualification.
         */
        abort();
    }

    return 0;
}
