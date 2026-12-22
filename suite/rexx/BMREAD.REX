/* Read a single BMEXCH member once via BMSTUB OP=DUMP_EXCH + PARSE LINEIN. */
/* Uses C:/E: chunk framing (<=82 chars) so 100-char records fit RCDLEN(100). */
parse upper arg rlib efile embr dmbr extra
rlib = strip(rlib)
efile = strip(efile)
embr = strip(embr)
dmbr = strip(dmbr)
extra = strip(extra)

if extra <> '' then exit 8
if rlib == '' then exit 8
if efile == '' then exit 8
if embr == '' then exit 8
if dmbr == '' then exit 8

cmd = 'OVRDBF FILE(STDOUT) TOFILE('efile') MBR('dmbr')'
address command cmd
if rc <> 0 then do
  push 'BMREAD_ERR OVRDBF_OUT 'rc
  exit 8
end

dparms = "'OP=DUMP_EXCH' 'EXCH_FILE="efile"' 'EXCH_MBR="embr"'"
address command 'CALL PGM('rlib'/BMSTUB) PARM('dparms')'
dump_rc = rc

address command 'DLTOVR FILE(STDOUT)'
if rc <> 0 then do
  push 'BMREAD_ERR DLTOVR_OUT 'rc
  exit 8
end
if dump_rc <> 0 then do
  push 'BMREAD_ERR DUMP 'dump_rc
  exit 8
end

cmd = 'OVRDBF FILE(STDIN) TOFILE('efile') MBR('dmbr')'
address command cmd
if rc <> 0 then do
  push 'BMREAD_ERR OVRDBF_IN 'rc
  exit 8
end

cnt = 0
cur = ''
overflow = 0
saw_eof = 0
bad_eof = 0
do idx = 1 to 1050
  parse linein rec
  if substr(rec, 1, 2) == 'C:' then do
    /* Preserve all 80 payload columns including trailing spaces. */
    cur = cur''substr(rec, 3, 80)
  end
  else do
    rec = strip(rec, 'T')
    if substr(rec, 1, 2) == 'E:' then do
      if cnt >= 256 then do
        overflow = 1
        leave
      end
      cnt = cnt + 1
      ln.cnt = cur''substr(rec, 3)
      cur = ''
    end
    else if rec == 'BMREAD_OVERFLOW 256' then do
      overflow = 1
      leave
    end
    else if substr(rec, 1, 11) == 'BMREAD_EOF ' then do
      if cur <> '' then bad_eof = 1
      eof_cnt = strip(substr(rec, 12))
      if (eof_cnt == cnt) = 0 then bad_eof = 1
      saw_eof = 1
      leave
    end
    else leave
  end
end

address command 'DLTOVR FILE(STDIN)'
if rc <> 0 then do
  push 'BMREAD_ERR DLTOVR_IN 'rc
  exit 8
end

if overflow = 1 then do
  push 'BMREAD_ERR OVERFLOW 256'
  exit 8
end
if saw_eof = 0 then do
  push 'BMREAD_ERR TRUNCATED'
  exit 8
end
if bad_eof = 1 then do
  push 'BMREAD_ERR COUNT_MISMATCH'
  exit 8
end

do k = cnt to 1 by -1
  push ln.k
end
push 'BMREAD_OK 'cnt
exit 0
