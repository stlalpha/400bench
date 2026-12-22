             CMD        PROMPT('Private benchmark worker')
             PARM       KWD(RECORDS) TYPE(*DEC) LEN(7 0) MIN(1) +
                          RANGE(1 32767)
             PARM       KWD(OPS) TYPE(*DEC) LEN(7 0) MIN(1) +
                          RANGE(1 1000000)
             PARM       KWD(FORCE) TYPE(*CHAR) LEN(5) MIN(1) +
                          RSTD(*YES) VALUES(*NONE *EACH)
             PARM       KWD(CACHE) TYPE(*CHAR) LEN(7) MIN(1) +
                          RSTD(*YES) VALUES(*NORMAL *PURGE)
             PARM       KWD(POOLKB) TYPE(*DEC) LEN(7 0) MIN(1) +
                          RANGE(1024 4096)
             PARM       KWD(CHANNEL) TYPE(*NAME) LEN(10) MIN(1)
