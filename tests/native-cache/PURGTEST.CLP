             PGM
             DCL        VAR(&STATUS) TYPE(*CHAR) LEN(1) VALUE('0')
             DCL        VAR(&CREATED) TYPE(*LGL) VALUE('0')
             MONMSG     MSGID(CPF0000) EXEC(GOTO FAIL)
             CRTDUPOBJ  OBJ(BDATA) FROMLIB(DSKBENCH) OBJTYPE(*FILE) +
                          TOLIB(QTEMP) DATA(*NO)
             CHGVAR     VAR(&CREATED) VALUE('1')
             CALL       PGM(DSKBENCH/PURGEREAD) PARM(&STATUS)
             IF         COND(&STATUS *NE '0') THEN(GOTO FAIL)
             DLTF       FILE(QTEMP/BDATA)
             CHGVAR     VAR(&CREATED) VALUE('0')
             CHGVAR     VAR(&STATUS) VALUE('0')
             CALL       PGM(DSKBENCH/PURGEREAD) PARM(&STATUS)
             IF         COND(&STATUS *NE '1') THEN(GOTO FAIL)
             SNDPGMMSG  MSG('PASS: purge succeeds; missing file fails closed.')
             RETURN
 FAIL:       IF         COND(&CREATED) THEN(DO)
             DLTF       FILE(QTEMP/BDATA)
             MONMSG     MSGID(CPF0000)
             ENDDO
             SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA('Purge regression test failed.') +
                          MSGTYPE(*ESCAPE)
             ENDPGM
