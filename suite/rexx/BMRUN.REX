/* Launch the minimal worker and report success only after it returns. */
parse upper arg lib extra
lib = strip(lib)
extra = strip(extra)

if extra <> '' then do
  say 'BMSUITE RUN ERROR: UNEXPECTED ARGUMENTS' extra
  say 'RUN STATUS=FAILED'
  exit 8
end

if lib = '' then lib = 'BMSUITE'
validfirst = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
validname = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_'
if length(lib) > 10 then validlib = 0
else if verify(substr(lib, 1, 1), validfirst) <> 0 then validlib = 0
else if verify(lib, validname) <> 0 then validlib = 0
else validlib = 1
if validlib = 0 then do
  say 'BMSUITE RUN ERROR: INVALID LIBRARY' lib
  say 'RUN STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/BMHELLO) OBJTYPE(*PGM)'
if rc <> 0 then do
  say 'BMSUITE RUN ERROR: MISSING' lib'/BMHELLO MSGID='rc
  say 'RUN STATUS=FAILED'
  exit 8
end

/* BMHELLO calls abort() on output failure; live CALL RC pending target test. */
address command 'CALL PGM('lib'/BMHELLO)'
if rc <> 0 then do
  say 'BMSUITE RUN ERROR: WORKER FAILED MSGID='rc
  say 'RUN STATUS=FAILED'
  exit 8
end

say 'RUN OBJECT='lib'/BMHELLO'
say 'RUN STATUS=SUCCESS'
exit 0
