# Native private-pool checks

These are opt-in integration tests for an idle DSKBENCH/DBPOOL configured at
1024 KiB. Run in an isolated test window, with DSKBENCH in the library list.
They create/delete benchmark-owned definitions and start/end the subsystem.
Do not run against a subsystem hosting someone else's work.

Transfer these source members into DSKBENCH/QSOURCE using their filename stems.
Create BPOOL from BPOOL.PF, compile POOLPROBE with CRTBNDRPG, and compile the CL
members with CRTCLPGM. BPOOL is an append-only, 128-byte API probe capture.

- POOLTEST checks existing-object refusal, partial rollback and preservation of
  pre-existing class/subsystem definitions. It restores the benchmark job queue.
- POOLFAIL verifies that an ordinary *BASE job cannot pass the private-worker
  check, and that a mismatched configured size is rejected without startup.
- STATETEST accepts a 26-character qualified job name (job 10, user 10,
  number 6) for a real ended worker in OUTQ. It checks queued-state recognition
  and detection of an ended worker whose channel still says running. It creates
  and removes its own STATECHK data area, refusing a pre-existing object.
- POOLRTEST starts the 1024 KiB subsystem, submits POOLPROBE through its routing
  entry, waits for its BPOOL record, then stops it. Inspect BPOOL for actual runtime pool/size/class and use
  WRKACTJOB SBS(DBPOOL) to verify no active jobs remain.

POOLPROBE parameter WANT is packed DEC(7,0). For direct API inventory:

```text
CALL PGM(DSKBENCH/POOLPROBE) PARM(X'0000000F')
```

Never pass an ordinary numeric CALL literal: it has a different native ABI.
The public DSKBENCH and internal DSKWORK commands define typed parameters.

The complete workflow additionally requires guided and explicit current-job
regressions, small/above-pool private runs, saved-report/CSV assertions,
completed-run cleanup, and failure/cancellation observations. Evidence belongs
in your capture directory.
