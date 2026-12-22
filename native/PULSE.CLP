             PGM        PARM(&ACTION &RECORDS &OPS &FORCE &CACHE +
                          &STEP &DUR &RATE &POOLKB &CHANNEL)
             DCL        VAR(&ACTION) TYPE(*CHAR) LEN(1)
             DCL        VAR(&RECORDS) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&OPS) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&FORCE) TYPE(*CHAR) LEN(5)
             DCL        VAR(&CACHE) TYPE(*CHAR) LEN(7)
             DCL        VAR(&STEP) TYPE(*DEC) LEN(2 0)
             DCL        VAR(&DUR) TYPE(*DEC) LEN(15 0)
             DCL        VAR(&RATE) TYPE(*DEC) LEN(15 0)
             DCL        VAR(&POOLKB) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&CHANNEL) TYPE(*CHAR) LEN(10)
             DCL        VAR(&RESET) TYPE(*CHAR) LEN(10) VALUE('*NO')
             DCL        VAR(&INFO) TYPE(*CHAR) LEN(128)
             DCL        VAR(&MSG) TYPE(*CHAR) LEN(128)
             DCL        VAR(&LENGTH) TYPE(*DEC) LEN(5 0) VALUE(128)
             DCL        VAR(&LIB) TYPE(*CHAR) LEN(10) VALUE('DSKBENCH')
             DCL        VAR(&T7) TYPE(*CHAR) LEN(7)
             DCL        VAR(&T15) TYPE(*CHAR) LEN(15)
             IF         COND(&POOLKB *GT 0 *AND +
                          (&ACTION *EQ 'P' *OR &ACTION *EQ 'V')) THEN(DO)
             CALL       PGM(DSKBENCH/POOLINFO) PARM(&POOLKB &RESET &INFO)
             ENDDO
             IF         COND(&ACTION *EQ 'V') THEN(RETURN)
             IF         COND(&CHANNEL *EQ ' ') THEN(DO)
             CALL       PGM(DSKBENCH/GUIDE) PARM(&ACTION &RECORDS &OPS +
                          &FORCE &CACHE &STEP &DUR &RATE &POOLKB &CHANNEL)
             RETURN
             ENDDO
             CHGVAR     VAR(%SST(&MSG 1 1)) VALUE(&ACTION)
             CHGVAR     VAR(&T7) VALUE(&STEP)
             CHGVAR     VAR(%SST(&MSG 2 7)) VALUE(&T7)
             CHGVAR     VAR(&T15) VALUE(&DUR)
             CHGVAR     VAR(%SST(&MSG 9 15)) VALUE(&T15)
             CHGVAR     VAR(&T15) VALUE(&RATE)
             CHGVAR     VAR(%SST(&MSG 24 15)) VALUE(&T15)
             CALL       PGM(QSYS/QSNDDTAQ) PARM(&CHANNEL &LIB &LENGTH &MSG)
             ENDPGM
