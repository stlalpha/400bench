             PGM
             DCL        VAR(&WHY) TYPE(*CHAR) LEN(256)
             DCL        VAR(&SIZE) TYPE(*DEC) LEN(7 0) VALUE(1024)
             DCL        VAR(&STARTED) TYPE(*CHAR) LEN(1) VALUE('0')
             DCL        VAR(&BEFORE) TYPE(*DEC) LEN(10 0)
             DCL        VAR(&AFTER) TYPE(*DEC) LEN(10 0)
             DCL        VAR(&TRIES) TYPE(*DEC) LEN(3 0) VALUE(0)
             MONMSG     MSGID(CPF0000) EXEC(GOTO FAIL)
             CALL       PGM(DSKBENCH/POOLSTART) PARM(&SIZE &STARTED)
             RTVMBRD    FILE(DSKBENCH/BPOOL) NBRCURRCD(&BEFORE)
             SBMJOB     CMD(CALL PGM(DSKBENCH/POOLPROBE) +
                          PARM(X'0001024F')) JOB(PPOOLCHK) +
                          JOBQ(DSKBENCH/DBPOOL) +
                          INLLIBL(DSKBENCH QGPL QTEMP) +
                          LOG(4 00 *NOLIST)
 WAIT:       RTVMBRD    FILE(DSKBENCH/BPOOL) NBRCURRCD(&AFTER)
             IF         COND(&AFTER *GT &BEFORE) THEN(GOTO DONE)
             CHGVAR     VAR(&TRIES) VALUE(&TRIES + 1)
             IF         COND(&TRIES *GE 120) THEN(GOTO FAIL)
             DLYJOB     DLY(1)
             GOTO       WAIT
 DONE:       CHGVAR     VAR(&TRIES) VALUE(0)
             CALL       PGM(DSKBENCH/POOLSTOP) PARM(&STARTED)
             RETURN
 FAIL:       RCVMSG     MSGTYPE(*EXCP) MSGDTA(&WHY) RMV(*NO)
             MONMSG     MSGID(CPF0000)
             CALL       PGM(DSKBENCH/POOLSTOP) PARM(&STARTED)
             MONMSG     MSGID(CPF0000)
             SNDPGMMSG  MSGID(CPF9898) MSGF(QCPFMSG) +
                          MSGDTA(&WHY) MSGTYPE(*ESCAPE)
             ENDPGM
