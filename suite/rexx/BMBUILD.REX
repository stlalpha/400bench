/* Build suite workers and primitives with an explicit release profile. */
parse upper arg lib release extra
lib = strip(lib)
release = strip(release)
extra = strip(extra)

/* Single-use STDIN reader for QTEMP/BMBLDOBJ ODOBTX verification so each */
/* verification runs in a fresh REXX/400 invocation (one STDIN bind) and */
/* creates QTEMP/BMBLDACK only on positive ODOBTX match. */
if release = '_VOBJ' then do
  parse var extra vobj vtyp vextra
  vobj = strip(vobj)
  vtyp = strip(vtyp)
  if vobj = '' then exit 8
  if vtyp = '' then exit 8
  if strip(vextra) <> '' then exit 8
  cmd = 'OVRDBF FILE(STDIN) TOFILE(QTEMP/BMBLDOBJ) OVRSCOPE(*CALLLVL)'
  address command cmd
  if rc <> 0 then exit 8
  parse linein bld_rec
  address command 'DLTOVR FILE(STDIN) LVL(*)'
  if rc <> 0 then do
    say 'BMSUITE BUILD ERROR: DLTOVR STDIN FAILED MSGID='rc
    exit 8
  end
  if strip(substr(bld_rec, 59, 50)) <> 'BMSUITE 'vobj then exit 8
  cmd = 'CRTDTAARA DTAARA(QTEMP/BMBLDACK) TYPE(*CHAR) LEN(64)'
  cmd = cmd "VALUE('"lib"/"vobj"/"vtyp"') AUT(*EXCLUDE)"
  address command cmd
  if rc <> 0 then exit 8
  exit 0
end

pub_tok = ''
optdev = 'NONE'
if substr(extra, 1, 8) == 'PUBLISH=' then do
  pub_tok = substr(extra, 9)
  if pub_tok <> '' & pos(' ', pub_tok) = 0 then extra = ''
end
else if extra = 'MATRMD' then do
  optdev = 'MATRMD'
  extra = ''
end

if extra <> '' then do
  say 'BMSUITE BUILD ERROR: UNEXPECTED ARGUMENTS' extra
  say 'BUILD STATUS=FAILED'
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
  say 'BMSUITE BUILD ERROR: INVALID LIBRARY' lib
  say 'BUILD STATUS=FAILED'
  exit 8
end
if lib = 'QSYS' then reslib = 1
else if lib = 'QGPL' then reslib = 1
else if lib = 'QTEMP' then reslib = 1
else if lib = 'QUSRSYS' then reslib = 1
else if lib = 'QSYS2' then reslib = 1
else if lib = 'QHLPSYS' then reslib = 1
else if lib = 'QRECOVERY' then reslib = 1
else if lib = 'QSPL' then reslib = 1
else if lib = 'QHTTPSVR' then reslib = 1
else reslib = 0
if reslib = 1 then do
  say 'BMSUITE BUILD ERROR: RESERVED SYSTEM LIBRARY' lib
  say 'BUILD STATUS=FAILED'
  exit 8
end

if release = '' then do
  say 'BMSUITE BUILD ERROR: RELEASE IS REQUIRED'
  say 'BUILD STATUS=FAILED'
  exit 8
end

select
  when release = 'V2R3M0' then opts = 'OUTPUT(*PRINT) OPTIMIZE(*BASIC)'
  when release = 'V3R1M0' then opts = 'OUTPUT(*PRINT) OPTIMIZE(*BASIC)'
  when release = 'V3R2M0' then opts = 'OUTPUT(*PRINT) OPTIMIZE(*BASIC)'
  when release = 'V4R4M0' then opts = 'OUTPUT(*PRINT) OPTIMIZE(*BASIC)'
  when release = 'V5R2M0' then opts = 'OUTPUT(*PRINT) OPTIMIZE(20)'
  otherwise do
    say 'BMSUITE BUILD ERROR: UNSUPPORTED RELEASE' release
    say 'BUILD STATUS=FAILED'
    exit 8
  end
end

/* Preflight all required source members before deleting any installed object. */
address command 'CHKOBJ OBJ('lib'/QCSRC) OBJTYPE(*FILE) MBR(BMHELLO)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: MISSING' lib'/QCSRC(BMHELLO) MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/QCSRC) OBJTYPE(*FILE) MBR(BMDISC)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: MISSING' lib'/QCSRC(BMDISC) MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/H) OBJTYPE(*FILE) MBR(BMPRIM)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: MISSING' lib'/H(BMPRIM) MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/QCSRC) OBJTYPE(*FILE) MBR(BMPRIM)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: MISSING' lib'/QCSRC(BMPRIM) MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/QCSRC) OBJTYPE(*FILE) MBR(BMSTAT)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: MISSING' lib'/QCSRC(BMSTAT) MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/H) OBJTYPE(*FILE) MBR(BMRSLT)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: MISSING' lib'/H(BMRSLT) MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/QCSRC) OBJTYPE(*FILE) MBR(BMRSLT)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: MISSING' lib'/QCSRC(BMRSLT) MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/QCSRC) OBJTYPE(*FILE) MBR(BMSTUB)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: MISSING' lib'/QCSRC(BMSTUB) MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/QCSRC) OBJTYPE(*FILE) MBR(BMCOL)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: MISSING' lib'/QCSRC(BMCOL) MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/QCSRC) OBJTYPE(*FILE) MBR(BMPOOL)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: MISSING' lib'/QCSRC(BMPOOL) MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

/* Remove any prior BMHELLO so a failed rebuild cannot leave a stale *PGM. */
address command 'CHKOBJ OBJ('lib'/BMHELLO) OBJTYPE(*PGM)'
if rc = 0 then do
  address command 'DLTPGM PGM('lib'/BMHELLO)'
  if rc <> 0 then do
    say 'BMSUITE BUILD ERROR: DLTPGM FAILED FOR' lib'/BMHELLO MSGID='rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
end
else if rc <> 'CPF9801' then do
  say 'BMSUITE BUILD ERROR: UNABLE TO CHECK' lib'/BMHELLO MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

cmd = 'CRTBNDC PGM('lib'/BMHELLO) SRCFILE('lib'/QCSRC)'
cmd = cmd 'SRCMBR(BMHELLO)' opts
address command cmd
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: CRTBNDC FAILED MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/BMHELLO) OBJTYPE(*PGM)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: PROGRAM OBJECT WAS NOT CREATED MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

say 'BUILD OBJECT='lib'/BMHELLO TYPE=*PGM'

/* Remove any prior BMDISC so a failed rebuild cannot leave a stale *PGM. */
address command 'CHKOBJ OBJ('lib'/BMDISC) OBJTYPE(*PGM)'
if rc = 0 then do
  address command 'DLTPGM PGM('lib'/BMDISC)'
  if rc <> 0 then do
    say 'BMSUITE BUILD ERROR: DLTPGM FAILED FOR' lib'/BMDISC MSGID='rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
end
else if rc <> 'CPF9801' then do
  say 'BMSUITE BUILD ERROR: UNABLE TO CHECK' lib'/BMDISC MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

cmd = 'CRTBNDC PGM('lib'/BMDISC) SRCFILE('lib'/QCSRC)'
cmd = cmd 'SRCMBR(BMDISC)' opts
address command cmd
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: CRTBNDC FAILED FOR' lib'/BMDISC MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/BMDISC) OBJTYPE(*PGM)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: PROGRAM OBJECT WAS NOT CREATED FOR' lib'/BMDISC MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

say 'BUILD OBJECT='lib'/BMDISC TYPE=*PGM'

/* Remove any prior BMPRIM *PGM before deleting BMPRIM *MODULE so a failed */
/* CRTCMOD cannot leave a stale self-test *PGM callable without a *MODULE. */
address command 'CHKOBJ OBJ('lib'/BMPRIM) OBJTYPE(*PGM)'
if rc = 0 then do
  address command 'DLTPGM PGM('lib'/BMPRIM)'
  if rc <> 0 then do
    say 'BMSUITE BUILD ERROR: DLTPGM FAILED FOR' lib'/BMPRIM MSGID='rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
end
else if rc <> 'CPF9801' then do
  say 'BMSUITE BUILD ERROR: UNABLE TO CHECK' lib'/BMPRIM MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

/* Build reusable BMPRIM *MODULE (without main) for downstream ILE workers. */
address command 'CHKOBJ OBJ('lib'/BMPRIM) OBJTYPE(*MODULE)'
if rc = 0 then do
  address command 'DLTMOD MODULE('lib'/BMPRIM)'
  if rc <> 0 then do
    say 'BMSUITE BUILD ERROR: DLTMOD FAILED FOR' lib'/BMPRIM MSGID='rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
end
else if rc <> 'CPF9801' then do
  say 'BMSUITE BUILD ERROR: UNABLE TO CHECK' lib'/BMPRIM *MODULE MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

cmd = 'CRTCMOD MODULE('lib'/BMPRIM) SRCFILE('lib'/QCSRC)'
cmd = cmd 'SRCMBR(BMPRIM) DEFINE(BMPRIM_NO_MAIN)' opts
address command cmd
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: CRTCMOD FAILED FOR' lib'/BMPRIM MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/BMPRIM) OBJTYPE(*MODULE)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: MODULE OBJECT WAS NOT CREATED FOR' lib'/BMPRIM MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

say 'BUILD OBJECT='lib'/BMPRIM TYPE=*MODULE'

/* Build standalone BMPRIM *PGM self-test after reusable *MODULE succeeds. */
cmd = 'CRTBNDC PGM('lib'/BMPRIM) SRCFILE('lib'/QCSRC)'
cmd = cmd 'SRCMBR(BMPRIM)' opts
address command cmd
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: CRTBNDC FAILED FOR' lib'/BMPRIM MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/BMPRIM) OBJTYPE(*PGM)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: PROGRAM OBJECT WAS NOT CREATED FOR' lib'/BMPRIM MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

say 'BUILD OBJECT='lib'/BMPRIM TYPE=*PGM'

/* Remove any prior BMSTAT so a failed rebuild cannot leave a stale *PGM. */
address command 'CHKOBJ OBJ('lib'/BMSTAT) OBJTYPE(*PGM)'
if rc = 0 then do
  address command 'DLTPGM PGM('lib'/BMSTAT)'
  if rc <> 0 then do
    say 'BMSUITE BUILD ERROR: DLTPGM FAILED FOR' lib'/BMSTAT MSGID='rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
end
else if rc <> 'CPF9801' then do
  say 'BMSUITE BUILD ERROR: UNABLE TO CHECK' lib'/BMSTAT MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

cmd = 'CRTBNDC PGM('lib'/BMSTAT) SRCFILE('lib'/QCSRC)'
cmd = cmd 'SRCMBR(BMSTAT)' opts
address command cmd
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: CRTBNDC FAILED FOR' lib'/BMSTAT MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/BMSTAT) OBJTYPE(*PGM)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: PROGRAM OBJECT WAS NOT CREATED FOR' lib'/BMSTAT MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

say 'BUILD OBJECT='lib'/BMSTAT TYPE=*PGM'

/* Remove any prior BMRSLT so a failed rebuild cannot leave a stale *PGM. */
address command 'CHKOBJ OBJ('lib'/BMRSLT) OBJTYPE(*PGM)'
if rc = 0 then do
  address command 'DLTPGM PGM('lib'/BMRSLT)'
  if rc <> 0 then do
    say 'BMSUITE BUILD ERROR: DLTPGM FAILED FOR' lib'/BMRSLT MSGID='rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
end
else if rc <> 'CPF9801' then do
  say 'BMSUITE BUILD ERROR: UNABLE TO CHECK' lib'/BMRSLT MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

cmd = 'CRTBNDC PGM('lib'/BMRSLT) SRCFILE('lib'/QCSRC)'
cmd = cmd 'SRCMBR(BMRSLT)' opts
address command cmd
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: CRTBNDC FAILED FOR' lib'/BMRSLT MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/BMRSLT) OBJTYPE(*PGM)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: PROGRAM OBJECT WAS NOT CREATED FOR' lib'/BMRSLT MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

say 'BUILD OBJECT='lib'/BMRSLT TYPE=*PGM'

/* Remove any prior BMSTUB so a failed rebuild cannot leave a stale *PGM. */
address command 'CHKOBJ OBJ('lib'/BMSTUB) OBJTYPE(*PGM)'
if rc = 0 then do
  address command 'DLTPGM PGM('lib'/BMSTUB)'
  if rc <> 0 then do
    say 'BMSUITE BUILD ERROR: DLTPGM FAILED FOR' lib'/BMSTUB MSGID='rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
end
else if rc <> 'CPF9801' then do
  say 'BMSUITE BUILD ERROR: UNABLE TO CHECK' lib'/BMSTUB MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

cmd = 'CRTBNDC PGM('lib'/BMSTUB) SRCFILE('lib'/QCSRC)'
cmd = cmd 'SRCMBR(BMSTUB)' opts
address command cmd
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: CRTBNDC FAILED FOR' lib'/BMSTUB MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/BMSTUB) OBJTYPE(*PGM)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: PROGRAM OBJECT WAS NOT CREATED FOR' lib'/BMSTUB MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

say 'BUILD OBJECT='lib'/BMSTUB TYPE=*PGM'

/* Remove any prior BMCOL so a failed rebuild cannot leave a stale *PGM. */
address command 'CHKOBJ OBJ('lib'/BMCOL) OBJTYPE(*PGM)'
if rc = 0 then do
  address command 'DLTPGM PGM('lib'/BMCOL)'
  if rc <> 0 then do
    say 'BMSUITE BUILD ERROR: DLTPGM FAILED FOR' lib'/BMCOL MSGID='rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
end
else if rc <> 'CPF9801' then do
  say 'BMSUITE BUILD ERROR: UNABLE TO CHECK' lib'/BMCOL MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

cmd = 'CRTBNDC PGM('lib'/BMCOL) SRCFILE('lib'/QCSRC)'
cmd = cmd 'SRCMBR(BMCOL)' opts
if optdev = 'MATRMD' then cmd = cmd 'DEFINE(BMCOL_ENABLE_MATRMD)'
address command cmd
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: CRTBNDC FAILED FOR' lib'/BMCOL MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/BMCOL) OBJTYPE(*PGM)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: PROGRAM OBJECT WAS NOT CREATED FOR' lib'/BMCOL MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

say 'BUILD OBJECT='lib'/BMCOL TYPE=*PGM'
if optdev = 'MATRMD' then say 'BUILD BMCOL_MATRMD=ENABLED'
else say 'BUILD BMCOL_MATRMD=DISABLED'

/* Serialize BMPOOL verification and rebuild using suite *DTAARA BMBLDLK */
/* (survives CRTBNDC REPLACE(*YES) while preserving private authorities). */
address command 'CHKOBJ OBJ('lib'/BMBLDLK) OBJTYPE(*DTAARA)'
if rc = 'CPF9801' then do
  cmd = 'CRTDTAARA DTAARA('lib'/BMBLDLK) TYPE(*CHAR) LEN(32)'
  cmd = cmd "VALUE('BMSUITE_BMBLDLK_V1') AUT(*EXCLUDE) TEXT('BMSUITE BMBLDLK')"
  address command cmd
  if rc <> 0 then do
    say 'BMSUITE BUILD ERROR: CRTDTAARA BMBLDLK FAILED MSGID='rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
end
else if rc = 0 then do
  address command 'CHKOBJ OBJ(QTEMP/BMBLDOBJ) OBJTYPE(*FILE)'
  if rc = 0 then do
    say 'BMSUITE BUILD ERROR: EXISTING QTEMP/BMBLDOBJ COLLISION'
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  else if rc <> 'CPF9801' then do
    say 'BMSUITE BUILD ERROR: UNABLE TO CHECK QTEMP/BMBLDOBJ MSGID='rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  address command 'CHKOBJ OBJ(QTEMP/BMBLDACK) OBJTYPE(*DTAARA)'
  if rc = 0 then do
    say 'BMSUITE BUILD ERROR: EXISTING QTEMP/BMBLDACK COLLISION'
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  else if rc <> 'CPF9801' then do
    say 'BMSUITE BUILD ERROR: UNABLE TO CHECK QTEMP/BMBLDACK MSGID='rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  cmd = 'DSPOBJD OBJ('lib'/BMBLDLK) OBJTYPE(*DTAARA) DETAIL(*BASIC)'
  cmd = cmd 'OUTPUT(*OUTFILE) OUTFILE(QTEMP/BMBLDOBJ)'
  address command cmd
  if rc <> 0 then do
    say 'BMSUITE BUILD ERROR: DSPOBJD FAILED FOR' lib'/BMBLDLK MSGID='rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  cmd = 'STRREXPRC SRCMBR(BMBUILD) SRCFILE('lib'/QREXSRC)'
  cmd = cmd "PARM('"lib" _VOBJ BMBLDLK *DTAARA')"
  address command cmd
  ver_rc = rc
  address command 'CHKOBJ OBJ(QTEMP/BMBLDACK) OBJTYPE(*DTAARA)'
  ack_rc = rc
  dlt_ack_rc = 0
  if ack_rc = 0 then do
    address command 'DLTDTAARA DTAARA(QTEMP/BMBLDACK)'
    dlt_ack_rc = rc
  end
  address command 'DLTF FILE(QTEMP/BMBLDOBJ)'
  dlt_obj_rc = rc
  if ver_rc <> 0 then do
    say 'BMSUITE BUILD ERROR: FOREIGN BMBLDLK *DTAARA COLLISION IN' lib
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  if ack_rc <> 0 then do
    say 'BMSUITE BUILD ERROR: FOREIGN BMBLDLK *DTAARA COLLISION IN' lib
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  if dlt_ack_rc <> 0 then do
    say 'BMSUITE BUILD ERROR: DLTDTAARA QTEMP/BMBLDACK FAILED MSGID='dlt_ack_rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  if dlt_obj_rc <> 0 then do
    say 'BMSUITE BUILD ERROR: DLTF QTEMP/BMBLDOBJ FAILED MSGID='dlt_obj_rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
end
else do
  say 'BMSUITE BUILD ERROR: UNABLE TO CHECK' lib'/BMBLDLK MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'ALCOBJ OBJ(('lib'/BMBLDLK *DTAARA *EXCL)) WAIT(0)'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: ALCOBJ FAILED FOR' lib'/BMBLDLK MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

bm_exists = 0
address command 'CHKOBJ OBJ('lib'/BMPOOL) OBJTYPE(*PGM)'
if rc = 0 then do
  address command 'CHKOBJ OBJ(QTEMP/BMBLDOBJ) OBJTYPE(*FILE)'
  if rc = 0 then do
    address command 'DLCOBJ OBJ(('lib'/BMBLDLK *DTAARA *EXCL))'
    if rc <> 0 then
      say 'BMSUITE BUILD ERROR: DLCOBJ FAILED FOR' lib'/BMBLDLK MSGID='rc
    say 'BMSUITE BUILD ERROR: EXISTING QTEMP/BMBLDOBJ COLLISION'
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  else if rc <> 'CPF9801' then do
    save_rc = rc
    address command 'DLCOBJ OBJ(('lib'/BMBLDLK *DTAARA *EXCL))'
    if rc <> 0 then
      say 'BMSUITE BUILD ERROR: DLCOBJ FAILED FOR' lib'/BMBLDLK MSGID='rc
    say 'BMSUITE BUILD ERROR: UNABLE TO CHECK QTEMP/BMBLDOBJ MSGID='save_rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  address command 'CHKOBJ OBJ(QTEMP/BMBLDACK) OBJTYPE(*DTAARA)'
  if rc = 0 then do
    address command 'DLCOBJ OBJ(('lib'/BMBLDLK *DTAARA *EXCL))'
    if rc <> 0 then
      say 'BMSUITE BUILD ERROR: DLCOBJ FAILED FOR' lib'/BMBLDLK MSGID='rc
    say 'BMSUITE BUILD ERROR: EXISTING QTEMP/BMBLDACK COLLISION'
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  else if rc <> 'CPF9801' then do
    save_rc = rc
    address command 'DLCOBJ OBJ(('lib'/BMBLDLK *DTAARA *EXCL))'
    if rc <> 0 then
      say 'BMSUITE BUILD ERROR: DLCOBJ FAILED FOR' lib'/BMBLDLK MSGID='rc
    say 'BMSUITE BUILD ERROR: UNABLE TO CHECK QTEMP/BMBLDACK MSGID='save_rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  cmd = 'DSPOBJD OBJ('lib'/BMPOOL) OBJTYPE(*PGM) DETAIL(*BASIC)'
  cmd = cmd 'OUTPUT(*OUTFILE) OUTFILE(QTEMP/BMBLDOBJ)'
  address command cmd
  if rc <> 0 then do
    save_rc = rc
    address command 'DLCOBJ OBJ(('lib'/BMBLDLK *DTAARA *EXCL))'
    if rc <> 0 then
      say 'BMSUITE BUILD ERROR: DLCOBJ FAILED FOR' lib'/BMBLDLK MSGID='rc
    say 'BMSUITE BUILD ERROR: DSPOBJD FAILED FOR' lib'/BMPOOL MSGID='save_rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  cmd = 'STRREXPRC SRCMBR(BMBUILD) SRCFILE('lib'/QREXSRC)'
  cmd = cmd "PARM('"lib" _VOBJ BMPOOL *PGM')"
  address command cmd
  ver_rc = rc
  address command 'CHKOBJ OBJ(QTEMP/BMBLDACK) OBJTYPE(*DTAARA)'
  ack_rc = rc
  dlt_ack_rc = 0
  if ack_rc = 0 then do
    address command 'DLTDTAARA DTAARA(QTEMP/BMBLDACK)'
    dlt_ack_rc = rc
  end
  address command 'DLTF FILE(QTEMP/BMBLDOBJ)'
  dlt_obj_rc = rc
  if ver_rc <> 0 then do
    address command 'DLCOBJ OBJ(('lib'/BMBLDLK *DTAARA *EXCL))'
    if rc <> 0 then
      say 'BMSUITE BUILD ERROR: DLCOBJ FAILED FOR' lib'/BMBLDLK MSGID='rc
    say 'BMSUITE BUILD ERROR: FOREIGN BMPOOL *PGM COLLISION IN' lib
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  if ack_rc <> 0 then do
    address command 'DLCOBJ OBJ(('lib'/BMBLDLK *DTAARA *EXCL))'
    if rc <> 0 then
      say 'BMSUITE BUILD ERROR: DLCOBJ FAILED FOR' lib'/BMBLDLK MSGID='rc
    say 'BMSUITE BUILD ERROR: FOREIGN BMPOOL *PGM COLLISION IN' lib
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  if dlt_ack_rc <> 0 then do
    address command 'DLCOBJ OBJ(('lib'/BMBLDLK *DTAARA *EXCL))'
    if rc <> 0 then
      say 'BMSUITE BUILD ERROR: DLCOBJ FAILED FOR' lib'/BMBLDLK MSGID='rc
    say 'BMSUITE BUILD ERROR: DLTDTAARA QTEMP/BMBLDACK FAILED MSGID='dlt_ack_rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  if dlt_obj_rc <> 0 then do
    address command 'DLCOBJ OBJ(('lib'/BMBLDLK *DTAARA *EXCL))'
    if rc <> 0 then
      say 'BMSUITE BUILD ERROR: DLCOBJ FAILED FOR' lib'/BMBLDLK MSGID='rc
    say 'BMSUITE BUILD ERROR: DLTF QTEMP/BMBLDOBJ FAILED MSGID='dlt_obj_rc
    say 'BUILD STATUS=FAILED'
    exit 8
  end
  bm_exists = 1
end
else if rc <> 'CPF9801' then do
  save_rc = rc
  address command 'DLCOBJ OBJ(('lib'/BMBLDLK *DTAARA *EXCL))'
  if rc <> 0 then
    say 'BMSUITE BUILD ERROR: DLCOBJ FAILED FOR' lib'/BMBLDLK MSGID='rc
  say 'BMSUITE BUILD ERROR: UNABLE TO CHECK' lib'/BMPOOL MSGID='save_rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

cmd = 'CRTBNDC PGM('lib'/BMPOOL) SRCFILE('lib'/QCSRC)'
if bm_exists = 1 then
  cmd = cmd "SRCMBR(BMPOOL) TEXT('BMSUITE BMPOOL') REPLACE(*YES)" opts
else
  cmd = cmd "SRCMBR(BMPOOL) TEXT('BMSUITE BMPOOL') REPLACE(*NO)" opts
address command cmd
if rc <> 0 then do
  save_rc = rc
  address command 'DLCOBJ OBJ(('lib'/BMBLDLK *DTAARA *EXCL))'
  if rc <> 0 then
    say 'BMSUITE BUILD ERROR: DLCOBJ FAILED FOR' lib'/BMBLDLK MSGID='rc
  say 'BMSUITE BUILD ERROR: CRTBNDC FAILED FOR' lib'/BMPOOL MSGID='save_rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'CHKOBJ OBJ('lib'/BMPOOL) OBJTYPE(*PGM)'
if rc <> 0 then do
  save_rc = rc
  address command 'DLCOBJ OBJ(('lib'/BMBLDLK *DTAARA *EXCL))'
  if rc <> 0 then
    say 'BMSUITE BUILD ERROR: DLCOBJ FAILED FOR' lib'/BMBLDLK MSGID='rc
  say 'BMSUITE BUILD ERROR: PROGRAM OBJECT WAS NOT CREATED FOR' lib'/BMPOOL MSGID='save_rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

address command 'DLCOBJ OBJ(('lib'/BMBLDLK *DTAARA *EXCL))'
if rc <> 0 then do
  say 'BMSUITE BUILD ERROR: DLCOBJ FAILED FOR' lib'/BMBLDLK MSGID='rc
  say 'BUILD STATUS=FAILED'
  exit 8
end

say 'BUILD OBJECT='lib'/BMPOOL TYPE=*PGM'
say 'BUILD RELEASE='release
say 'BUILD STATUS=SUCCESS'
if pub_tok <> '' then push 'BMBUILD_OK 'pub_tok' 'lib' 'release
exit 0
