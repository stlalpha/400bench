#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
int dhrystone_entry(int, char **);
static int ticks, corrupt;
extern int Int_Glob;
static clock_t duration;
clock_t test_clock(void)
{
    if (ticks++ == 0) return (clock_t)0;
    if (corrupt) Int_Glob = -99;
    return duration;
}
int main(int argc, char **argv)
{
    char report[801], status, *args[4];
    args[0] = "DHRYSTONE"; args[1] = "25000";
    args[2] = report; args[3] = &status; report[800] = '\0';
    duration = 20 * CLOCKS_PER_SEC; ticks = 0;
    (void)argv;
    if (argc > 1) return dhrystone_entry(2, args);
    assert(dhrystone_entry(4, args) == 0);
    assert(status == 'S');
    assert(strstr(report, "1250.0 Dhrystones/s; 0.711 DMIPS"));
    assert(strstr(report, "Iterations: 25000; CPU seconds: 20.000000; validation PASS"));
    duration = 5 * CLOCKS_PER_SEC; ticks = 0;
    assert(dhrystone_entry(4, args) == 2);
    assert(status == 'T');
    assert(strstr(report, "score withheld"));
    assert(!strstr(report, "1250.0"));
    duration = 20 * CLOCKS_PER_SEC; ticks = 0; corrupt = 1;
    assert(dhrystone_entry(4, args) == 1);
    assert(status == 'F');
    assert(strstr(report, "Final-value validation failed"));
    assert(!strstr(report, "validation PASS"));
    corrupt = 0; duration = (clock_t)-1; ticks = 0;
    assert(dhrystone_entry(4, args) == 2);
    assert(status == 'F');
    assert(strstr(report, "CPU timer unavailable"));
    args[1] = "0";
    assert(dhrystone_entry(4, args) == 1);
    assert(status == 'F');
    assert(strstr(report, "FAILED; no CPU score"));
    assert(!strstr(report, "validation PASS"));
    /* Terminal output from integrated mode would precede this sole line. */
    puts("Dhrystone integration tests passed");
    return 0;
}
