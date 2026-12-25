"""Exercise the fast multiplier with a small synthetic control program."""


def multiply_program(u):
    def store(target, negative=False, done=False):
        return u(target, 0x2e, size=3, spw=1, msrc=18, bus=26, data=49*8+1,
                 alp=0x80 if negative else 0xa4, but=4 if done else 0 if negative else 0x2d)

    program = {
        # INDEX, MISQUE.MIC pp.508–509 and IANDE.MIC p.948.
        0x318: u(0x100, msrc=7, spw=3, alp=0x3a4, size=3, data=0x1b0, but=6, push=1),
        0x319: u(0x100, spw=2, alp=0x2c7, size=3, data=0x48, but=6, push=1),
        0x31a: u(0x100, spw=2, alp=0x2c7, size=3, data=0x50, but=6, push=1),
        0x31b: u(0x140, msrc=18, alp=18, size=3, data=0x38, but=6, push=1),
        0x31c: u(0xca0, 0x6, spw=2, rot=22, alp=0x324, size=2, data=0x33),
        0xca0: u(0x30, msrc=4, spw=3, alp=0x3a4, size=2, data=0x1b0, but=0x2d, push=1),
        0xca3: u(0xca1, 0x2e, msrc=18, spw=2, alp=0xa4, size=2, data=0x18a, bus=26),
        0xca4: u(0xca1, 0x2e, msrc=18, spw=2, alp=0x80, size=2, data=0x18a, bus=26),
        0xca1: u(0xc99, msrc=7, size=2, data=0x48, but=0x2d),
        0xc99: u(0xca5, msrc=7, alp=0x30, size=2, data=0x50, but=0x2d),
        0xc9b: u(0xfba, alp=0x364, size=3, misc=11),
        0xca5: u(0x3f9, alp=0x364, size=3, but=4),
        0xca7: u(0xfba, alp=0x364, size=3, misc=11),
        0xfba: u(0xf84, lit=1, msrc=11, spw=3, rot=0x30, alp=0x370, size=3, data=7, misc=11),
        # IE.ARITH.TRP and common IE.TRAP, pp.948,912.
        0xf84: u(0xecc, 0x25, lit=1, msrc=14, rot=0x30, alp=0x110, size=3, data=0x34, push=1, misc=2),
        0xf85: u(0xfa7, 0x25, spw=2, rot=28, alp=0x3c0, size=2, data=0xf0),
        0xecc: u(0xee8, 0x4, msrc=8, spw=3, alp=0x364, size=3, but=26),
        # EMUL uses the same loop and adds the sign-extended third
        # operand in two carry-linked halves (INTLOG.MIC pp.225–226).
        4: u(0x100, push=1, spw=3, msrc=4, data=432, alp=0x3a4, but=6),
        5: u(0x150, 6, push=1, spw=3, msrc=6, data=435, alp=0x3a4, but=6),
        6: u(0x44d, spw=3, msrc=1, data=432, alp=0x3a4, size=2, but=45),
        **{a: u(0x440, spw=2, data=16, rot=r, alp=0x370) for a,r in ((0x44d,22),(0x44f,57))},
        0x440: u(0x30, 6, push=1, msrc=4, size=2, data=433, alp=0x25, but=33),
        **{0x443+i: u(0x4a8+2*i, 0x2e, spw=2, msrc=1, size=3, data=393,
                       alp=0x80 if i else 0x90, but=36, bus=26) for i in range(2)},
        **{0x4a8+2*i: u(0x4a9+2*i, 0x22, msrc=1, alp=0x80 if i else 0x90) for i in range(2)},
        **{0x4a9+2*i: u(0x466, spw=2, data=18, rot=1, alp=0x230 if i else 0x210) for i in range(2)},
        0x466: u(0, 0x2e, spw=2, msrc=2, size=2, data=61<<3, rot=22, alp=0x124, bus=26, but=4),
        0x40: u(0x140, 6, push=True, size=3, spw=2, msrc=18,
                data=6*8+3, rot=57, alp=0x1e0, but=6),
        0x297: u(0x41, 6, size=3, spw=2, msrc=18, data=6*8+3, rot=57, alp=0x1e0),
        0x41: u(0x30, 6, size=3, spw=3, msrc=4, data=54*8+1, alp=0x3a4, but=45, push=True),
        0x44: store(0x445),
        0x445: u(0x3f9, size=3, data=54*8+2, alp=0x224, but=4),
        # Negation is legal for exactly one product with the sign bit set.
        0x45: u(0x452, size=3, data=54<<3, rot=1, alp=0x210, but=40),
        0x452: u(0x450, size=3, data=54*8, alp=0x224, but=41),
        0x450: u(0x451, size=3, data=54*8, alp=0x39c, but=54),
        0x451: store(0x447, negative=True),
        0x453: store(0x3f9, negative=True, done=True),
    }
    for signs in range(4):
        program[0x30+signs] = u(0x54 if signs & 2 else 0x48, 0x27, size=3,
                                misc=8 if signs in (1, 2) else 16, msrc=4,
                                data=54*8, rot=32, alp=0x171 if signs & 1 else 0x165, but=49)
    for setup, loop, finish, operation in ((0x48, 0x46, 0x4c, 0x279), (0x54, 0x6c, 0x72, 0x269)):
        for size in range(4):
            program[setup+size] = u(loop, misc=20+min(size, 2), alp=operation, data=6*8)
        program[loop] = u(loop, but=12, alp=operation, data=6*8)
        program[loop+1] = u(finish, but=16, alp=operation, data=6*8)
        for sign in range(2):
            program[finish+sign] = u(3+sign, but=2, alp=operation, data=6*8)
    return program
