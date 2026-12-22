             PGM        PARM(&RECORDS &OPS &FORCE &CACHE &POOLKB &CHANNEL)
             DCL        VAR(&RECORDS) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&OPS) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&FORCE) TYPE(*CHAR) LEN(5)
             DCL        VAR(&CACHE) TYPE(*CHAR) LEN(7)
             DCL        VAR(&POOLKB) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&CHANNEL) TYPE(*CHAR) LEN(10)
             DCL        VAR(&DATA) TYPE(*CHAR) LEN(27)
             DCL        VAR(&JOB) TYPE(*CHAR) LEN(10)
             DCL        VAR(&USER) TYPE(*CHAR) LEN(10)
             DCL        VAR(&NBR) TYPE(*CHAR) LEN(6)
             DCL        VAR(&MSG) TYPE(*CHAR) LEN(128)
             DCL        VAR(&LENGTH) TYPE(*DEC) LEN(5 0) VALUE(128)
             DCL        VAR(&LIB) TYPE(*CHAR) LEN(10) VALUE('DSKBENCH')
             MONMSG     MSGID(CPF0000 RPG0000 RNX0000 CEE0000 MCH0000) +
                          EXEC(GOTO FAIL)
             RTVJOBA    JOB(&JOB) USER(&USER) NBR(&NBR)
             CHGVAR     VAR(&DATA) VALUE('R' *CAT &JOB *CAT &USER *CAT &NBR)
             CHGDTAARA  DTAARA(DSKBENCH/&CHANNEL) VALUE(&DATA)
             CALL       PGM(DSKBENCH/RUNCORE) PARM(&RECORDS &OPS +
                          &FORCE &CACHE &POOLKB &CHANNEL)
             CHGDTAARA  DTAARA(DSKBENCH/&CHANNEL (1 1)) VALUE('S')
             CHGVAR     VAR(&MSG) VALUE('F')
             CALL       PGM(QSYS/QSNDDTAQ) PARM(&CHANNEL &LIB &LENGTH &MSG)
             RETURN
 FAIL:       CHGDTAARA  DTAARA(DSKBENCH/&CHANNEL (1 1)) VALUE('F')
             MONMSG     MSGID(CPF0000)
             CHGVAR     VAR(&MSG) VALUE('E')
             CALL       PGM(QSYS/QSNDDTAQ) PARM(&CHANNEL &LIB &LENGTH &MSG)
             MONMSG     MSGID(CPF0000)
             SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA('Private benchmark failed; inspect this +
                          worker job log for the original error.') +
                          MSGTYPE(*ESCAPE)
             ENDPGM
