# Dedicated subsystem / fixed private pool

Status: native 1024 KiB execution validated on an IBM AS/400 9402-200 running OS/400 V3R2M0.
Current-job regression, below/above-pool workloads, *PURGE, reports, concurrent
submission refusal, ended-worker detection and normal cleanup were checked.

Private-pool execution submits the benchmark worker to DSKBENCH/DBPOOL and
keeps the interactive monitor in its original job. The default profile is
`POOLKB(1024) FORCE(*EACH) READCACHE(*PURGE)`. Select another private size in
the guide or use `POOLKB(*CURRENT)` to run in the current job. For example:

```text
DSKBENCH/DSKBENCH RECORDS(512) RANDOMOPS(64) POOLKB(1024)
```

512 records contain 2048 KiB of logical data. The 1024 KiB pool also holds code
and system data, so the dataset/pool ratio is context, not a cache-hit estimate.
A fixed pool encourages memory pressure; it does not guarantee that each read
reaches a platter, bypass controller caches, or isolate CPU and disk traffic.

## Configuration and allocation

The first private run creates DBPOOL definitions if its subsystem description
is absent. `DSKBENCH/DSKPOOL POOLKB(1024)` can provision them separately without
starting anything. Provisioning refuses existing object names and rolls back
only objects created by that invocation.

DBPOOL consists of an owner-managed job queue, class, and subsystem description,
with public authority excluded and no adopted authority. Subsystem pool 1 uses
*BASE for its monitor. Routing uses private pool 2 with activity level 1. The
subsystem, queue entry and routing entry each allow only one worker. The worker
class specifies priority 50 and a 2000 ms time slice.

Existing definitions must match the requested size. The benchmark does not
resize an existing subsystem automatically. To change the size, first ensure
DBPOOL is inactive and no benchmark is pending, then explicitly change its
private pool definition with CHGSBSD and use the matching POOLKB. Allowed
benchmark sizes are 1024–4096 KiB; this is a project bound, not an OS limit.

A DBLOCK data-area lock serializes benchmark controllers. Before starting an
inactive subsystem, the controller checks that *BASE would retain at least
QBASPOOL plus 1024 KiB. This is a conservative admission check, not a guarantee
against concurrent administrative changes. Existing active subsystems must be
idle and are left active afterward. A subsystem started by this invocation is
ended after the worker finishes; shutdown is checked before releasing the lock.
V3R2 can return CPF1606 while the ending subsystem locks its description. The
controller retries that transient allocation failure within a bounded wait,
and only accepts a successful API response confirming *INACTIVE.
Global QPFRADJ and other subsystems are never changed.

On a 16,384 KiB V3R2 test system (four pools: 5000, 5084, 300, 6000 KiB;
QPFRADJ 0; QBASPOOL 500 KiB), a 1024 KiB worker pool was selected for initial
testing.

## Runtime proof and reports

QUSRJOBI JOBI0150 identifies the worker's actual system pool, job type, priority
and time slice. QWCRSSTS SSTS0300 supplies actual allocated size, activity level,
subsystem identity and paging policy. The worker must be batch, outside *BASE,
in DSKBENCH/DBPOOL, at the requested size, activity 1, priority 50, slice 2000 ms
and *FIXED paging. Checks run before timing and at phase boundaries, including
before the final VERIFIED result. Missing or unexpected API data fails the run.
These are sampled checks, not continuous monitoring of administrative changes.

The readable report adds requested/actual KiB, runtime system pool, policy,
class, dataset/pool ratio and idle/workload database and non-database paging
rates. QWCRSSTS rates have 0.1/second resolution; elapsed intervals are HHMMSS.
The workload pool interval includes verification and report/disk-capture work;
it is not identical to the sum of timed data phases. Non-database paging can
include worker code. Disk-status figures still include all jobs on the machine.

The saved report also includes MATRMD read/write request and block-counter
changes for each device during the idle wait and the full BENCH call. These
snapshots do not reserve I/O or isolate the disks. They provide evidence of
system-wide disk activity while the private-pool workload runs. Counter
collection and its working storage add overhead; compare runs using the same
collector version. Dhrystone runs in the same worker after both disk windows have ended. Its
CPU score is displayed separately and the pool is checked again afterward.
The interactive card retains its application-rate view and adds the CPU score;
use DSKREPORT for device details, idle evidence and pool measurements.

Machine-readable history appends typed `pool` and `poolstats` sections linked
by run ID. Each section supplies its own header; consumers must honor headers.
Historical phase rows retain their format. The results card identifies the
execution mode; `DSKBENCH/DSKREPORT` opens saved readable reports later.

## Progress, cancellation and recovery

QSNDDTAQ/QRCVDTAQ carry phase-boundary progress to the controller. Timed inner
loops do not send progress. The worker owns its scratch files in QTEMP and
copies its finished card into a per-controller transfer file. The saved spool
report is produced before success is signaled. The progress display uses KEEP
to remain visible while the controller confirms subsystem shutdown.

In private mode, leaving the monitor with System Request does **not** cancel
the submitted worker. Use WRKSBMJOB to inspect or end the worker shown on the
progress screen. The worker can finish and save its report without a monitor.
A stopped monitor preserves resources while worker status is pending or unknown.
Do not delete them while the worker may still be running.

Run-scoped transfer file, data queue and status data area are named R followed
by the controller job number. A normal finish removes them. A later invocation
from that controller cleans up a known completed run; unknown/pending state
fails closed. If the controller was abruptly canceled, DBPOOL can remain active
and its lock can remain allocated in the controller job until sign-off. Inspect
WRKSBMJOB and the job log before ending that subsystem or removing stale objects.
A queued worker that never started requires manual inspection; the monitor does
not guess that it is safe to delete its channel.

## V3R2 compatibility evidence

Native layouts were checked against OS/400 V3R2 QSYSINC headers: QUSRJOBI
JOBI0150, QWCRSSTS SSTS0300, QWDRSBSD SBSI0100. On this machine,
QWCRSSTS requires the error-code argument; SBSD does not support *EXCLRD locks;
generic DLTOBJ is absent. The implementation uses a data-area mutex and the
native DLTSBSD/DLTCLS/DLTJOBQ deletion commands.

The September 1992 IBM CL reference SC41-0030-01, CRTSBSD pages P3-1079–1081, documents a fallback-to-*BASE failure mode
when a private pool cannot be allocated. That is why a successful STRSBS alone
is insufficient and the worker checks its actual allocation.

Newer IBM documentation, used with the archived layouts and native tests:

- [Retrieve System Status](https://www.ibm.com/docs/en/i/7.5.0?topic=ssw_ibm_i_75%2Fapis%2Fqwcrssts.html)
- [Retrieve Subsystem Information](https://www.ibm.com/docs/en/i/7.4.0?topic=q-retrieve-subsystem-information-qwdrsbsd)

## Internal interfaces

These are implementation interfaces, not supported entry points for callers:

- RUNBENCH validates the command/guide options, then selects RUNCORE or POOLRUN.
- POOLRUN owns the mutex, subsystem lifecycle, channel objects and terminal.
  DSKWORK supplies the correctly typed SBMJOB command interface to POOLWORK.
- RUNCORE owns worker QTEMP files, measurement intervals, saved report and
  card transfer. BENCH remains the timed record-I/O engine.
- PULSE verifies private execution and sends progress outside the timers.
  POOLWAIT receives progress and calls GUIDE from the controller job.
- POOLSTATE reads persistent channel state and detects a worker in *OUTQ;
  POOLCLEAN only removes resources for a known completed/failed worker.

The 128-byte progress message contains action at byte 1, step as seven numeric
characters at 2–8, duration in milliseconds at 9–23 and rate in thousandths of
operations/second at 24–38. P/D are phase/start-result messages; F/E terminate
the monitor with success/failure. The 27-byte status data area contains Q/R/S/F
(queued/running/success/failure), followed by the qualified worker job name once
it starts. A worker that remains queued for 60 empty polls returns control with
its resources retained for inspection.

POOLINFO's 128-byte record uses seven-character numeric fields for system pool,
size, reserved size, activity, priority and time slice (bytes 1–42); ten-character
pool/subsystem/library/paging names (43–82); elapsed HHMMSS (83–88); and four
ten-character rates in tenths/second (89–128): DB faults, DB pages, non-DB faults,
non-DB pages. Native probe captures preserve this raw record for verification.
