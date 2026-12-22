             PGM        PARM(&POOLKB)
             DCL        VAR(&POOLKB) TYPE(*DEC) LEN(7 0)
             DCL        VAR(&JQMADE) TYPE(*LGL) VALUE('0')
             DCL        VAR(&CLSMADE) TYPE(*LGL) VALUE('0')
             DCL        VAR(&SBSMADE) TYPE(*LGL) VALUE('0')
             MONMSG     MSGID(CPF0000) EXEC(GOTO FAIL)
             IF         COND(&POOLKB *LT 1024 *OR +
                          &POOLKB *GT 4096) THEN(DO)
             SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA('POOLKB must be 1024 through 4096 KiB.') +
                          MSGTYPE(*ESCAPE)
             ENDDO
             CRTJOBQ    JOBQ(DSKBENCH/DBPOOL) AUT(*EXCLUDE) +
                          TEXT('Disk benchmark private-pool job queue')
             CHGVAR     VAR(&JQMADE) VALUE('1')
             CRTCLS     CLS(DSKBENCH/DBPOOL) RUNPTY(50) TIMESLICE(2000) +
                          AUT(*EXCLUDE) TEXT('Disk benchmark worker class')
             CHGVAR     VAR(&CLSMADE) VALUE('1')
             CRTSBSD    SBSD(DSKBENCH/DBPOOL) +
                          POOLS((1 *BASE) (2 &POOLKB 1)) MAXJOBS(1) +
                          AUT(*EXCLUDE) +
                          TEXT('Disk benchmark fixed private worker pool')
             CHGVAR     VAR(&SBSMADE) VALUE('1')
             ADDJOBQE   SBSD(DSKBENCH/DBPOOL) JOBQ(DSKBENCH/DBPOOL) +
                          MAXACT(1) SEQNBR(10)
             ADDRTGE    SBSD(DSKBENCH/DBPOOL) SEQNBR(9999) +
                          CMPVAL(*ANY) PGM(QSYS/QCMD) +
                          CLS(DSKBENCH/DBPOOL) MAXACT(1) POOLID(2)
             SNDPGMMSG  MSG('DBPOOL definitions created. Subsystem not +
                          started; verify available memory before use.')
             RETURN
 FAIL:       IF         COND(&SBSMADE) THEN(DO)
             DLTSBSD    SBSD(DSKBENCH/DBPOOL)
             MONMSG     MSGID(CPF0000)
             ENDDO
             IF         COND(&CLSMADE) THEN(DO)
             DLTCLS     CLS(DSKBENCH/DBPOOL)
             MONMSG     MSGID(CPF0000)
             ENDDO
             IF         COND(&JQMADE) THEN(DO)
             DLTJOBQ    JOBQ(DSKBENCH/DBPOOL)
             MONMSG     MSGID(CPF0000)
             ENDDO
             SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA('Private-pool setup failed. See prior +
                          messages. Existing objects are not replaced; +
                          check for incomplete setup before retrying.') +
                          MSGTYPE(*ESCAPE)
             ENDPGM
