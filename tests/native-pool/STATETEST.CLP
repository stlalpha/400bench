             PGM        PARM(&JOB)
             DCL        VAR(&JOB) TYPE(*CHAR) LEN(26)
             DCL        VAR(&DATA) TYPE(*CHAR) LEN(27)
             DCL        VAR(&CHANNEL) TYPE(*CHAR) LEN(10) +
                          VALUE('STATECHK')
             DCL        VAR(&STATE) TYPE(*CHAR) LEN(1)
             DCL        VAR(&MADE) TYPE(*LGL) VALUE('0')
             MONMSG     MSGID(CPF0000) EXEC(GOTO FAIL)
             CRTDTAARA  DTAARA(DSKBENCH/&CHANNEL) TYPE(*CHAR) LEN(27) +
                          VALUE('Q') AUT(*EXCLUDE)
             CHGVAR     VAR(&MADE) VALUE('1')
             CALL       PGM(DSKBENCH/POOLSTATE) PARM(&CHANNEL &STATE)
             IF         COND(&STATE *NE '3') THEN(GOTO FAIL)
             CHGVAR     VAR(&DATA) VALUE('R' *CAT &JOB)
             CHGDTAARA  DTAARA(DSKBENCH/&CHANNEL) VALUE(&DATA)
             CALL       PGM(DSKBENCH/POOLSTATE) PARM(&CHANNEL &STATE)
             IF         COND(&STATE *NE '2') THEN(GOTO FAIL)
             RTVDTAARA  DTAARA(DSKBENCH/&CHANNEL) RTNVAR(&DATA)
             IF         COND(%SST(&DATA 1 1) *NE 'F') THEN(GOTO FAIL)
             DLTDTAARA  DTAARA(DSKBENCH/&CHANNEL)
             SNDPGMMSG  MSG('PASS: queued worker recognized; OUTQ worker +
                          changed from running to failed/completed state.')
             RETURN
 FAIL:       IF         COND(&MADE) THEN(DO)
             DLTDTAARA  DTAARA(DSKBENCH/&CHANNEL)
             MONMSG     MSGID(CPF0000)
             ENDDO
             SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA('Worker state transition test failed.') +
                          MSGTYPE(*ESCAPE)
             ENDPGM
