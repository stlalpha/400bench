     FBDATA     UF A E             DISK    USROPN
     FBREAD     IF   E             DISK    USROPN
     F                                     RENAME(DISKREC:READREC)
     FBRESULT   O  A E             DISK
     FBREPORT   O  A E             DISK
     D NRECS           S              7P 0
     D NOPS            S              7P 0
     D FORCE           S              5A
     D CACHE           S              7A
     D PSTAT           S              1A
     D PURGPGM         S             21A
     D                                     INZ('DSKBENCH/PURGEREAD')
     D POOLKB          S              7P 0
     D CHANNEL         S             10A
     D JOBTYPE         S              1A
     D UIACT           S              1A
     D UISTEP          S              2P 0
     D UIPGM           S             21A   INZ('DSKBENCH/PULSE')
     D STATUS          S              1A
     D IDX             S              7P 0
     D RRN             S              7P 0
     D COUNT           S              7P 0
     D SEED            S             10P 0 INZ(1)
     D WORK            S             15P 0
     D QUOT            S             15P 0
     D REMAIN          S             10P 0
     D LIMIT           S             10P 0
     D SEEN            S              1A   DIM(32767) INZ('N')
     D PHASE           S              8A
     D RUNID           S             17A
     D LILIAN          S              9B 0
     D SECONDS         S              8A
     D GREGOR          DS
     D   GDAT                         8A
     D   GHOUR                        2A
     D   GMIN                         2A
     D   GSEC                         2A
     D   GMILLI                       3A
     D HH              S              2P 0
     D MM              S              2P 0
     D SS              S              2P 0
     D MS              S              3P 0
     D TICKS           S             15P 0
     D STARTMS         S             15P 0
     D ELAPSE          S             15P 0
     D IOPS            S             15P 0
     D MIBPS           S             15P 0
     D CTXT            S              7A
     D MSTXT           S             15A
     D IOPTXT          S             15A
     D MBTXT           S             15A
     D RECBYTES        S              4A
     D RPTN            S              2P 0
     D RI              S              2P 0
     D BI              S              2P 0
     D BARS            S              2P 0
     D MAXRATE         S             15P 0
     D TDUR            S             15P 0 DIM(5)
     D TRATE           S             15P 0 DIM(5)
     D TMB             S             15P 0 DIM(5)
     D TPHASE          S              8A   DIM(5)
     D FMTVAL          S             15P 0
     D FMTTXT          S             15A
     D FMTSTR          S             16A
     D DSTR            S             16A
     D RSTR            S             16A
     D MSTR            S             16A
     D BAR             S             32A
     C     *ENTRY        PLIST
     C                   PARM                    NRECS
     C                   PARM                    NOPS
     C                   PARM                    FORCE
     C                   PARM                    STATUS
     C                   PARM                    CACHE
     C                   PARM                    JOBTYPE
     C                   PARM                    POOLKB
     C                   PARM                    CHANNEL
     C                   PARM                    RUNID
     C                   EVAL      STATUS = '1'
     C                   EVAL      RPTN = 0
     C                   IF        NRECS < 1 OR NRECS > 32767 OR
     C                             NOPS < 1 OR NOPS > 1000000
     C                   SETON                                        LR
     C                   RETURN
     C                   ENDIF
     C                   DO        NRECS         IDX
     C                   EVAL      SEEN(IDX) = 'N'
     C                   ENDDO
     C                   EXSR      CLOCK
     C                   EVAL      RUNID = GREGOR
     C                   EVAL      LINE = 'run,phase,operations,' +
     C                             'record_bytes,elapsed_ms,logical_ops_s,' +
     C                             'mib_s,force,read_cache'
     C                   WRITE     RESULTREC
     C* Rejection limit for unbiased random relative-record numbers.
     C     2147483646    DIV       NRECS         QUOT
     C                   MVR                     REMAIN
     C                   EVAL      LIMIT = 2147483646 - REMAIN
     C                   EVAL      UISTEP = 1
     C                   EVAL      UIACT = 'P'
     C                   EXSR      SHOWUI
     C* CPU-only baseline exposes random-number/loop overhead.
     C                   EVAL      SEED = 1
     C                   EXSR      START
     C                   DO        NOPS          IDX
     C                   EXSR      RANDOM
     C                   ENDDO
     C                   EVAL      COUNT = NOPS
     C                   EVAL      PHASE = 'RNGBASE'
     C                   EXSR      REPORT
     C                   EVAL      UISTEP = 2
     C                   EVAL      UIACT = 'P'
     C                   EXSR      SHOWUI
     C* Sequential creation includes record allocation and close time.
     C                   OPEN      BDATA
     C                   EXSR      START
     C                   DO        NRECS         IDX
     C                   EVAL      RECID = IDX
     C                   EVAL      PAYLOAD = *ALL'0123456789ABCDEF'
     C                   WRITE     DISKREC
     C                   ENDDO
     C                   CLOSE     BDATA
     C                   EVAL      COUNT = NRECS
     C                   EVAL      PHASE = 'SEQWRITE'
     C                   EXSR      REPORT
     C                   EVAL      UISTEP = 3
     C                   EVAL      UIACT = 'P'
     C                   EXSR      SHOWUI
     C* Purge only our closed scratch object, outside phase timing.
     C                   EXSR      PREPREAD
     C                   IF        PSTAT <> '0'
     C                   EXSR      BADRUN
     C                   RETURN
     C                   ENDIF
     C* Read-only opens avoid update locks in read measurements.
     C                   OPEN      BREAD
     C                   EXSR      START
     C                   DO        NRECS         IDX
     C                   READ      BREAD                                  90
     C                   IF        *IN90 OR RECID <> IDX
     C                   CLOSE     BREAD
     C                   EXSR      BADRUN
     C                   RETURN
     C                   ENDIF
     C                   ENDDO
     C                   CLOSE     BREAD
     C                   EVAL      COUNT = NRECS
     C                   EVAL      PHASE = 'SEQREAD'
     C                   EXSR      REPORT
     C                   EVAL      UISTEP = 4
     C                   EVAL      UIACT = 'P'
     C                   EXSR      SHOWUI
     C                   EXSR      PREPREAD
     C                   IF        PSTAT <> '0'
     C                   EXSR      BADRUN
     C                   RETURN
     C                   ENDIF
     C                   OPEN      BREAD
     C                   EVAL      SEED = 1
     C                   EXSR      START
     C                   DO        NOPS          IDX
     C                   EXSR      RANDOM
     C     RRN           CHAIN     BREAD                              90
     C                   IF        *IN90 OR RECID <> RRN
     C                   CLOSE     BREAD
     C                   EXSR      BADRUN
     C                   RETURN
     C                   ENDIF
     C                   ENDDO
     C                   CLOSE     BREAD
     C                   EVAL      COUNT = NOPS
     C                   EVAL      PHASE = 'RANDREAD'
     C                   EXSR      REPORT
     C                   EVAL      UISTEP = 5
     C                   EVAL      UIACT = 'P'
     C                   EXSR      SHOWUI
     C* One random update means one CHAIN plus one UPDATE transaction.
     C                   OPEN      BDATA
     C                   EVAL      SEED = 1
     C                   EXSR      START
     C                   DO        NOPS          IDX
     C                   EXSR      RANDOM
     C     RRN           CHAIN     BDATA                              90
     C                   IF        *IN90 OR RECID <> RRN
     C                   CLOSE     BDATA
     C                   EXSR      BADRUN
     C                   RETURN
     C                   ENDIF
     C                   EVAL      PAYLOAD = *ALL'89ABCDEF01234567'
     C                   UPDATE    DISKREC
     C                   EVAL      SEEN(RRN) = 'Y'
     C                   ENDDO
     C                   CLOSE     BDATA
     C                   EVAL      COUNT = NOPS
     C                   EVAL      PHASE = 'RANDUPDT'
     C                   EXSR      REPORT
     C                   EVAL      UISTEP = 6
     C                   EVAL      UIACT = 'P'
     C                   EXSR      SHOWUI
     C* Full data validation is separate from measured read throughput.
     C                   OPEN      BREAD
     C                   DO        NRECS         IDX
     C                   READ      BREAD                                  90
     C                   IF        *IN90 OR RECID <> IDX
     C                   CLOSE     BREAD
     C                   EXSR      BADRUN
     C                   RETURN
     C                   ENDIF
     C                   IF        SEEN(IDX) = 'Y'
     C                   IF        PAYLOAD <> *ALL'89ABCDEF01234567'
     C                   CLOSE     BREAD
     C                   EXSR      BADRUN
     C                   RETURN
     C                   ENDIF
     C                   ELSE
     C                   IF        PAYLOAD <> *ALL'0123456789ABCDEF'
     C                   CLOSE     BREAD
     C                   EXSR      BADRUN
     C                   RETURN
     C                   ENDIF
     C                   ENDIF
     C                   ENDDO
     C                   READ      BREAD                                  90
     C                   CLOSE     BREAD
     C                   IF        NOT *IN90
     C                   EXSR      BADRUN
     C                   RETURN
     C                   ENDIF
     C                   EVAL      UIACT = 'V'
     C                   EXSR      SHOWUI
     C                   MOVE      NRECS         CTXT
     C                   EXSR      GRAPH
     C                   EVAL      LINE = RUNID + ',VERIFIED,' +
     C                             CTXT + ',4096,,,,' + FORCE + ',' + CACHE
     C                   WRITE     RESULTREC
     C                   EVAL      STATUS = '0'
     C                   SETON                                        LR
     C                   RETURN
     C     START         BEGSR
     C                   EXSR      CLOCK
     C                   EVAL      STARTMS = TICKS
     C                   ENDSR
     C     REPORT        BEGSR
     C                   EXSR      CLOCK
     C                   EVAL      ELAPSE = TICKS - STARTMS
     C                   IF        ELAPSE < 0
     C                   EXSR      BADRUN
     C                   RETURN
     C                   ENDIF
     C                   EVAL      IOPS = 0
     C                   EVAL      MIBPS = 0
     C                   IF        ELAPSE > 0
     C                   EVAL      IOPS = COUNT * 1000000 / ELAPSE
     C                   EVAL      MIBPS = IOPS / 256
     C                   ENDIF
     C                   EVAL      RECBYTES = '4096'
     C                   IF        PHASE = 'RNGBASE'
     C                   EVAL      RECBYTES = '0000'
     C                   EVAL      MIBPS = 0
     C                   ENDIF
     C                   MOVE      COUNT         CTXT
     C                   MOVE      ELAPSE        MSTXT
     C                   MOVE      IOPS          IOPTXT
     C                   MOVE      MIBPS         MBTXT
     C                   EVAL      LINE = RUNID + ',' + PHASE + ',' +
     C                             CTXT + ',' + RECBYTES + ',' +
     C                             MSTXT + ',' +
     C                             %SUBST(IOPTXT:1:12) + '.' +
     C                             %SUBST(IOPTXT:13:3) + ',' +
     C                             %SUBST(MBTXT:1:12) + '.' +
     C                             %SUBST(MBTXT:13:3) + ',' + FORCE +
     C                             ',' + CACHE
     C                   WRITE     RESULTREC
     C                   EVAL      RPTN = RPTN + 1
     C                   EVAL      TDUR(RPTN) = ELAPSE
     C                   EVAL      TRATE(RPTN) = IOPS
     C                   EVAL      TMB(RPTN) = MIBPS
     C                   EVAL      TPHASE(RPTN) = PHASE
     C                   EVAL      UIACT = 'D'
     C                   EXSR      SHOWUI
     C                   ENDSR
     C     GRAPH         BEGSR
     C                   EVAL      BTEXT = 'AS/400 SYNTHETIC DISK I/O'
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT = 'Run: ' + RUNID +
     C                             '   Force-write mode: ' + FORCE +
     C                             '   Read cache: ' + CACHE
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT = '4096-byte records: ' + CTXT
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT =
     C                             'PASS: record count, IDs and final contents'
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT =
     C                             'Workload          Seconds    Logical ops/s'
     C                   WRITE     REPORTREC
     C                   EVAL      MAXRATE = 0
     C     2             DO        5             RI
     C                   IF        TRATE(RI) > MAXRATE
     C                   EVAL      MAXRATE = TRATE(RI)
     C                   ENDIF
     C                   ENDDO
     C     2             DO        5             RI
     C                   EVAL      FMTVAL = TDUR(RI)
     C                   EXSR      FORMAT
     C                   EVAL      DSTR = FMTSTR
     C                   EVAL      FMTVAL = TRATE(RI)
     C                   EXSR      FORMAT
     C                   EVAL      RSTR = FMTSTR
     C                   EVAL      FMTVAL = TMB(RI)
     C                   EXSR      FORMAT
     C                   EVAL      MSTR = FMTSTR
     C                   EVAL      BTEXT = TPHASE(RI) + ' ' + DSTR +
     C                             's ' + RSTR + '/s ' + MSTR + ' MiB/s'
     C                   WRITE     REPORTREC
     C                   EVAL      BAR = *BLANKS
     C                   EVAL      BARS = 0
     C                   IF        MAXRATE > 0
     C                   EVAL      BARS = TRATE(RI) * 32 / MAXRATE
     C                   ENDIF
     C                   IF        BARS > 0
     C                   EVAL      %SUBST(BAR:1:BARS) = *ALL'='
     C                   ENDIF
     C                   EVAL      BTEXT = '         |' + BAR + '|'
     C                   WRITE     REPORTREC
     C                   ENDDO
     C                   EVAL      FMTVAL = TDUR(1)
     C                   EXSR      FORMAT
     C                   EVAL      DSTR = FMTSTR
     C                   EVAL      FMTVAL = TRATE(1)
     C                   EXSR      FORMAT
     C                   EVAL      BTEXT = 'CPU/RNG baseline: ' + DSTR +
     C                             's ' + FMTSTR + ' loops/s (no disk)'
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT =
     C                             'Bars are relative logical throughput.'
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT =
     C                             'RANDUPDT = CHAIN + UPDATE; reads cached?'
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT =
     C                             'Disk interval includes preparation ' +
     C                             'and screen updates.'
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT =
     C                             'Short runs check operation; ' +
     C                             'use longer runs to measure speed.'
     C                   WRITE     REPORTREC
     C                   ENDSR
     C     PREPREAD      BEGSR
     C                   EVAL      PSTAT = '0'
     C                   IF        CACHE = '*PURGE'
     C                   EVAL      PSTAT = '1'
     C                   CALL      PURGPGM
     C                   PARM                    PSTAT
     C                   ENDIF
     C                   ENDSR
     C     FORMAT        BEGSR
     C                   MOVE      FMTVAL        FMTTXT
     C                   DO        11            BI
     C                   IF        %SUBST(FMTTXT:BI:1) <> '0'
     C                   LEAVE
     C                   ENDIF
     C                   EVAL      %SUBST(FMTTXT:BI:1) = ' '
     C                   ENDDO
     C                   EVAL      FMTSTR = %SUBST(FMTTXT:1:12) +
     C                             '.' + %SUBST(FMTTXT:13:3)
     C                   ENDSR
     C     CLOCK         BEGSR
     C                   CALLB     'CEELOCT'
     C                   PARM                    LILIAN
     C                   PARM                    SECONDS
     C                   PARM                    GREGOR
     C                   MOVE      GHOUR         HH
     C                   MOVE      GMIN          MM
     C                   MOVE      GSEC          SS
     C                   MOVE      GMILLI        MS
     C                   EVAL      TICKS = LILIAN * 86400000 +
     C                             HH * 3600000 + MM * 60000 +
     C                             SS * 1000 + MS
     C                   ENDSR
     C     RANDOM        BEGSR
     C                   DOU       WORK < LIMIT
     C                   EVAL      WORK = SEED * 16807
     C     WORK          DIV       2147483647    QUOT
     C                   MVR                     SEED
     C                   EVAL      WORK = SEED - 1
     C                   IF        WORK < LIMIT
     C                   LEAVE
     C                   ENDIF
     C                   ENDDO
     C     WORK          DIV       NRECS         QUOT
     C                   MVR                     REMAIN
     C                   EVAL      RRN = REMAIN + 1
     C                   ENDSR
     C     BADRUN        BEGSR
     C                   EVAL      LINE = RUNID + ',FAILED'
     C                   WRITE     RESULTREC
     C                   EVAL      STATUS = '1'
     C                   SETON                                        LR
     C                   ENDSR
     C     SHOWUI        BEGSR
     C                   IF        JOBTYPE = '1' OR CHANNEL <> *BLANKS
     C                   CALL      UIPGM
     C                   PARM                    UIACT
     C                   PARM                    NRECS
     C                   PARM                    NOPS
     C                   PARM                    FORCE
     C                   PARM                    CACHE
     C                   PARM                    UISTEP
     C                   PARM                    ELAPSE
     C                   PARM                    IOPS
     C                   PARM                    POOLKB
     C                   PARM                    CHANNEL
     C                   ENDIF
     C                   ENDSR
