             PGM        PARM(&RECORDS &OPS &FORCE &CACHE &POOLKB)
             DCL        VAR(&RECORDS) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&OPS) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&FORCE) TYPE(*CHAR) LEN(5)
             DCL        VAR(&CACHE) TYPE(*CHAR) LEN(7)
             DCL        VAR(&POOLKB) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&CHANNEL) TYPE(*CHAR) LEN(10)
             DCL        VAR(&NBR) TYPE(*CHAR) LEN(6)
             DCL        VAR(&TYPE) TYPE(*CHAR) LEN(1)
             DCL        VAR(&STATUS) TYPE(*CHAR) LEN(1)
             DCL        VAR(&STATE) TYPE(*CHAR) LEN(1)
             DCL        VAR(&STARTED) TYPE(*CHAR) LEN(1) VALUE('0')
             DCL        VAR(&LOCKED) TYPE(*LGL) VALUE('0')
             DCL        VAR(&SUBMITTED) TYPE(*LGL) VALUE('0')
             DCL        VAR(&FMADE) TYPE(*LGL) VALUE('0')
             DCL        VAR(&QMADE) TYPE(*LGL) VALUE('0')
             DCL        VAR(&AMADE) TYPE(*LGL) VALUE('0')
             MONMSG     MSGID(CPF0000 RPG0000 RNX0000 CEE0000 MCH0000) +
                          EXEC(GOTO FAIL)
             RTVJOBA    NBR(&NBR) TYPE(&TYPE)
             CHGVAR     VAR(&CHANNEL) VALUE('R' *CAT &NBR)
             CALL       PGM(DSKBENCH/POOLCLEAN) PARM(&CHANNEL)
             CHKOBJ     OBJ(DSKBENCH/DBPOOL) OBJTYPE(*SBSD)
             MONMSG     MSGID(CPF9801) EXEC(CALL +
                          PGM(DSKBENCH/POOLSETUP) PARM(&POOLKB))
             CALL       PGM(DSKBENCH/POOLSTART) PARM(&POOLKB &STARTED)
             CHGVAR     VAR(&LOCKED) VALUE('1')
             CRTDUPOBJ  OBJ(BREPORT) FROMLIB(DSKBENCH) OBJTYPE(*FILE) +
                          TOLIB(DSKBENCH) NEWOBJ(&CHANNEL) DATA(*NO)
             CHGVAR     VAR(&FMADE) VALUE('1')
             GRTOBJAUT  OBJ(DSKBENCH/&CHANNEL) OBJTYPE(*FILE) +
                          USER(*PUBLIC) AUT(*EXCLUDE)
             CRTDTAQ    DTAQ(DSKBENCH/&CHANNEL) MAXLEN(128) +
                          AUT(*EXCLUDE)
             CHGVAR     VAR(&QMADE) VALUE('1')
             CRTDTAARA  DTAARA(DSKBENCH/&CHANNEL) TYPE(*CHAR) LEN(27) +
                          VALUE('Q') AUT(*EXCLUDE)
             CHGVAR     VAR(&AMADE) VALUE('1')
             SBMJOB     CMD(DSKBENCH/DSKWORK RECORDS(&RECORDS) OPS(&OPS) +
                          FORCE(&FORCE) CACHE(&CACHE) POOLKB(&POOLKB) +
                          CHANNEL(&CHANNEL)) JOB(&CHANNEL) +
                          JOBQ(DSKBENCH/DBPOOL) HOLD(*NO) +
                          INLLIBL(DSKBENCH QGPL QTEMP) +
                          INQMSGRPY(*DFT) LOG(4 00 *NOLIST)
             CHGVAR     VAR(&SUBMITTED) VALUE('1')
             OVRDSPF    FILE(BGUIDE) TOFILE(DSKBENCH/BGUIDE)
             CALL       PGM(DSKBENCH/POOLWAIT) PARM(&CHANNEL &RECORDS +
                          &OPS &FORCE &CACHE &POOLKB &TYPE &STATUS)
             DLTOVR     FILE(BGUIDE)
             IF         COND(&STATUS *NE '0') THEN(GOTO FAIL)
             CALL       PGM(DSKBENCH/POOLSTOP) PARM(&STARTED)
             CHGVAR     VAR(&LOCKED) VALUE('0')
             IF         COND(&TYPE *EQ '1') THEN(DO)
             OVRDBF     FILE(BREPORT) TOFILE(DSKBENCH/&CHANNEL)
             OVRDSPF    FILE(BSCREEN) TOFILE(DSKBENCH/BSCREEN)
             CALL       PGM(DSKBENCH/RPTVIEW) PARM(&POOLKB)
             DLTOVR     FILE(BREPORT BSCREEN)
             ENDDO
             CALL       PGM(DSKBENCH/POOLCLEAN) PARM(&CHANNEL)
             SNDPGMMSG  MSG('Private benchmark verified. Saved reports: +
                          DSKBENCH/DSKREPORT')
             RETURN
 FAIL:       DLTOVR     FILE(BGUIDE BREPORT BSCREEN)
             MONMSG     MSGID(CPF0000)
             IF         COND(&SUBMITTED) THEN(DO)
             CALL       PGM(DSKBENCH/POOLSTATE) PARM(&CHANNEL &STATE)
             MONMSG     MSGID(CPF0000) EXEC(CHGVAR &STATE '4')
             IF         COND(&STATE *NE '1' *AND &STATE *NE '2') +
                          THEN(GOTO PENDING)
             CALL       PGM(DSKBENCH/POOLCLEAN) PARM(&CHANNEL)
             MONMSG     MSGID(CPF0000)
             GOTO       STOP
             ENDDO
             IF         COND(&FMADE) THEN(DO)
             DLTF       FILE(DSKBENCH/&CHANNEL)
             MONMSG     MSGID(CPF0000)
             ENDDO
             IF         COND(&QMADE) THEN(DO)
             DLTDTAQ    DTAQ(DSKBENCH/&CHANNEL)
             MONMSG     MSGID(CPF0000)
             ENDDO
             IF         COND(&AMADE) THEN(DO)
             DLTDTAARA  DTAARA(DSKBENCH/&CHANNEL)
             MONMSG     MSGID(CPF0000)
             ENDDO
 STOP:       IF         COND(&LOCKED) THEN(DO)
             CALL       PGM(DSKBENCH/POOLSTOP) PARM(&STARTED)
             MONMSG     MSGID(CPF0000)
             ENDDO
             SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA('Private benchmark failed; see prior +
                          messages. If a worker was submitted, inspect +
                          its job log with WRKSBMJOB.') +
                          MSGTYPE(*ESCAPE)
 PENDING:    DLCOBJ     OBJ((DSKBENCH/DBLOCK *DTAARA *EXCL))
             MONMSG     MSGID(CPF0000)
             SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA('Monitor stopped; worker may still run. +
                          Check WRKSBMJOB. Resources retained for safety; +
                          saved reports remain available via DSKREPORT.') +
                          MSGTYPE(*ESCAPE)
             ENDPGM
