             PGM        PARM(&RECORDS &RANDOMOPS &FORCE &CACHE &POOLKB)
             DCL        VAR(&RECORDS) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&RANDOMOPS) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&FORCE) TYPE(*CHAR) LEN(5)
             DCL        VAR(&CACHE) TYPE(*CHAR) LEN(7)
             DCL        VAR(&POOLKB) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&CHANNEL) TYPE(*CHAR) LEN(10)
             DCL        VAR(&JOBTYPE) TYPE(*CHAR) LEN(1)
             DCL        VAR(&ACTION) TYPE(*CHAR) LEN(1) VALUE('S')
             DCL        VAR(&STEP) TYPE(*DEC) LEN(2 0) VALUE(0)
             DCL        VAR(&DUR) TYPE(*DEC) LEN(15 0) VALUE(0)
             DCL        VAR(&RATE) TYPE(*DEC) LEN(15 0) VALUE(0)
             MONMSG     MSGID(CPF0000 RPG0000 RNX0000 CEE0000 MCH0000) +
                          EXEC(GOTO FAIL)
             RTVJOBA    TYPE(&JOBTYPE)
             IF         COND(&RECORDS *EQ 0) THEN(DO)
             IF         COND(&JOBTYPE *NE '1') THEN(GOTO BAD)
             OVRDSPF    FILE(BGUIDE) TOFILE(DSKBENCH/BGUIDE)
             CALL       PGM(DSKBENCH/GUIDE) PARM(&ACTION &RECORDS +
                          &RANDOMOPS &FORCE &CACHE &STEP &DUR &RATE +
                          &POOLKB &CHANNEL)
             DLTOVR     FILE(BGUIDE)
             IF         COND(&ACTION *EQ 'X') THEN(RETURN)
             ENDDO
             IF         COND(&RECORDS *LT 1 *OR &RECORDS *GT 32767 +
                          *OR &RANDOMOPS *LT 1 *OR +
                          &RANDOMOPS *GT 1000000) THEN(GOTO BAD)
             IF         COND(&FORCE *NE '*NONE' *AND +
                          &FORCE *NE '*EACH') THEN(GOTO BAD)
             IF         COND(&CACHE *NE '*NORMAL' *AND +
                          &CACHE *NE '*PURGE') THEN(GOTO BAD)
             IF         COND(&POOLKB *NE 0 *AND (&POOLKB *LT 1024 +
                          *OR &POOLKB *GT 4096)) THEN(GOTO BAD)
             IF         COND(&POOLKB *GT 0) THEN(DO)
             CALL       PGM(DSKBENCH/POOLRUN) PARM(&RECORDS +
                          &RANDOMOPS &FORCE &CACHE &POOLKB)
             RETURN
             ENDDO
             CALL       PGM(DSKBENCH/RUNCORE) PARM(&RECORDS +
                          &RANDOMOPS &FORCE &CACHE &POOLKB &CHANNEL)
             RETURN
 BAD:        SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA('Invalid benchmark options; batch runs +
                          require a numeric record count.') MSGTYPE(*ESCAPE)
 FAIL:       DLTOVR     FILE(BGUIDE)
             MONMSG     MSGID(CPF0000)
             SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA('Benchmark did not complete. See prior +
                          messages and the worker job log if submitted.') +
                          MSGTYPE(*ESCAPE)
             ENDPGM
