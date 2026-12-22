/* Portable uncompiled REXX run driver for the AS/400 benchmark suite. */
/* Entry: STRREXPRC SRCMBR(BMDRV) SRCFILE(BMSUITE/QREXSRC) PARM('...') */
/* Validates KEY=VALUE options, reserves monotonic RUN_ID, verifies PF, */
/* binds EXCH_OWNER, enforces budget, and reads exchanges via BMREAD. */
numeric digits 12
stamp = date('S') time('L') time('R')
parse var stamp ymd tl t_init

parse upper arg raw_args
raw_args = strip(raw_args)

/* Approved defaults */
lib = 'BMSUITE'
release = ''
workload = 'STUB'
worker = 'BMSTUB'
seed = '1'
poolkb = '*AUTO'
actlvl = '*AUTO'
dsmult = '2'
budget_sec = '1800'
mode = 'NONINTERACTIVE'
dryrun = 'NO'
do_build = 'NO'
do_disc = 'YES'
threads_ovr = '*NONE'
exchlib = 'QTEMP'
runseq = '*AUTO'
pre_elapsed = '*NONE'
start_date = '*NONE'
start_time = '*NONE'
jobnum = '*NONE'

seen_keys = ' '
validfirst = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
validname = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_'
digits = '0123456789'

/* Parse and strictly validate space-delimited KEY=VALUE options. */
rest = raw_args
do while rest <> ''
  parse var rest tok rest
  tok = strip(tok)
  rest = strip(rest)
  if tok == '' then iterate

  eqpos = pos('=', tok)
  if eqpos < 2 then do
    say 'BMSUITE DRIVER ERROR: MALFORMED OPTION' tok
    say 'RUN STATUS=FAILED'
    exit 8
  end

  k = substr(tok, 1, eqpos - 1)
  v = substr(tok, eqpos + 1)
  if v == '' then do
    say 'BMSUITE DRIVER ERROR: EMPTY VALUE FOR' k
    say 'RUN STATUS=FAILED'
    exit 8
  end

  if pos(' 'k' ', seen_keys) > 0 then do
    say 'BMSUITE DRIVER ERROR: DUPLICATE OPTION' k
    say 'RUN STATUS=FAILED'
    exit 8
  end
  seen_keys = seen_keys''k' '

  select
    when k == 'LIB' then lib = v
    when k == 'RELEASE' then release = v
    when k == 'WORKLOAD' then workload = v
    when k == 'WORKER' then worker = v
    when k == 'SEED' then seed = v
    when k == 'POOLKB' then poolkb = v
    when k == 'ACTLVL' then actlvl = v
    when k == 'DSMULT' then dsmult = v
    when k == 'BUDGET' then budget_sec = v
    when k == 'MODE' then mode = v
    when k == 'DRYRUN' then dryrun = v
    when k == 'BUILD' then do_build = v
    when k == 'DISCOVER' then do_disc = v
    when k == 'THREADS' then threads_ovr = v
    when k == 'EXCHLIB' then exchlib = v
    when k == 'RUNSEQ' then runseq = v
    when k == 'PRE_ELAPSED' then pre_elapsed = v
    when k == 'START_DATE' then start_date = v
    when k == 'START_TIME' then start_time = v
    when k == 'JOBNUM' then jobnum = v
    otherwise do
      say 'BMSUITE DRIVER ERROR: UNKNOWN OPTION' k
      say 'RUN STATUS=FAILED'
      exit 8
    end
  end
end

/* Validate portable object names (CCSID-invariant, 1..10 chars). */
if is_name(lib) = 0 then do
  say 'BMSUITE DRIVER ERROR: INVALID LIB' lib
  say 'RUN STATUS=FAILED'
  exit 8
end
if is_name(worker) = 0 then do
  say 'BMSUITE DRIVER ERROR: INVALID WORKER' worker
  say 'RUN STATUS=FAILED'
  exit 8
end
if is_name(exchlib) = 0 then do
  say 'BMSUITE DRIVER ERROR: INVALID EXCHLIB' exchlib
  say 'RUN STATUS=FAILED'
  exit 8
end

/* Validate target release against approved release table. */
if release == '' then do
  say 'BMSUITE DRIVER ERROR: RELEASE IS REQUIRED'
  say 'RUN STATUS=FAILED'
  exit 8
end
select
  when release == 'V2R3M0' then rel_ok = 1
  when release == 'V3R1M0' then rel_ok = 1
  when release == 'V3R2M0' then rel_ok = 1
  when release == 'V4R4M0' then rel_ok = 1
  when release == 'V5R2M0' then rel_ok = 1
  otherwise do
    say 'BMSUITE DRIVER ERROR: UNSUPPORTED RELEASE' release
    say 'RUN STATUS=FAILED'
    exit 8
  end
end

/* Validate workload, mode, and boolean switches. */
select
  when workload == 'STUB' then wl_ok = 1
  when workload == 'ALL' then wl_ok = 1
  when workload == 'CPU' then wl_ok = 1
  when workload == 'PAGING' then wl_ok = 1
  when workload == 'TX' then wl_ok = 1
  otherwise do
    say 'BMSUITE DRIVER ERROR: INVALID WORKLOAD' workload
    say 'RUN STATUS=FAILED'
    exit 8
  end
end

if mode <> 'NONINTERACTIVE' & mode <> 'INTERACTIVE' then do
  say 'BMSUITE DRIVER ERROR: INVALID MODE' mode
  say 'RUN STATUS=FAILED'
  exit 8
end
if dryrun <> 'NO' & dryrun <> 'YES' then do
  say 'BMSUITE DRIVER ERROR: INVALID DRYRUN' dryrun
  say 'RUN STATUS=FAILED'
  exit 8
end
if do_build <> 'NO' & do_build <> 'YES' then do
  say 'BMSUITE DRIVER ERROR: INVALID BUILD' do_build
  say 'RUN STATUS=FAILED'
  exit 8
end
if do_disc <> 'NO' & do_disc <> 'YES' then do
  say 'BMSUITE DRIVER ERROR: INVALID DISCOVER' do_disc
  say 'RUN STATUS=FAILED'
  exit 8
end

/* Validate and canonicalize numeric options via verify(..., digits) = 0. */
if is_uint_range(seed, 1, 2147483647) = 0 then do
  say 'BMSUITE DRIVER ERROR: INVALID SEED' seed
  say 'RUN STATUS=FAILED'
  exit 8
end
seed = seed + 0
if poolkb <> '*AUTO' then do
  if is_uint_range(poolkb, 256, 2147483647) = 0 then do
    say 'BMSUITE DRIVER ERROR: INVALID POOLKB' poolkb
    say 'RUN STATUS=FAILED'
    exit 8
  end
  poolkb = poolkb + 0
end
if actlvl <> '*AUTO' then do
  if is_uint_range(actlvl, 1, 32767) = 0 then do
    say 'BMSUITE DRIVER ERROR: INVALID ACTLVL' actlvl
    say 'RUN STATUS=FAILED'
    exit 8
  end
  actlvl = actlvl + 0
end
if is_uint_range(dsmult, 1, 16) = 0 then do
  say 'BMSUITE DRIVER ERROR: INVALID DSMULT' dsmult
  say 'RUN STATUS=FAILED'
  exit 8
end
dsmult = dsmult + 0
if is_uint_range(budget_sec, 120, 1800) = 0 then do
  say 'BMSUITE DRIVER ERROR: INVALID BUDGET' budget_sec
  say 'RUN STATUS=FAILED'
  exit 8
end
budget_sec = budget_sec + 0
if threads_ovr <> '*NONE' then do
  if is_uint_range(threads_ovr, 1, 2147483647) = 0 then do
    say 'BMSUITE DRIVER ERROR: INVALID THREADS' threads_ovr
    say 'RUN STATUS=FAILED'
    exit 8
  end
  threads_ovr = threads_ovr + 0
end
if runseq <> '*AUTO' then do
  if is_uint_range(runseq, 0, 9999) = 0 then do
    say 'BMSUITE DRIVER ERROR: INVALID RUNSEQ' runseq
    say 'RUN STATUS=FAILED'
    exit 8
  end
end
if jobnum <> '*NONE' then do
  if length(jobnum) <> 6 then bad_job = 1
  else if verify(jobnum, digits) <> 0 then bad_job = 1
  else bad_job = 0
  if bad_job = 1 then do
    say 'BMSUITE DRIVER ERROR: INVALID JOBNUM' jobnum
    say 'RUN STATUS=FAILED'
    exit 8
  end
end
if pre_elapsed <> '*NONE' & start_time <> '*NONE' then do
  say 'BMSUITE DRIVER ERROR: SPECIFY PRE_ELAPSED OR START_TIME, NOT BOTH'
  say 'RUN STATUS=FAILED'
  exit 8
end
if start_date <> '*NONE' & start_time == '*NONE' then do
  say 'BMSUITE DRIVER ERROR: START_DATE REQUIRES START_TIME'
  say 'RUN STATUS=FAILED'
  exit 8
end

/* Compute fractional launch-boundary overhead from coherent entry stamp. */
hms = substr(tl, 1, 2)substr(tl, 4, 2)substr(tl, 7, 2)
usec = substr(tl, 10, 6)
if verify(usec, digits) <> 0 then usec = '000000'
now_frac = (usec + 0) / 1000000

launch_elapsed = 0
if pre_elapsed <> '*NONE' then do
  if is_uint_range(pre_elapsed, 0, 86400) = 0 then do
    say 'BMSUITE DRIVER ERROR: INVALID PRE_ELAPSED' pre_elapsed
    say 'RUN STATUS=FAILED'
    exit 8
  end
  launch_elapsed = pre_elapsed + 0
end
else if start_time <> '*NONE' then do
  if length(start_time) <> 6 then bad_st = 1
  else if verify(start_time, digits) <> 0 then bad_st = 1
  else if substr(start_time, 1, 2) > 23 then bad_st = 1
  else if substr(start_time, 3, 2) > 59 then bad_st = 1
  else if substr(start_time, 5, 2) > 59 then bad_st = 1
  else bad_st = 0
  if bad_st = 1 then do
    say 'BMSUITE DRIVER ERROR: INVALID START_TIME' start_time
    say 'RUN STATUS=FAILED'
    exit 8
  end
  st_s = hms_to_sec(start_time)
  now_s = hms_to_sec(hms)
  if start_date == '*NONE' then do
    if now_s + now_frac < st_s then do
      say 'BMSUITE DRIVER ERROR: START_TIME IS IN THE FUTURE' start_time
      say 'RUN STATUS=FAILED'
      exit 8
    end
    launch_elapsed = (now_s - st_s) + now_frac
  end
  else do
    sd_days = ymd_to_days(start_date)
    now_days = ymd_to_days(ymd)
    if sd_days < 0 then do
      say 'BMSUITE DRIVER ERROR: INVALID START_DATE' start_date
      say 'RUN STATUS=FAILED'
      exit 8
    end
    if now_days < 0 then do
      say 'BMSUITE DRIVER ERROR: INVALID SYSTEM DATE' ymd
      say 'RUN STATUS=FAILED'
      exit 8
    end
    day_diff = now_days - sd_days
    if day_diff < 0 then do
      say 'BMSUITE DRIVER ERROR: START_DATE IS IN THE FUTURE' start_date
      say 'RUN STATUS=FAILED'
      exit 8
    end
    if day_diff > 1 then do
      say 'BMSUITE DRIVER ERROR: START_DATE EXPIRED' start_date
      say 'BUDGET_STATUS=OVERRUN'
      say 'RUN STATUS=FAILED'
      exit 8
    end
    launch_elapsed = day_diff * 86400 + (now_s - st_s) + now_frac
    if launch_elapsed < 0 then do
      say 'BMSUITE DRIVER ERROR: START_TIME IS IN THE FUTURE' start_time
      say 'RUN STATUS=FAILED'
      exit 8
    end
    if launch_elapsed > 86400 then do
      say 'BMSUITE DRIVER ERROR: START_DATE EXPIRED' start_date
      say 'BUDGET_STATUS=OVERRUN'
      say 'RUN STATUS=FAILED'
      exit 8
    end
  end
end

/* Reject unsupported stub workload combinations before work starts. */
if worker == 'BMSTUB' & workload <> 'STUB' then do
  say 'BMSUITE DRIVER ERROR: WORKLOAD' workload 'UNAVAILABLE FOR BMSTUB'
  say 'WORKER_STATUS=UNAVAILABLE'
  say 'RUN STATUS=FAILED'
  exit 8
end

cleanup_tail_sec = 60
exch_file = exchlib'/BMEXCH'
seq_file = lib'/BMRUNSEQ'
if runseq == '*AUTO' then base_seq = random(0, 9999)
else base_seq = runseq + 0

/* Check deadline BEFORE executing the first object command. */
if dryrun == 'NO' then do
  if check_setup_budget(launch_elapsed + time('E'), budget_sec, cleanup_tail_sec) = 0 then do
    say 'RUN STATUS=FAILED'
    exit 8
  end
end

if dryrun == 'YES' then do
  startup_raw = launch_elapsed + time('E')
  startup_sec = trunc(startup_raw)
  say 'BENCH_VER=1.0'
  say 'DRIVER=BMDRV'
  say 'RUN_ID=*DRYRUN'
  say 'CFG_LIB='lib
  say 'CFG_RELEASE='release
  say 'CFG_WORKLOAD='workload
  say 'CFG_WORKER='worker
  say 'CFG_SEED='seed
  say 'CFG_POOLKB='poolkb
  say 'CFG_ACTLVL='actlvl
  say 'CFG_DSMULT='dsmult
  say 'CFG_BUDGET_SEC='budget_sec
  say 'CFG_CLEANUP_TAIL_SEC='cleanup_tail_sec
  say 'CFG_MODE='mode
  say 'CFG_DRYRUN='dryrun
  say 'CFG_BUILD='do_build
  say 'CFG_DISCOVER='do_disc
  say 'CFG_THREADS_OVR='threads_ovr
  say 'CFG_EXCH_FILE='exch_file
  say 'CFG_EXCH_MBR=*DRYRUN'
  say 'LAUNCH_ELAPSED_SEC='trunc(launch_elapsed)
  say 'STARTUP_SEC='startup_sec
  work_raw = budget_sec - startup_raw - cleanup_tail_sec
  work_budget_sec = trunc(work_raw)
  if work_budget_sec < 0 then work_budget_sec = 0
  say 'WORK_BUDGET_SEC='work_budget_sec
  say 'BUDGET_STATUS=PLANNED'
  say 'RUN STATUS=DRYRUN'
  exit 0
end

/* Optional build step (runs first so BMSTUB exists even on clean library). */
build_sec = 0
build_status = 'SKIPPED'
if do_build == 'YES' then do
  t_b0 = time('E')
  address command 'CHKOBJ OBJ('lib'/QREXSRC) OBJTYPE(*FILE) MBR(BMBUILD)'
  if rc <> 0 then do
    say 'BMSUITE DRIVER ERROR: MISSING' lib'/QREXSRC(BMBUILD) MSGID='rc
    say 'BUILD_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end

  bld_tok = 'BLD'ymd'_'hms'_'usec
  q_before = queued()
  cmd = 'STRREXPRC SRCMBR(BMBUILD) SRCFILE('lib'/QREXSRC)'
  cmd = cmd "PARM('"lib" "release" PUBLISH="bld_tok"')"
  address command cmd
  bld_cmd_rc = rc

  q_added = queued() - q_before
  bld_res = ''
  if q_added > 0 then do
    do qk = 1 to q_added
      parse pull qline
      if qk = 1 then bld_res = strip(qline)
    end
  end

  if bld_cmd_rc <> 0 then do
    say 'BMSUITE DRIVER ERROR: BUILD FAILED MSGID='bld_cmd_rc
    say 'BUILD_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end
  if q_added <> 1 then do
    say 'BMSUITE DRIVER ERROR: BUILD DID NOT PUBLISH EXPLICIT SUCCESS'
    say 'BUILD_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end
  if (bld_res == 'BMBUILD_OK 'bld_tok' 'lib' 'release) = 0 then do
    say 'BMSUITE DRIVER ERROR: UNEXPECTED BUILD RESULT' bld_res
    say 'BUILD_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end

  address command 'CHKOBJ OBJ('lib'/BMHELLO) OBJTYPE(*PGM)'
  if rc <> 0 then do
    say 'BMSUITE DRIVER ERROR: MISSING' lib'/BMHELLO AFTER BUILD MSGID='rc
    say 'BUILD_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end
  address command 'CHKOBJ OBJ('lib'/BMDISC) OBJTYPE(*PGM)'
  if rc <> 0 then do
    say 'BMSUITE DRIVER ERROR: MISSING' lib'/BMDISC AFTER BUILD MSGID='rc
    say 'BUILD_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end
  address command 'CHKOBJ OBJ('lib'/BMSTUB) OBJTYPE(*PGM)'
  if rc <> 0 then do
    say 'BMSUITE DRIVER ERROR: MISSING' lib'/BMSTUB AFTER BUILD MSGID='rc
    say 'BUILD_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end

  build_sec = trunc(time('E') - t_b0)
  if build_sec < 0 then build_sec = 0
  build_status = 'OK'
end

/* Verify BMSTUB helper exists before PF inspection & monotonic RUN_ID. */
address command 'CHKOBJ OBJ('lib'/BMSTUB) OBJTYPE(*PGM)'
if rc <> 0 then do
  say 'BMSUITE DRIVER ERROR: MISSING' lib'/BMSTUB MSGID='rc
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end

/* Ensure & non-destructively inspect BMEXCH PF (RCDLEN>=100, MAXMBRS). */
if ensure_exch_file(lib, exch_file) = 0 then do
  say 'RUN STATUS=FAILED'
  exit 8
end

/* Allocate 1-to-1 monotonic sequence from LIB/BMRUNSEQ (all paths incl JOBNUM). */
id_seq = alloc_monotonic_seq(lib, seq_file, exch_file, hms, usec, base_seq)
if id_seq == '' then do
  say 'BMSUITE DRIVER ERROR: UNABLE TO ALLOCATE MONOTONIC RUN_ID'
  say 'RUN STATUS=FAILED'
  exit 8
end
seq6 = right(id_seq, 6, '0')
if jobnum <> '*NONE' then run_id = 'BM'ymd'_'hms'_'jobnum'_'seq6
else run_id = 'BM'ymd'_'hms'_'usec'_'seq6

/* Allocate local exchange member independently (never alters RUN_ID). */
alloc_res = alloc_mbr(exch_file, 'R', hms, usec, id_seq)
if alloc_res == '' then do
  say 'BMSUITE DRIVER ERROR: UNABLE TO ALLOCATE EXCHANGE MEMBER'
  say 'RUN STATUS=FAILED'
  exit 8
end
parse var alloc_res exch_mbr .

/* Record startup elapsed and expose resolved configuration before work. */
startup_raw = launch_elapsed + time('E')
startup_sec = trunc(startup_raw)

say 'BENCH_VER=1.0'
say 'DRIVER=BMDRV'
say 'RUN_ID='run_id
say 'CFG_LIB='lib
say 'CFG_RELEASE='release
say 'CFG_WORKLOAD='workload
say 'CFG_WORKER='worker
say 'CFG_SEED='seed
say 'CFG_POOLKB='poolkb
say 'CFG_ACTLVL='actlvl
say 'CFG_DSMULT='dsmult
say 'CFG_BUDGET_SEC='budget_sec
say 'CFG_CLEANUP_TAIL_SEC='cleanup_tail_sec
say 'CFG_MODE='mode
say 'CFG_DRYRUN='dryrun
say 'CFG_BUILD='do_build
say 'CFG_DISCOVER='do_disc
say 'CFG_THREADS_OVR='threads_ovr
say 'CFG_EXCH_FILE='exch_file
say 'CFG_EXCH_MBR='exch_mbr
say 'LAUNCH_ELAPSED_SEC='trunc(launch_elapsed)
say 'STARTUP_SEC='startup_sec
say 'BUILD_STATUS='build_status
say 'BUILD_SEC='build_sec

/* Check budget before optional capability discovery step. */
if check_setup_budget(launch_elapsed + time('E'), budget_sec, cleanup_tail_sec) = 0 then do
  say 'RUN STATUS=FAILED'
  exit 8
end

/* Optional capability discovery: ILE C stdout -> member, read via BMREAD. */
disc_sec = 0
disc_status = 'SKIPPED'
resolved_threads = '*AUTO'
if threads_ovr <> '*NONE' then resolved_threads = threads_ovr

if do_disc == 'YES' then do
  t_d0 = time('E')
  address command 'CHKOBJ OBJ('lib'/BMDISC) OBJTYPE(*PGM)'
  if rc <> 0 then do
    say 'BMSUITE DRIVER ERROR: MISSING' lib'/BMDISC MSGID='rc
    say 'DISCOVERY_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end
  dsc_alloc = alloc_mbr(exch_file, 'D', hms, usec, id_seq)
  if dsc_alloc == '' then do
    say 'BMSUITE DRIVER ERROR: UNABLE TO ALLOCATE DISCOVERY CAPTURE MEMBER'
    say 'DISCOVERY_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end
  parse var dsc_alloc dsc_mbr .

  dparms = "'RELEASE="release"'"
  if threads_ovr <> '*NONE' then
    dparms = dparms "'THREADS_OVERRIDE="threads_ovr"'"

  cmd = 'OVRDBF FILE(STDOUT) TOFILE('exch_file') MBR('dsc_mbr')'
  address command cmd
  if rc <> 0 then do
    say 'BMSUITE DRIVER ERROR: OVRDBF STDOUT FAILED FOR DISCOVERY MSGID='rc
    say 'DISCOVERY_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end

  cmd = 'CALL PGM('lib'/BMDISC) PARM('dparms')'
  address command cmd
  dsc_cmd_rc = rc

  address command 'DLTOVR FILE(STDOUT)'
  if rc <> 0 then do
    say 'BMSUITE DRIVER ERROR: DLTOVR STDOUT FAILED AFTER DISCOVERY MSGID='rc
    say 'DISCOVERY_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end

  if dsc_cmd_rc <> 0 then do
    say 'BMSUITE DRIVER ERROR: CAPABILITY DISCOVERY FAILED MSGID='dsc_cmd_rc
    say 'DISCOVERY_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end

  rd_cnt = read_member(lib, exch_file, dsc_mbr, hms, usec, id_seq)
  if rd_cnt < 0 then do
    say 'DISCOVERY_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end

  dsc_stat_val = ''
  dsc_stat_cnt = 0
  dsc_threads = ''
  dsc_thr_cnt = 0
  do didx = 1 to rd_cnt
    drec = strip(rd_line.didx)
    deqp = pos('=', drec)
    if deqp < 2 then iterate
    dk = strip(substr(drec, 1, deqp - 1))
    dv = strip(substr(drec, deqp + 1))
    if dk == 'DISCOVERY_STATUS' then do
      dsc_stat_val = dv
      dsc_stat_cnt = dsc_stat_cnt + 1
    end
    else if dk == 'THREADS' then do
      dsc_threads = dv
      dsc_thr_cnt = dsc_thr_cnt + 1
    end
  end

  if dsc_stat_cnt <> 1 then do
    say 'BMSUITE DRIVER ERROR: MISSING OR DUPLICATE DISCOVERY_STATUS'
    say 'DISCOVERY_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end
  if dsc_stat_val <> 'OK' & dsc_stat_val <> 'DEGRADED' then do
    say 'BMSUITE DRIVER ERROR: DISCOVERY REPORTED' dsc_stat_val
    say 'DISCOVERY_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end
  if dsc_thr_cnt <> 1 then do
    say 'BMSUITE DRIVER ERROR: MISSING OR DUPLICATE THREADS IN DISCOVERY'
    say 'DISCOVERY_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end
  if is_uint_range(dsc_threads, 1, 2147483647) = 0 then do
    say 'BMSUITE DRIVER ERROR: INVALID THREADS IN DISCOVERY' dsc_threads
    say 'DISCOVERY_STATUS=FAILED'
    say 'RUN STATUS=FAILED'
    exit 8
  end
  dsc_threads = dsc_threads + 0
  if threads_ovr <> '*NONE' then do
    if dsc_threads <> threads_ovr then do
      say 'BMSUITE DRIVER ERROR: DISCOVERY THREADS MISMATCH OVERRIDE'
      say 'DISCOVERY_STATUS=FAILED'
      say 'RUN STATUS=FAILED'
      exit 8
    end
  end

  disc_status = dsc_stat_val
  resolved_threads = dsc_threads

  disc_sec = trunc(time('E') - t_d0)
  if disc_sec < 0 then disc_sec = 0
  say 'PRIVATE_POOL_GRANT=DEFERRED'
  say 'DISCOVERY_STATUS='disc_status
  if disc_status == 'DEGRADED' & workload <> 'STUB' then do
    say 'BMSUITE DRIVER ERROR: DEGRADED DISCOVERY BLOCKS WORKLOAD' workload
    say 'RUN STATUS=FAILED'
    exit 8
  end
end
else do
  say 'PRIVATE_POOL_GRANT=DEFERRED'
  say 'DISCOVERY_STATUS=SKIPPED'
end
say 'DISC_SEC='disc_sec
say 'RESOLVED_THREADS='resolved_threads

/* Verify worker program exists and stamp positive EXCH_OWNER=<run_id>. */
address command 'CHKOBJ OBJ('lib'/'worker') OBJTYPE(*PGM)'
if rc <> 0 then do
  say 'BMSUITE DRIVER ERROR: MISSING' lib'/'worker 'MSGID='rc
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end

oparms = "'RUN_ID="run_id"' 'WORKLOAD=STUB' 'SEED=1' 'BUDGET_SEC=1'"
oparms = oparms "'EXCH_FILE="exch_file"' 'EXCH_MBR="exch_mbr"'"
oparms = oparms "'RESERVE_OWNER=1'"
address command 'CALL PGM('lib'/BMSTUB) PARM('oparms')'
if rc <> 0 then do
  say 'BMSUITE DRIVER ERROR: EXCH_OWNER RESERVATION FAILED MSGID='rc
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end

/* Build static worker parameters BEFORE taking the final dispatch sample. */
wbase = "'RUN_ID="run_id"'"
wbase = wbase "'RELEASE="release"'"
wbase = wbase "'WORKLOAD="workload"'"
wbase = wbase "'SEED="seed"'"
wbase = wbase "'POOL_REQ_KB="poolkb"'"
wbase = wbase "'ACTLVL_REQ="actlvl"'"
wbase = wbase "'THREADS="resolved_threads"'"
wbase = wbase "'DATASET_MULT="dsmult"'"
wbase = wbase "'MODE="mode"'"
wbase = wbase "'EXCH_FILE="exch_file"'"
wbase = wbase "'EXCH_MBR="exch_mbr"'"

/* Final dispatch sample with ZERO blocking SAYs before CALL. */
cleanup_cutoff_raw = budget_sec - cleanup_tail_sec
t_w0 = time('E')
dispatch_raw = launch_elapsed + t_w0
setup_sec = trunc(dispatch_raw)
rem_after_setup_raw = budget_sec - dispatch_raw
work_budget_raw = cleanup_cutoff_raw - dispatch_raw
work_budget_sec = trunc(work_budget_raw)

if dispatch_raw > budget_sec then do
  say 'SETUP_SEC='setup_sec
  say 'WORK_BUDGET_SEC='work_budget_sec
  say 'BUDGET_STATUS=OVERRUN'
  say 'BMSUITE DRIVER ERROR: SETUP EXCEEDED WALL BUDGET'
  say 'RUN STATUS=FAILED'
  exit 8
end
if work_budget_sec < 1 then do
  say 'SETUP_SEC='setup_sec
  say 'WORK_BUDGET_SEC='work_budget_sec
  say 'BUDGET_STATUS=EXHAUSTED'
  say 'BMSUITE DRIVER ERROR: RUN BUDGET EXHAUSTED BEFORE WORKER DISPATCH'
  say 'RUN STATUS=FAILED'
  exit 8
end

rem_int = trunc(rem_after_setup_raw)
cpu_budget_sec = trunc(rem_int * 10 / 100)
if cpu_budget_sec > 60 then cpu_budget_sec = 60
page_budget_sec = trunc(rem_int * 15 / 100)
if page_budget_sec > 120 then page_budget_sec = 120
if cpu_budget_sec > work_budget_sec then cpu_budget_sec = work_budget_sec
if cpu_budget_sec + page_budget_sec > work_budget_sec then
  page_budget_sec = work_budget_sec - cpu_budget_sec
tx_budget_sec = work_budget_sec - cpu_budget_sec - page_budget_sec

wparms = wbase "'BUDGET_SEC="work_budget_sec"'"
wparms = wparms "'CPU_BUDGET_SEC="cpu_budget_sec"'"
wparms = wparms "'PAGE_BUDGET_SEC="page_budget_sec"'"
wparms = wparms "'TX_BUDGET_SEC="tx_budget_sec"'"

cmd = 'CALL PGM('lib'/'worker') PARM('wparms')'
address command cmd
worker_call_rc = rc
t_w1 = time('E')
worker_finish_raw = launch_elapsed + t_w1
worker_wall_raw = t_w1 - t_w0
if worker_wall_raw < 0 then worker_wall_raw = 0
worker_wall_sec = trunc(worker_wall_raw)

say 'SETUP_SEC='setup_sec
say 'WORK_BUDGET_SEC='work_budget_sec
say 'CPU_BUDGET_SEC='cpu_budget_sec
say 'PAGE_BUDGET_SEC='page_budget_sec
say 'TX_BUDGET_SEC='tx_budget_sec

if worker_call_rc <> 0 then do
  say 'BMSUITE DRIVER ERROR: WORKER CALL FAILED MSGID='worker_call_rc
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end

/* Read worker exchange via fresh BMREAD invocation (L: framed EOF). */
w_cnt = read_member(lib, exch_file, exch_mbr, hms, usec, id_seq)
if w_cnt < 0 then do
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end

exch_ver = ''
exch_run_id = ''
exch_worker = ''
exch_workload = ''
exch_status = ''
exch_rc = ''
exch_elapsed = ''
exch_units = ''
exch_err = ''
exch_end = ''
seen_ek = ' '
dup_ek = ''
saw_end = 0
trailing_rec = ''

do idx = 1 to w_cnt
  rec = strip(rd_line.idx)
  if rec == '' then iterate
  if saw_end = 1 then do
    trailing_rec = rec
    leave
  end
  eqp = pos('=', rec)
  if eqp < 2 then iterate
  ek = strip(substr(rec, 1, eqp - 1))
  ev = strip(substr(rec, eqp + 1))
  if pos(' 'ek' ', seen_ek) > 0 then do
    dup_ek = ek
    leave
  end
  seen_ek = seen_ek''ek' '
  select
    when ek == 'EXCH_VER' then exch_ver = ev
    when ek == 'EXCH_RUN_ID' then exch_run_id = ev
    when ek == 'WORKER' then exch_worker = ev
    when ek == 'WORKLOAD' then exch_workload = ev
    when ek == 'WORKER_STATUS' then exch_status = ev
    when ek == 'WORKER_RC' then exch_rc = ev
    when ek == 'WORKER_ELAPSED_SEC' then exch_elapsed = ev
    when ek == 'WORK_UNITS' then exch_units = ev
    when ek == 'WORKER_ERR' then exch_err = ev
    when ek == 'EXCH_END' then do
      exch_end = ev
      saw_end = 1
    end
    otherwise nop
  end
end

/* Validate explicit worker exchange contract fail-closed (strict ==). */
if dup_ek <> '' then do
  say 'BMSUITE DRIVER ERROR: DUPLICATE EXCHANGE KEY' dup_ek
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end
if trailing_rec <> '' then do
  say 'BMSUITE DRIVER ERROR: TRAILING RECORD AFTER EXCH_END' trailing_rec
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end
if (exch_end == '1') = 0 then do
  say 'BMSUITE DRIVER ERROR: INCOMPLETE WORKER EXCHANGE'
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end
if (exch_ver == '1') = 0 then do
  say 'BMSUITE DRIVER ERROR: UNSUPPORTED EXCHANGE VERSION' exch_ver
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end
if (exch_run_id == run_id) = 0 then do
  say 'BMSUITE DRIVER ERROR: RUN_ID MISMATCH EXPECTED' run_id 'GOT' exch_run_id
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end
if (exch_worker == worker) = 0 then do
  say 'BMSUITE DRIVER ERROR: WORKER MISMATCH EXPECTED' worker 'GOT' exch_worker
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end
if (exch_workload == workload) = 0 then do
  say 'BMSUITE DRIVER ERROR: WORKLOAD MISMATCH EXPECTED' workload 'GOT' exch_workload
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end
if (exch_status == 'OK') = 0 then do
  say 'BMSUITE DRIVER ERROR: WORKER REPORTED STATUS='exch_status 'ERR='exch_err
  say 'WORKER_STATUS='exch_status
  say 'RUN STATUS=FAILED'
  exit 8
end
rc_ok = 1
if is_uint_range(exch_rc, 0, 999) = 0 then rc_ok = 0
else if (exch_rc == '0') = 0 then rc_ok = 0
if rc_ok = 0 then do
  say 'BMSUITE DRIVER ERROR: WORKER REPORTED NONZERO OR INVALID RC='exch_rc
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end
if (exch_err == 'NONE') = 0 then do
  say 'BMSUITE DRIVER ERROR: MISSING OR CONTRADICTORY WORKER_ERR='exch_err
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end
if is_uint_range(exch_elapsed, 0, 86400) = 0 then do
  say 'BMSUITE DRIVER ERROR: INVALID WORKER_ELAPSED_SEC' exch_elapsed
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end
if is_uint_range(exch_units, 0, 2147483647) = 0 then do
  say 'BMSUITE DRIVER ERROR: INVALID WORK_UNITS' exch_units
  say 'WORKER_STATUS=FAILED'
  say 'RUN STATUS=FAILED'
  exit 8
end

/* Sample final elapsed AFTER all reads/cleanup complete. */
total_elapsed_raw = launch_elapsed + time('E')
total_elapsed_sec = trunc(total_elapsed_raw)
budget_remain_sec = trunc(budget_sec - total_elapsed_raw)
say 'WORKER_OBJECT='lib'/'worker
say 'WORKER_REPORTED='exch_worker
say 'WORKER_WORKLOAD='exch_workload
say 'WORKER_STATUS='exch_status
say 'WORKER_WALL_SEC='worker_wall_sec
say 'WORKER_ELAPSED_SEC='exch_elapsed
say 'WORK_UNITS='exch_units
say 'TOTAL_ELAPSED_SEC='total_elapsed_sec
say 'BUDGET_REMAIN_SEC='budget_remain_sec

if total_elapsed_raw > budget_sec then do
  say 'BUDGET_STATUS=OVERRUN'
  say 'BMSUITE DRIVER ERROR: RUN EXCEEDED WALL BUDGET'
  say 'RUN STATUS=FAILED'
  exit 8
end
if worker_finish_raw > cleanup_cutoff_raw then do
  say 'BUDGET_STATUS=WORK_OVERRUN'
  say 'BMSUITE DRIVER ERROR: WORKER EXCEEDED CLEANUP RESERVE CUTOFF'
  say 'RUN STATUS=FAILED'
  exit 8
end

say 'BUDGET_STATUS=OK'
say 'RUN STATUS=SUCCESS'
exit 0

/* Helper: read a BMEXCH member via fresh BMREAD (BMSTUB OP=DUMP_EXCH). */
read_member: procedure expose rd_line. digits
  parse arg rlib, efile, embr, hms_v, usec_v, bseq
  address command 'CHKOBJ OBJ('rlib'/QREXSRC) OBJTYPE(*FILE) MBR(BMREAD)'
  if rc <> 0 then do
    say 'BMSUITE DRIVER ERROR: MISSING' rlib'/QREXSRC(BMREAD) MSGID='rc
    return -1
  end
  d_alloc = alloc_mbr(efile, 'M', hms_v, usec_v, bseq)
  if d_alloc == '' then do
    say 'BMSUITE DRIVER ERROR: UNABLE TO ALLOCATE DUMP MEMBER'
    return -1
  end
  parse var d_alloc dmbr .
  qb = queued()
  cmd = 'STRREXPRC SRCMBR(BMREAD) SRCFILE('rlib'/QREXSRC)'
  cmd = cmd "PARM('"rlib" "efile" "embr" "dmbr"')"
  address command cmd
  rd_rc = rc
  /* Remove temporary dump member right after BMREAD finishes. */
  address command 'RMVM FILE('efile') MBR('dmbr')'
  rm_rc = rc
  qa = queued() - qb
  if qa < 1 then do
    say 'BMSUITE DRIVER ERROR: BMREAD RETURNED NO STATUS MSGID='rd_rc
    return -1
  end
  parse pull hdr
  hdr = strip(hdr)
  parse var hdr htag hval hrest
  if (htag == 'BMREAD_OK') = 0 then do
    do dk = 2 to qa
      parse pull .
    end
    say 'BMSUITE DRIVER ERROR: BMREAD FAILED' hdr
    return -1
  end
  if is_uint_range(hval, 0, 256) = 0 then do
    do dk = 2 to qa
      parse pull .
    end
    say 'BMSUITE DRIVER ERROR: INVALID BMREAD COUNT' hval
    return -1
  end
  if rd_rc <> 0 then do
    do dk = 2 to qa
      parse pull .
    end
    say 'BMSUITE DRIVER ERROR: BMREAD FAILED MSGID='rd_rc
    return -1
  end
  if qa <> hval + 1 then do
    do dk = 2 to qa
      parse pull .
    end
    say 'BMSUITE DRIVER ERROR: BMREAD QUEUE COUNT MISMATCH'
    return -1
  end
  do rk = 1 to hval
    parse pull rrec
    rd_line.rk = rrec
  end
  if rm_rc <> 0 then do
    say 'BMSUITE DRIVER ERROR: RMVM CLEANUP FAILED FOR' dmbr 'MSGID='rm_rc
    return -1
  end
  return hval

/* Helper: ensure BMEXCH PF exists & inspect attributes without mutating. */
ensure_exch_file: procedure
  parse arg rlib, efile
  address command 'CHKOBJ OBJ('efile') OBJTYPE(*FILE)'
  if rc == 'CPF9801' then do
    cmd = 'CRTPF FILE('efile') RCDLEN(100) MAXMBRS(*NOMAX)'
    address command cmd
    crt_rc = rc
    if crt_rc <> 0 then do
      address command 'CHKOBJ OBJ('efile') OBJTYPE(*FILE)'
      if rc <> 0 then do
        say 'BMSUITE DRIVER ERROR: CRTPF FAILED FOR' efile 'MSGID='crt_rc
        return 0
      end
    end
  end
  else if rc <> 0 then do
    say 'BMSUITE DRIVER ERROR: UNABLE TO CHECK' efile 'MSGID='rc
    return 0
  end
  /* Non-destructive PF/RCDLEN/MAXMBRS inspection via BMSTUB OP=CHECK_EXCH. */
  cparms = "'OP=CHECK_EXCH' 'EXCH_FILE="efile"'"
  address command 'CALL PGM('rlib'/BMSTUB) PARM('cparms')'
  if rc <> 0 then do
    say 'BMSUITE DRIVER ERROR: INCOMPATIBLE EXCHANGE PF' efile 'MSGID='rc
    return 0
  end
  return 1

/* Helper: allocate 1-to-1 monotonic sequence via ALCOBJ + BMSTUB OP=NEXT_SEQ. */
alloc_monotonic_seq: procedure expose rd_line. digits
  parse arg rlib, sfile, efile, hms_v, usec_v, bseq
  just_created = 0
  address command 'CHKOBJ OBJ('sfile') OBJTYPE(*FILE)'
  if rc == 'CPF9801' then do
    address command 'CRTPF FILE('sfile') RCDLEN(32) MBR(SEQ) MAXMBRS(1)'
    if rc = 0 then just_created = 1
    else do
      address command 'CHKOBJ OBJ('sfile') OBJTYPE(*FILE)'
      if rc <> 0 then return ''
    end
  end
  else if rc <> 0 then return ''

  address command 'ALCOBJ OBJ(('sfile' *FILE *EXCL)) WAIT(10)'
  if rc <> 0 then do
    say 'BMSUITE DRIVER ERROR: ALCOBJ FAILED FOR' sfile 'MSGID='rc
    return ''
  end

  ok = 1
  locked = 1
  ov_open = 0
  smbr = ''
  result_seq = ''

  address command 'CHKOBJ OBJ('sfile') OBJTYPE(*FILE) MBR(SEQ)'
  if rc <> 0 then ok = 0

  if ok = 1 & just_created = 1 then do
    iparms = "'OP=INIT_SEQ' 'SEQ_FILE="sfile"'"
    address command 'CALL PGM('rlib'/BMSTUB) PARM('iparms')'
    if rc <> 0 then ok = 0
  end

  if ok = 1 then do
    s_alloc = alloc_mbr(efile, 'S', hms_v, usec_v, bseq)
    if s_alloc == '' then ok = 0
    else parse var s_alloc smbr .
  end

  if ok = 1 then do
    address command 'OVRDBF FILE(STDOUT) TOFILE('efile') MBR('smbr')'
    if rc = 0 then ov_open = 1
    else ok = 0
  end

  if ok = 1 then do
    sparms = "'OP=NEXT_SEQ' 'SEQ_FILE="sfile"'"
    address command 'CALL PGM('rlib'/BMSTUB) PARM('sparms')'
    if rc <> 0 then ok = 0
  end

  /* Common cleanup path: remove override, release lock, remove S member. */
  if ov_open = 1 then do
    address command 'DLTOVR FILE(STDOUT)'
    if rc <> 0 then ok = 0
  end
  if locked = 1 then do
    address command 'DLCOBJ OBJ(('sfile' *FILE *EXCL))'
    if rc <> 0 then ok = 0
  end

  if ok = 1 then do
    scnt = read_member(rlib, efile, smbr, hms_v, usec_v, bseq)
    if scnt = 1 then do
      srec = strip(rd_line.1)
      if substr(srec, 1, 9) == 'NEXT_SEQ=' then do
        sval = strip(substr(srec, 10))
        if is_uint_range(sval, 1, 999999) = 1 then result_seq = sval + 0
      end
    end
  end

  if smbr <> '' then do
    address command 'RMVM FILE('efile') MBR('smbr')'
    if rc <> 0 then result_seq = ''
  end

  if ok = 0 then return ''
  return result_seq

/* Helper: atomically allocate a fresh local BMEXCH member via ADDPFM. */
alloc_mbr: procedure
  parse arg efile, pfx, hms_v, usec_v, base_seq
  mmss = substr(hms_v, 3, 4)
  u3 = substr(usec_v, 1, 3)
  do att = 0 to 15
    cseq = base_seq + att
    if cseq > 9999 then cseq = cseq - 10000
    n2 = cseq // 100
    cand = pfx''mmss''u3''right(n2, 2, '0')
    address command 'ADDPFM FILE('efile') MBR('cand')'
    if rc = 0 then return cand cseq
    if rc <> 'CPF5812' & rc <> 'CPF7306' then do
      say 'BMSUITE DRIVER ERROR: ADDPFM FAILED FOR' cand 'MSGID='rc
      return ''
    end
  end
  return ''

/* Helper: check setup elapsed against wall budget and cleanup reserve. */
check_setup_budget: procedure
  parse arg elap_raw, bud, tail
  if elap_raw > bud then do
    say 'SETUP_SEC='trunc(elap_raw)
    say 'BUDGET_STATUS=OVERRUN'
    say 'BMSUITE DRIVER ERROR: SETUP EXCEEDED WALL BUDGET'
    return 0
  end
  if bud - elap_raw - tail <= 0 then do
    say 'SETUP_SEC='trunc(elap_raw)
    say 'BUDGET_STATUS=EXHAUSTED'
    say 'BMSUITE DRIVER ERROR: RUN BUDGET EXHAUSTED DURING SETUP'
    return 0
  end
  return 1

/* Helper: convert HHMMSS to seconds since midnight. */
hms_to_sec: procedure
  parse arg t6
  hh = substr(t6, 1, 2) + 0
  mm = substr(t6, 3, 2) + 0
  ss = substr(t6, 5, 2) + 0
  return hh * 3600 + mm * 60 + ss

/* Helper: validate YYYYMMDD Gregorian calendar date and return day number. */
ymd_to_days: procedure expose digits
  parse arg d8
  if length(d8) <> 8 then return -1
  if verify(d8, digits) <> 0 then return -1
  yy = substr(d8, 1, 4) + 0
  mm = substr(d8, 5, 2) + 0
  dd = substr(d8, 7, 2) + 0
  if yy < 1970 then return -1
  if mm < 1 then return -1
  if mm > 12 then return -1
  is_leap = 0
  if yy // 4 = 0 then do
    if yy // 100 <> 0 then is_leap = 1
    else if yy // 400 = 0 then is_leap = 1
  end
  select
    when mm = 2 then maxd = 28 + is_leap
    when mm = 4 then maxd = 30
    when mm = 6 then maxd = 30
    when mm = 9 then maxd = 30
    when mm = 11 then maxd = 30
    otherwise maxd = 31
  end
  if dd < 1 then return -1
  if dd > maxd then return -1
  if mm <= 2 then do
    yy = yy - 1
    mm = mm + 12
  end
  era = trunc(yy / 400)
  yoe = yy - era * 400
  doy = trunc((153 * (mm - 3) + 2) / 5) + dd - 1
  doe = yoe * 365 + trunc(yoe / 4) - trunc(yoe / 100) + doy
  return era * 146097 + doe

/* Helper: validate 1..10 char CCSID-invariant OS/400 object name. */
is_name: procedure expose validfirst validname
  parse arg s
  if s == '' then return 0
  if length(s) > 10 then return 0
  if verify(substr(s, 1, 1), validfirst) <> 0 then return 0
  if verify(s, validname) <> 0 then return 0
  return 1

/* Helper: strict unsigned integer range check via verify(..., digits). */
is_uint_range: procedure expose digits
  parse arg val, lo, hi
  if val == '' then return 0
  if verify(val, digits) <> 0 then return 0
  if length(val) > 10 then return 0
  if val < lo then return 0
  if val > hi then return 0
  return 1
