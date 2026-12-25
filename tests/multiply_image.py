"""Exercise the fast multiplier with a small synthetic control program."""


def multiply_program(u):
    def store(target, negative=False, done=False):
        return u(target, 0x2e, size=3, spw=1, msrc=18, bus=26, data=49*8+1,
                 alp=0x80 if negative else 0xa4, but=4 if done else 0 if negative else 0x2d)

    program = {
        0x297: u(0x41, 6, size=3, spw=2, msrc=18, data=6*8+3, rot=57, alp=0x1e0),
        0x41: u(0x30, 6, size=3, spw=3, msrc=4, data=54*8+1, alp=0x3a4, but=45, push=True),
        0x44: store(0x445),
        0x445: u(0x3f9, size=3, data=54*8+2, alp=0x224, but=4),
        # Negation is legal for exactly one product with the sign bit set.
        0x45: u(0x452, size=3, rot=1, alp=0x210, but=40),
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
        for size in range(3):
            program[setup+size] = u(loop, misc=20+size, alp=operation, data=6*8)
        program[loop] = u(loop, but=12, alp=operation, data=6*8)
        program[loop+1] = u(finish, but=16, alp=operation, data=6*8)
        for sign in range(2):
            program[finish+sign] = u(3+sign, but=2, alp=operation, data=6*8)
    return program
