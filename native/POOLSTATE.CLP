             PGM        PARM(&CHANNEL &STATE)
             DCL        VAR(&CHANNEL) TYPE(*CHAR) LEN(10)
             DCL        VAR(&STATE) TYPE(*CHAR) LEN(1)
             DCL        VAR(&DATA) TYPE(*CHAR) LEN(27)
             DCL        VAR(&JOB) TYPE(*CHAR) LEN(128)
             DCL        VAR(&NAME) TYPE(*CHAR) LEN(26)
             DCL        VAR(&JID) TYPE(*CHAR) LEN(16)
             DCL        VAR(&LEN) TYPE(*CHAR) LEN(4) VALUE(X'00000080')
             DCL        VAR(&FMT) TYPE(*CHAR) LEN(8) VALUE('JOBI0200')
             MONMSG     MSGID(CPF0000 MCH0000) EXEC(GOTO UNKNOWN)
             CHGVAR     VAR(&STATE) VALUE('0')
             RTVDTAARA  DTAARA(DSKBENCH/&CHANNEL) RTNVAR(&DATA)
             IF         COND(%SST(&DATA 1 1) *EQ 'S') THEN(DO)
             CHGVAR     VAR(&STATE) VALUE('1')
             RETURN
             ENDDO
             IF         COND(%SST(&DATA 1 1) *EQ 'F') THEN(DO)
             CHGVAR     VAR(&STATE) VALUE('2')
             RETURN
             ENDDO
             IF         COND(%SST(&DATA 1 1) *EQ 'Q') THEN(DO)
             CHGVAR     VAR(&STATE) VALUE('3')
             RETURN
             ENDDO
             IF         COND(%SST(&DATA 1 1) *NE 'R') THEN(GOTO UNKNOWN)
             CHGVAR     VAR(&NAME) VALUE(%SST(&DATA 2 26))
             CALL       PGM(QSYS/QUSRJOBI) PARM(&JOB &LEN &FMT &NAME &JID)
             IF         COND(%BIN(&JOB 1 4) *LT 62) THEN(GOTO UNKNOWN)
             IF         COND(%SST(&JOB 51 10) *EQ '*OUTQ') THEN(DO)
             CHGDTAARA  DTAARA(DSKBENCH/&CHANNEL (1 1)) VALUE('F')
             CHGVAR     VAR(&STATE) VALUE('2')
             ENDDO
             RETURN
 UNKNOWN:    CHGVAR     VAR(&STATE) VALUE('4')
             ENDPGM
