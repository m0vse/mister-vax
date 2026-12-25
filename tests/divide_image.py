"""Synthetic control path for integer divide and the shared DIVFAST loop."""


def divide_program(u):
    def store(target, operation, **fields):
        return u(target, 0x2e, spw=1, size=3, data=49*8+1, bus=26,
                 alp=operation, **fields)

    program = {
        # Enter OS.MOD with R[TEMP3] and a width-dependent step count.
        **{entry: u(0x110, 6, misc=20+i, spw=2, msrc=18, rot=57,
                    alp=0x1e0, but=6, size=3, data=3*8+3)
           for i, entry in enumerate((0x2b9, 0x2bf, 0x2c9))},
        # CMT098 pp.231–232. DIV3 reads the dividend before OS.WRT1.
        **{entry: u(0x100, 6, misc=20+i, spw=2, msrc=18, rot=57,
                    alp=0x1e0, but=6, size=3, data=3*8+3)
           for i, entry in enumerate((0x2cd, 0x301, 0x305))},
        0x8c: u(0x140, push=1, msrc=18, rot=32, alp=0x165, but=6, size=3, data=54*8),
        0x8d: u(0x456, spw=3, rot=22, alp=0x3e6, but=45, size=3, data=54*8+3),
        0x309: u(0x456, spw=3, msrc=18, rot=32, alp=0x157, but=45, size=3, data=54*8+3),
        0x456: u(0x448, 6, push=True, spw=3, msrc=1, alp=0x3a4, but=33, size=3, data=54*8+1),
        0x457: store(0xfb8, 0xa4, misc=12),
        # DIVSUB returns to one of two locations according to quotient sign.
        0x454: u(0x51, alp=0x3a4, but=45, size=3, data=54*8),
        0x455: store(0x3f9, 0x80, but=4),
        0x51: store(0x3f9, 0x2c7, but=4),
        0x53: store(0x447, 0x124, misc=12, msrc=1, rot=22),
        0x449: u(0x448, misc=8, rot=59, alp=0x81, but=18, size=3, data=32, lit=1),
        0x44b: u(0x442, rot=59, alp=0x81, but=18, size=3, data=32, lit=1),
    }
    for negative, alp in enumerate((0x26c, 0x27c)):
        loop = 0x470 + 2*negative
        finish = 0x4b0 + 2*negative
        program[0x448+2*negative] = u(loop, 6, misc=8 if negative else 16,
                                      alp=alp, but=18, size=3, data=26)
        program[loop] = u(loop, alp=alp, but=12, size=3, data=24)
        program[loop+1] = u(finish, alp=alp, but=16, size=3, data=24)
        for sign in range(2):
            program[finish+sign] = u(0x3ffe+sign, 6, misc=16 if negative else 11,
                                     alp=alp, but=2, size=3, data=26)
    program[0x442] = u(0x472, 6, alp=0x27c, but=18, size=3, data=26)
    return program
