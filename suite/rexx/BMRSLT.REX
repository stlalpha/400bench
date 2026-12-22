/* Manage structured benchmark results via the compiled BMRSLT program. */
parse arg lib mode store arg4 arg5 extra
lib = translate(strip(lib))
mode = translate(strip(mode))
store = strip(store)
arg4 = strip(arg4)
arg5 = strip(arg5)
extra = strip(extra)

if extra <> '' then do
  say 'BMSUITE RESULT ERROR: UNEXPECTED ARGUMENTS' extra
  say 'RESULT STATUS=FAILED'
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
  say 'BMSUITE RESULT ERROR: INVALID LIBRARY' lib
  say 'RESULT STATUS=FAILED'
  exit 8
end

if mode = '' then do
  say 'BMSUITE RESULT ERROR: MODE IS REQUIRED'
  say 'RESULT STATUS=FAILED'
  exit 8
end

select
  when mode = 'APPEND' then mode_ok = 1
  when mode = 'READ' then mode_ok = 1
  when mode = 'VALIDATE' then mode_ok = 1
  when mode = 'EXPORT_KV' then mode_ok = 1
  when mode = 'EXPORT_CSV' then mode_ok = 1
  when mode = 'EXPORT_JSON' then mode_ok = 1
  when mode = 'CHECK_COMPAT' then mode_ok = 1
  when mode = 'MIGRATE_LEGACY' then mode_ok = 1
  otherwise do
    say 'BMSUITE RESULT ERROR: UNSUPPORTED MODE' mode
    say 'RESULT STATUS=FAILED'
    exit 8
  end
end

if store = '' then do
  say 'BMSUITE RESULT ERROR: STORE IS REQUIRED'
  say 'RESULT STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/BMRSLT) OBJTYPE(*PGM)'
if rc <> 0 then do
  say 'BMSUITE RESULT ERROR: MISSING' lib'/BMRSLT MSGID='rc
  say 'RESULT STATUS=FAILED'
  exit 8
end

arg4_up = translate(arg4)
arg5_up = translate(arg5)
if arg4 = '' then no_arg4 = 1
else if arg4_up = '*NONE' then no_arg4 = 1
else no_arg4 = 0

if arg5 = '' then no_arg5 = 1
else if arg5_up = '*NONE' then no_arg5 = 1
else no_arg5 = 0

parms = quote_cl('MODE='mode) quote_cl('STORE='store)
if mode = 'APPEND' then do
  if no_arg4 = 1 then do
    say 'BMSUITE RESULT ERROR: INPUT FILE IS REQUIRED FOR APPEND'
    say 'RESULT STATUS=FAILED'
    exit 8
  end
  parms = parms quote_cl('INPUT='arg4)
  if no_arg5 = 0 then
    parms = parms quote_cl('DISC_FILE='arg5)
end
else if mode = 'MIGRATE_LEGACY' then do
  if no_arg4 = 1 then do
    say 'BMSUITE RESULT ERROR: LEGACY FILE IS REQUIRED FOR MIGRATE_LEGACY'
    say 'RESULT STATUS=FAILED'
    exit 8
  end
  parms = parms quote_cl('LEGACY_FILE='arg4)
  if no_arg5 = 0 then do
    if left(arg5_up, 7) = 'RUN_ID=' then do
      rid_val = substr(arg5, 8)
      if rid_val = '' then do
        say 'BMSUITE RESULT ERROR: INVALID RUN_ID'
        say 'RESULT STATUS=FAILED'
        exit 8
      end
      parms = parms quote_cl('RUN_ID='rid_val)
    end
    else
      parms = parms quote_cl('RUN_ID='arg5)
  end
end
else if mode = 'CHECK_COMPAT' then do
  if no_arg4 = 1 then do
    say 'BMSUITE RESULT ERROR: SECOND STORE IS REQUIRED FOR CHECK_COMPAT'
    say 'RESULT STATUS=FAILED'
    exit 8
  end
  parms = quote_cl('MODE=CHECK_COMPAT') quote_cl('STORE_A='store)
  parms = parms quote_cl('STORE_B='arg4)
  if no_arg5 = 0 then do
    if left(arg5_up, 8) = 'INDEX_B=' then do
      idx_val = substr(arg5, 9)
      if idx_val = '' then bad_idx = 1
      else if verify(idx_val, digits) <> 0 then bad_idx = 1
      else bad_idx = 0
      if bad_idx = 1 then do
        say 'BMSUITE RESULT ERROR: INVALID INDEX_B' idx_val
        say 'RESULT STATUS=FAILED'
        exit 8
      end
      parms = parms quote_cl('INDEX_B='idx_val)
    end
    else if left(arg5_up, 9) = 'RUN_ID_B=' then do
      rid_val = substr(arg5, 10)
      if rid_val = '' then do
        say 'BMSUITE RESULT ERROR: INVALID RUN_ID_B'
        say 'RESULT STATUS=FAILED'
        exit 8
      end
      parms = parms quote_cl('RUN_ID_B='rid_val)
    end
    else do
      say 'BMSUITE RESULT ERROR: USE INDEX_B=N OR RUN_ID_B=ID'
      say 'RESULT STATUS=FAILED'
      exit 8
    end
  end
end
else do
  if no_arg4 = 0 then do
    if left(arg4_up, 6) = 'INDEX=' then do
      idx_val = substr(arg4, 7)
      if idx_val = '' then bad_idx = 1
      else if verify(idx_val, digits) <> 0 then bad_idx = 1
      else bad_idx = 0
      if bad_idx = 1 then do
        say 'BMSUITE RESULT ERROR: INVALID INDEX' idx_val
        say 'RESULT STATUS=FAILED'
        exit 8
      end
      parms = parms quote_cl('INDEX='idx_val)
    end
    else if left(arg4_up, 7) = 'RUN_ID=' then do
      rid_val = substr(arg4, 8)
      if rid_val = '' then do
        say 'BMSUITE RESULT ERROR: INVALID RUN_ID'
        say 'RESULT STATUS=FAILED'
        exit 8
      end
      parms = parms quote_cl('RUN_ID='rid_val)
    end
    else do
      say 'BMSUITE RESULT ERROR: USE RUN_ID=ID OR INDEX=N'
      say 'RESULT STATUS=FAILED'
      exit 8
    end
  end
  if no_arg5 = 0 then
    parms = parms quote_cl('OUT='arg5)
end

cmd = 'CALL PGM('lib'/BMRSLT) PARM('parms')'
address command cmd
if rc <> 0 then do
  say 'BMSUITE RESULT ERROR: RESULT PROGRAM FAILED MSGID='rc
  say 'RESULT STATUS=FAILED'
  exit 8
end

say 'RESULT OBJECT='lib'/BMRSLT'
say 'RESULT MODE='mode
say 'RESULT STATUS=SUCCESS'
exit 0

quote_cl: procedure
  parse arg raw
  out = ''
  do i = 1 to length(raw)
    ch = substr(raw, i, 1)
    if ch = "'" then out = out"''"
    else out = out""ch
  end
  return "'"out"'"
