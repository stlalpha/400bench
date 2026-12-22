             PGM        PARM(&STARTED)
             DCL        VAR(&STARTED) TYPE(*CHAR) LEN(1)
             DCL        VAR(&WHY) TYPE(*CHAR) LEN(128) +
                          VALUE('Private-pool shutdown failed.')
             DCL        VAR(&FAILED) TYPE(*LGL) VALUE('0')
             DCL        VAR(&SBS) TYPE(*CHAR) LEN(512)
             DCL        VAR(&LEN) TYPE(*CHAR) LEN(4) VALUE(X'00000200')
             DCL        VAR(&FMT) TYPE(*CHAR) LEN(8) VALUE('SBSI0100')
             DCL        VAR(&NAME) TYPE(*CHAR) LEN(20) +
                          VALUE('DBPOOL    DSKBENCH  ')
             DCL        VAR(&ERR) TYPE(*CHAR) LEN(4) VALUE(X'00000000')
             DCL        VAR(&TRIES) TYPE(*DEC) LEN(3 0) VALUE(0)
             IF         COND(&STARTED *EQ '1') THEN(DO)
             ENDSBS     SBS(DBPOOL) OPTION(*CNTRLD) DELAY(30)
             MONMSG     MSGID(CPF0000) EXEC(DO)
             CHGVAR     VAR(&FAILED) VALUE('1')
             CHGVAR     VAR(&WHY) VALUE('ENDSBS failed; inspect DBPOOL.')
             ENDDO
 CHECK:      CALL       PGM(QSYS/QWDRSBSD) PARM(&SBS &LEN &FMT +
                          &NAME &ERR)
             MONMSG     MSGID(CPF1606) EXEC(GOTO RETRY)
             MONMSG     MSGID(CPF0000 MCH0000) EXEC(GOTO APIERR)
             IF         COND(%BIN(&SBS 1 4) *LT 80) THEN(GOTO APIERR)
             IF         COND(%SST(&SBS 29 10) *EQ '*INACTIVE') +
                          THEN(GOTO RELEASE)
 RETRY:      CHGVAR     VAR(&TRIES) VALUE(&TRIES + 1)
             IF         COND(&TRIES *GE 120) THEN(DO)
             CHGVAR     VAR(&WHY) VALUE('DBPOOL inactivity could not be +
                          confirmed before the shutdown wait ended.')
             GOTO       BAD
             ENDDO
             DLYJOB     DLY(1)
             GOTO       CHECK
             ENDDO
             GOTO       RELEASE
 APIERR:     CHGVAR     VAR(&WHY) VALUE('Cannot verify DBPOOL shutdown: +
                          QWDRSBSD failed or returned a short receiver.')
 BAD:        CHGVAR     VAR(&FAILED) VALUE('1')
 RELEASE:    DLCOBJ     OBJ((DSKBENCH/DBLOCK *DTAARA *EXCL))
             MONMSG     MSGID(CPF0000) EXEC(DO)
             CHGVAR     VAR(&FAILED) VALUE('1')
             CHGVAR     VAR(&WHY) VALUE('Could not release DBLOCK +
                          allocation after private-pool shutdown.')
             ENDDO
             IF         COND(&FAILED) THEN(SNDPGMMSG MSGID(CPF9898) +
                          MSGF(QCPFMSG) MSGDTA(&WHY) +
                          MSGTYPE(*ESCAPE))
             ENDPGM
