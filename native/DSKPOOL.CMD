             CMD        PROMPT('Configure private worker pool')
             PARM       KWD(POOLKB) TYPE(*DEC) LEN(7 0) MIN(1) +
                          RANGE(1024 4096) +
                          PROMPT('Private worker pool size (KiB)')
