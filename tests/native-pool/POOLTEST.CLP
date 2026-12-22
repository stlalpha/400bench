             PGM
             DCL        VAR(&SIZE) TYPE(*DEC) LEN(7 0) VALUE(1024)
             DCL        VAR(&CAUGHT) TYPE(*LGL) VALUE('0')
             ALCOBJ     OBJ((DSKBENCH/DBPOOL *SBSD *EXCL)) WAIT(0)
             CHKOBJ     OBJ(DSKBENCH/DBPOOL) OBJTYPE(*JOBQ)
             CHKOBJ     OBJ(DSKBENCH/DBPOOL) OBJTYPE(*CLS)
             CALL       PGM(DSKBENCH/POOLSETUP) PARM(&SIZE)
             MONMSG     MSGID(CPF9898) EXEC(CHGVAR &CAUGHT '1')
             IF         COND(*NOT &CAUGHT) THEN(GOTO BAD)
             CHKOBJ     OBJ(DSKBENCH/DBPOOL) OBJTYPE(*JOBQ)
             CHKOBJ     OBJ(DSKBENCH/DBPOOL) OBJTYPE(*CLS)
             CHKOBJ     OBJ(DSKBENCH/DBPOOL) OBJTYPE(*SBSD)
             DLTJOBQ    JOBQ(DSKBENCH/DBPOOL)
             CHGVAR     VAR(&CAUGHT) VALUE('0')
             CALL       PGM(DSKBENCH/POOLSETUP) PARM(&SIZE)
             MONMSG     MSGID(CPF9898) EXEC(CHGVAR &CAUGHT '1')
             IF         COND(*NOT &CAUGHT) THEN(GOTO BAD)
             CHGVAR     VAR(&CAUGHT) VALUE('0')
             CHKOBJ     OBJ(DSKBENCH/DBPOOL) OBJTYPE(*JOBQ)
             MONMSG     MSGID(CPF9801) EXEC(CHGVAR &CAUGHT '1')
             IF         COND(*NOT &CAUGHT) THEN(GOTO BAD)
             CHKOBJ     OBJ(DSKBENCH/DBPOOL) OBJTYPE(*CLS)
             CHKOBJ     OBJ(DSKBENCH/DBPOOL) OBJTYPE(*SBSD)
             CRTJOBQ    JOBQ(DSKBENCH/DBPOOL) AUT(*EXCLUDE) +
                          TEXT('Disk benchmark private-pool job queue')
             DLCOBJ     OBJ((DSKBENCH/DBPOOL *SBSD *EXCL))
             SNDPGMMSG  MSG('PASS: setup collision and partial rollback.')
             RETURN
 BAD:        DLCOBJ     OBJ((DSKBENCH/DBPOOL *SBSD *EXCL))
             MONMSG     MSGID(CPF0000)
             SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA('POOLTEST failed; inspect DBPOOL objects.') +
                          MSGTYPE(*ESCAPE)
             ENDPGM
