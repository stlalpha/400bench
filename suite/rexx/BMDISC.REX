/* Run target capability discovery and capture effective configuration. */
parse upper arg lib release pool_req actlvl_req pool_sbs pool_sbslib ,
  pool_paging pool_id threads_ovr extra
lib = strip(lib)
release = strip(release)
pool_req = strip(pool_req)
actlvl_req = strip(actlvl_req)
pool_sbs = strip(pool_sbs)
pool_sbslib = strip(pool_sbslib)
pool_paging = strip(pool_paging)
pool_id = strip(pool_id)
threads_ovr = strip(threads_ovr)
extra = strip(extra)

if extra <> '' then do
  say 'BMSUITE DISCOVERY ERROR: UNEXPECTED ARGUMENTS' extra
  say 'DISCOVERY STATUS=FAILED'
  exit 8
end

if lib = '' then lib = 'BMSUITE'
validfirst = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
validname = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_'
digits = '0123456789'
if length(lib) > 10 then validlib = 0
else if verify(substr(lib, 1, 1), validfirst) <> 0 then validlib = 0
else if verify(lib, validname) <> 0 then validlib = 0
else validlib = 1
if validlib = 0 then do
  say 'BMSUITE DISCOVERY ERROR: INVALID LIBRARY' lib
  say 'DISCOVERY STATUS=FAILED'
  exit 8
end

if release = '' then do
  say 'BMSUITE DISCOVERY ERROR: RELEASE IS REQUIRED'
  say 'DISCOVERY STATUS=FAILED'
  exit 8
end

select
  when release = 'V2R3M0' then rel_ok = 1
  when release = 'V3R1M0' then rel_ok = 1
  when release = 'V3R2M0' then rel_ok = 1
  when release = 'V4R4M0' then rel_ok = 1
  when release = 'V5R2M0' then rel_ok = 1
  otherwise do
    say 'BMSUITE DISCOVERY ERROR: UNSUPPORTED RELEASE' release
    say 'DISCOVERY STATUS=FAILED'
    exit 8
  end
end

if pool_req <> '' & pool_req <> '*NONE' then do
  if verify(pool_req, digits) <> 0 then bad_preq = 1
  else if pool_req = 0 then bad_preq = 1
  else bad_preq = 0
  if bad_preq = 1 then do
    say 'BMSUITE DISCOVERY ERROR: INVALID POOL_REQ_KB' pool_req
    say 'DISCOVERY STATUS=FAILED'
    exit 8
  end
end

if actlvl_req <> '' & actlvl_req <> '*NONE' then do
  if verify(actlvl_req, digits) <> 0 then bad_act = 1
  else if actlvl_req = 0 then bad_act = 1
  else bad_act = 0
  if bad_act = 1 then do
    say 'BMSUITE DISCOVERY ERROR: INVALID ACTLVL_REQ' actlvl_req
    say 'DISCOVERY STATUS=FAILED'
    exit 8
  end
end

if pool_sbs <> '' & pool_sbs <> '*NONE' then do
  if length(pool_sbs) > 10 then bad_sbs = 1
  else if verify(substr(pool_sbs, 1, 1), validfirst) <> 0 then bad_sbs = 1
  else if verify(pool_sbs, validname) <> 0 then bad_sbs = 1
  else bad_sbs = 0
  if bad_sbs = 1 then do
    say 'BMSUITE DISCOVERY ERROR: INVALID POOL_SBS' pool_sbs
    say 'DISCOVERY STATUS=FAILED'
    exit 8
  end
end

if pool_sbslib <> '' & pool_sbslib <> '*NONE' then do
  if length(pool_sbslib) > 10 then bad_slib = 1
  else if verify(substr(pool_sbslib, 1, 1), validfirst) <> 0 then bad_slib = 1
  else if verify(pool_sbslib, validname) <> 0 then bad_slib = 1
  else bad_slib = 0
  if bad_slib = 1 then do
    say 'BMSUITE DISCOVERY ERROR: INVALID POOL_SBSLIB' pool_sbslib
    say 'DISCOVERY STATUS=FAILED'
    exit 8
  end
end

if pool_paging <> '' & pool_paging <> '*NONE' then do
  if pool_paging <> '*FIXED' & pool_paging <> '*CALC' then do
    say 'BMSUITE DISCOVERY ERROR: INVALID POOL_PAGING' pool_paging
    say 'DISCOVERY STATUS=FAILED'
    exit 8
  end
end

if pool_id <> '' & pool_id <> '*NONE' then do
  if verify(pool_id, digits) <> 0 then bad_pid = 1
  else if pool_id = 0 then bad_pid = 1
  else bad_pid = 0
  if bad_pid = 1 then do
    say 'BMSUITE DISCOVERY ERROR: INVALID POOL_ID' pool_id
    say 'DISCOVERY STATUS=FAILED'
    exit 8
  end
end

if threads_ovr <> '' & threads_ovr <> '*NONE' then do
  if verify(threads_ovr, digits) <> 0 then bad_thr = 1
  else if threads_ovr = 0 then bad_thr = 1
  else bad_thr = 0
  if bad_thr = 1 then do
    say 'BMSUITE DISCOVERY ERROR: INVALID THREADS_OVERRIDE' threads_ovr
    say 'DISCOVERY STATUS=FAILED'
    exit 8
  end
end

address command 'CHKOBJ OBJ('lib'/BMDISC) OBJTYPE(*PGM)'
if rc <> 0 then do
  say 'BMSUITE DISCOVERY ERROR: MISSING' lib'/BMDISC MSGID='rc
  say 'DISCOVERY STATUS=FAILED'
  exit 8
end

/* BMDISC reads QPFRADJ/QMAXACTLVL/QBASPOOL/QMODEL (and QPRCFEAT on POWER) */
/* via QWCRSVAL and SSTS0200/SSTS0300 via QWCRSSTS without changing tuning. */
parms = "'RELEASE="release"'"
if pool_req <> '' & pool_req <> '*NONE' then
  parms = parms "'POOL_REQ_KB="pool_req"'"
if actlvl_req <> '' & actlvl_req <> '*NONE' then
  parms = parms "'ACTLVL_REQ="actlvl_req"'"
if pool_sbs <> '' & pool_sbs <> '*NONE' then
  parms = parms "'POOL_SBS="pool_sbs"'"
if pool_sbslib <> '' & pool_sbslib <> '*NONE' then
  parms = parms "'POOL_SBSLIB="pool_sbslib"'"
if pool_paging <> '' & pool_paging <> '*NONE' then
  parms = parms "'POOL_PAGING="pool_paging"'"
if pool_id <> '' & pool_id <> '*NONE' then
  parms = parms "'POOL_ID="pool_id"'"
if threads_ovr <> '' & threads_ovr <> '*NONE' then
  parms = parms "'THREADS_OVERRIDE="threads_ovr"'"

cmd = 'CALL PGM('lib'/BMDISC) PARM('parms')'
address command cmd
if rc <> 0 then do
  say 'BMSUITE DISCOVERY ERROR: DISCOVERY PROGRAM FAILED MSGID='rc
  say 'DISCOVERY STATUS=FAILED'
  exit 8
end

say 'DISCOVERY OBJECT='lib'/BMDISC'
say 'DISCOVERY RELEASE='release
say 'DISCOVERY STATUS=SUCCESS'
exit 0
