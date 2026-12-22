# Native disk-report regression fixtures

These inputs exercise the **compiled V3R2 PRTREPORT**, not a reimplementation of
its parser. In an isolated native job:

1. Duplicate the empty DSKBENCH/BIDLE, BDISK and BREPORT files into QTEMP.
2. Transfer `idle.txt` into QTEMP/BIDLE and `active.txt` into QTEMP/BDISK in ASCII
   mode, retaining leading spaces. Transfer `preamble.txt` to QTEMP/BREPORT to
   force this component test across several printed pages.
3. Compile the adjacent PRTFIX.CLP into a test program. CALL that program to
   establish overrides and invoke PRTREPORT within a single native call level.
   Separate FTP RCMD overrides do not survive until a later RCMD CALL.
4. CPYSPLF FILE(BRPRINT) TOFILE(a scratch 132-byte PF)
   JOB(*) SPLNBR(*LAST) MBROPT(*REPLACE). Download the PF as ASCII text.
5. Run `sh tests/check-native-disk-fixture.sh exported-report.txt`.
6. Delete only the test spool and scratch objects, or end the isolated job.

Assertions cover a known rate-times-duration result (12.3 x 10 = 123), legitimate
zero requests, repeated page headers without double-counting elapsed time,
unavailable rates, a zero-duration interval, 50%/100% busy bars, page-overflow handling, and the completion footer. A full native
benchmark smoke run separately checks actual snapshot capture, spool lifecycle,
report persistence, and integration with the existing card.

For FTP tests the spool belongs to the signed-on user's QPRTJOB, not the FTP
server job. Use its observed full job identifier instead of JOB(*), and identify
the DSKTEST spool explicitly before cleanup. Normal 5250 and submitted batch jobs
use their own job. Never delete other jobs' reports by assuming *LAST is yours.
