     FBGuide    CF   E             WORKSTN
     D ACTION          S              1A
     D NRECS           S              7P 0
     D NOPS            S              7P 0
     D FORCE           S              5A
     D CACHE           S              7A
     D STEP            S              2P 0
     D DUR             S             15P 0
     D RATE            S             15P 0
     D POOLKB          S              7P 0
     D CHANNEL         S             10A
     D PKTXT           S              7A
     D ROWS            S             48A   DIM(7)
     D DTXT            S             15A
     D RTXT            S             15A
     D I               S              2P 0
     C     *ENTRY        PLIST
     C                   PARM                    ACTION
     C                   PARM                    NRECS
     C                   PARM                    NOPS
     C                   PARM                    FORCE
     C                   PARM                    CACHE
     C                   PARM                    STEP
     C                   PARM                    DUR
     C                   PARM                    RATE
     C                   PARM                    POOLKB
     C                   PARM                    CHANNEL
     C                   IF        ACTION = 'X'
     C                   SETON                                        LR
     C                   RETURN
     C                   ENDIF
     C                   IF        ACTION = 'S'
     C                   EVAL      URECS = 64
     C                   EVAL      UPKB = POOLKB
     C                   EVAL      UOPS = NOPS
     C                   EVAL      UFORCE = FORCE
     C                   EVAL      UCACHE = CACHE
     C                   EVAL      UERROR = *BLANKS
     C                   DOU       ACTION <> 'S'
     C                   EXFMT     SETUP
     C                   IF        *IN06
     C                   EVAL      *IN06 = *OFF
     C                   EXFMT     WORKLOAD
     C                   EVAL      *IN12 = *OFF
     C                   IF        *IN03
     C                   EVAL      ACTION = 'X'
     C                   ENDIF
     C                   ITER
     C                   ENDIF
     C                   IF        *IN03 OR *IN12
     C                   EVAL      ACTION = 'X'
     C                   ELSE
     C                   SELECT
     C                   WHEN      URECS < 1 OR URECS > 32767
     C                   EVAL      UERROR = 'Records must be 1 - 32767.'
     C                   WHEN      UOPS < 1 OR UOPS > 1000000
     C                   EVAL      UERROR =
     C                             'Random operations must be 1 - 1000000.'
     C                   WHEN      UFORCE <> '*NONE' AND UFORCE <> '*EACH'
     C                   EVAL      UERROR = 'Write policy: *NONE or *EACH.'
     C                   WHEN      UCACHE <> '*NORMAL' AND UCACHE <> '*PURGE'
     C                   EVAL      UERROR = 'Read cache: *NORMAL or *PURGE.'
     C                   WHEN      UPKB <> 0 AND
     C                             (UPKB < 1024 OR UPKB > 4096)
     C                   EVAL      UERROR =
     C                             'Worker pool: 0 or 1024 - 4096 KiB.'
     C                   OTHER
     C                   EVAL      POOLKB = UPKB
     C                   EVAL      NRECS = URECS
     C                   EVAL      NOPS = UOPS
     C                   EVAL      FORCE = UFORCE
     C                   EVAL      CACHE = UCACHE
     C                   EVAL      ACTION = 'R'
     C                   ENDSL
     C                   ENDIF
     C                   ENDDO
     C                   SETON                                        LR
     C                   RETURN
     C                   ENDIF
     C                   IF        STEP = 0
     C                   DO        7             I
     C                   EVAL      ROWS(I) = 'Waiting'
     C                   ENDDO
     C                   EVAL      PBAR = *BLANKS
     C                   EVAL      PSTAGE =
     C                             'Preparing files and measuring ' +
     C                             'idle disk activity'
     C                   ENDIF
     C                   IF        ACTION = 'P' AND STEP >= 1 AND STEP <= 6
     C                   EVAL      ROWS(STEP) = 'Running...'
     C                   EVAL      PSTAGE = 'Running workload and data checks'
     C                   ENDIF
     C                   IF        ACTION = 'D' AND STEP >= 1 AND STEP <= 5
     C                   MOVE      DUR           DTXT
     C                   MOVE      RATE          RTXT
     C                   EXSR      ZEROS
     C                   EVAL      ROWS(STEP) = 'Done ' +
     C                             %SUBST(DTXT:7:6) + '.' +
     C                             %SUBST(DTXT:13:3) + ' s  ' +
     C                             %SUBST(RTXT:4:9) + '.' +
     C                             %SUBST(RTXT:13:3) + ' ops/s'
     C                   EVAL      %SUBST(PBAR:STEP * 4 - 3:4) = '####'
     C                   ENDIF
     C                   IF        STEP = 7
     C                   EVAL      ROWS(6) = 'Passed'
     C                   EVAL      PBAR = '########################'
     C                   EVAL      PSTAGE =
     C                             'Data verified. Capturing disk activity ' +
     C                             'and saving report'
     C                   ENDIF
     C                   IF        STEP = 8
     C                   EVAL      ROWS(7) = 'Running 25,000 iterations...'
     C                   EVAL      PSTAGE = 'Dhrystone CPU test; disk ' +
     C                             'measurement is complete'
     C                   ENDIF
     C                   IF        STEP = 9
     C                   EVAL      ROWS(7) = 'Finished; score on result card'
     C                   EVAL      PBAR = '############################'
     C                   EVAL      PSTAGE = 'Saving CPU and disk results'
     C                   ENDIF
     C                   IF        STEP = 10
     C                   EVAL      PSTAGE = 'Starting disk counters, then ' +
     C                             'measuring the 10-second idle reference'
     C                   ENDIF
     C                   IF        STEP = 11
     C                   EVAL      PSTAGE = 'Saving idle disk statistics ' +
     C                             'and preparing workload'
     C                   ENDIF
     C                   MOVE      NRECS         PRECS
     C                   MOVE      NOPS          POPS
     C                   EVAL      PFORCE = FORCE
     C                   EVAL      PCACHE = CACHE
     C                   EVAL      P1 = ROWS(1)
     C                   EVAL      P2 = ROWS(2)
     C                   EVAL      P3 = ROWS(3)
     C                   EVAL      P4 = ROWS(4)
     C                   EVAL      P5 = ROWS(5)
     C                   EVAL      P6 = ROWS(6)
     C                   EVAL      P7 = ROWS(7)
     C                   EVAL      PENV = 'Current job'
     C                   EVAL      PHELP1 =
     C                             'To cancel: System Request, then 2.'
     C                   EVAL      PHELP2 =
     C                             'Verified results and saved report follow.'
     C                   IF        POOLKB > 0
     C                   MOVE      POOLKB        PKTXT
     C                   EVAL      PENV = 'Private pool ' + PKTXT + ' KiB'
     C                   EVAL      PHELP1 =
     C                             'SysReq leaves monitor; worker continues.'
     C                   EVAL      PHELP2 = 'Worker ' + CHANNEL +
     C                             ': use WRKSBMJOB to cancel the worker.'
     C                   ENDIF
     C                   WRITE     PROGRESS
     C                   RETURN
     C     ZEROS         BEGSR
     C                   DO        11            I
     C                   IF        %SUBST(DTXT:I:1) <> '0'
     C                   LEAVE
     C                   ENDIF
     C                   EVAL      %SUBST(DTXT:I:1) = ' '
     C                   ENDDO
     C                   DO        11            I
     C                   IF        %SUBST(RTXT:I:1) <> '0'
     C                   LEAVE
     C                   ENDIF
     C                   EVAL      %SUBST(RTXT:I:1) = ' '
     C                   ENDDO
     C                   ENDSR
