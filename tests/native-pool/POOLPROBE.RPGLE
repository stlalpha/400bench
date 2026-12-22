     FBPOOL     O  A E             DISK
     D WANT            S              7P 0
     D RESET           S             10A   INZ('*NO')
     D PGMNAME         S             21A   INZ('DSKBENCH/POOLINFO')
     C     *ENTRY        PLIST
     C                   PARM                    WANT
     C                   CALL      PGMNAME
     C                   PARM                    WANT
     C                   PARM                    RESET
     C                   PARM                    PRAW
     C                   WRITE     POOLREC
     C                   SETON                                        LR
     C                   RETURN
