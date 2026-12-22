     FBREPORT   O  A E             DISK
     FBRESULT   O  A E             DISK
     D RUNID           S             17A
     D NRECS           S              7P 0
     D WANT            S              7P 0
     D IDLE            S            128A
     D ACTIVE          S            128A
     D RAW             S            128A   DIM(2)
     D LABEL           S              8A
     D WTXT            S              7A
     D KTXT            S              7A
     D DATAKB          S              7P 0
     D VAL             S             15P 0
     D TXT             S             15A
     D SMALL           S             10A
     D FMT             S             16A
     D RATIO           S             16A
     D DF              S             16A
     D DP              S             16A
     D NF              S             16A
     D NP              S             16A
     D N               S              2P 0
     D I               S              2P 0
     C     *ENTRY        PLIST
     C                   PARM                    RUNID
     C                   PARM                    NRECS
     C                   PARM                    WANT
     C                   PARM                    IDLE
     C                   PARM                    ACTIVE
     C                   MOVE      WANT          WTXT
     C                   EVAL      DATAKB = NRECS * 4
     C                   MOVE      DATAKB        KTXT
     C                   EVAL      VAL = DATAKB * 1000 / WANT
     C                   EXSR      FORMAT3
     C                   EVAL      RATIO = FMT
     C                   EVAL      BTEXT = ' '
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT = 'EXECUTION: VERIFIED PRIVATE POOL'
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT = 'Subsystem: DSKBENCH/DBPOOL; ' +
     C                             'one worker, routing pool 2.'
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT = 'Requested KiB: ' + WTXT +
     C                             '  Actual KiB: ' + %SUBST(ACTIVE:8:7)
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT = 'System pool: ' +
     C                             %SUBST(ACTIVE:1:7) + '  Activity: ' +
     C                             %SUBST(ACTIVE:22:7) + '  Paging: ' +
     C                             %SUBST(ACTIVE:73:10)
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT = 'Priority: ' +
     C                             %SUBST(ACTIVE:29:7) + '  Time slice ms: ' +
     C                             %SUBST(ACTIVE:36:7)
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT = 'Dataset KiB: ' + KTXT +
     C                             '  Dataset/pool ratio: ' + RATIO + 'x'
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT = 'Pool budget also holds code ' +
     C                             'and system data; ratio uses total KiB.'
     C                   WRITE     REPORTREC
     C                   EVAL      LINE = 'pool,run,requested_kib,' +
     C                             'actual_kib,system_pool,activity,' +
     C                             'priority,timeslice_ms,paging,dataset_kib'
     C                   WRITE     RESULTREC
     C                   EVAL      LINE = 'pool,' + RUNID + ',' + WTXT +
     C                             ',' + %SUBST(ACTIVE:8:7) + ',' +
     C                             %SUBST(ACTIVE:1:7) + ',' +
     C                             %SUBST(ACTIVE:22:7) + ',' +
     C                             %SUBST(ACTIVE:29:7) + ',' +
     C                             %SUBST(ACTIVE:36:7) + ',' +
     C                             %SUBST(ACTIVE:73:10) + ',' + KTXT
     C                   WRITE     RESULTREC
     C                   EVAL      LINE = 'poolstats,run,interval,' +
     C                             'elapsed_hhmmss,db_faults_0.1_s,' +
     C                             'db_pages_0.1_s,nondb_faults_0.1_s,' +
     C                             'nondb_pages_0.1_s'
     C                   WRITE     RESULTREC
     C                   EVAL      RAW(1) = IDLE
     C                   EVAL      RAW(2) = ACTIVE
     C                   DO        2             N
     C                   EVAL      LABEL = 'IDLE'
     C                   IF        N = 2
     C                   EVAL      LABEL = 'WORKLOAD'
     C                   ENDIF
     C                   EVAL      LINE = 'poolstats,' + RUNID + ',' +
     C                             LABEL + ',' + %SUBST(RAW(N):83:6) +
     C                             ',' + %SUBST(RAW(N):89:10) + ',' +
     C                             %SUBST(RAW(N):99:10) + ',' +
     C                             %SUBST(RAW(N):109:10) + ',' +
     C                             %SUBST(RAW(N):119:10)
     C                   WRITE     RESULTREC
     C                   EVAL      SMALL = %SUBST(RAW(N):89:10)
     C                   MOVE      SMALL         VAL
     C                   EXSR      FORMAT1
     C                   EVAL      DF = FMT
     C                   EVAL      SMALL = %SUBST(RAW(N):99:10)
     C                   MOVE      SMALL         VAL
     C                   EXSR      FORMAT1
     C                   EVAL      DP = FMT
     C                   EVAL      SMALL = %SUBST(RAW(N):109:10)
     C                   MOVE      SMALL         VAL
     C                   EXSR      FORMAT1
     C                   EVAL      NF = FMT
     C                   EVAL      SMALL = %SUBST(RAW(N):119:10)
     C                   MOVE      SMALL         VAL
     C                   EXSR      FORMAT1
     C                   EVAL      NP = FMT
     C                   EVAL      BTEXT = LABEL + ' pool interval ' +
     C                             '(HHMMSS): ' + %SUBST(RAW(N):83:6)
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT = 'DB faults/s: ' + DF +
     C                             '  DB pages/s: ' + DP
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT = 'Non-DB faults/s: ' + NF +
     C                             '  Non-DB pages/s: ' + NP
     C                   WRITE     REPORTREC
     C                   ENDDO
     C                   EVAL      BTEXT = 'Paging rates include worker ' +
     C                             'code and verification; rounded by OS.'
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT = 'Pool identity/size/policy ' +
     C                             'checked at phase boundaries.'
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT = 'Private RAM allocation does ' +
     C                             'not isolate physical disks or CPU.'
     C                   WRITE     REPORTREC
     C                   SETON                                        LR
     C                   RETURN
     C     FORMAT1       BEGSR
     C                   MOVE      VAL           TXT
     C                   DO        13            I
     C                   IF        %SUBST(TXT:I:1) <> '0'
     C                   LEAVE
     C                   ENDIF
     C                   EVAL      %SUBST(TXT:I:1) = ' '
     C                   ENDDO
     C                   EVAL      FMT = %SUBST(TXT:1:14) + '.' +
     C                             %SUBST(TXT:15:1)
     C                   ENDSR
     C     FORMAT3       BEGSR
     C                   MOVE      VAL           TXT
     C                   DO        11            I
     C                   IF        %SUBST(TXT:I:1) <> '0'
     C                   LEAVE
     C                   ENDIF
     C                   EVAL      %SUBST(TXT:I:1) = ' '
     C                   ENDDO
     C                   EVAL      FMT = %SUBST(TXT:1:12) + '.' +
     C                             %SUBST(TXT:13:3)
     C                   ENDSR
