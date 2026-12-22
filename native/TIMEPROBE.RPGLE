     D LILIAN          S              9B 0
     D SECONDS         S              8A
     D GREGOR          S             17A
     D VALUE           S             11P 3 INZ(123.456)
     D MSG             S             52A
     C                   CALLB     'CEELOCT'
     C                   PARM                    LILIAN
     C                   PARM                    SECONDS
     C                   PARM                    GREGOR
     C                   EVAL      MSG = GREGOR
     C     MSG           DSPLY
     C                   SETON                                        LR
