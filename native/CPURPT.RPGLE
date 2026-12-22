     FBREPORT   O  A E             DISK
     FBRESULT   O  A E             DISK
     D RUNID           S             17A
     D CPU             S             80A   DIM(10)
     D I               S              2P 0
     C     *ENTRY        PLIST
     C                   PARM                    RUNID
     C                   PARM                    CPU
     C                   EVAL      BTEXT = ' '
     C                   WRITE     REPORTREC
     C                   EVAL      BTEXT = 'CPU PERFORMANCE - DHRYSTONE 2.1'
     C                   WRITE     REPORTREC
     C                   DO        10            I
     C                   IF        CPU(I) <> *BLANKS
     C                   EVAL      BTEXT = CPU(I)
     C                   WRITE     REPORTREC
     C                   EVAL      LINE = 'dhrystone,' + RUNID + ',' + CPU(I)
     C                   WRITE     RESULTREC
     C                   ENDIF
     C                   ENDDO
     C                   SETON                                        LR
     C                   RETURN
