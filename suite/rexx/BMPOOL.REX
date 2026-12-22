/* Private-pool and owned-subsystem lifecycle manager for the portable suite. */
parse upper arg lib release action sbs pool_req actlvl_req worker_pgm ,
  run_tag w_idx extra
lib = strip(lib)
release = strip(release)
action = strip(action)
sbs = strip(sbs)
pool_req = strip(pool_req)
actlvl_req = strip(actlvl_req)
worker_pgm = strip(worker_pgm)
run_tag = strip(run_tag)
w_idx = strip(w_idx)
extra = strip(extra)

if extra <> '' then do
  say 'BMSUITE POOL ERROR: UNEXPECTED ARGUMENTS' extra
  say 'POOL STATUS=FAILED'
  exit 8
end

/* Fresh child REXX/400 invocation for single-use STDIN read of QTEMP file */
/* so parent deletes QTEMP/<qfile> strictly AFTER this child closes STDIN. */
if action = '_READ' then do
  validfirst = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
  validname = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_'
  if valid_objname(sbs) = 0 then exit 8
  cmd = 'OVRDBF FILE(STDIN) TOFILE(QTEMP/'sbs') OVRSCOPE(*CALLLVL)'
  address command cmd
  if rc <> 0 then exit 8
  ln_cnt = 0
  do lcnt = 1 to 40000
    parse linein rline
    rline = strip(rline)
    if rline = '' then leave
    ln_cnt = ln_cnt + 1
    ln.ln_cnt = rline
    if rline = 'BMPOOL_END=1' then leave
  end
  address command 'DLTOVR FILE(STDIN) LVL(*)'
  if rc <> 0 then exit 8
  pidx = ln_cnt
  do k = 1 to ln_cnt
    push ln.pidx
    pidx = pidx - 1
  end
  push 'BMREAD_OK 'sbs' 'ln_cnt
  exit 0
end

if lib = '' then lib = 'BMSUITE'
if sbs = '' then sbs = 'BMPOOL'
if pool_req = '' then pool_req = '*AUTO'
if actlvl_req = '' then actlvl_req = '1'
if worker_pgm = '' then worker_pgm = '*NONE'
if run_tag = '' then run_tag = '0001'
if w_idx = '' then w_idx = '00001'

validfirst = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
validname = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_'
digits = '0123456789'

if valid_objname(lib) = 0 then do
  say 'BMSUITE POOL ERROR: INVALID LIBRARY' lib
  say 'POOL STATUS=FAILED'
  exit 8
end
if is_reserved(lib) = 1 then do
  say 'BMSUITE POOL ERROR: RESERVED SYSTEM LIBRARY' lib
  say 'POOL STATUS=FAILED'
  exit 8
end
if valid_objname(sbs) = 0 then do
  say 'BMSUITE POOL ERROR: INVALID SUBSYSTEM NAME' sbs
  say 'POOL STATUS=FAILED'
  exit 8
end
if is_reserved(sbs) = 1 then do
  say 'BMSUITE POOL ERROR: RESERVED SYSTEM SUBSYSTEM' sbs
  say 'POOL STATUS=FAILED'
  exit 8
end
if release = '' then do
  say 'BMSUITE POOL ERROR: RELEASE IS REQUIRED'
  say 'POOL STATUS=FAILED'
  exit 8
end

select
  when release = 'V2R3M0' then rel_ok = 1
  when release = 'V3R1M0' then rel_ok = 1
  when release = 'V3R2M0' then rel_ok = 1
  when release = 'V4R4M0' then rel_ok = 1
  when release = 'V5R2M0' then rel_ok = 1
  otherwise do
    say 'BMSUITE POOL ERROR: UNSUPPORTED RELEASE' release
    say 'POOL STATUS=FAILED'
    exit 8
  end
end

select
  when action = 'PLAN' then act_ok = 1
  when action = 'SETUP' then act_ok = 1
  when action = 'START' then act_ok = 1
  when action = 'RUN' then act_ok = 1
  when action = 'WORKER_RUN' then act_ok = 1
  when action = 'VERIFY_ALLOC' then act_ok = 1
  when action = 'VERIFY_WORKER' then act_ok = 1
  when action = 'RECONCILE' then act_ok = 1
  when action = 'STOP' then act_ok = 1
  when action = 'CLEANUP' then act_ok = 1
  otherwise do
    say 'BMSUITE POOL ERROR: INVALID ACTION' action
    say 'POOL STATUS=FAILED'
    exit 8
  end
end

if pool_req <> '*AUTO' then do
  if verify(pool_req, digits) <> 0 then bad_preq = 1
  else if pool_req = 0 then bad_preq = 1
  else bad_preq = 0
  if bad_preq = 1 then do
    say 'BMSUITE POOL ERROR: INVALID POOL_REQ_KB' pool_req
    say 'POOL STATUS=FAILED'
    exit 8
  end
end

if verify(actlvl_req, digits) <> 0 then bad_act = 1
else if actlvl_req = 0 then bad_act = 1
else if actlvl_req > 32767 then bad_act = 1
else bad_act = 0
if bad_act = 1 then do
  say 'BMSUITE POOL ERROR: INVALID ACTLVL_REQ' actlvl_req
  say 'POOL STATUS=FAILED'
  exit 8
end

if worker_pgm <> '*NONE' then do
  if valid_objname(worker_pgm) = 0 then do
    say 'BMSUITE POOL ERROR: INVALID WORKER_PGM' worker_pgm
    say 'POOL STATUS=FAILED'
    exit 8
  end
end

if verify(run_tag, digits) <> 0 then bad_tag = 1
else if length(run_tag) > 4 then bad_tag = 1
else bad_tag = 0
if bad_tag = 1 then do
  say 'BMSUITE POOL ERROR: INVALID RUN_TAG' run_tag
  say 'POOL STATUS=FAILED'
  exit 8
end

if verify(w_idx, digits) <> 0 then bad_widx = 1
else if length(w_idx) > 5 then bad_widx = 1
else if w_idx = 0 then bad_widx = 1
else if w_idx > 32767 then bad_widx = 1
else bad_widx = 0
if bad_widx = 1 then do
  say 'BMSUITE POOL ERROR: INVALID WORKER_IDX' w_idx
  say 'POOL STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/BMPOOL) OBJTYPE(*PGM)'
if rc <> 0 then do
  say 'BMSUITE POOL ERROR: MISSING' lib'/BMPOOL MSGID='rc
  say 'POOL STATUS=FAILED'
  exit 8
end

l_own_file = lib'/BMOWN('sbs')'
l_own_bak = lib'/BMOWNB('sbs')'
l_own_tag = 'BMSUITE_OWN:'lib'/'sbs
l_lock_held = 0
l_stdin_used = 0
l_own_mbr_made = 0
l_bak_mbr_made = 0
l_inv_jq = 0
l_inv_cls = 0
l_inv_jobd = 0
l_inv_sbs = 0
l_inv_started = 0
l_inv_chgd = 0
l_hist_started = 0
l_hist_chgd = 0
l_prev_kb = 0
l_prev_act = 0
l_own_valid = 0
l_own_jq = 0
l_own_cls = 0
l_own_jobd = 0
l_own_sbsd = 0
l_own_started = 0
l_own_chgd = 0
l_own_starting = 0
l_own_changing = 0
l_pjob_cnt = 0
l_w_sub = 0
l_unres_sbm = 0
l_unres = 'NONE'
l_unres_rec = 'NO'
l_own_rtag = 'NONE'
l_own_crt = 'NONE'
l_tag_res = 0
l_plog_res = 0
kv. = ''

if action = 'PLAN' then do
  parms = "'ACTION=PLAN' 'RELEASE="release"'"
  parms = parms "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
  parms = parms "'POOL_REQ_KB="pool_req"' 'ACTLVL_REQ="actlvl_req"'"
  address command 'CALL PGM('lib'/BMPOOL) PARM('parms')'
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: POLICY PLAN FAILED MSGID='rc
    say 'POOL STATUS=FAILED'
    exit 8
  end
  say 'POOL ACTION=PLAN'
  say 'POOL STATUS=SUCCESS'
  exit 0
end

if action = 'VERIFY_ALLOC' then do
  parms = "'ACTION=VERIFY_ALLOC' 'RELEASE="release"'"
  parms = parms "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
  if pool_req <> '*AUTO' then parms = parms "'POOL_REQ_KB="pool_req"'"
  parms = parms "'ACTLVL_REQ="actlvl_req"'"
  address command 'CALL PGM('lib'/BMPOOL) PARM('parms')'
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: POOL ALLOC VERIFY FAILED MSGID='rc
    say 'POOL STATUS=FAILED'
    exit 8
  end
  say 'POOL ACTION=VERIFY_ALLOC'
  say 'POOL STATUS=SUCCESS'
  exit 0
end

if action = 'VERIFY_WORKER' then do
  l_r4 = right(run_tag, 4, '0')
  l_i5 = right(w_idx, 5, '0')
  parms = "'ACTION=VERIFY_WORKER' 'RELEASE="release"'"
  parms = parms "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
  if pool_req <> '*AUTO' then parms = parms "'POOL_REQ_KB="pool_req"'"
  parms = parms "'ACTLVL_REQ="actlvl_req"'"
  parms = parms "'EXPECT_JOB=B"l_r4""l_i5"'"
  address command 'CALL PGM('lib'/BMPOOL) PARM('parms')'
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: WORKER ROUTING VERIFY FAILED MSGID='rc
    say 'POOL STATUS=FAILED'
    exit 8
  end
  say 'POOL ACTION=VERIFY_WORKER'
  say 'POOL STATUS=SUCCESS'
  exit 0
end

/* WORKER_RUN executes inside each submitted batch worker job. */
if action = 'WORKER_RUN' then do
  /* Injective 10-char member names across full 1..32767 worker range. */
  l_r4 = right(run_tag, 4, '0')
  l_i5 = right(w_idx, 5, '0')
  wtag = 'W'l_r4''l_i5
  dtag = 'D'l_r4''l_i5
  ftag = 'F'l_r4''l_i5
  /* Verify ALL THREE worker PFs exist and are owned BEFORE opening W member. */
  if verify_wrk_pfs(1) <> 0 then do
    say 'BMSUITE POOL ERROR: WORKER PF IDENTITY VERIFY FAILED'
    say 'POOL STATUS=FAILED'
    exit 8
  end
  cp = "'ACTION=CHECK_RTAG' 'RELEASE="release"' 'QUIET=1'"
  cp = cp "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
  cp = cp "'RTAG_FILE="lib"/BMWRKT(T"l_r4")' 'RTAG_MBR=T"l_r4"'"
  cp = cp "'EXPECT_OWNER=YES'"
  address command 'CALL PGM('lib'/BMPOOL) PARM('cp')'
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: WORKER RUN_TAG RESERVATION UNVERIFIED T'l_r4
    say 'POOL STATUS=FAILED'
    exit 8
  end
  /* Pre-create W member with owning subsystem + short job in member TEXT */
  /* so RECONCILE can safely recover an empty/incomplete W member on crash. */
  cmd = 'ADDPFM FILE('lib'/BMWRKW) MBR('wtag')'
  cmd = cmd " TEXT('BMPOOL WRKW "lib"/"sbs" B"l_r4""l_i5"')"
  address command cmd
  if rc <> 0 then do
    fail_rc = rc
    address command 'ADDPFM FILE('lib'/BMWRKD) MBR('ftag')'
    say 'BMSUITE POOL ERROR: WORKER WRKW MEMBER ADD FAILED MSGID='fail_rc
    say 'POOL STATUS=FAILED'
    exit 8
  end
  parms = "'ACTION=VERIFY_WORKER' 'RELEASE="release"'"
  parms = parms "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
  if pool_req <> '*AUTO' then parms = parms "'POOL_REQ_KB="pool_req"'"
  parms = parms "'ACTLVL_REQ="actlvl_req"'"
  parms = parms "'EXPECT_JOB=B"l_r4""l_i5"'"
  parms = parms "'OUT_FILE="lib"/BMWRKW("wtag")'"
  address command 'CALL PGM('lib'/BMPOOL) PARM('parms')'
  if rc <> 0 then do
    fail_rc = rc
    address command 'ADDPFM FILE('lib'/BMWRKD) MBR('ftag')'
    say 'BMSUITE POOL ERROR: WORKER ROUTING VERIFY FAILED MSGID='fail_rc
    say 'POOL STATUS=FAILED'
    exit 8
  end
  address command 'CALL PGM('lib'/'worker_pgm')'
  if rc <> 0 then do
    fail_rc = rc
    address command 'ADDPFM FILE('lib'/BMWRKD) MBR('ftag')'
    say 'BMSUITE POOL ERROR: WORKER PROGRAM FAILED MSGID='fail_rc
    say 'POOL STATUS=FAILED'
    exit 8
  end
  address command 'ADDPFM FILE('lib'/BMWRKD) MBR('dtag')'
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: WORKER DONE MARKER FAILED MSGID='rc
    say 'POOL STATUS=FAILED'
    exit 8
  end
  say 'POOL ACTION=WORKER_RUN'
  say 'POOL STATUS=SUCCESS'
  exit 0
end

/* Acquire owned mutex data area lib/BMLOCK before mutating owned objects. */
address command 'CHKOBJ OBJ('lib'/BMLOCK) OBJTYPE(*DTAARA)'
if rc = 'CPF9801' then do
  cmd = 'CRTDTAARA DTAARA('lib'/BMLOCK) TYPE(*CHAR) LEN(64)'
  cmd = cmd "VALUE('BMSUITE_BMLOCK_V1') AUT(*EXCLUDE) TEXT('BMSUITE BMLOCK')"
  address command cmd
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: CRTDTAARA BMLOCK FAILED MSGID='rc
    say 'POOL STATUS=FAILED'
    exit 8
  end
end
else if rc = 0 then do
  vlk = "'ACTION=VERIFY_LOCK' 'RELEASE="release"'"
vlk = vlk "'POOL_SBSLIB="lib"' 'QUIET=1'"
  address command 'CALL PGM('lib'/BMPOOL) PARM('vlk')'
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: FOREIGN BMLOCK COLLISION IN' lib
    say 'POOL STATUS=FAILED'
    exit 8
  end
end
else do
  say 'BMSUITE POOL ERROR: UNABLE TO CHECK BMLOCK MSGID='rc
  say 'POOL STATUS=FAILED'
  exit 8
end

address command 'ALCOBJ OBJ(('lib'/BMLOCK *DTAARA *EXCL)) WAIT(0)'
if rc <> 0 then do
  say 'BMSUITE POOL ERROR: ANOTHER BENCHMARK OWNS BMLOCK MSGID='rc
  say 'POOL STATUS=FAILED'
  exit 8
end
l_lock_held = 1

if action = 'RECONCILE' then do
  if verify_own_pfs() <> 0 then do
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  if verify_wrk_pfs(0) <> 0 then do
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  rparms = "'ACTION=OWN_READ' 'RELEASE="release"'"
  rparms = rparms "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
  rparms = rparms "'OWN_FILE="l_own_file"' 'OWN_BAK="l_own_bak"'"
  if read_once_bmpool(rparms, 'OWN_READ') <> 0 then do
    say 'BMSUITE POOL ERROR: NO VERIFIED OWNERSHIP RECORD FOR' lib'/'sbs
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  call load_kv_own
  l_has_plog = 0
  if l_own_rtag <> 'NONE' then do
    address command 'CHKOBJ OBJ('lib'/BMWRKT) OBJTYPE(*FILE) MBR(P'l_own_rtag')'
    if rc = 0 then l_has_plog = 1
    else if rc <> 'CPF9815' & rc <> 'CPF9801' then do
      say 'BMSUITE POOL ERROR: CHKOBJ PJOB_LOG FAILED P'l_own_rtag 'MSGID='rc
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
  end
  if l_unres <> 'NONE' & l_unres_rec <> 'YES' then do
    say 'BMSUITE POOL ERROR: UNRESOLVED SUBMISSION PENDING' l_unres
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  if l_pjob_cnt > 0 & l_own_rtag = 'NONE' then do
    say 'BMSUITE POOL ERROR: PENDING JOBS EXIST WITHOUT RESERVED RUN_TAG'
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  /* Before removing ANY D/F/W member, verify BMWRKT(T<rtag>) ownership and */
  /* confirm every pending job name matches the reserved tag + worker range. */
  if l_pjob_cnt > 0 & l_own_rtag <> 'NONE' then do
    cp = "'ACTION=CHECK_RTAG' 'RELEASE="release"' 'QUIET=1'"
    cp = cp "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
    cp = cp "'RTAG_FILE="lib"/BMWRKT(T"l_own_rtag")'"
    cp = cp "'RTAG_MBR=T"l_own_rtag"' 'EXPECT_OWNER=YES'"
    address command 'CALL PGM('lib'/BMPOOL) PARM('cp')'
    if rc <> 0 then do
      say 'BMSUITE POOL ERROR: BMWRKT RESERVATION NOT OWNED FOR T'l_own_rtag
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    do pj = 1 to l_pjob_cnt
      l_k = 'OWN_PJOB_'pj
      l_qj = kv.l_k
      l_s1 = pos('/', l_qj)
      l_okjn = 0
      if l_s1 > 0 then do
        l_rest = substr(l_qj, l_s1 + 1)
        l_s2 = pos('/', l_rest)
        if l_s2 > 0 then do
          l_jn = substr(l_rest, l_s2 + 1)
          if length(l_jn) = 10 & substr(l_jn, 1, 5) = 'B'l_own_rtag then do
            l_wi = substr(l_jn, 6, 5)
            if verify(l_wi, digits) = 0 then do
              if l_wi >= 1 & l_wi <= 32767 then l_okjn = 1
            end
          end
        end
      end
      if l_okjn = 0 then do
        say 'BMSUITE POOL ERROR: PENDING JOB DOES NOT MATCH RTAG' l_qj
        call release_lock
        say 'POOL STATUS=FAILED'
        exit 8
      end
    end
  end
  l_rem_cnt = 0
  do pj = 1 to l_pjob_cnt
    l_k = 'OWN_PJOB_'pj
    l_qj = kv.l_k
    cparms = "'ACTION=CHECK_JOB_END' 'RELEASE="release"' 'QUIET=1'"
    cparms = cparms "'QUAL_JOB="l_qj"'"
    address command 'CALL PGM('lib'/BMPOOL) PARM('cparms')'
    if rc = 0 then do
      l_ret_ok = 1
      if l_own_rtag <> 'NONE' then do
        l_s1 = pos('/', l_qj)
        if l_s1 > 0 then do
          l_rest = substr(l_qj, l_s1 + 1)
          l_s2 = pos('/', l_rest)
          if l_s2 > 0 then do
            l_jn = substr(l_rest, l_s2 + 1)
            if length(l_jn) = 10 then do
              l_suf = substr(l_jn, 2)
              l_widx_s = substr(l_jn, 6, 5)
              l_widx = l_widx_s + 0
              l_d_pres = 0
              l_f_pres = 0
              l_w_pres = 0
              address command 'CHKOBJ OBJ('lib'/BMWRKD) OBJTYPE(*FILE) MBR(D'l_suf')'
              if rc = 0 then l_d_pres = 1
              else if rc <> 'CPF9815' & rc <> 'CPF9801' then l_ret_ok = 0
              address command 'CHKOBJ OBJ('lib'/BMWRKD) OBJTYPE(*FILE) MBR(F'l_suf')'
              if rc = 0 then l_f_pres = 1
              else if rc <> 'CPF9815' & rc <> 'CPF9801' then l_ret_ok = 0
              address command 'CHKOBJ OBJ('lib'/BMWRKW) OBJTYPE(*FILE) MBR(W'l_suf')'
              if rc = 0 then l_w_pres = 1
              else if rc <> 'CPF9815' & rc <> 'CPF9801' then l_ret_ok = 0
              if l_ret_ok = 1 & l_d_pres = 1 & l_w_pres = 0 then l_ret_ok = 0
              if l_ret_ok = 1 & l_w_pres = 1 then do
                pparm = "'ACTION=PRINT_WRK' 'RELEASE="release"'"
                pparm = pparm "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
                pparm = pparm "'WRK_IDX="l_widx"' 'EXPECT_JOB="l_qj"'"
                pparm = pparm "'WRK_FILE="lib"/BMWRKW(W"l_suf")'"
                pparm = pparm "'WRK_MBR=W"l_suf"'"
                if l_d_pres = 0 then
                  pparm = pparm "'ALLOW_FAILED=YES'"
                address command 'CALL PGM('lib'/BMPOOL) PARM('pparm')'
                if rc <> 0 then l_ret_ok = 0
              end
              if l_ret_ok = 1 then do
                if l_f_pres = 1 & l_d_pres = 0 then do
                  /* Failed worker: retire W FIRST, then F only after W gone. */
                  if l_w_pres = 1 then do
                    if retire_mbr('BMWRKW', 'W'l_suf) <> 0 then l_ret_ok = 0
                  end
                  if l_ret_ok = 1 then do
                    if retire_mbr('BMWRKD', 'F'l_suf) <> 0 then l_ret_ok = 0
                  end
                end
                else do
                  if l_d_pres = 1 then do
                    if retire_mbr('BMWRKD', 'D'l_suf) <> 0 then l_ret_ok = 0
                  end
                  if l_f_pres = 1 then do
                    if retire_mbr('BMWRKD', 'F'l_suf) <> 0 then l_ret_ok = 0
                  end
                  if l_ret_ok = 1 & l_w_pres = 1 then do
                    if retire_mbr('BMWRKW', 'W'l_suf) <> 0 then l_ret_ok = 0
                  end
                end
              end
            end
          end
        end
      end
      if l_ret_ok = 1 then do
        if l_has_plog = 0 then do
          if save_own_delta("'DEL_PJOB="l_qj"'", '') <> 0 then do
            call release_lock
            say 'POOL STATUS=FAILED'
            exit 8
          end
        end
      end
      else l_rem_cnt = l_rem_cnt + 1
    end
    else l_rem_cnt = l_rem_cnt + 1
  end
  /* Verify BOTH T<rtag> AND P<rtag> owner text BEFORE retiring P<rtag>. */
  if l_rem_cnt = 0 & l_has_plog = 1 & l_own_rtag <> 'NONE' then do
    cp = "'ACTION=CHECK_RTAG' 'RELEASE="release"' 'QUIET=1'"
    cp = cp "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
    cp = cp "'RTAG_FILE="lib"/BMWRKT(T"l_own_rtag")'"
    cp = cp "'RTAG_MBR=T"l_own_rtag"' 'EXPECT_OWNER=YES'"
    address command 'CALL PGM('lib'/BMPOOL) PARM('cp')'
    if rc = 0 then do
      plp = "'ACTION=CHECK_PLOG' 'RELEASE="release"' 'QUIET=1'"
      plp = plp "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
      plp = plp "'PJOB_MBR=P"l_own_rtag"'"
      address command 'CALL PGM('lib'/BMPOOL) PARM('plp')'
      if rc <> 0 then l_rem_cnt = 1
      else do
        clr_d = "'CLEAR_PJOBS=YES'"
        if l_unres_rec = 'YES' then clr_d = clr_d " 'SET_UNRESOLVED=NONE'"
        if save_own_delta(clr_d, '') <> 0 then l_rem_cnt = 1
        else if retire_mbr('BMWRKT', 'P'l_own_rtag) <> 0 then l_rem_cnt = 1
        else do
          l_has_plog = 0
          l_unres = 'NONE'
          l_unres_rec = 'NO'
        end
      end
    end
    else do
      cp2 = "'ACTION=CHECK_RTAG' 'RELEASE="release"' 'QUIET=1'"
      cp2 = cp2 "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
      cp2 = cp2 "'RTAG_FILE="lib"/BMWRKT(T"l_own_rtag")'"
      cp2 = cp2 "'RTAG_MBR=T"l_own_rtag"' 'EXPECT_OWNER=NO'"
      address command 'CALL PGM('lib'/BMPOOL) PARM('cp2')'
      if rc = 0 then l_has_plog = 0
      else l_rem_cnt = 1
    end
  end
  /* Retire persisted run tag ONLY after all pending IDs are cleared, and */
  /* clear OWN_RTAG ONLY after BMWRKT retirement is confirmed via CHKOBJ. */
  if l_rem_cnt = 0 & l_own_rtag <> 'NONE' then do
    if retire_owned_rtag(l_own_rtag) <> 0 then l_rem_cnt = 1
    else do
      if save_own_delta("'CLEAR_PJOBS=YES' 'SET_RTAG=NONE'", '') <> 0 then do
        call release_lock
        say 'POOL STATUS=FAILED'
        exit 8
      end
      l_own_rtag = 'NONE'
    end
  end
  if l_rem_cnt = 0 & l_own_starting = 1 then do
    inact = "'ACTION=CHECK_INACTIVE' 'RELEASE="release"' 'QUIET=1'"
    inact = inact "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
    address command 'CALL PGM('lib'/BMPOOL) PARM('inact')'
    if rc = 0 then do
      if save_own_delta("'SET_STARTING=0'", '') <> 0 then l_rem_cnt = 1
      else l_own_starting = 0
    end
    else do
      say 'BMSUITE POOL ERROR: STRSBS_AMBIGUOUS_RETAINED FOR' lib'/'sbs
      l_rem_cnt = 1
    end
  end
  if l_rem_cnt = 0 & l_own_changing = 1 then do
    if restore_sbsd_pool() <> 0 then l_rem_cnt = 1
    else do
      delta = "'SET_CHGD=0' 'SET_CHANGING=0'"
      delta = delta " 'SET_PREV_KB=0' 'SET_PREV_ACT=0'"
      if save_own_delta(delta, '') <> 0 then l_rem_cnt = 1
      else l_own_changing = 0
    end
  end
  if release_lock() <> 0 then do
    say 'POOL STATUS=FAILED'
    exit 8
  end
  say 'POOL ACTION=RECONCILE'
  say 'PENDING_REMAINING='l_rem_cnt
  if l_rem_cnt > 0 then do
    say 'POOL STATUS=FAILED'
    exit 8
  end
  say 'POOL STATUS=SUCCESS'
  exit 0
end

if action = 'STOP' then do
  if verify_own_pfs() <> 0 then do
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  rparms = "'ACTION=OWN_READ' 'RELEASE="release"'"
  rparms = rparms "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
  rparms = rparms "'OWN_FILE="l_own_file"' 'OWN_BAK="l_own_bak"'"
  if read_once_bmpool(rparms, 'OWN_READ') <> 0 then do
    say 'BMSUITE POOL ERROR: NO VERIFIED OWNERSHIP RECORD FOR' lib'/'sbs
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  call load_kv_own
  l_has_plog = 0
  if l_own_rtag <> 'NONE' then do
    address command 'CHKOBJ OBJ('lib'/BMWRKT) OBJTYPE(*FILE) MBR(P'l_own_rtag')'
    if rc = 0 then l_has_plog = 1
  end
  if l_own_valid = 0 then stop_denied = 1
  else if l_own_started = 1 then stop_denied = 0
  else if l_own_chgd = 1 then stop_denied = 0
  else if l_own_changing = 1 then stop_denied = 0
  else stop_denied = 1
  if stop_denied = 1 then do
    say 'BMSUITE POOL ERROR: RUN DID NOT START ACTIVE SUBSYSTEM' lib'/'sbs
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  if l_unres <> 'NONE' then do
    say 'BMSUITE POOL ERROR: UNRESOLVED SUBMISSION PENDING' l_unres
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  if l_pjob_cnt > 0 then do
    say 'BMSUITE POOL ERROR: UNRECONCILED PENDING JOBS COUNT='l_pjob_cnt
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  if l_own_rtag <> 'NONE' then do
    say 'BMSUITE POOL ERROR: UNRECONCILED RUN_TAG PENDING' l_own_rtag
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  if l_own_started = 1 then do
    if stop_owned_sbs() <> 0 then do
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    if save_own_delta("'SET_STARTED=0' 'SET_STARTING=0'", '') <> 0 then do
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
  end
  else do
    inact = "'ACTION=CHECK_INACTIVE' 'RELEASE="release"' 'QUIET=1'"
    inact = inact "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
    address command 'CALL PGM('lib'/BMPOOL) PARM('inact')'
    if rc <> 0 then do
      say 'BMSUITE POOL ERROR: SUBSYSTEM ACTIVE AND NOT STARTED BY THIS RUN'
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
  end
  need_rest = 0
  if l_own_chgd = 1 then need_rest = 1
  else if l_own_changing = 1 then need_rest = 1
  if need_rest = 1 then do
    if restore_sbsd_pool() <> 0 then do
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    delta = "'SET_CHGD=0' 'SET_CHANGING=0'"
    delta = delta " 'SET_PREV_KB=0' 'SET_PREV_ACT=0'"
    if save_own_delta(delta, '') <> 0 then do
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
  end
  if release_lock() <> 0 then do
    say 'POOL STATUS=FAILED'
    exit 8
  end
  say 'POOL ACTION=STOP'
  say 'POOL SBS='lib'/'sbs
  say 'POOL STATUS=SUCCESS'
  exit 0
end

if action = 'CLEANUP' then do
  if verify_own_pfs() <> 0 then do
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  if verify_wrk_pfs(0) <> 0 then do
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  rparms = "'ACTION=OWN_READ' 'RELEASE="release"'"
  rparms = rparms "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
  rparms = rparms "'OWN_FILE="l_own_file"' 'OWN_BAK="l_own_bak"'"
  if read_once_bmpool(rparms, 'OWN_READ') <> 0 then do
    say 'BMSUITE POOL ERROR: NO VERIFIED OWNERSHIP RECORD FOR' lib'/'sbs
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  call load_kv_own
  l_has_plog = 0
  if l_own_rtag <> 'NONE' then do
    address command 'CHKOBJ OBJ('lib'/BMWRKT) OBJTYPE(*FILE) MBR(P'l_own_rtag')'
    if rc = 0 then l_has_plog = 1
  end
  if l_own_valid = 0 then do
    say 'BMSUITE POOL ERROR: INVALID OWNERSHIP RECORD FOR' lib'/'sbs
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  if l_unres <> 'NONE' then do
    say 'BMSUITE POOL ERROR: UNRESOLVED SUBMISSION PENDING' l_unres
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  if l_pjob_cnt > 0 then do
    say 'BMSUITE POOL ERROR: UNRECONCILED PENDING JOBS COUNT='l_pjob_cnt
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  if l_own_rtag <> 'NONE' then do
    say 'BMSUITE POOL ERROR: UNRECONCILED RUN_TAG PENDING' l_own_rtag
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  if l_own_starting = 1 & l_own_started = 0 then do
    inact = "'ACTION=CHECK_INACTIVE' 'RELEASE="release"' 'QUIET=1'"
    inact = inact "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
    address command 'CALL PGM('lib'/BMPOOL) PARM('inact')'
    if rc <> 0 then do
      say 'BMSUITE POOL ERROR: STRSBS_AMBIGUOUS_RETAINED FOR' lib'/'sbs
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    if save_own_delta("'SET_STARTING=0'", '') <> 0 then do
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    l_own_starting = 0
  end
  l_inv_jq = l_own_jq
  l_inv_cls = l_own_cls
  l_inv_jobd = l_own_jobd
  l_inv_sbs = l_own_sbsd
  l_inv_started = l_own_started
  l_inv_chgd = 0
  if l_own_chgd = 1 then l_inv_chgd = 1
  else if l_own_changing = 1 then l_inv_chgd = 1
  if substr(l_own_crt, 1, length('*JOBQ:'sbs':')) = '*JOBQ:'sbs':' then
    l_inv_jq = 1
  if substr(l_own_crt, 1, length('*CLS:'sbs':')) = '*CLS:'sbs':' then
    l_inv_cls = 1
  if substr(l_own_crt, 1, length('*JOBD:'sbs':')) = '*JOBD:'sbs':' then
    l_inv_jobd = 1
  if substr(l_own_crt, 1, length('*SBSD:'sbs':')) = '*SBSD:'sbs':' then
    l_inv_sbs = 1
  if cleanup_owned_objects() <> 0 then do
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  /* Remove backup FIRST; confirm absence via CHKOBJ on any RMVM error. */
  if retire_mbr('BMOWNB', sbs) <> 0 then do
    say 'BMSUITE POOL ERROR: RMVM BMOWNB FAILED FOR' sbs
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  if retire_mbr('BMOWN', sbs) <> 0 then do
    say 'BMSUITE POOL ERROR: RMVM BMOWN FAILED FOR' sbs
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  if release_lock() <> 0 then do
    say 'POOL STATUS=FAILED'
    exit 8
  end
  say 'POOL ACTION=CLEANUP'
  say 'POOL SBS='lib'/'sbs
  say 'POOL STATUS=SUCCESS'
  exit 0
end

if action = 'RUN' then do
  if worker_pgm = '*NONE' then do
    say 'BMSUITE POOL ERROR: WORKER_PGM IS REQUIRED FOR ACTION=RUN'
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  address command 'CHKOBJ OBJ('lib'/'worker_pgm') OBJTYPE(*PGM)'
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: MISSING WORKER' lib'/'worker_pgm 'MSGID='rc
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
end

address command 'CHKOBJ OBJ('lib'/'sbs') OBJTYPE(*SBSD)'
if rc = 0 then l_sbs_exists = 'YES'
else if rc = 'CPF9801' then l_sbs_exists = 'NO'
else do
  say 'BMSUITE POOL ERROR: UNABLE TO CHECK SBSD MSGID='rc
  call release_lock
  say 'POOL STATUS=FAILED'
  exit 8
end

if ensure_own_member() <> 0 then do
  call release_lock
  say 'POOL STATUS=FAILED'
  exit 8
end

/* When reusing existing SBSD, capture real DSPSBSD JOBQE/RTGE entries. */
l_ent_file = ''
if l_sbs_exists = 'YES' then do
  l_r4 = right(run_tag, 4, '0')
  l_seq = l_r4 + 0
  l_efile = ''
  do l_try = 1 to 32
    l_cand = 'BE'right(l_seq, 4, '0')
    address command 'CHKOBJ OBJ(QTEMP/'l_cand') OBJTYPE(*FILE)'
    if rc = 'CPF9801' then do
      address command 'CHGSPLFA FILE('l_cand') SPLNBR(*LAST)'
      l_sp_abs = 0
      if rc = 'CPF3303' then l_sp_abs = 1
      else if rc = 'CPF3309' then l_sp_abs = 1
      if l_sp_abs = 1 then do
        l_efile = l_cand
        leave
      end
      if rc <> 0 then do
        say 'BMSUITE POOL ERROR: UNABLE TO CHECK SPOOL' l_cand 'MSGID='rc
        call cleanup_new_own_mbrs
        call release_lock
        say 'POOL STATUS=FAILED'
        exit 8
      end
    end
    else if rc <> 0 then do
      say 'BMSUITE POOL ERROR: UNABLE TO CHECK QTEMP/'l_cand 'MSGID='rc
      call cleanup_new_own_mbrs
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    l_seq = l_seq + 1
    if l_seq > 9999 then l_seq = 0
  end
  if l_efile = '' then do
    say 'BMSUITE POOL ERROR: NO FREE QTEMP/SPOOL SLOT FOR DSPSBSD'
    call cleanup_new_own_mbrs
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  address command 'CRTPF FILE(QTEMP/'l_efile') RCDLEN(132)'
  if rc <> 0 then do
    call cleanup_new_own_mbrs
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  cmd = 'OVRPRTF FILE(QPRTSBSD) HOLD(*YES) SPLFNAME('l_efile')'
  cmd = cmd ' OVRSCOPE(*CALLLVL)'
  address command cmd
  if rc <> 0 then do
    cmd_rc = rc
    say 'BMSUITE POOL ERROR: OVRPRTF QPRTSBSD FAILED MSGID='cmd_rc
    address command 'DLTF FILE(QTEMP/'l_efile')'
    if rc <> 0 then
      say 'BMSUITE POOL ERROR: DLTF QTEMP/'l_efile 'FAILED MSGID='rc
    call cleanup_new_own_mbrs
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  address command 'DSPSBSD SBSD('lib'/'sbs') OUTPUT(*PRINT)'
  l_dsp_rc = rc
  address command 'DLTOVR FILE(QPRTSBSD) LVL(*)'
  l_ovr_rc = rc
  if l_ovr_rc <> 0 then
    say 'BMSUITE POOL ERROR: DLTOVR QPRTSBSD FAILED MSGID='l_ovr_rc
  if l_dsp_rc <> 0 then do
    say 'BMSUITE POOL ERROR: DSPSBSD FAILED MSGID='l_dsp_rc
    address command 'DLTSPLF FILE('l_efile') SPLNBR(*LAST)'
    if rc <> 0 & rc <> 'CPF3303' & rc <> 'CPF3309' then
      say 'BMSUITE POOL ERROR: DLTSPLF' l_efile 'FAILED MSGID='rc
    address command 'DLTF FILE(QTEMP/'l_efile')'
    if rc <> 0 then
      say 'BMSUITE POOL ERROR: DLTF QTEMP/'l_efile 'FAILED MSGID='rc
    call cleanup_new_own_mbrs
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  cmd = 'CPYSPLF FILE('l_efile') TOFILE(QTEMP/'l_efile') SPLNBR(*LAST)'
  address command cmd
  l_cpy_rc = rc
  address command 'DLTSPLF FILE('l_efile') SPLNBR(*LAST)'
  l_spl_rc = rc
  if l_spl_rc <> 0 then
    say 'BMSUITE POOL ERROR: DLTSPLF' l_efile 'FAILED MSGID='l_spl_rc
  if l_cpy_rc <> 0 then do
    say 'BMSUITE POOL ERROR: CPYSPLF' l_efile 'FAILED MSGID='l_cpy_rc
    address command 'DLTF FILE(QTEMP/'l_efile')'
    if rc <> 0 then
      say 'BMSUITE POOL ERROR: DLTF QTEMP/'l_efile 'FAILED MSGID='rc
    call cleanup_new_own_mbrs
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  l_spl_err = 0
  if l_ovr_rc <> 0 then l_spl_err = 1
  else if l_spl_rc <> 0 then l_spl_err = 1
  if l_spl_err = 1 then do
    address command 'DLTF FILE(QTEMP/'l_efile')'
    if rc <> 0 then
      say 'BMSUITE POOL ERROR: DLTF QTEMP/'l_efile 'FAILED MSGID='rc
    call cleanup_new_own_mbrs
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  l_ent_file = 'QTEMP/'l_efile
end

parms = "'ACTION=PREPARE' 'RELEASE="release"'"
parms = parms "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
parms = parms "'POOL_REQ_KB="pool_req"' 'ACTLVL_REQ="actlvl_req"'"
parms = parms "'SBS_EXISTS="l_sbs_exists"'"
parms = parms "'OWN_FILE="l_own_file"' 'OWN_BAK="l_own_bak"'"
if l_ent_file <> '' then
  parms = parms "'SBS_ENTRIES_FILE="l_ent_file"'"
l_prep_rc = read_once_bmpool(parms, 'PREPARE')
l_dlt_ent_rc = 0
if l_ent_file <> '' then do
  address command 'DLTF FILE('l_ent_file')'
  l_dlt_ent_rc = rc
  if l_dlt_ent_rc <> 0 then
    say 'BMSUITE POOL ERROR: DLTF' l_ent_file 'FAILED MSGID='l_dlt_ent_rc
end
if l_prep_rc <> 0 then do
  say 'BMSUITE POOL ERROR: PREPARE FAILED'
  call cleanup_new_own_mbrs
  call release_lock
  say 'POOL STATUS=FAILED'
  exit 8
end
if l_dlt_ent_rc <> 0 then do
  call cleanup_new_own_mbrs
  call release_lock
  say 'POOL STATUS=FAILED'
  exit 8
end
call load_kv_own

/* Ownership verified by PREPARE: now ensure BMOWN/BMOWNB capacity (*NOMAX). */
cmd = 'CHGPF FILE('lib'/BMOWN) SIZE(*NOMAX) MAXMBRS(*NOMAX)'
address command cmd
if rc <> 0 then do
  call cleanup_new_own_mbrs
  call release_lock
  say 'POOL STATUS=FAILED'
  exit 8
end
cmd = 'CHGPF FILE('lib'/BMOWNB) SIZE(*NOMAX) MAXMBRS(*NOMAX)'
address command cmd
if rc <> 0 then do
  call cleanup_new_own_mbrs
  call release_lock
  say 'POOL STATUS=FAILED'
  exit 8
end

l_eff_kb = kv.POOL_EFF_TARGET_KB
l_eff_act = kv.ACTLVL_EFF_TARGET
if l_eff_kb = '' then bad_plan = 1
else if verify(l_eff_kb, digits) <> 0 then bad_plan = 1
else if l_eff_act = '' then bad_plan = 1
else if verify(l_eff_act, digits) <> 0 then bad_plan = 1
else bad_plan = 0
if bad_plan = 1 then do
  say 'BMSUITE POOL ERROR: PREPARE DID NOT RETURN VALID EFFECTIVE TARGETS'
  call release_lock
  say 'POOL STATUS=FAILED'
  exit 8
end

l_sbs_status = kv.SBS_STATUS
if l_sbs_exists = 'YES' then do
  if kv.SBS_REUSE_SAFE <> 'YES' then do
    say 'BMSUITE POOL ERROR: EXISTING SBSD REUSE DENIED' kv.SBS_REUSE_REASON
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  if kv.SBS_NEEDS_CHG = 'YES' then do
    l_prev_kb = kv.SBS_POOL2_KB
    l_prev_act = kv.SBS_POOL2_ACTLVL
    if verify(l_prev_kb, digits) <> 0 then bad_prev = 1
    else if verify(l_prev_act, digits) <> 0 then bad_prev = 1
    else bad_prev = 0
    if bad_prev = 1 then do
      say 'BMSUITE POOL ERROR: CANNOT SAVE PRIOR SBSD POOL DEFINITION'
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    if l_own_chgd = 1 then do
      say 'BMSUITE POOL ERROR: UNRESTORED POOL CHANGE PENDING'
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    if l_own_changing = 1 then do
      say 'BMSUITE POOL ERROR: UNRESTORED POOL CHANGE PENDING'
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    address command 'ALCOBJ OBJ(('lib'/'sbs' *SBSD *EXCL)) WAIT(0)'
    if rc <> 0 then do
      say 'BMSUITE POOL ERROR: ALCOBJ SBSD FAILED BEFORE CHGSBSD MSGID='rc
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    if verify_owned_obj('*SBSD') <> 0 then do
      address command 'DLCOBJ OBJ(('lib'/'sbs' *SBSD *EXCL))'
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    delta = "'SET_CHANGING=1' 'SET_PREV_KB="l_prev_kb"'"
    delta = delta " 'SET_PREV_ACT="l_prev_act"'"
    if save_own_delta(delta, '*SBSD') <> 0 then do
      address command 'DLCOBJ OBJ(('lib'/'sbs' *SBSD *EXCL))'
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    cmd = 'CHGSBSD SBSD('lib'/'sbs') POOLS((2 'l_eff_kb' 'l_eff_act'))'
    address command cmd
    if rc <> 0 then do
      /* Do NOT clear OWN_CHANGING or prior settings (e.g. CPF1001). */
      say 'BMSUITE POOL ERROR: CHGSBSD FAILED MSGID='rc
      address command 'DLCOBJ OBJ(('lib'/'sbs' *SBSD *EXCL))'
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    l_inv_chgd = 1
    l_hist_chgd = 1
    delta = "'SET_CHGD=1' 'SET_CHANGING=0'"
    if save_own_delta(delta, '') <> 0 then do
      address command 'DLCOBJ OBJ(('lib'/'sbs' *SBSD *EXCL))'
      call rollback_owned
      say 'POOL STATUS=FAILED'
      exit 8
    end
    address command 'DLCOBJ OBJ(('lib'/'sbs' *SBSD *EXCL))'
    if rc <> 0 then do
      say 'BMSUITE POOL ERROR: DLCOBJ SBSD FAILED AFTER CHGSBSD MSGID='rc
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
  end
end
else do
  l_ctok_s = right(time('S'), 4, '0')
  l_ctok_q = 'Q'right(run_tag, 4, '0')''l_ctok_s
  if save_own_delta("'SET_CREATING=*JOBQ:"sbs":"l_ctok_q"'", '') <> 0 then do
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end
  cmd = 'CRTJOBQ JOBQ('lib'/'sbs') AUT(*EXCLUDE)'
  cmd = cmd "TEXT('"l_own_tag" JOBQ "l_ctok_q"')"
  address command cmd
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: CRTJOBQ FAILED MSGID='rc
    if save_own_delta("'SET_CREATING=NONE'", '') <> 0 then do
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end
  l_inv_jq = 1
  if save_own_delta("'SET_JOBQ=1'", '*JOBQ') <> 0 then do
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end

  l_ctok_c = 'C'right(run_tag, 4, '0')''l_ctok_s
  if save_own_delta("'SET_CREATING=*CLS:"sbs":"l_ctok_c"'", '') <> 0 then do
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end
  cmd = 'CRTCLS CLS('lib'/'sbs') RUNPTY(50) TIMESLICE(2000) AUT(*EXCLUDE)'
  cmd = cmd "TEXT('"l_own_tag" CLS "l_ctok_c"')"
  address command cmd
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: CRTCLS FAILED MSGID='rc
    if save_own_delta("'SET_CREATING=NONE'", '') <> 0 then do
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end
  l_inv_cls = 1
  if save_own_delta("'SET_CLS=1'", '*CLS') <> 0 then do
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end

  l_ctok_d = 'D'right(run_tag, 4, '0')''l_ctok_s
  if save_own_delta("'SET_CREATING=*JOBD:"sbs":"l_ctok_d"'", '') <> 0 then do
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end
  cmd = 'CRTJOBD JOBD('lib'/'sbs') JOBQ('lib'/'sbs')'
  cmd = cmd "RTGDTA('BMWORK') AUT(*EXCLUDE)"
  cmd = cmd "TEXT('"l_own_tag" JOBD "l_ctok_d"')"
  address command cmd
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: CRTJOBD FAILED MSGID='rc
    if save_own_delta("'SET_CREATING=NONE'", '') <> 0 then do
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end
  l_inv_jobd = 1
  if save_own_delta("'SET_JOBD=1'", '*JOBD') <> 0 then do
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end

  l_ctok_b = 'S'right(run_tag, 4, '0')''l_ctok_s
  if save_own_delta("'SET_CREATING=*SBSD:"sbs":"l_ctok_b"'", '') <> 0 then do
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end
  cmd = 'CRTSBSD SBSD('lib'/'sbs') POOLS((1 *BASE) (2 'l_eff_kb
  cmd = cmd l_eff_act')) MAXJOBS(*NOMAX) AUT(*EXCLUDE)'
  cmd = cmd "TEXT('"l_own_tag" SBSD "l_ctok_b"')"
  address command cmd
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: CRTSBSD FAILED MSGID='rc
    if save_own_delta("'SET_CREATING=NONE'", '') <> 0 then do
      call release_lock
      say 'POOL STATUS=FAILED'
      exit 8
    end
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end
  l_inv_sbs = 1
  if save_own_delta("'SET_SBSD=1'", '*SBSD') <> 0 then do
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end

  cmd = 'ADDJOBQE SBSD('lib'/'sbs') JOBQ('lib'/'sbs')'
  cmd = cmd 'MAXACT(*NOMAX) SEQNBR(10)'
  address command cmd
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: ADDJOBQE FAILED MSGID='rc
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end

  cmd = 'ADDRTGE SBSD('lib'/'sbs') SEQNBR(9999) CMPVAL(*ANY)'
  cmd = cmd 'PGM(QSYS/QCMD) CLS('lib'/'sbs') MAXACT(*NOMAX) POOLID(2)'
  address command cmd
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: ADDRTGE FAILED MSGID='rc
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end
end

if action = 'SETUP' then do
  if release_lock() <> 0 then do
    say 'POOL STATUS=FAILED'
    exit 8
  end
  say 'POOL ACTION=SETUP'
  say 'POOL SBS='lib'/'sbs
  say 'POOL_REQ_KB='pool_req
  say 'POOL_EFF_TARGET_KB='l_eff_kb
  say 'ACTLVL_REQ='actlvl_req
  say 'ACTLVL_EFF_TARGET='l_eff_act
  say 'POOL_OWNED_CREATED='l_inv_sbs
  say 'POOL STATUS=SUCCESS'
  exit 0
end

if l_sbs_exists = 'YES' & l_sbs_status = '*ACTIVE' then do
  /* Already-active idle owned subsystem: skip SET_STARTING and STRSBS. */
  l_inv_started = 0
end
else do
  if save_own_delta("'SET_STARTING=1'", '') <> 0 then do
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end
  address command 'STRSBS SBSD('lib'/'sbs')'
  if rc = 0 then do
    l_inv_started = 1
    l_hist_started = 1
    if save_own_delta("'SET_STARTED=1' 'SET_STARTING=0'", '') <> 0 then do
      call rollback_owned
      say 'POOL STATUS=FAILED'
      exit 8
    end
  end
  else if rc = 'CPF1010' then do
    l_inv_started = 0
    if save_own_delta("'SET_STARTING=0'", '') <> 0 then do
      call rollback_owned
      say 'POOL STATUS=FAILED'
      exit 8
    end
  end
  else do
    /* Unclassified STRSBS failure: do NOT issue ENDSBS; retain OWN_STARTING. */
    say 'BMSUITE POOL ERROR: STRSBS_AMBIGUOUS_RETAINED MSGID='rc
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
end

parms = "'ACTION=VERIFY_ALLOC' 'RELEASE="release"'"
parms = parms "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
parms = parms "'POOL_REQ_KB="l_eff_kb"' 'ACTLVL_REQ="l_eff_act"'"
address command 'CALL PGM('lib'/BMPOOL) PARM('parms')'
if rc <> 0 then do
  say 'BMSUITE POOL ERROR: POST-START ALLOC VERIFY FAILED MSGID='rc
  call rollback_owned
  say 'POOL STATUS=FAILED'
  exit 8
end

if action = 'START' then do
  if release_lock() <> 0 then do
    say 'POOL STATUS=FAILED'
    exit 8
  end
  say 'POOL ACTION=START'
  say 'POOL SBS='lib'/'sbs
  say 'SBS_STARTED_BY_RUN='l_inv_started
  say 'POOL_REQ_KB='pool_req
  say 'POOL_EFF_TARGET_KB='l_eff_kb
  say 'ACTLVL_REQ='actlvl_req
  say 'ACTLVL_EFF_TARGET='l_eff_act
  say 'POOL STATUS=SUCCESS'
  exit 0
end

if ensure_wrk_file() <> 0 then do
  call rollback_owned
  say 'POOL STATUS=FAILED'
  exit 8
end

l_r4 = right(run_tag, 4, '0')
/* Reserve library-wide run tag in BMWRKT BEFORE SBMJOB so concurrent/timed- */
/* out subsystems cannot collide on shared marker names before RECONCILE. */
address command 'CHKOBJ OBJ('lib'/BMWRKT) OBJTYPE(*FILE) MBR(T'l_r4')'
if rc <> 'CPF9815' then do
  say 'BMSUITE POOL ERROR: ACTIVE OR UNRECONCILED RUN_TAG COLLISION T'l_r4
  call rollback_owned
  say 'POOL STATUS=FAILED'
  exit 8
end
/* Preflight D, F (BMWRKD) AND W (BMWRKW) so prior runs cannot collide. */
/* Separate PFs keep <= 32767 members per file across full activity range. */
do idx = 1 to actlvl_req
  l_i5 = right(idx, 5, '0')
  dtag = 'D'l_r4''l_i5
  ftag = 'F'l_r4''l_i5
  wtag = 'W'l_r4''l_i5
  address command 'CHKOBJ OBJ('lib'/BMWRKD) OBJTYPE(*FILE) MBR('dtag')'
  if rc <> 'CPF9815' then do
    say 'BMSUITE POOL ERROR: STALE RUN_TAG MARKER COLLISION' dtag
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end
  address command 'CHKOBJ OBJ('lib'/BMWRKD) OBJTYPE(*FILE) MBR('ftag')'
  if rc <> 'CPF9815' then do
    say 'BMSUITE POOL ERROR: STALE RUN_TAG MARKER COLLISION' ftag
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end
  address command 'CHKOBJ OBJ('lib'/BMWRKW) OBJTYPE(*FILE) MBR('wtag')'
  if rc <> 'CPF9815' then do
    say 'BMSUITE POOL ERROR: STALE RUN_TAG MARKER COLLISION' wtag
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end
end
/* Persist run-tag ownership in manifest BEFORE reserving BMWRKT(T<r4>). */
if save_own_delta("'SET_RTAG="l_r4"'", '') <> 0 then do
  call rollback_owned
  say 'POOL STATUS=FAILED'
  exit 8
end
cmd = 'ADDPFM FILE('lib'/BMWRKT) MBR(T'l_r4')'
cmd = cmd "TEXT('BMPOOL RTAG "lib"/"sbs"')"
address command cmd
if rc <> 0 then do
  say 'BMSUITE POOL ERROR: RUN_TAG RESERVATION FAILED T'l_r4 'MSGID='rc
  if save_own_delta("'SET_RTAG=NONE'", '') <> 0 then do
    say 'BMSUITE POOL ERROR: RUN_TAG CLEAR FAILED; MANIFEST RETAINED'
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  call rollback_owned
  say 'POOL STATUS=FAILED'
  exit 8
end
wtagp = "'ACTION=WRITE_RTAG' 'RELEASE="release"' 'QUIET=1'"
wtagp = wtagp "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
wtagp = wtagp "'RTAG_FILE="lib"/BMWRKT(T"l_r4")' 'RTAG_MBR=T"l_r4"'"
address command 'CALL PGM('lib'/BMPOOL) PARM('wtagp')'
if rc <> 0 then do
  say 'BMSUITE POOL ERROR: RUN_TAG OWNER WRITE FAILED T'l_r4 'MSGID='rc
  if retire_mbr('BMWRKT', 'T'l_r4) <> 0 then do
    say 'BMSUITE POOL ERROR: RUN_TAG RETIRE FAILED; MANIFEST RETAINED'
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  if save_own_delta("'SET_RTAG=NONE'", '') <> 0 then do
    say 'BMSUITE POOL ERROR: RUN_TAG CLEAR FAILED; MANIFEST RETAINED'
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  call rollback_owned
  say 'POOL STATUS=FAILED'
  exit 8
end
l_tag_res = 1
cmd = 'ADDPFM FILE('lib'/BMWRKT) MBR(P'l_r4')'
cmd = cmd "TEXT('BMPOOL PJOB "lib"/"sbs"')"
address command cmd
if rc <> 0 then do
  say 'BMSUITE POOL ERROR: PJOB_LOG CREATE FAILED P'l_r4 'MSGID='rc
  call rollback_owned
  say 'POOL STATUS=FAILED'
  exit 8
end
l_plog_res = 1

/* SUBMIT_WORKER persists OWN_UNRESOLVED strictly inside BMPOOL.C right */
/* before SBMJOB, after all pre-submit validation passes. */
do idx = 1 to actlvl_req
  l_i5 = right(idx, 5, '0')
  jname = 'B'l_r4''l_i5
  sparms = "'ACTION=SUBMIT_WORKER' 'RELEASE="release"' 'QUIET=1'"
  sparms = sparms "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
  sparms = sparms "'POOL_REQ_KB="l_eff_kb"' 'ACTLVL_REQ="l_eff_act"'"
  sparms = sparms "'WORKER_PGM="worker_pgm"' 'RUN_TAG="l_r4"'"
  sparms = sparms "'WRK_IDX="idx"' 'EXPECT_JOB="jname"'"
  sparms = sparms "'PJOB_LOG="lib"/BMWRKT(P"l_r4")' 'PJOB_MBR=P"l_r4"'"
  sparms = sparms "'OWN_FILE="l_own_file"' 'OWN_BAK="l_own_bak"'"
  address command 'CALL PGM('lib'/BMPOOL) PARM('sparms')'
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: SUBMIT_WORKER FAILED FOR' jname 'MSGID='rc
    rparms = "'ACTION=OWN_READ' 'RELEASE="release"'"
    rparms = rparms "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
    rparms = rparms "'OWN_FILE="l_own_file"' 'OWN_BAK="l_own_bak"'"
    rparms = rparms "'PJOB_LOG="lib"/BMWRKT(P"l_r4")' 'PJOB_MBR=P"l_r4"'"
    if read_bmpool_recv(rparms, 'OWN_READ', 'BMR') = 0 then do
      if kv.OWN_VALID <> 'YES' then
        l_unres_sbm = 1
      else if kv.OWN_UNRESOLVED <> 'NONE' then
        l_unres_sbm = 1
      else if kv.OWN_PJOB_COUNT <> l_w_sub then
        l_unres_sbm = 1
    end
    else do
      l_unres_sbm = 1
    end
    call rollback_owned
    say 'POOL STATUS=FAILED'
    exit 8
  end
  l_w_sub = l_w_sub + 1
end

parms = "'ACTION=VERIFY_ALLOC' 'RELEASE="release"'"
parms = parms "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
parms = parms "'POOL_REQ_KB="l_eff_kb"' 'ACTLVL_REQ="l_eff_act"'"
address command 'CALL PGM('lib'/BMPOOL) PARM('parms')'
if rc <> 0 then do
  say 'BMSUITE POOL ERROR: IN-RUN ALLOC VERIFY FAILED MSGID='rc
  call rollback_owned
  say 'POOL STATUS=FAILED'
  exit 8
end

l_w_ver = 0
l_w_fail = 0
do wtry = 1 to 120
  done_cnt = 0
  fail_cnt = 0
  do idx = 1 to actlvl_req
    l_i5 = right(idx, 5, '0')
    dtag = 'D'l_r4''l_i5
    ftag = 'F'l_r4''l_i5
    address command 'CHKOBJ OBJ('lib'/BMWRKD) OBJTYPE(*FILE) MBR('dtag')'
    if rc = 0 then done_cnt = done_cnt + 1
    else do
      address command 'CHKOBJ OBJ('lib'/BMWRKD) OBJTYPE(*FILE) MBR('ftag')'
      if rc = 0 then fail_cnt = fail_cnt + 1
    end
  end
  l_w_ver = done_cnt
  l_w_fail = fail_cnt
  if done_cnt + fail_cnt = actlvl_req then leave
  address command 'DLYJOB DLY(1)'
end

if l_w_fail > 0 then do
  say 'BMSUITE POOL ERROR: WORKER VERIFICATION OR EXECUTION FAILED'
  say 'WORKERS_VERIFIED='l_w_ver
  say 'WORKERS_FAILED='l_w_fail
  call rollback_owned
  say 'POOL STATUS=FAILED'
  exit 8
end

if l_w_ver < actlvl_req then do
  say 'BMSUITE POOL ERROR: WORKERS DID NOT COMPLETE WITHIN BOUNDED WAIT'
  say 'WORKERS_SUBMITTED='l_w_sub
  say 'WORKERS_VERIFIED='l_w_ver
  call release_lock
  say 'POOL STATUS=FAILED'
  exit 8
end

/* Emit observed per-worker routing evidence in ONE O(N) pass over P<r4>. */
pparm = "'ACTION=PRINT_WRK_ALL' 'RELEASE="release"'"
pparm = pparm "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
pparm = pparm "'EXPECT_COUNT="actlvl_req"' 'RUN_TAG="l_r4"'"
pparm = pparm "'PJOB_LOG="lib"/BMWRKT(P"l_r4")' 'PJOB_MBR=P"l_r4"'"
address command 'CALL PGM('lib'/BMPOOL) PARM('pparm')'
if rc <> 0 then do
  say 'BMSUITE POOL ERROR: WORKER VERIFY EVIDENCE INVALID FOR RUN 'l_r4
  call release_lock
  say 'POOL STATUS=FAILED'
  exit 8
end

/* Confirm every submitted worker job has actually terminated before */
/* retiring markers, clearing pending IDs, or releasing BMWRKT. */
l_all_end = 0
eparms = "'ACTION=CHECK_JOB_END' 'RELEASE="release"' 'QUIET=1'"
eparms = eparms "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
eparms = eparms "'EXPECT_COUNT="actlvl_req"' 'RUN_TAG="l_r4"'"
eparms = eparms "'PJOB_LOG="lib"/BMWRKT(P"l_r4")' 'PJOB_MBR=P"l_r4"'"
do poll_e = 1 to 10
  address command 'CALL PGM('lib'/BMPOOL) PARM('eparms')'
  if rc = 0 then do
    l_all_end = 1
    leave
  end
  address command 'DLYJOB DLY(1)'
end
if l_all_end = 0 then do
  say 'BMSUITE POOL ERROR: WORKER JOBS STILL ACTIVE AFTER MARKER COMPLETION'
  call release_lock
  say 'POOL STATUS=FAILED'
  exit 8
end

/* Retire verified run markers BEFORE clearing pending IDs; keep BMWRKT */
/* reserved UNTIL CLEAR_PJOBS succeeds so no other subsystem can steal it. */
l_ret_err = 0
do idx = 1 to actlvl_req
  l_i5 = right(idx, 5, '0')
  dtag = 'D'l_r4''l_i5
  wtag = 'W'l_r4''l_i5
  if retire_mbr('BMWRKD', dtag) <> 0 then do
    say 'BMSUITE POOL ERROR: RMVM BMWRKD FAILED FOR' dtag
    l_ret_err = 1
  end
  else if retire_mbr('BMWRKW', wtag) <> 0 then do
    say 'BMSUITE POOL ERROR: RMVM BMWRKW FAILED FOR' wtag
    l_ret_err = 1
  end
end
if l_ret_err = 1 then do
  call release_lock
  say 'POOL STATUS=FAILED'
  exit 8
end

if save_own_delta("'CLEAR_PJOBS=YES'", '') <> 0 then do
  call release_lock
  say 'POOL STATUS=FAILED'
  exit 8
end

if retire_mbr('BMWRKT', 'P'l_r4) <> 0 then do
  call release_lock
  say 'POOL STATUS=FAILED'
  exit 8
end
l_plog_res = 0

/* Now that CLEAR_PJOBS is durable, retire owned BMWRKT(T<r4>), then RTAG. */
if l_tag_res = 1 then do
  if retire_owned_rtag(l_r4) <> 0 then do
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
  l_tag_res = 0
  if save_own_delta("'SET_RTAG=NONE'", '') <> 0 then do
    call release_lock
    say 'POOL STATUS=FAILED'
    exit 8
  end
end

teardown_rc = 0
if l_inv_started = 1 then do
  if stop_owned_sbs() <> 0 then teardown_rc = 8
  else do
    l_inv_started = 0
    if save_own_delta("'SET_STARTED=0' 'SET_STARTING=0'", '') <> 0 then
      teardown_rc = 8
  end
end
if teardown_rc = 0 & l_inv_chgd = 1 & l_inv_sbs = 0 then do
  if restore_sbsd_pool() <> 0 then teardown_rc = 8
  else do
    l_inv_chgd = 0
    delta = "'SET_CHGD=0' 'SET_CHANGING=0' 'SET_PREV_KB=0' 'SET_PREV_ACT=0'"
    if save_own_delta(delta, '') <> 0 then teardown_rc = 8
  end
end

if release_lock() <> 0 then teardown_rc = 8
if teardown_rc <> 0 then do
  say 'POOL STATUS=FAILED'
  exit 8
end

say 'POOL ACTION=RUN'
say 'POOL SBS='lib'/'sbs
say 'POOL_REQ_KB='pool_req
say 'POOL_EFF_TARGET_KB='l_eff_kb
say 'ACTLVL_REQ='actlvl_req
say 'ACTLVL_EFF_TARGET='l_eff_act
say 'WORKER_PGM='lib'/'worker_pgm
say 'WORKER_JOBQ='lib'/'sbs
say 'WORKER_JOBD='lib'/'sbs
say 'WORKERS_SUBMITTED='l_w_sub
say 'WORKERS_VERIFIED='l_w_ver
say 'SBS_STARTED_BY_RUN='l_hist_started
say 'SBS_OWNED_CREATED='l_inv_sbs
say 'SBS_CONFIG_CHANGED='l_hist_chgd
say 'POOL STATUS=SUCCESS'
exit 0

rollback_owned:
  /* If any submission succeeded (or is unresolved), retain resources for */
  /* RECONCILE rather than tearing down while jobs may still be active. */
  if l_w_sub + l_unres_sbm > 0 then do
    say 'BMSUITE POOL NOTICE: SUBMITTED JOBS PERSISTED FOR RECONCILE'
    call release_lock
    return
  end
  if l_plog_res = 1 then do
    plp = "'ACTION=CHECK_PLOG' 'RELEASE="release"' 'QUIET=1'"
    plp = plp "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
    plp = plp "'PJOB_MBR=P"l_r4"'"
    address command 'CALL PGM('lib'/BMPOOL) PARM('plp')'
    if rc <> 0 then do
      say 'BMSUITE POOL NOTICE: PJOB_LOG OWNER UNVERIFIED; RETAINED'
      call release_lock
      return
    end
    if retire_mbr('BMWRKT', 'P'l_r4) <> 0 then do
      say 'BMSUITE POOL NOTICE: PJOB_LOG RETAINED FOR RECONCILE'
      call release_lock
      return
    end
    l_plog_res = 0
  end
  if l_tag_res = 1 then do
    if retire_owned_rtag(l_r4) <> 0 then do
      say 'BMSUITE POOL NOTICE: RUN_TAG RETAINED FOR RECONCILE'
      call release_lock
      return
    end
    l_tag_res = 0
    if save_own_delta("'SET_RTAG=NONE'", '') <> 0 then do
      say 'BMSUITE POOL NOTICE: RUN_TAG CLEAR FAILED; MANIFEST RETAINED'
      call release_lock
      return
    end
  end
  if cleanup_owned_objects() = 0 then do
    if l_inv_jq = 0 & l_inv_cls = 0 & l_inv_jobd = 0 & l_inv_sbs = 0 & ,
       l_inv_started = 0 & l_inv_chgd = 0 then do
      if l_bak_mbr_made = 1 then
        address command 'RMVM FILE('lib'/BMOWNB) MBR('sbs')'
      if l_own_mbr_made = 1 then
        address command 'RMVM FILE('lib'/BMOWN) MBR('sbs')'
    end
  end
  call release_lock
  return

restore_sbsd_pool: procedure expose lib sbs release l_own_file l_own_bak ,
  l_prev_kb l_prev_act
  address command 'ALCOBJ OBJ(('lib'/'sbs' *SBSD *EXCL)) WAIT(0)'
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: ALCOBJ SBSD FAILED BEFORE RESTORE MSGID='rc
    return 8
  end
  if verify_owned_obj('*SBSD') <> 0 then do
    address command 'DLCOBJ OBJ(('lib'/'sbs' *SBSD *EXCL))'
    return 8
  end
  cmd = 'CHGSBSD SBSD('lib'/'sbs') POOLS((2 'l_prev_kb' 'l_prev_act'))'
  address command cmd
  if rc <> 0 then do
    chg_rc = rc
    address command 'DLCOBJ OBJ(('lib'/'sbs' *SBSD *EXCL))'
    dlc_rc = rc
    say 'BMSUITE POOL ERROR: RESTORE CHGSBSD FAILED MSGID='chg_rc
    if dlc_rc <> 0 then
      say 'BMSUITE POOL ERROR: DLCOBJ SBSD FAILED DLCOBJ_RC='dlc_rc
    return 8
  end
  address command 'DLCOBJ OBJ(('lib'/'sbs' *SBSD *EXCL))'
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: DLCOBJ SBSD FAILED AFTER RESTORE MSGID='rc
    return 8
  end
  return 0

cleanup_owned_objects: procedure expose lib sbs release l_own_file l_own_bak ,
  l_inv_started l_inv_sbs l_inv_jobd l_inv_cls l_inv_jq l_inv_chgd ,
  l_prev_kb l_prev_act
  if l_inv_started = 1 then do
    if stop_owned_sbs() <> 0 then return 8
    l_inv_started = 0
    if save_own_delta("'SET_STARTED=0' 'SET_STARTING=0'", '') <> 0 then return 8
  end
  if l_inv_chgd = 1 & l_inv_sbs = 0 then do
    if restore_sbsd_pool() <> 0 then return 8
    l_inv_chgd = 0
    delta = "'SET_CHGD=0' 'SET_CHANGING=0' 'SET_PREV_KB=0' 'SET_PREV_ACT=0'"
    if save_own_delta(delta, '') <> 0 then return 8
  end
  if l_inv_sbs = 1 then do
    inact = "'ACTION=CHECK_INACTIVE' 'RELEASE="release"' 'QUIET=1'"
    inact = inact "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
    address command 'CHKOBJ OBJ('lib'/'sbs') OBJTYPE(*SBSD)'
    if rc = 'CPF9801' then l_inv_sbs = 0
    else if rc = 0 then do
      address command 'CALL PGM('lib'/BMPOOL) PARM('inact')'
      if rc <> 0 then do
        say 'BMSUITE POOL ERROR: SUBSYSTEM ACTIVE AND NOT STARTED BY THIS RUN'
        return 8
      end
      address command 'ALCOBJ OBJ(('lib'/'sbs' *SBSD *EXCL)) WAIT(0)'
      l_nf = 0
      if rc = 'CPF0943' then l_nf = 1
      else if rc = 'CPF9801' then l_nf = 1
      if l_nf = 1 then do
        address command 'CHKOBJ OBJ('lib'/'sbs') OBJTYPE(*SBSD)'
        if rc = 'CPF9801' then l_inv_sbs = 0
        else return 8
      end
      else if rc <> 0 then do
        say 'BMSUITE POOL ERROR: ALCOBJ SBSD FAILED MSGID='rc
        return 8
      end
      else do
        if verify_owned_obj('*SBSD') <> 0 then do
          address command 'DLCOBJ OBJ(('lib'/'sbs' *SBSD *EXCL))'
          return 8
        end
        address command 'DLTSBSD SBSD('lib'/'sbs')'
        del_rc = rc
        if del_rc = 0 then l_inv_sbs = 0
        else if del_rc = 'CPF2105' then l_inv_sbs = 0
        else do
          address command 'DLCOBJ OBJ(('lib'/'sbs' *SBSD *EXCL))'
          if rc <> 0 then
            say 'BMSUITE POOL ERROR: DLCOBJ SBSD FAILED MSGID='rc
          say 'BMSUITE POOL ERROR: DLTSBSD FAILED FOR' lib'/'sbs 'MSGID='del_rc
          return 8
        end
      end
    end
    else do
      say 'BMSUITE POOL ERROR: CHKOBJ SBSD FAILED MSGID='rc
      return 8
    end
    l_inv_chgd = 0
    delta = "'SET_SBSD=0' 'SET_CHGD=0' 'SET_CHANGING=0'"
    delta = delta " 'SET_PREV_KB=0' 'SET_PREV_ACT=0' 'SET_CREATING=NONE'"
    if save_own_delta(delta, '') <> 0 then
      return 8
  end
  /* OS/400 ALCOBJ supports *SBSD, *DTAARA, *FILE, *PGM, NOT *JOBD, *CLS, *JOBQ. */
  /* *JOBD, *CLS, *JOBQ are serialized under BMLOCK + AUT(*EXCLUDE) + VERIFY. */
  if l_inv_jobd = 1 then do
    address command 'CHKOBJ OBJ('lib'/'sbs') OBJTYPE(*JOBD)'
    if rc = 'CPF9801' then l_inv_jobd = 0
    else if rc = 0 then do
      if verify_owned_obj('*JOBD') <> 0 then return 8
      address command 'DLTJOBD JOBD('lib'/'sbs')'
      if rc = 0 then l_inv_jobd = 0
      else if rc = 'CPF2105' then l_inv_jobd = 0
      else do
        say 'BMSUITE POOL ERROR: DLTJOBD FAILED FOR' lib'/'sbs 'MSGID='rc
        return 8
      end
    end
    else do
      say 'BMSUITE POOL ERROR: CHKOBJ JOBD FAILED MSGID='rc
      return 8
    end
    if save_own_delta("'SET_JOBD=0' 'SET_CREATING=NONE'", '') <> 0 then
      return 8
  end
  if l_inv_cls = 1 then do
    address command 'CHKOBJ OBJ('lib'/'sbs') OBJTYPE(*CLS)'
    if rc = 'CPF9801' then l_inv_cls = 0
    else if rc = 0 then do
      if verify_owned_obj('*CLS') <> 0 then return 8
      address command 'DLTCLS CLS('lib'/'sbs')'
      if rc = 0 then l_inv_cls = 0
      else if rc = 'CPF2105' then l_inv_cls = 0
      else do
        say 'BMSUITE POOL ERROR: DLTCLS FAILED FOR' lib'/'sbs 'MSGID='rc
        return 8
      end
    end
    else do
      say 'BMSUITE POOL ERROR: CHKOBJ CLS FAILED MSGID='rc
      return 8
    end
    if save_own_delta("'SET_CLS=0' 'SET_CREATING=NONE'", '') <> 0 then
      return 8
  end
  if l_inv_jq = 1 then do
    address command 'CHKOBJ OBJ('lib'/'sbs') OBJTYPE(*JOBQ)'
    if rc = 'CPF9801' then l_inv_jq = 0
    else if rc = 0 then do
      if verify_owned_obj('*JOBQ') <> 0 then return 8
      address command 'DLTJOBQ JOBQ('lib'/'sbs')'
      if rc = 0 then l_inv_jq = 0
      else if rc = 'CPF2105' then l_inv_jq = 0
      else do
        say 'BMSUITE POOL ERROR: DLTJOBQ FAILED FOR' lib'/'sbs 'MSGID='rc
        return 8
      end
    end
    else do
      say 'BMSUITE POOL ERROR: CHKOBJ JOBQ FAILED MSGID='rc
      return 8
    end
    if save_own_delta("'SET_JOBQ=0' 'SET_CREATING=NONE'", '') <> 0 then
      return 8
  end
  return 0

stop_owned_sbs: procedure expose lib sbs release l_own_file l_own_bak
  /* Verify *SBSD object identity BEFORE ENDSBS (never stop replacement). */
  if verify_owned_obj('*SBSD') <> 0 then return 8
  inact = "'ACTION=CHECK_INACTIVE' 'RELEASE="release"' 'QUIET=1'"
  inact = inact "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
  address command 'CALL PGM('lib'/BMPOOL) PARM('inact')'
  if rc = 0 then return 0
  chk = "'ACTION=CHECK_STOP_ID' 'RELEASE="release"' 'QUIET=1'"
  chk = chk "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
  address command 'CALL PGM('lib'/BMPOOL) PARM('chk')'
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: QUALIFIED STOP IDENTITY CHECK FAILED MSGID='rc
    return 8
  end
  address command 'ENDSBS SBS('sbs') OPTION(*CNTRLD) DELAY(30)'
  if rc <> 0 & rc <> 'CPF1054' then do
    address command 'CALL PGM('lib'/BMPOOL) PARM('chk')'
    if rc <> 0 then do
      say 'BMSUITE POOL ERROR: REVALIDATION FAILED BEFORE IMMED MSGID='rc
      return 8
    end
    address command 'ENDSBS SBS('sbs') OPTION(*IMMED)'
    if rc <> 0 & rc <> 'CPF1054' then do
      say 'BMSUITE POOL ERROR: ENDSBS FAILED FOR' lib'/'sbs 'MSGID='rc
      return 8
    end
  end
  do stry = 1 to 60
    address command 'CALL PGM('lib'/BMPOOL) PARM('inact')'
    if rc = 0 then return 0
    address command 'DLYJOB DLY(1)'
  end
  say 'BMSUITE POOL ERROR: SUBSYSTEM INACTIVITY NOT CONFIRMED FOR' lib'/'sbs
  return 8

verify_owned_obj: procedure expose lib sbs release l_own_file l_own_bak
  parse arg otype
  parms = "'ACTION=VERIFY_OBJ' 'RELEASE="release"' 'QUIET=1'"
  parms = parms "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
  parms = parms "'OBJ_TYPE="otype"' 'OWN_FILE="l_own_file"'"
  parms = parms "'OWN_BAK="l_own_bak"'"
  address command 'CALL PGM('lib'/BMPOOL) PARM('parms')'
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: OBJECT IDENTITY MISMATCH FOR' otype 'MSGID='rc
    return 8
  end
  return 0

read_once_bmpool: procedure expose lib release run_tag l_stdin_used kv.
  parse arg parms, want_act
  if l_stdin_used = 1 then do
    say 'BMSUITE POOL ERROR: INTERNAL STDIN REUSE BLOCKED'
    return 8
  end
  l_stdin_used = 1
  return read_bmpool_recv(parms, want_act, 'BMP')

read_bmpool_recv: procedure expose lib release run_tag kv.
  parse arg parms, want_act, qpfx
  kv. = ''
  qfile = qpfx''right(run_tag, 4, '0')
  address command 'CHKOBJ OBJ(QTEMP/'qfile') OBJTYPE(*FILE)'
  if rc = 0 then do
    say 'BMSUITE POOL ERROR: QTEMP RECEIVER COLLISION' qfile
    return 8
  end
  if rc <> 'CPF9801' then return 8
  address command 'CRTPF FILE(QTEMP/'qfile') RCDLEN(120) SIZE(*NOMAX)'
  if rc <> 0 then return 8

  full_parms = parms "'OUT_FILE=QTEMP/"qfile"' 'QUIET=1'"
  address command 'CALL PGM('lib'/BMPOOL) PARM('full_parms')'
  prog_rc = rc

  /* Read in a fresh child REXX invocation so child STDIN closes BEFORE */
  /* parent calls DLTF FILE(QTEMP/<qfile>). */
  got_end = 0
  got_ver = ''
  got_act = ''
  rd_ok = 0
  q_before = queued()
  cmd = 'STRREXPRC SRCMBR(BMPOOL) SRCFILE('lib'/QREXSRC)'
  cmd = cmd "PARM('"lib" "release" _READ "qfile"')"
  address command cmd
  rd_rc = rc
  address command 'DLTF FILE(QTEMP/'qfile')'
  dlt_f_rc = rc
  if dlt_f_rc <> 0 then
    say 'BMSUITE POOL ERROR: DLTF QTEMP/'qfile 'FAILED MSGID='dlt_f_rc
  exp_hdr = 'BMREAD_OK 'qfile' '
  exp_len = length(exp_hdr)
  exp_pos = exp_len + 1
  if rd_rc = 0 & queued() > q_before then do
    parse pull hdr
    if substr(hdr, 1, exp_len) = exp_hdr then do
      nlines = strip(substr(hdr, exp_pos))
      if nlines <> '' & verify(nlines, '0123456789') = 0 then do
        exp_q = q_before + nlines
        if queued() = exp_q then do
          rd_ok = 1
          do lcnt = 1 to nlines
            if queued() <= q_before then do
              rd_ok = 0
              leave
            end
            parse pull line
            line = strip(line)
            if line <> '' then do
              say line
              eqpos = pos('=', line)
              if eqpos > 1 then do
                k = substr(line, 1, eqpos - 1)
                v = substr(line, eqpos + 1)
                kv.k = v
                if k = 'BENCH_VER' then got_ver = v
                if k = 'ACTION' then got_act = v
                if k = 'BMPOOL_END' & v = '1' then got_end = 1
              end
            end
          end
        end
      end
    end
  end
  /* Drain any excess entries pushed above q_before on partial/rejected */
  /* child output, leaving all q_before caller entries untouched. */
  do lcnt = 1 to 40001
    if queued() <= q_before then leave
    parse pull discard
  end
  if prog_rc <> 0 then return prog_rc
  if dlt_f_rc <> 0 then return 8
  if rd_rc <> 0 then return 8
  if rd_ok = 0 then return 8
  if got_end = 0 then do
    say 'BMSUITE POOL ERROR: INCOMPLETE BMPOOL RESPONSE (MISSING BMPOOL_END)'
    return 8
  end
  if got_ver <> '1.0' then do
    say 'BMSUITE POOL ERROR: INVALID BMPOOL RESPONSE VERSION'
    return 8
  end
  if want_act <> '' & got_act <> want_act then do
    say 'BMSUITE POOL ERROR: UNEXPECTED BMPOOL RESPONSE ACTION'
    return 8
  end
  return 0

save_own_delta: procedure expose lib sbs release l_own_file l_own_bak
  parse arg delta, otype
  parms = "'ACTION=OWN_SAVE' 'RELEASE="release"' 'QUIET=1'"
  parms = parms "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
  parms = parms "'OWN_FILE="l_own_file"' 'OWN_BAK="l_own_bak"'" delta
  if otype <> '' then
    parms = parms "'CAPTURE_OBJ=YES' 'OBJ_TYPE="otype"'"
  address command 'CALL PGM('lib'/BMPOOL) PARM('parms')'
  if rc <> 0 then do
    say 'BMSUITE POOL ERROR: MANIFEST SAVE FAILED FOR' l_own_file 'MSGID='rc
    return 8
  end
  return 0

ensure_own_member: procedure expose lib sbs release l_own_mbr_made ,
  l_bak_mbr_made
  l_own_pri_created = 0
  address command 'CHKOBJ OBJ('lib'/BMOWN) OBJTYPE(*FILE)'
  if rc = 'CPF9801' then do
    cmd = 'CRTPF FILE('lib'/BMOWN) RCDLEN(120) MBR(*NONE) AUT(*EXCLUDE)'
    cmd = cmd "SIZE(*NOMAX) MAXMBRS(*NOMAX) TEXT('BMSUITE_PF:BMOWN')"
    address command cmd
    if rc <> 0 then return 8
    cmd = 'GRTOBJAUT OBJ('lib'/BMOWN) OBJTYPE(*FILE)'
    cmd = cmd 'USER(*PUBLIC) AUT(*EXCLUDE)'
    address command cmd
    if rc <> 0 then return 8
  end
  else if rc = 0 then do
    /* Verify file-level ownership BEFORE adding members or calling CHGPF. */
    vpf = "'ACTION=VERIFY_PF' 'RELEASE="release"' 'QUIET=1'"
    vpf = vpf "'POOL_SBSLIB="lib"' 'PF_NAME=BMOWN'"
    address command 'CALL PGM('lib'/BMPOOL) PARM('vpf')'
    if rc <> 0 then do
      say 'BMSUITE POOL ERROR: FOREIGN PF COLLISION ON' lib'/BMOWN'
      return 8
    end
  end
  else return 8
  address command 'CHKOBJ OBJ('lib'/BMOWN) OBJTYPE(*FILE) MBR('sbs')'
  if rc = 'CPF9815' then do
    address command 'ADDPFM FILE('lib'/BMOWN) MBR('sbs')'
    if rc <> 0 then return 8
    l_own_mbr_made = 1
    l_own_pri_created = 1
  end
  else if rc <> 0 then return 8

  l_bak_ok = 1
  address command 'CHKOBJ OBJ('lib'/BMOWNB) OBJTYPE(*FILE)'
  if rc = 'CPF9801' then do
    cmd = 'CRTPF FILE('lib'/BMOWNB) RCDLEN(120) MBR(*NONE) AUT(*EXCLUDE)'
    cmd = cmd "SIZE(*NOMAX) MAXMBRS(*NOMAX) TEXT('BMSUITE_PF:BMOWNB')"
    address command cmd
    if rc <> 0 then l_bak_ok = 0
    if l_bak_ok = 1 then do
      cmd = 'GRTOBJAUT OBJ('lib'/BMOWNB) OBJTYPE(*FILE)'
      cmd = cmd 'USER(*PUBLIC) AUT(*EXCLUDE)'
      address command cmd
      if rc <> 0 then l_bak_ok = 0
    end
  end
  else if rc = 0 then do
    vpf = "'ACTION=VERIFY_PF' 'RELEASE="release"' 'QUIET=1'"
    vpf = vpf "'POOL_SBSLIB="lib"' 'PF_NAME=BMOWNB'"
    address command 'CALL PGM('lib'/BMPOOL) PARM('vpf')'
    if rc <> 0 then do
      say 'BMSUITE POOL ERROR: FOREIGN PF COLLISION ON' lib'/BMOWNB'
      l_bak_ok = 0
    end
  end
  else l_bak_ok = 0
  if l_bak_ok = 1 then do
    address command 'CHKOBJ OBJ('lib'/BMOWNB) OBJTYPE(*FILE) MBR('sbs')'
    if rc = 'CPF9815' then do
      address command 'ADDPFM FILE('lib'/BMOWNB) MBR('sbs')'
      if rc <> 0 then l_bak_ok = 0
      else l_bak_mbr_made = 1
    end
    else if rc <> 0 then l_bak_ok = 0
  end
  if l_bak_ok = 0 then do
    if l_own_pri_created = 1 then do
      if retire_mbr('BMOWN', sbs) = 0 then l_own_mbr_made = 0
      else say 'BMSUITE POOL ERROR: RETAINED NEW MEMBER' lib'/BMOWN('sbs')'
    end
    return 8
  end
  return 0

cleanup_new_own_mbrs:
  if l_bak_mbr_made = 1 then do
    if retire_mbr('BMOWNB', sbs) = 0 then l_bak_mbr_made = 0
    else say 'BMSUITE POOL ERROR: RETAINED NEW MEMBER' lib'/BMOWNB('sbs')'
  end
  if l_own_mbr_made = 1 then do
    if retire_mbr('BMOWN', sbs) = 0 then l_own_mbr_made = 0
    else say 'BMSUITE POOL ERROR: RETAINED NEW MEMBER' lib'/BMOWN('sbs')'
  end
  return

retire_mbr: procedure expose lib
  parse arg fname, mname
  address command 'RMVM FILE('lib'/'fname') MBR('mname')'
  if rc = 0 then return 0
  /* Confirm absence with CHKOBJ; never assume CPF7310 means already gone. */
  address command 'CHKOBJ OBJ('lib'/'fname') OBJTYPE(*FILE) MBR('mname')'
  if rc = 'CPF9815' then return 0
  if rc = 'CPF9801' then return 0
  return 8

retire_owned_rtag: procedure expose lib sbs release
  parse arg rtag
  cp = "'ACTION=CHECK_RTAG' 'RELEASE="release"' 'QUIET=1'"
  cp = cp "'POOL_SBS="sbs"' 'POOL_SBSLIB="lib"'"
  cp = cp "'RTAG_FILE="lib"/BMWRKT(T"rtag")' 'RTAG_MBR=T"rtag"'"
  address command 'CALL PGM('lib'/BMPOOL) PARM('cp" 'EXPECT_OWNER=YES')"
  if rc = 0 then return retire_mbr('BMWRKT', 'T'rtag)
  address command 'CALL PGM('lib'/BMPOOL) PARM('cp" 'EXPECT_OWNER=NO')"
  if rc = 0 then return 0
  return 8

verify_wrk_pfs: procedure expose lib release
  parse arg req_exists
  if req_exists = '' then req_exists = 0
  do wi = 1 to 3
    if wi = 1 then wpf = 'BMWRKW'
    else if wi = 2 then wpf = 'BMWRKD'
    else wpf = 'BMWRKT'
    address command 'CHKOBJ OBJ('lib'/'wpf') OBJTYPE(*FILE)'
    if rc = 0 then do
      vpf = "'ACTION=VERIFY_PF' 'RELEASE="release"' 'QUIET=1'"
      vpf = vpf "'POOL_SBSLIB="lib"' 'PF_NAME="wpf"'"
      address command 'CALL PGM('lib'/BMPOOL) PARM('vpf')'
      if rc <> 0 then do
        say 'BMSUITE POOL ERROR: FOREIGN PF COLLISION ON' lib'/'wpf
        return 8
      end
    end
    else if rc = 'CPF9801' then do
      if req_exists = 1 then do
        say 'BMSUITE POOL ERROR: MISSING WORKER PF' lib'/'wpf
        return 8
      end
    end
    else return 8
  end
  return 0

verify_own_pfs: procedure expose lib release
  address command 'CHKOBJ OBJ('lib'/BMOWN) OBJTYPE(*FILE)'
  if rc = 0 then do
    vpf = "'ACTION=VERIFY_PF' 'RELEASE="release"' 'QUIET=1'"
    vpf = vpf "'POOL_SBSLIB="lib"' 'PF_NAME=BMOWN'"
    address command 'CALL PGM('lib'/BMPOOL) PARM('vpf')'
    if rc <> 0 then do
      say 'BMSUITE POOL ERROR: FOREIGN PF COLLISION ON' lib'/BMOWN'
      return 8
    end
  end
  else if rc <> 'CPF9801' then return 8
  address command 'CHKOBJ OBJ('lib'/BMOWNB) OBJTYPE(*FILE)'
  if rc = 0 then do
    vpf = "'ACTION=VERIFY_PF' 'RELEASE="release"' 'QUIET=1'"
    vpf = vpf "'POOL_SBSLIB="lib"' 'PF_NAME=BMOWNB'"
    address command 'CALL PGM('lib'/BMPOOL) PARM('vpf')'
    if rc <> 0 then do
      say 'BMSUITE POOL ERROR: FOREIGN PF COLLISION ON' lib'/BMOWNB'
      return 8
    end
  end
  else if rc <> 'CPF9801' then return 8
  return 0

ensure_wrk_file: procedure expose lib release
  if verify_wrk_pfs(0) <> 0 then return 8
  address command 'CHKOBJ OBJ('lib'/BMWRKW) OBJTYPE(*FILE)'
  if rc = 'CPF9801' then do
    cmd = 'CRTPF FILE('lib'/BMWRKW) RCDLEN(120) MBR(*NONE)'
    cmd = cmd "MAXMBRS(*NOMAX) AUT(*EXCLUDE) TEXT('BMSUITE_PF:BMWRKW')"
    address command cmd
    if rc <> 0 then return 8
    cmd = 'GRTOBJAUT OBJ('lib'/BMWRKW) OBJTYPE(*FILE)'
    cmd = cmd 'USER(*PUBLIC) AUT(*EXCLUDE)'
    address command cmd
    if rc <> 0 then return 8
  end
  else if rc <> 0 then return 8
  address command 'CHKOBJ OBJ('lib'/BMWRKD) OBJTYPE(*FILE)'
  if rc = 'CPF9801' then do
    cmd = 'CRTPF FILE('lib'/BMWRKD) RCDLEN(120) MBR(*NONE)'
    cmd = cmd "MAXMBRS(*NOMAX) AUT(*EXCLUDE) TEXT('BMSUITE_PF:BMWRKD')"
    address command cmd
    if rc <> 0 then return 8
    cmd = 'GRTOBJAUT OBJ('lib'/BMWRKD) OBJTYPE(*FILE)'
    cmd = cmd 'USER(*PUBLIC) AUT(*EXCLUDE)'
    address command cmd
    if rc <> 0 then return 8
  end
  else if rc <> 0 then return 8
  address command 'CHKOBJ OBJ('lib'/BMWRKT) OBJTYPE(*FILE)'
  if rc = 'CPF9801' then do
    cmd = 'CRTPF FILE('lib'/BMWRKT) RCDLEN(120) MBR(*NONE) SIZE(*NOMAX)'
    cmd = cmd "MAXMBRS(*NOMAX) AUT(*EXCLUDE) TEXT('BMSUITE_PF:BMWRKT')"
    address command cmd
    if rc <> 0 then return 8
    cmd = 'GRTOBJAUT OBJ('lib'/BMWRKT) OBJTYPE(*FILE)'
    cmd = cmd 'USER(*PUBLIC) AUT(*EXCLUDE)'
    address command cmd
    if rc <> 0 then return 8
  end
  else if rc = 0 then do
    /* Upgrade reused verified BMWRKT to SIZE(*NOMAX) for >13,000 workers. */
    address command 'CHGPF FILE('lib'/BMWRKT) SIZE(*NOMAX)'
    if rc <> 0 then return 8
  end
  else return 8
  return 0

load_kv_own:
  if kv.OWN_VALID = 'YES' then do
    l_own_valid = 1
    l_own_jq = kv.OWN_JOBQ
    l_own_cls = kv.OWN_CLS
    l_own_jobd = kv.OWN_JOBD
    l_own_sbsd = kv.OWN_SBSD
    l_own_started = kv.OWN_STARTED
    l_own_chgd = kv.OWN_CHGD
    l_own_starting = kv.OWN_STARTING
    l_own_changing = kv.OWN_CHANGING
    l_prev_kb = kv.OWN_PREV_KB
    l_prev_act = kv.OWN_PREV_ACT
    l_unres = kv.OWN_UNRESOLVED
    if l_unres = '' then l_unres = 'NONE'
    l_unres_rec = kv.OWN_UNRESOLVED_RECOVERED
    if l_unres_rec = '' then l_unres_rec = 'NO'
    l_own_rtag = kv.OWN_RTAG
    if l_own_rtag = '' then l_own_rtag = 'NONE'
    l_own_crt = kv.OWN_CREATING
    if l_own_crt = '' then l_own_crt = 'NONE'
    l_pjob_cnt = kv.OWN_PJOB_COUNT
    if l_pjob_cnt = '' then l_pjob_cnt = 0
  end
  else do
    l_own_valid = 0
    l_own_starting = 0
    l_own_changing = 0
    l_unres = 'NONE'
    l_unres_rec = 'NO'
    l_own_rtag = 'NONE'
    l_own_crt = 'NONE'
    l_pjob_cnt = 0
  end
  return

release_lock:
  if l_lock_held = 1 then do
    address command 'DLCOBJ OBJ(('lib'/BMLOCK *DTAARA *EXCL))'
    if rc <> 0 then do
      say 'BMSUITE POOL ERROR: DLCOBJ BMLOCK FAILED MSGID='rc
      return 8
    end
    l_lock_held = 0
  end
  return 0

valid_objname: procedure expose validfirst validname
  parse arg nm
  if nm = '' then return 0
  if length(nm) > 10 then return 0
  if verify(substr(nm, 1, 1), validfirst) <> 0 then return 0
  if verify(nm, validname) <> 0 then return 0
  return 1

is_reserved: procedure
  parse arg nm
  select
    when nm = 'QSYS' then return 1
    when nm = 'QGPL' then return 1
    when nm = 'QTEMP' then return 1
    when nm = 'QUSRSYS' then return 1
    when nm = 'QBATCH' then return 1
    when nm = 'QINTER' then return 1
    when nm = 'QCTL' then return 1
    when nm = 'QSPL' then return 1
    when nm = 'QCMN' then return 1
    when nm = 'QSERVER' then return 1
    when nm = 'QUSRWRK' then return 1
    when nm = 'QHTTPSVR' then return 1
    when nm = 'QBASE' then return 1
    otherwise return 0
  end
