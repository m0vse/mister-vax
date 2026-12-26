"""Synthetic control path for integer divide and the shared DIVFAST loop."""


def divide_program(u):
    def store(target, operation, **fields):
        return u(target, 0x2e, spw=1, size=3, data=49*8+1, bus=26,
                 alp=operation, **fields)

    program = {
        # EDIV, CMT098 pp.233–239.
        # MM.PRB.WRITE.SIZ.00 (p.1001), probe remainder before quotient writeback.
        0x1796: u(0x1684, alp=0x364, bus=29, size=3, but=30),
        0x064: u(0x140, msrc=18, spw=2, rot=22, alp=0x126, size=3, data=16, but=6, push=1, misc=22),
        0x065: u(0x4ac, 0x6, msrc=3, spw=3, alp=0x3a4, size=3, data=0x1b3, but=0x24, push=1, misc=10),
        0x066: u(0x3f6, spw=3, rot=22, alp=0x3c7, size=3, data=11, but=0x2d),
        0x4ac: u(0x140, lit=1, msrc=27, spw=2, rot=0x3b, alp=0x120, size=3, data=0x1ff, but=6),
        0x4ad: u(0x140, lit=1, msrc=22, spw=2, rot=0x3b, alp=0x364, size=3, data=0x1ff, but=6, misc=9),
        0x3f4: u(0x3f1, rot=2, alp=0x380, size=3, data=0x1b0, but=27),
        0x3f5: u(0x3f1, alp=0x381, size=2, data=0x1b0, but=27),
        0x3f6: u(0x448, 0x6, msrc=2, rot=22, alp=0x124, size=2, data=1, but=0x2d, push=1),
        0x3f7: u(0x46c, lit=1, rot=0x3b, alp=0x364, size=3),
        0x3f1: u(0x3f2, alp=0x3a5, size=3, data=0x1b0, but=0x28),
        0x3f2: u(0x46c, lit=1, rot=0x3b, alp=0x364, size=3, data=1),
        0x3f3: u(0x461, msrc=5, spw=3, alp=0x26a, size=3, data=0x1b3, but=0x2d),
        0x46c: u(0x461, msrc=1, alp=0x57, size=3, data=0x1b0),
        0x460: u(0x461, msrc=5, alp=2, size=3, data=24),
        0x461: u(0x4ae, msrc=22, spw=2, alp=0x364, size=3, data=0x20, but=0x24),
        0x463: u(0x460, alp=0x212, size=3, data=24, but=19),
        0x4ae: u(0x1796, msrc=27, spw=2, rot=22, alp=0x124, size=3, data=0x20, push=1),
        0x4af: u(0x465, 0x25, msrc=29, rot=22, alp=0x3e4, size=3, data=0x38, but=23),
        0x465: u(0x46e, 0x2e, alp=0x3a4, size=3, data=0x1b1, misc=12, bus=24),
        0x467: u(0x46e, spw=1, alp=0xa4, size=3, data=0x199, misc=12),
        0x46e: u(0x468, 0x25, msrc=29, rot=0x28, alp=0x47, size=3, data=0x20, but=0x37),
        0x468: u(0x447, 0x2e, spw=2, rot=22, alp=0x324, size=3, data=0x188, bus=26),
        0x469: u(0x3f9, 0x2e, spw=2, rot=22, alp=0x324, size=3, data=0x188, but=4, bus=26),
        0x46a: u(0xfb8, 0x2e, spw=2, rot=22, alp=0x324, size=3, data=0x188, bus=26),
        0x46b: u(0x3f9, 0x2e, spw=2, rot=22, alp=0x330, size=3, data=0x188, but=4, bus=26),
        0x44c: u(0x448, rot=1, alp=0x232, size=3, data=0x1b0),
        0x446: u(0x442, rot=1, alp=0x232, size=3, data=0x1b0),
        0x474: u(0x46d, alp=0x26c, size=3, data=27, but=0x2d, misc=19),
        0x46d: u(0x3ffe, rot=0x39, alp=0x371, size=3, but=2),
        0x46f: u(0x470, alp=0x26c, size=3, data=24, misc=19),
        0x476: u(0x475, alp=0x27c, size=3, data=27, but=0x2d, misc=19),
        0x475: u(0x3ffe, rot=0x39, alp=0x371, size=3, but=2),
        0x477: u(0x472, alp=0x27c, size=3, data=24, misc=19),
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
