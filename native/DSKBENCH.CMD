             CMD        PROMPT('Synthetic disk I/O benchmark')
             PARM       KWD(RECORDS) TYPE(*DEC) LEN(7 0) DFT(*SELECT) +
                          SPCVAL((*SELECT 0)) RANGE(1 32767) PROMPT('4096-byte records')
             PARM       KWD(RANDOMOPS) TYPE(*DEC) LEN(7 0) DFT(64) +
                          RANGE(1 1000000) PROMPT('Random operations')
             PARM       KWD(FORCE) TYPE(*CHAR) LEN(5) DFT(*EACH) +
                          RSTD(*YES) VALUES(*NONE *EACH) +
                          PROMPT('Force every record write')
             PARM       KWD(READCACHE) TYPE(*CHAR) LEN(7) DFT(*PURGE) +
                          RSTD(*YES) VALUES(*NORMAL *PURGE) +
                          PROMPT('Read phase cache preparation')
             PARM       KWD(POOLKB) TYPE(*DEC) LEN(7 0) DFT(1024) +
                          SPCVAL((*CURRENT 0)) RANGE(1024 4096) +
                          PROMPT('Private worker pool (KiB)')
