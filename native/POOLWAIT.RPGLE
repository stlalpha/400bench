     D CHANNEL         S             10A
     D NRECS           S              7P 0
     D NOPS            S              7P 0
     D FORCE           S              5A
     D CACHE           S              7A
     D POOLKB          S              7P 0
     D JOBTYPE         S              1A
     D STATUS          S              1A
     D STATE           S              1A
     D ACTION          S              1A
     D STEP            S              2P 0
     D DUR             S             15P 0
     D RATE            S             15P 0
     D LIB             S             10A   INZ('DSKBENCH')
     D LENGTH          S              5P 0
     D WAIT            S              5P 0 INZ(1)
     D MSG             S            128A
     D T7              S              7A
     D T15             S             15A
     D EMPTY           S              7P 0
     D TOTAL           S              7P 0
     D UIPGM           S             21A   INZ('DSKBENCH/GUIDE')
     D STPGM           S             21A   INZ('DSKBENCH/POOLSTATE')
     C     *ENTRY        PLIST
     C                   PARM                    CHANNEL
     C                   PARM                    NRECS
     C                   PARM                    NOPS
     C                   PARM                    FORCE
     C                   PARM                    CACHE
     C                   PARM                    POOLKB
     C                   PARM                    JOBTYPE
     C                   PARM                    STATUS
     C                   EVAL      STATUS = '1'
     C                   EVAL      EMPTY = 0
     C                   EVAL      TOTAL = 0
     C                   EVAL      ACTION = 'P'
     C                   EVAL      STEP = 0
     C                   EVAL      DUR = 0
     C                   EVAL      RATE = 0
     C                   EXSR      SHOW
     C                   DOU       ACTION = 'F' OR ACTION = 'E'
     C                   EVAL      LENGTH = 0
     C                   CALL      'QRCVDTAQ'
     C                   PARM                    CHANNEL
     C                   PARM                    LIB
     C                   PARM                    LENGTH
     C                   PARM                    MSG
     C                   PARM                    WAIT
     C                   EVAL      TOTAL = TOTAL + 1
     C                   IF        LENGTH = 128
     C                   EVAL      EMPTY = 0
     C                   EVAL      ACTION = %SUBST(MSG:1:1)
     C                   IF        ACTION = 'P' OR ACTION = 'D'
     C                   EVAL      T7 = %SUBST(MSG:2:7)
     C                   MOVE      T7            STEP
     C                   EVAL      T15 = %SUBST(MSG:9:15)
     C                   MOVE      T15           DUR
     C                   EVAL      T15 = %SUBST(MSG:24:15)
     C                   MOVE      T15           RATE
     C                   EXSR      SHOW
     C                   ENDIF
     C                   ELSE
     C                   EVAL      EMPTY = EMPTY + 1
     C                   CALL      STPGM
     C                   PARM                    CHANNEL
     C                   PARM                    STATE
     C                   SELECT
     C                   WHEN      STATE = '1'
     C                   EVAL      ACTION = 'F'
     C                   WHEN      STATE = '3' AND EMPTY >= 60
     C                   EVAL      ACTION = 'E'
     C                   WHEN      STATE = '2' OR STATE = '4'
     C                   EVAL      ACTION = 'E'
     C                   ENDSL
     C                   ENDIF
     C                   IF        TOTAL >= 86400
     C                   EVAL      ACTION = 'E'
     C                   ENDIF
     C                   ENDDO
     C                   IF        ACTION = 'F'
     C                   EVAL      STATUS = '0'
     C                   ENDIF
     C                   EVAL      ACTION = 'X'
     C                   EXSR      SHOW
     C                   SETON                                        LR
     C                   RETURN
     C     SHOW          BEGSR
     C                   IF        JOBTYPE = '1'
     C                   CALL      UIPGM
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
     C                   ENDIF
     C                   ENDSR
