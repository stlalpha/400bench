# Native guided workflow checks

Build BGUIDE and GUIDE, then rebuild BENCH, RUNBENCH, DSKBENCH, BSCREEN,
and RPTVIEW using the README build commands. Run these checks in a dedicated
5250 session with no pre-existing QTEMP benchmark files.

1. Add DSKBENCH to the library list. Enter `DSKBENCH` without parameters.
   Expect setup, 64 records, 64 random operations, *NONE, and *NORMAL.
2. Enter zero records. Expect a validation message and no benchmark start.
   Repeat for zero random operations, an invalid write policy, and an invalid
   cache policy. F12 must return without creating benchmark data or results.
3. Reopen setup, choose 64/64 and *PURGE, and press Enter. Observe preparation,
   a running workload, and completed-phase results on the progress card.
   Completed measurements must remain visible as subsequent phases run.
4. Expect VERIFIED / PASS on the final card with 64 records and *PURGE.
   F6 notes must use plain language for short runs; F12 returns; F3 exits.
   The saved report and six CSV rows must identify the same run and mode.
5. Run `DSKBENCH RECORDS(1) RANDOMOPS(1)`. It must skip setup, reset all progress
   rows, and finish with *NORMAL. This checks repeated calls in one job.
6. Submit `DSKBENCH/DSKBENCH RECORDS(1) RANDOMOPS(1)` in batch. It must produce
   VERIFIED CSV data and a saved report without attempting display I/O.
   Batch `RECORDS(*SELECT)` must fail without creating benchmark files.

Screen writes occur before phase timers or after their final timestamp. The
stage bar counts completed phases; it is not a time estimate. The aggregate
disk interval includes terminal updates and background work.

The MCP terminal tool holds its session lock until Enter returns or times out
after 60 seconds. Read-only snapshots cannot run through that lock. The live
progress capture used 512 records and 64 random operations so the run was still
active when the tool released its lock; the earlier 64/64 run checked setup
and final results. A tool timeout does not cancel the host benchmark.

Validate the saved native screen captures with:

```sh
sh tests/check-native-guide.sh <capture-dir>
```
