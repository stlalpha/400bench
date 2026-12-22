             PGM        PARM(&WANT &STARTED)
             DCL        VAR(&WANT) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&STARTED) TYPE(*CHAR) LEN(1)
             DCL        VAR(&SBS) TYPE(*CHAR) LEN(512)
             DCL        VAR(&LEN) TYPE(*CHAR) LEN(4) VALUE(X'00000200')
             DCL        VAR(&FMT) TYPE(*CHAR) LEN(8) VALUE('SBSI0100')
             DCL        VAR(&NAME) TYPE(*CHAR) LEN(20) +
                          VALUE('DBPOOL    DSKBENCH  ')
             DCL        VAR(&ERR) TYPE(*CHAR) LEN(4) VALUE(X'00000000')
             DCL        VAR(&BASESEL) TYPE(*DEC) LEN(7 0) VALUE(-1)
             DCL        VAR(&RESET) TYPE(*CHAR) LEN(10) VALUE('*NO')
             DCL        VAR(&INFO) TYPE(*CHAR) LEN(128)
             DCL        VAR(&BASE) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&MINBASE) TYPE(*DEC) LEN(15 5)
             DCL        VAR(&LOCKED) TYPE(*LGL) VALUE('0')
             MONMSG     MSGID(CPF0000 MCH0000) EXEC(GOTO FAIL)
             CHGVAR     VAR(&STARTED) VALUE('0')
             IF         COND(&WANT *LT 1024 *OR &WANT *GT 4096) +
                          THEN(GOTO FAIL)
             CHKOBJ     OBJ(DSKBENCH/DBLOCK) OBJTYPE(*DTAARA)
             MONMSG     MSGID(CPF9801) EXEC(CRTDTAARA +
                          DTAARA(DSKBENCH/DBLOCK) TYPE(*CHAR) LEN(1) +
                          AUT(*EXCLUDE))
             ALCOBJ     OBJ((DSKBENCH/DBLOCK *DTAARA *EXCL)) WAIT(0)
             CHGVAR     VAR(&LOCKED) VALUE('1')
             CALL       PGM(QSYS/QWDRSBSD) PARM(&SBS &LEN &FMT +
                          &NAME &ERR)
             IF         COND(%BIN(&SBS 1 4) *LT 136 *OR +
                          %BIN(&SBS 5 4) *GT 512 *OR +
                          %BIN(&SBS 69 4) *NE 1 *OR +
                          %BIN(&SBS 73 4) *NE 0 *OR +
                          %BIN(&SBS 77 4) *NE 2) THEN(GOTO FAIL)
             IF         COND(%BIN(&SBS 81 4) *NE 1 *OR +
                          %SST(&SBS 85 10) *NE '*BASE' *OR +
                          %BIN(&SBS 109 4) *NE 2 *OR +
                          %BIN(&SBS 129 4) *NE &WANT *OR +
                          %BIN(&SBS 133 4) *NE 1) THEN(GOTO FAIL)
             IF         COND(%SST(&SBS 29 10) *EQ '*ACTIVE') +
                          THEN(RETURN)
             IF         COND(%SST(&SBS 29 10) *NE '*INACTIVE') +
                          THEN(GOTO FAIL)
             CALL       PGM(DSKBENCH/POOLINFO) PARM(&BASESEL &RESET &INFO)
             CHGVAR     VAR(&BASE) VALUE(%SST(&INFO 8 7))
             RTVSYSVAL  SYSVAL(QBASPOOL) RTNVAR(&MINBASE)
             IF         COND(&BASE - &WANT *LT &MINBASE + 1024) +
                          THEN(GOTO FAIL)
             STRSBS     SBSD(DSKBENCH/DBPOOL)
             CHGVAR     VAR(&STARTED) VALUE('1')
             RETURN
 FAIL:       IF         COND(&LOCKED) THEN(DO)
             DLCOBJ     OBJ((DSKBENCH/DBLOCK *DTAARA *EXCL))
             MONMSG     MSGID(CPF0000)
             ENDDO
             SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA('Cannot start isolated run: DBPOOL must +
                          match requested size and be idle; base pool +
                          must retain QBASPOOL plus 1024 KiB.') +
                          MSGTYPE(*ESCAPE)
             ENDPGM
