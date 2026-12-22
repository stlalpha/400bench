/* Run portable collector description or phase-bracketed BEGIN/END capture. */
parse upper arg lib mode phase state_file pool_id pool_sbs pool_sbslib ,
  begin_done extra
lib = strip(lib)
mode = strip(mode)
phase = strip(phase)
state_file = strip(state_file)
pool_id = strip(pool_id)
pool_sbs = strip(pool_sbs)
pool_sbslib = strip(pool_sbslib)
begin_done = strip(begin_done)
extra = strip(extra)

if extra <> '' then do
  say 'BMSUITE COLLECTOR ERROR: UNEXPECTED ARGUMENTS' extra
  say 'COLLECTOR STATUS=FAILED'
  exit 8
end

if lib = '' then lib = 'BMSUITE'
if mode = '' then mode = 'DESCRIBE'

validfirst = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
validname = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_'
digits = '0123456789'

if length(lib) > 10 then validlib = 0
else if verify(substr(lib, 1, 1), validfirst) <> 0 then validlib = 0
else if verify(lib, validname) <> 0 then validlib = 0
else validlib = 1
if validlib = 0 then do
  say 'BMSUITE COLLECTOR ERROR: INVALID LIBRARY' lib
  say 'COLLECTOR STATUS=FAILED'
  exit 8
end

if mode <> 'DESCRIBE' & mode <> 'BEGIN' & mode <> 'END' then do
  say 'BMSUITE COLLECTOR ERROR: INVALID MODE' mode
  say 'COLLECTOR STATUS=FAILED'
  exit 8
end

if mode <> 'DESCRIBE' then do
  select
    when phase = 'SETUP' then ph_ok = 1
    when phase = 'TIMED_WORK' then ph_ok = 1
    when phase = 'VERIFICATION' then ph_ok = 1
    when phase = 'COLLECTION_OVERHEAD' then ph_ok = 1
    otherwise do
      say 'BMSUITE COLLECTOR ERROR: INVALID PHASE' phase
      say 'COLLECTOR STATUS=FAILED'
      exit 8
    end
  end
  need_st = 0
  if state_file = '' then need_st = 1
  else if state_file = '*NONE' then need_st = 1
  if need_st = 1 then do
    say 'BMSUITE COLLECTOR ERROR: STATE_FILE IS REQUIRED FOR BEGIN/END'
    say 'COLLECTOR STATUS=FAILED'
    exit 8
  end
end

if pool_id <> '' & pool_id <> '*NONE' then do
  if verify(pool_id, digits) <> 0 then bad_pid = 1
  else if pool_id = 0 then bad_pid = 1
  else bad_pid = 0
  if bad_pid = 1 then do
    say 'BMSUITE COLLECTOR ERROR: INVALID POOL_ID' pool_id
    say 'COLLECTOR STATUS=FAILED'
    exit 8
  end
end

if pool_sbs <> '' & pool_sbs <> '*NONE' then do
  if length(pool_sbs) > 10 then bad_sbs = 1
  else if verify(substr(pool_sbs, 1, 1), validfirst) <> 0 then bad_sbs = 1
  else if verify(pool_sbs, validname) <> 0 then bad_sbs = 1
  else bad_sbs = 0
  if bad_sbs = 1 then do
    say 'BMSUITE COLLECTOR ERROR: INVALID POOL_SBS' pool_sbs
    say 'COLLECTOR STATUS=FAILED'
    exit 8
  end
end

if pool_sbslib <> '' & pool_sbslib <> '*NONE' then do
  if length(pool_sbslib) > 10 then bad_slib = 1
  else if verify(substr(pool_sbslib, 1, 1), validfirst) <> 0 then bad_slib = 1
  else if verify(pool_sbslib, validname) <> 0 then bad_slib = 1
  else bad_slib = 0
  if bad_slib = 1 then do
    say 'BMSUITE COLLECTOR ERROR: INVALID POOL_SBSLIB' pool_sbslib
    say 'COLLECTOR STATUS=FAILED'
    exit 8
  end
end

if begin_done <> '' & begin_done <> '*NONE' then do
  if verify(begin_done, digits) <> 0 then do
    say 'BMSUITE COLLECTOR ERROR: INVALID BEGIN_DONE_MS' begin_done
    say 'COLLECTOR STATUS=FAILED'
    exit 8
  end
end

address command 'CHKOBJ OBJ('lib'/BMCOL) OBJTYPE(*PGM)'
if rc <> 0 then do
  say 'BMSUITE COLLECTOR ERROR: MISSING' lib'/BMCOL MSGID='rc
  say 'COLLECTOR STATUS=FAILED'
  exit 8
end

parms = "'MODE="mode"'"
if phase <> '' & phase <> '*NONE' then
  parms = parms "'PHASE="phase"'"
if state_file <> '' & state_file <> '*NONE' then
  parms = parms "'STATE_FILE="state_file"'"
if pool_id <> '' & pool_id <> '*NONE' then
  parms = parms "'POOL_ID="pool_id"'"
if pool_sbs <> '' & pool_sbs <> '*NONE' then
  parms = parms "'POOL_SBS="pool_sbs"'"
if pool_sbslib <> '' & pool_sbslib <> '*NONE' then
  parms = parms "'POOL_SBSLIB="pool_sbslib"'"
if begin_done <> '' & begin_done <> '*NONE' then
  parms = parms "'BEGIN_DONE_MS="begin_done"'"

cmd = 'CALL PGM('lib'/BMCOL) PARM('parms')'
address command cmd
if rc <> 0 then do
  say 'BMSUITE COLLECTOR ERROR: COLLECTOR PROGRAM FAILED MSGID='rc
  say 'COLLECTOR STATUS=FAILED'
  exit 8
end

say 'COLLECTOR OBJECT='lib'/BMCOL'
say 'COLLECTOR MODE='mode
say 'COLLECTOR STATUS=SUCCESS'
exit 0
