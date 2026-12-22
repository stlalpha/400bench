     FBREPORT   IF   E             DISK
     FBIDLE     IF   E             DISK
     FBDISK     IF   E             DISK
     FBRPRINT   O    E             PRINTER OFLIND(*IN99)
     D RAW             S            132A
     D NUMTXT          S             16A
     D DIGITS          S             10A   INZ('0123456789')
     D CH              S              1A
     D VALUE           S             15P 0
     D N               S              5P 0
     D J               S              5P 0
     D GOOD            S              1A
     D VALID           S              1A
     D HEADER          S              1A
     D SECS            S              9P 0
     D PART            S              9P 0
     D EST             S             15P 0
     D ESTTXT          S             15A
     D ROWS            S              5P 0
     D ROWTXT          S              5A
     D BUSY            S              3P 0
     D BARS            S              3P 0
     C                   READ      BREPORT                                90
     C                   DOW       NOT *IN90
     C                   EVAL      PTEXT = BTEXT
     C                   EXSR      PUTLINE
     C                   READ      BREPORT                                90
     C                   ENDDO
     C                   EVAL      PTEXT = ' '
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'HOW THE TEST WORKS'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'One worker uses a new QTEMP file' +
     C                             ' of 4096-byte records (256 = 1 ' +
     C                             'MiB).'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'Records sets file size. Random ' +
     C                             'operations sets the count for ' +
     C                             'EACH random phase.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'Phases run in this order, one ' +
     C                             'operation at a time:'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = '1. CPU baseline: generate record' +
     C                             ' numbers without file I/O.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = '2. Sequential write: fill the ' +
     C                             'file with numbered records and a' +
     C                             ' fixed pattern.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = '3. Sequential read: read every ' +
     C                             'record in file order and check ' +
     C                             'its ID.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = '4. Random read: fetch records by' +
     C                             ' relative record number and ' +
     C                             'check their IDs.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = '5. Random update: fetch a ' +
     C                             'record, replace its contents, ' +
     C                             'then write it back.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'Random reads and updates start ' +
     C                             'with the same seed (1); records ' +
     C                             'can repeat.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'One random update counts as one ' +
     C                             'operation: one CHAIN plus one ' +
     C                             'UPDATE.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'File I/O timing starts after ' +
     C                             'open and includes close, RNG and ' +
     C                             'record-ID checks.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'File creation writes include ' +
     C                             'record allocation. Purging and ' +
     C                             'UI are not timed.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'The CPU baseline is reported ' +
     C                             'separately; it is not subtracted' +
     C                             ' from I/O times.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'After timing, a full scan checks' +
     C                             ' record count, IDs and expected ' +
     C                             'contents.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'Ops/s and MiB/s describe logical' +
     C                             ' work, not physical disk ' +
     C                             'requests or traffic.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'Update MiB/s counts bytes ' +
     C                             'updated, not the combined bytes ' +
     C                             'read and written.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'Disk snapshots include other ' +
     C                             'jobs, preparation, verification ' +
     C                             'and reporting.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = ' '
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'PHYSICAL DISK ACTIVITY - all' +
     C                              ' jobs, ' +
     C                              'not benchmark-only'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'Rates are requests/second. ~' +
     C                              'Request' +
     C                              's = I/O rate x elapsed seconds.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'Rounded rates give estimates' +
     C                              ', not e' +
     C                              'xact counts. Cached I/O may not rea' +
     C                              'ch disk.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'Repeated units are mirror me' +
     C                              'mbers; ' +
     C                              'row numbers are report order, not I' +
     C                              'Ds.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'Idle reference includes moni' +
     C                              'toring ' +
     C                              'overhead; do not subtract it as exa' +
     C                              'ct work.'
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = ' '
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'IDLE REFERENCE (10-second wa' +
     C                              'it plus' +
     C                              ' collection overhead)'
     C                   EXSR      PUTLINE
     C                   EXSR      INIT
     C                   READ      BIDLE                                  90
     C                   DOW       NOT *IN90
     C                   EVAL      RAW = ITEXT
     C                   EXSR      ROW
     C                   READ      BIDLE                                  90
     C                   ENDDO
     C                   IF        ROWS = 0 OR VALID <> 'Y'
     C                   EVAL      PTEXT = 'Disk summary unavailable/inc' +
     C                              'omplete' +
     C                              ': inspect the raw snapshot above.'
     C                   EXSR      PUTLINE
     C                   ENDIF
     C                   EVAL      PTEXT = ' '
     C                   EXSR      PUTLINE
     C                   EVAL      PTEXT = 'BENCHMARK WINDOW (all phases' +
     C                              ', verif' +
     C                              'ication and collection overhead)'
     C                   EXSR      PUTLINE
     C                   EXSR      INIT
     C                   READ      BDISK                                  90
     C                   DOW       NOT *IN90
     C                   EVAL      RAW = DTEXT
     C                   EXSR      ROW
     C                   READ      BDISK                                  90
     C                   ENDDO
     C                   IF        ROWS = 0 OR VALID <> 'Y'
     C                   EVAL      PTEXT = 'Disk summary unavailable/inc' +
     C                              'omplete' +
     C                              ': inspect the raw snapshot above.'
     C                   EXSR      PUTLINE
     C                   ENDIF
     C                   EVAL      PTEXT = 'END OF REPORT - ' +
     C                              'disk snapshots processed.'
     C                   EXSR      PUTLINE
     C                   SETON                                        LR
     C                   RETURN
     C     INIT          BEGSR
     C                   EVAL      VALID = 'N'
     C                   EVAL      HEADER = 'N'
     C                   EVAL      ROWS = 0
     C                   EVAL      SECS = 0
     C                   ENDSR
     C     ROW           BEGSR
     C                   IF        %SUBST(RAW:2:12) = 'Elapsed time'
     C                   EVAL      VALID = 'Y'
     C                   EVAL      SECS = 0
     C                   EVAL      NUMTXT = %SUBST(RAW:33:2)
     C                   EXSR      NUMBER
     C                   IF        GOOD <> 'Y'
     C                   EVAL      VALID = 'N'
     C                   ENDIF
     C                   EVAL      SECS = SECS + VALUE * 3600
     C                   EVAL      NUMTXT = %SUBST(RAW:36:2)
     C                   EXSR      NUMBER
     C                   IF        GOOD <> 'Y'
     C                   EVAL      VALID = 'N'
     C                   ENDIF
     C                   EVAL      SECS = SECS + VALUE * 60
     C                   EVAL      NUMTXT = %SUBST(RAW:39:2)
     C                   EXSR      NUMBER
     C                   IF        GOOD <> 'Y'
     C                   EVAL      VALID = 'N'
     C                   ENDIF
     C                   EVAL      SECS = SECS + VALUE * 1
     C                   IF        %SUBST(RAW:35:1) <> ':' OR
     C                              %SUBST(RAW:38:1) <> ':' OR SECS = 0
     C                   EVAL      VALID = 'N'
     C                   ENDIF
     C                   ENDIF
     C                   IF        %SUBST(RAW:2:4) = 'Unit' AND
     C                              %SUBST(RAW:29:3) = 'Rqs'
     C                   EVAL      HEADER = 'Y'
     C                   ENDIF
     C                   EVAL      PTEXT = %SUBST(RAW:1:80)
     C                   EXSR      PUTLINE
     C                   IF        %SUBST(RAW:81:52) <> *BLANKS
     C                   EVAL      PTEXT = '  > ' + %SUBST(RAW:81:52)
     C                   EXSR      PUTLINE
     C                   ENDIF
     C                   EVAL      NUMTXT = %SUBST(RAW:1:5)
     C                   EXSR      NUMBER
     C                   IF        GOOD = 'Y' AND VALUE > 0 AND HEADER = 'Y'
     C                   EVAL      ROWS = ROWS + 1
     C                   IF        VALID = 'Y'
     C                   EVAL      NUMTXT = %SUBST(RAW:25:7)
     C                   EXSR      NUMBER
     C                   IF        GOOD = 'Y' AND %SUBST(RAW:30:1) = '.'
     C                   EVAL      EST = VALUE * SECS / 10
     C                   MOVE      EST           ESTTXT
     C                   MOVE      ROWS          ROWTXT
     C                   EVAL      PTEXT = '  Row ' + ROWTXT + ' ~Requests: ' +
     C                              ESTTXT
     C                   EXSR      PUTLINE
     C                   ELSE
     C                   EVAL      PTEXT = '  Request estimate unavailab' +
     C                              'le: unr' +
     C                              'ecognized rate format.'
     C                   EXSR      PUTLINE
     C                   ENDIF
     C                   ELSE
     C                   EVAL      PTEXT = '  Request estimate unavailab' +
     C                              'le: ela' +
     C                              'psed time invalid or zero.'
     C                   EXSR      PUTLINE
     C                   ENDIF
     C                   EVAL      NUMTXT = %SUBST(RAW:70:6)
     C                   EXSR      NUMBER
     C                   IF        GOOD = 'Y' AND VALUE <= 100
     C                   EVAL      BARS = VALUE / 5
     C                   EVAL      PTEXT = '  Busy [                    ]' +
     C                              '  0-100% (one # = 5%)'
     C                   EVAL      N = 1
     C                   DOW       N <= BARS
     C                   EVAL      %SUBST(PTEXT:8 + N:1) = '#'
     C                   EVAL      N = N + 1
     C                   ENDDO
     C                   EXSR      PUTLINE
     C                   ENDIF
     C                   ENDIF
     C                   ENDSR
     C     NUMBER        BEGSR
     C                   EVAL      VALUE = 0
     C                   EVAL      GOOD = 'N'
     C                   EVAL      N = 1
     C                   DOW       N <= 16
     C                   EVAL      CH = %SUBST(NUMTXT:N:1)
     C                   IF        CH >= '0' AND CH <= '9'
     C                   EVAL      J = 1
     C                   DOW       %SUBST(DIGITS:J:1) <> CH
     C                   EVAL      J = J + 1
     C                   ENDDO
     C                   EVAL      VALUE = VALUE * 10 + J - 1
     C                   EVAL      GOOD = 'Y'
     C                   ELSE
     C                   IF        CH <> ' ' AND CH <> '.'
     C                   EVAL      GOOD = 'N'
     C                   LEAVE
     C                   ENDIF
     C                   ENDIF
     C                   EVAL      N = N + 1
     C                   ENDDO
     C                   ENDSR
     C     PUTLINE       BEGSR
     C                   IF        *IN99
     C                   WRITE     PRTHEAD
     C                   EVAL      *IN99 = *OFF
     C                   ENDIF
     C                   WRITE     PRTLINE
     C                   ENDSR
