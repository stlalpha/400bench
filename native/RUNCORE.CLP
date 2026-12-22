             PGM        PARM(&RECORDS &RANDOMOPS &FORCE &CACHE +
                          &POOLKB &CHANNEL)
             DCL        VAR(&RECORDS) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&RANDOMOPS) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&FORCE) TYPE(*CHAR) LEN(5)
             DCL        VAR(&CACHE) TYPE(*CHAR) LEN(7)
             DCL        VAR(&POOLKB) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&CHANNEL) TYPE(*CHAR) LEN(10)
             DCL        VAR(&CSNAP) TYPE(*CHAR) LEN(8192)
             DCL        VAR(&CIDLE) TYPE(*CHAR) LEN(8000)
             DCL        VAR(&CACTIVE) TYPE(*CHAR) LEN(8000)
             DCL        VAR(&CPUTEXT) TYPE(*CHAR) LEN(800)
             DCL        VAR(&CPUSTAT) TYPE(*CHAR) LEN(1) VALUE('F')
             DCL        VAR(&CPURUNS) TYPE(*CHAR) LEN(6) +
                          VALUE(X'F2F5F0F0F000')
             DCL        VAR(&COP) TYPE(*CHAR) LEN(1)
             DCL        VAR(&RUNID) TYPE(*CHAR) LEN(17)
             DCL        VAR(&RESET) TYPE(*CHAR) LEN(10)
             DCL        VAR(&IDLE) TYPE(*CHAR) LEN(128)
             DCL        VAR(&ACTIVE) TYPE(*CHAR) LEN(128)
             DCL        VAR(&STATUS) TYPE(*CHAR) LEN(1)
             DCL        VAR(&CREATED) TYPE(*LGL) VALUE('0')
             DCL        VAR(&RPTCREATED) TYPE(*LGL) VALUE('0')
             DCL        VAR(&DCREATED) TYPE(*LGL) VALUE('0')
             DCL        VAR(&ICREATED) TYPE(*LGL) VALUE('0')
             DCL        VAR(&JOBTYPE) TYPE(*CHAR) LEN(1)
             DCL        VAR(&ACTION) TYPE(*CHAR) LEN(1) VALUE('P')
             DCL        VAR(&STEP) TYPE(*DEC) LEN(2 0) VALUE(0)
             DCL        VAR(&DUR) TYPE(*DEC) LEN(15 0) VALUE(0)
             DCL        VAR(&RATE) TYPE(*DEC) LEN(15 0) VALUE(0)
             MONMSG     MSGID(CPF0000 RPG0000 RNX0000 CEE0000 MCH0000) +
                          EXEC(GOTO FAIL)
             RTVJOBA    TYPE(&JOBTYPE)
             IF         COND(&JOBTYPE *EQ '1') THEN(OVRDSPF +
                          FILE(BGUIDE) TOFILE(DSKBENCH/BGUIDE))
             IF         COND(&RECORDS *LT 1 *OR &RECORDS *GT 32767) +
                          THEN(GOTO FAIL)
             IF         COND(&RANDOMOPS *LT 1 *OR +
                          &RANDOMOPS *GT 1000000) THEN(GOTO FAIL)
             IF         COND(&FORCE *NE '*NONE' *AND +
                          &FORCE *NE '*EACH') THEN(GOTO FAIL)
             IF         COND(&CACHE *NE '*NORMAL' *AND +
                          &CACHE *NE '*PURGE') THEN(GOTO FAIL)
             IF         COND(&JOBTYPE *EQ '1' *OR +
                          &CHANNEL *NE ' ') THEN(DO)
             CHGVAR     VAR(&ACTION) VALUE('P')
             CALL       PGM(DSKBENCH/PULSE) PARM(&ACTION &RECORDS +
                          &RANDOMOPS &FORCE &CACHE &STEP &DUR &RATE +
                          &POOLKB &CHANNEL)
             ENDDO
             IF         COND(&POOLKB *GT 0) THEN(DO)
             CHGVAR     VAR(&RESET) VALUE('*NO')
             CALL       PGM(DSKBENCH/POOLINFO) PARM(&POOLKB &RESET &ACTIVE)
             ENDDO
             CRTDUPOBJ  OBJ(BDATA) FROMLIB(DSKBENCH) OBJTYPE(*FILE) +
                          TOLIB(QTEMP) DATA(*NO)
             CHGVAR     VAR(&CREATED) VALUE('1')
             CRTDUPOBJ  OBJ(BREPORT) FROMLIB(DSKBENCH) OBJTYPE(*FILE) +
                          TOLIB(QTEMP) DATA(*NO)
             CHGVAR     VAR(&RPTCREATED) VALUE('1')
             CRTDUPOBJ  OBJ(BDISK) FROMLIB(DSKBENCH) OBJTYPE(*FILE) +
                          TOLIB(QTEMP) DATA(*NO)
             CHGVAR     VAR(&DCREATED) VALUE('1')
             CRTDUPOBJ  OBJ(BIDLE) FROMLIB(DSKBENCH) OBJTYPE(*FILE) +
                          TOLIB(QTEMP) DATA(*NO)
             CHGVAR     VAR(&ICREATED) VALUE('1')
             OVRPRTF    FILE(QPWCDSKS) HOLD(*YES) SAVE(*YES)
             OVRDBF     FILE(BDATA) TOFILE(QTEMP/BDATA) SHARE(*NO) +
                          SEQONLY(*NO)
             IF         COND(&FORCE *EQ '*EACH') THEN(OVRDBF +
                          FILE(BDATA) TOFILE(QTEMP/BDATA) FRCRATIO(1))
             OVRDBF     FILE(BREAD) TOFILE(QTEMP/BDATA) SHARE(*NO) +
                          SEQONLY(*NO)
             OVRDBF     FILE(BRESULT) TOFILE(DSKBENCH/BRESULT) +
                          SHARE(*NO)
             OVRDBF     FILE(BREPORT) TOFILE(QTEMP/BREPORT) SHARE(*NO)
             WRKDSKSTS  OUTPUT(*PRINT) RESET(*YES)
             DLTSPLF    FILE(QPWCDSKS) JOB(*) SPLNBR(*LAST)
             IF         COND(&POOLKB *GT 0) THEN(DO)
             CHGVAR     VAR(&RESET) VALUE('*YES')
             CALL       PGM(DSKBENCH/POOLINFO) PARM(&POOLKB &RESET &IDLE)
             ENDDO
             IF         COND(&JOBTYPE *EQ '1' *OR +
                          &CHANNEL *NE ' ') THEN(DO)
             CHGVAR     VAR(&STEP) VALUE(10)
             CALL       PGM(DSKBENCH/PULSE) PARM(&ACTION &RECORDS +
                          &RANDOMOPS &FORCE &CACHE &STEP &DUR &RATE +
                          &POOLKB &CHANNEL)
             ENDDO
             CHGVAR     VAR(&COP) VALUE('B')
             CALL       PGM(DSKBENCH/DISKCNT) PARM(&COP &CSNAP &CIDLE)
             MONMSG     MSGID(CPF0000 CEE0000 MCH0000) EXEC(CHGVAR +
                          VAR(&CIDLE) VALUE('Disk counters unavailable; +
                          inspect worker job log.'))
             DLYJOB     DLY(10)
             CHGVAR     VAR(&COP) VALUE('E')
             CALL       PGM(DSKBENCH/DISKCNT) PARM(&COP &CSNAP &CIDLE)
             MONMSG     MSGID(CPF0000 CEE0000 MCH0000) EXEC(CHGVAR +
                          VAR(&CIDLE) VALUE('Disk counters unavailable; +
                          inspect worker job log.'))
             IF         COND(&POOLKB *GT 0) THEN(DO)
             CHGVAR     VAR(&RESET) VALUE('*NO')
             CALL       PGM(DSKBENCH/POOLINFO) PARM(&POOLKB &RESET &IDLE)
             ENDDO
             IF         COND(&JOBTYPE *EQ '1' *OR +
                          &CHANNEL *NE ' ') THEN(DO)
             CHGVAR     VAR(&STEP) VALUE(11)
             CALL       PGM(DSKBENCH/PULSE) PARM(&ACTION &RECORDS +
                          &RANDOMOPS &FORCE &CACHE &STEP &DUR &RATE +
                          &POOLKB &CHANNEL)
             ENDDO
             WRKDSKSTS  OUTPUT(*PRINT) RESET(*NO)
             CPYSPLF    FILE(QPWCDSKS) TOFILE(QTEMP/BIDLE) +
                          JOB(*) SPLNBR(*LAST) MBROPT(*REPLACE)
             DLTSPLF    FILE(QPWCDSKS) JOB(*) SPLNBR(*LAST)
             WRKDSKSTS  OUTPUT(*PRINT) RESET(*YES)
             DLTSPLF    FILE(QPWCDSKS) JOB(*) SPLNBR(*LAST)
             IF         COND(&POOLKB *GT 0) THEN(DO)
             CHGVAR     VAR(&RESET) VALUE('*YES')
             CALL       PGM(DSKBENCH/POOLINFO) PARM(&POOLKB &RESET &ACTIVE)
             ENDDO
             CHGVAR     VAR(&COP) VALUE('B')
             CALL       PGM(DSKBENCH/DISKCNT) PARM(&COP &CSNAP &CACTIVE)
             MONMSG     MSGID(CPF0000 CEE0000 MCH0000) EXEC(CHGVAR +
                          VAR(&CACTIVE) VALUE('Disk counters unavailable; +
                          inspect worker job log.'))
             CALL       PGM(DSKBENCH/BENCH) PARM(&RECORDS +
                          &RANDOMOPS &FORCE &STATUS &CACHE &JOBTYPE +
                          &POOLKB &CHANNEL &RUNID)
             CHGVAR     VAR(&COP) VALUE('E')
             CALL       PGM(DSKBENCH/DISKCNT) PARM(&COP &CSNAP &CACTIVE)
             MONMSG     MSGID(CPF0000 CEE0000 MCH0000) EXEC(CHGVAR +
                          VAR(&CACTIVE) VALUE('Disk counters unavailable; +
                          inspect worker job log.'))
             IF         COND(&STATUS *NE '0') THEN(GOTO FAIL)
             IF         COND(&JOBTYPE *EQ '1' *OR +
                          &CHANNEL *NE ' ') THEN(DO)
             CHGVAR     VAR(&STEP) VALUE(7)
             CALL       PGM(DSKBENCH/PULSE) PARM(&ACTION &RECORDS +
                          &RANDOMOPS &FORCE &CACHE &STEP &DUR &RATE +
                          &POOLKB &CHANNEL)
             ENDDO
             WRKDSKSTS  OUTPUT(*PRINT) RESET(*NO)
             CPYSPLF    FILE(QPWCDSKS) TOFILE(QTEMP/BDISK) +
                          JOB(*) SPLNBR(*LAST) MBROPT(*REPLACE)
             DLTSPLF    FILE(QPWCDSKS) JOB(*) SPLNBR(*LAST)
             IF         COND(&POOLKB *GT 0) THEN(DO)
             CHGVAR     VAR(&RESET) VALUE('*NO')
             CALL       PGM(DSKBENCH/POOLINFO) PARM(&POOLKB &RESET &ACTIVE)
             CALL       PGM(DSKBENCH/POOLRPT) PARM(&RUNID &RECORDS +
                          &POOLKB &IDLE &ACTIVE)
             ENDDO
             CALL       PGM(DSKBENCH/DISKRPT) PARM(&RUNID &CIDLE &CACTIVE)
             IF         COND(&JOBTYPE *EQ '1' *OR +
                          &CHANNEL *NE ' ') THEN(DO)
             CHGVAR     VAR(&STEP) VALUE(8)
             CALL       PGM(DSKBENCH/PULSE) PARM(&ACTION &RECORDS +
                          &RANDOMOPS &FORCE &CACHE &STEP &DUR &RATE +
                          &POOLKB &CHANNEL)
             ENDDO
             CALL       PGM(DSKBENCH/DHRYSTONE) PARM(&CPURUNS +
                          &CPUTEXT &CPUSTAT)
             IF         COND(&CPUSTAT *NE 'S' *AND &CPUSTAT *NE 'T') +
                          THEN(DO)
             SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA(%SST(&CPUTEXT 1 160)) MSGTYPE(*DIAG)
             GOTO       CMDLBL(FAIL)
             ENDDO
             IF         COND(&JOBTYPE *EQ '1' *OR +
                          &CHANNEL *NE ' ') THEN(DO)
             CHGVAR     VAR(&STEP) VALUE(9)
             CALL       PGM(DSKBENCH/PULSE) PARM(&ACTION &RECORDS +
                          &RANDOMOPS &FORCE &CACHE &STEP &DUR &RATE +
                          &POOLKB &CHANNEL)
             ENDDO
             CALL       PGM(DSKBENCH/CPURPT) PARM(&RUNID &CPUTEXT)
             DLTOVR     FILE(QPWCDSKS)
             DLTOVR     FILE(BDATA BREAD BRESULT BREPORT)
             DLTF       FILE(QTEMP/BDATA)
             CHGVAR     VAR(&CREATED) VALUE('0')
             IF         COND(&STATUS *NE '0') THEN(GOTO FAIL)
             OVRPRTF    FILE(BRPRINT) TOFILE(DSKBENCH/BRPRINT) +
                          USRDTA(DSKBENCH) +
                          HOLD(*YES) SAVE(*YES)
             OVRDBF     FILE(BREPORT) TOFILE(QTEMP/BREPORT)
             OVRDBF     FILE(BDISK) TOFILE(QTEMP/BDISK)
             OVRDBF     FILE(BIDLE) TOFILE(QTEMP/BIDLE)
             CALL       PGM(DSKBENCH/PRTREPORT)
             DLTOVR     FILE(BDISK BIDLE)
             DLTF       FILE(QTEMP/BDISK)
             CHGVAR     VAR(&DCREATED) VALUE('0')
             DLTF       FILE(QTEMP/BIDLE)
             CHGVAR     VAR(&ICREATED) VALUE('0')
             DLTOVR     FILE(BRPRINT BREPORT)
             RTVJOBA    TYPE(&JOBTYPE)
             IF         COND(&JOBTYPE *EQ '1') THEN(DO)
             CHGVAR     VAR(&ACTION) VALUE('X')
             CALL       PGM(DSKBENCH/PULSE) PARM(&ACTION &RECORDS +
                          &RANDOMOPS &FORCE &CACHE &STEP &DUR &RATE +
                          &POOLKB &CHANNEL)
             DLTOVR     FILE(BGUIDE)
             OVRDBF     FILE(BREPORT) TOFILE(QTEMP/BREPORT)
             OVRDSPF    FILE(BSCREEN) TOFILE(DSKBENCH/BSCREEN)
             CALL       PGM(DSKBENCH/RPTVIEW) PARM(&POOLKB)
             DLTOVR     FILE(BREPORT BSCREEN)
             ENDDO
             IF         COND(&CHANNEL *NE ' ') THEN(CPYF +
                          FROMFILE(QTEMP/BREPORT) +
                          TOFILE(DSKBENCH/&CHANNEL) MBROPT(*REPLACE))
             DLTF       FILE(QTEMP/BREPORT)
             CHGVAR     VAR(&RPTCREATED) VALUE('0')
             SNDPGMMSG  MSG('Benchmark verified. Read reports: +
                          DSKBENCH/DSKREPORT')
             RETURN
 FAIL:       IF         COND(&JOBTYPE *EQ '1') THEN(DO)
             CHGVAR     VAR(&ACTION) VALUE('X')
             CALL       PGM(DSKBENCH/PULSE) PARM(&ACTION &RECORDS +
                          &RANDOMOPS &FORCE &CACHE &STEP &DUR &RATE +
                          &POOLKB &CHANNEL)
             MONMSG     MSGID(CPF0000 RPG0000 RNX0000 CEE0000 MCH0000)
             DLTOVR     FILE(BGUIDE)
             MONMSG     MSGID(CPF0000)
             ENDDO
             DLTOVR     FILE(BRPRINT BSCREEN BREPORT BDISK BIDLE +
                          QPWCDSKS)
             MONMSG     MSGID(CPF0000)
             IF         COND(&DCREATED) THEN(DO)
             DLTF       FILE(QTEMP/BDISK)
             MONMSG     MSGID(CPF0000)
             ENDDO
             IF         COND(&ICREATED) THEN(DO)
             DLTF       FILE(QTEMP/BIDLE)
             MONMSG     MSGID(CPF0000)
             ENDDO
             IF         COND(&CREATED) THEN(DO)
             DLTOVR     FILE(BDATA BREAD BRESULT BREPORT)
             MONMSG     MSGID(CPF0000)
             DLTF       FILE(QTEMP/BDATA)
             MONMSG     MSGID(CPF0000)
             ENDDO
             IF         COND(&RPTCREATED) THEN(DO)
             DLTF       FILE(QTEMP/BREPORT)
             MONMSG     MSGID(CPF0000)
             ENDDO
             SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA('Benchmark failed; see preceding messages. +
                          Only runs ending in VERIFIED are valid.') +
                          MSGTYPE(*ESCAPE)
             ENDPGM
