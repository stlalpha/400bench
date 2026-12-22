     FBREPORT   O  A E             DISK
     FBRESULT   O  A E             DISK
     D RUNID           S             17A
     D IDLE            S             80A   DIM(100)
     D ACTIVE          S             80A   DIM(100)
     D I               S              3P 0
     C     *ENTRY        PLIST
     C                   PARM                    RUNID
     C                   PARM                    IDLE
     C                   PARM                    ACTIVE
     C                   EVAL      BTEXT = ' '
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT = 'PER-DISK COUNTERS: IDLE WINDOW'
     C                   WRITE     REPORTREC
     C                   DO        100           I
     C                   IF        IDLE(I) <> *BLANKS
     C                   EVAL      BTEXT = IDLE(I)
     C                   WRITE     REPORTREC
     C                   EVAL      LINE = 'diskcount,' + RUNID + ',idle,' +
     C                             IDLE(I)
     C                   WRITE     RESULTREC
     C                   ENDIF
     C                   ENDDO
     C                   EVAL      BTEXT = 'PER-DISK COUNTERS: WORKLOAD WINDOW'
     C                   WRITE     REPORTREC
     C                   DO        100           I
     C                   IF        ACTIVE(I) <> *BLANKS
     C                   EVAL      BTEXT = ACTIVE(I)
     C                   WRITE     REPORTREC
     C                   EVAL      LINE = 'diskcount,' + RUNID + ',workload,' +
     C                             ACTIVE(I)
     C                   WRITE     RESULTREC
     C                   ENDIF
     C                   ENDDO
     C                   SETON                                        LR
     C                   RETURN
