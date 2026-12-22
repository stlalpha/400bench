             PGM
             DCL        VAR(&WANT) TYPE(*DEC) LEN(7 0) VALUE(1024)
             DCL        VAR(&RESET) TYPE(*CHAR) LEN(10) VALUE('*NO')
             DCL        VAR(&INFO) TYPE(*CHAR) LEN(128)
             DCL        VAR(&STARTED) TYPE(*CHAR) LEN(1)
             DCL        VAR(&CAUGHT) TYPE(*LGL) VALUE('0')
             CALL       PGM(DSKBENCH/POOLINFO) PARM(&WANT &RESET &INFO)
             MONMSG     MSGID(CPF9898) EXEC(CHGVAR &CAUGHT '1')
             IF         COND(*NOT &CAUGHT *OR &INFO *NE ' ') +
                          THEN(GOTO FAIL)
             CHGVAR     VAR(&CAUGHT) VALUE('0')
             CHGVAR     VAR(&WANT) VALUE(2048)
             CALL       PGM(DSKBENCH/POOLSTART) PARM(&WANT &STARTED)
             MONMSG     MSGID(CPF9898) EXEC(CHGVAR &CAUGHT '1')
             IF         COND(*NOT &CAUGHT *OR &STARTED *NE '0') +
                          THEN(GOTO FAIL)
             SNDPGMMSG  MSG('PASS: base-pool worker and wrong configured +
                          size rejected without starting DBPOOL.')
             RETURN
 FAIL:       SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA('Private pool rejection test failed.') +
                          MSGTYPE(*ESCAPE)
             ENDPGM
