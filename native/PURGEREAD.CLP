             PGM        PARM(&STATUS)
             DCL        VAR(&STATUS) TYPE(*CHAR) LEN(1)
             CHGVAR     VAR(&STATUS) VALUE('1')
             SETOBJACC  OBJ(QTEMP/BDATA) OBJTYPE(*FILE) POOL(*PURGE)
             MONMSG     MSGID(CPF0000) EXEC(RETURN)
             CHGVAR     VAR(&STATUS) VALUE('0')
             ENDPGM
