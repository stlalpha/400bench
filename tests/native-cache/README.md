# Read-cache preparation checks

Compile PURGTEST.CLP on the target and call it in an isolated job whose QTEMP
has no BDATA. It creates only its own scratch file and verifies both successful
SETOBJACC purging and the fail-closed status returned when the file is absent.

Integration checks after deployment:

- Run the same 64-record/64-operation test with READCACHE(*NORMAL) and *PURGE.
- Require VERIFIED/PASS in both, correct mode on the card and saved report,
  and the corresponding value on each CSV workload and VERIFIED row.
- Check the complete physical-disk report and END OF REPORT footer.
- Review the job log for purge failures. Neither test establishes that every
  logical read reached physical media; the purge is only a phase-start request.
- Keep other compilers/benchmark runs off the machine for performance comparisons.

A test omitting READCACHE must now select *PURGE. Use explicit *NORMAL to
exercise normal caching. Omitting FORCE and POOLKB must select *EACH and 1024. This is a native integration test; local POSIX prototype
checks do not establish V3R2 compatibility.
