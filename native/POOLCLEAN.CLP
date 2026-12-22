             PGM        PARM(&CHANNEL)
             DCL        VAR(&CHANNEL) TYPE(*CHAR) LEN(10)
             DCL        VAR(&STATE) TYPE(*CHAR) LEN(1)
             CHKOBJ     OBJ(DSKBENCH/&CHANNEL) OBJTYPE(*DTAARA)
             MONMSG     MSGID(CPF9801) EXEC(RETURN)
             CALL       PGM(DSKBENCH/POOLSTATE) PARM(&CHANNEL &STATE)
             IF         COND(&STATE *NE '1' *AND &STATE *NE '2') THEN(DO)
             SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA('Previous pool worker is pending, active +
                          or unknown. Check WRKSBMJOB before retrying.') +
                          MSGTYPE(*ESCAPE)
             ENDDO
             DLTF       FILE(DSKBENCH/&CHANNEL)
             MONMSG     MSGID(CPF9801)
             DLTDTAQ    DTAQ(DSKBENCH/&CHANNEL)
             MONMSG     MSGID(CPF9801)
             DLTDTAARA  DTAARA(DSKBENCH/&CHANNEL)
             ENDPGM
