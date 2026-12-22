     FBREPORT   IF   E             DISK
     FBSCREEN   CF   E             WORKSTN
     D POOLKB          S              7P 0
     D PKTXT           S              7A
     D ROW             S              3P 0
     C     *ENTRY        PLIST
     C                   PARM                    POOLKB
     C                   EVAL      CENV = 'Current job / queue depth 1'
     C                   IF        POOLKB > 0
     C                   MOVE      POOLKB        PKTXT
     C                   EVAL      CENV = 'Private pool ' + PKTXT + ' KiB'
     C                   ENDIF
     C                   DO        18            ROW
     C                   READ      BREPORT                                90
     C                   IF        *IN90
     C                   SETON                                        LR
     C                   RETURN
     C                   ENDIF
     C                   IF        ROW = 2
     C                   EVAL      CRUN = %SUBST(BTEXT:6:17)
     C                   EVAL      CFORCE = %SUBST(BTEXT:44:5)
     C                   EVAL      CCACHE = %SUBST(BTEXT:64:7)
     C                   ENDIF
     C                   IF        ROW = 3
     C                   EVAL      CRECS = %SUBST(BTEXT:20:7)
     C                   ENDIF
     C                   IF        ROW = 6
     C                   EVAL      S1 = %SUBST(BTEXT:10:16)
     C                   EVAL      O1 = %SUBST(BTEXT:28:16)
     C                   EVAL      M1 = %SUBST(BTEXT:47:16)
     C                   ENDIF
     C                   IF        ROW = 8
     C                   EVAL      S2 = %SUBST(BTEXT:10:16)
     C                   EVAL      O2 = %SUBST(BTEXT:28:16)
     C                   EVAL      M2 = %SUBST(BTEXT:47:16)
     C                   ENDIF
     C                   IF        ROW = 10
     C                   EVAL      S3 = %SUBST(BTEXT:10:16)
     C                   EVAL      O3 = %SUBST(BTEXT:28:16)
     C                   EVAL      M3 = %SUBST(BTEXT:47:16)
     C                   ENDIF
     C                   IF        ROW = 12
     C                   EVAL      S4 = %SUBST(BTEXT:10:16)
     C                   EVAL      O4 = %SUBST(BTEXT:28:16)
     C                   EVAL      M4 = %SUBST(BTEXT:47:16)
     C                   ENDIF
     C                   IF        ROW = 7
     C                   EVAL      B1 = %SUBST(BTEXT:11:32)
     C                   ENDIF
     C                   IF        ROW = 9
     C                   EVAL      B2 = %SUBST(BTEXT:11:32)
     C                   ENDIF
     C                   IF        ROW = 11
     C                   EVAL      B3 = %SUBST(BTEXT:11:32)
     C                   ENDIF
     C                   IF        ROW = 13
     C                   EVAL      B4 = %SUBST(BTEXT:11:32)
     C                   ENDIF
     C                   IF        ROW = 14
     C                   EVAL      CBASE = %SUBST(BTEXT:1:72)
     C                   ENDIF
     C                   ENDDO
     C                   EVAL      CCPU = 'Dhrystone: no CPU result in ' +
     C                             'this report'
     C                   READ      BREPORT                                90
     C                   DOW       NOT *IN90
     C                   IF        %SUBST(BTEXT:1:14) = 'Dhrystone 2.1:'
     C                   EVAL      CCPU = %SUBST(BTEXT:1:72)
     C                   ENDIF
     C                   READ      BREPORT                                90
     C                   ENDDO
     C                   DOU       *IN03 OR *IN12
     C                   EXFMT     CARD
     C                   IF        *IN06
     C                   EVAL      *IN06 = *OFF
     C                   EXFMT     NOTES
     C                   EVAL      *IN12 = *OFF
     C                   ENDIF
     C                   ENDDO
     C                   SETON                                        LR
     C                   RETURN
