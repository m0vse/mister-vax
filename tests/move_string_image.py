"""Control fixture for MOVC3, MOVC5 and MOVTUC."""


def move_string_program(u):
    def read_pc(target, size):
        return u(target, spw=2, msrc=23, size=size, data=100, rot=22, alp=0x124)

    def write(target, size):
        return u(target, 0x2e, size=size, data=96, rot=22, alp=0x3e4, bus=24)

    def step(target, size, but=0):
        return u(target, 0x25, size=size, spw=2, data=152,
                 rot=57 if not size else 28, alp=0x3c0 if not size else 0x3d0, but=but)

    return {
        # MOVTUC. CHAR.MIC pp.546,549,563,568,570,573–575.
        0x3b2: u(0x120, 0x23, msrc=18, alp=0x164, size=1, data=0x1b0, but=6),
        0x3b3: u(0xa68, msrc=10, spw=3, alp=0x3a4, size=3, data=0x1b0),
        0xa68: u(0x100, msrc=18, spw=2, rot=22, alp=0x124, data=16, but=6, push=1),
        0xa69: u(0x120, msrc=18, spw=2, rot=22, alp=0x1e4, data=0x28, but=6, push=1),
        0xa6a: u(0x100, msrc=18, spw=2, rot=22, alp=0x124, data=0x38, but=6, push=1, misc=8),
        0xa6b: u(0xa42, alp=0x364, size=3),
        0xabc: u(0xa66, 0x24, msrc=23, alp=0x150, data=0x3c, but=25),
        0xa67: u(0xac2, msrc=23, alp=1, data=0x2c, but=0x2d),
        0xac2: u(0xb4c, 0x2e, msrc=5, alp=0x90, but=19, bus=24),
        0xac3: u(0xac5, 0x7, msrc=10, rot=22, alp=0x124, size=3, data=1, but=27),
        0xac5: u(0xb1c, rot=22, alp=0x3e6, size=3, data=0x80),
        0xac7: u(0xb4a, msrc=10, alp=0x32, size=3, data=0x80),
        0xb4a: u(0xaa5, msrc=27, spw=2, rot=22, alp=0x124, size=3, data=0xa8, push=1),
        0xb4b: u(0xb17, spw=2, rot=22, alp=0x324, size=3, data=0xa0),
        0xb17: u(0xb1b, msrc=7, spw=2, rot=22, alp=0x124, size=3, data=0x98, misc=28),
        0xb1c: u(0xb4a, msrc=10, spw=2, alp=16, size=3, data=0x80),
        0xb4c: u(0xb23, 0x24, spw=2, rot=0x39, alp=0x3c0, size=3, data=0x88),
        0xb23: u(0xb4e, spw=2, rot=0x39, alp=0x3d2, size=3, data=0x80, but=0x28),
        0xb4e: u(0xabc, 0x25, spw=2, rot=0x39, alp=0x3c0, size=3, data=0x98, but=11),
        0xb4f: u(0xb51, 0x25, spw=2, rot=0x39, alp=0x3c0, size=3, data=0x98),
        0xb51: u(0xb42, 0x25, rot=22, alp=0x3e4, size=3, data=0x98, but=19, misc=8),
        0xa6f: u(0xac5, msrc=10, rot=22, alp=0x124, size=3, but=27),
        0xa3f: u(0xa3c, lit=1, msrc=6, spw=3, rot=0x36, alp=0x370, size=3, data=4),
        0xb3d: u(0xabc, lit=1, msrc=12, spw=3, rot=0x30, alp=0x370, size=3, data=9, but=11),
        0xb42: u(0xa6e, alp=0x364, size=3, but=25),
        0xa57: u(0xac5, msrc=10, rot=22, alp=0x124, size=3, but=27),
        # Five specifiers. Keep the shorter length in D and retain
        # the difference in TEMP10 until the common copy loop exits.
        0x3af: u(0x120, 0x23, msrc=18, data=54<<3, size=1, alp=0x164, but=6),
        0x3b1: u(0xa40, spw=3, msrc=10, data=54<<3, alp=0x3a4),
        0xa40: u(0x100, spw=2, data=16, msrc=18, alp=0x124, rot=22, push=1, but=6),
        **{a: u(target, spw=2, data=reg<<3, msrc=18, alp=0x1e4,
                size=size, rot=22, push=1, but=6)
           for a,target,reg,size in ((0xa41,0x100,5,0),(0xa42,0x120,3,1))},
        0xa43: u(0xa9a, push=1, msrc=10, rot=22, alp=0x127, misc=9),
        0xa44: u(0xa61, msrc=10, spw=3, size=1, data=25, but=27),
        0xa61: u(0xa63, msrc=3, rot=22, alp=0x127),
        0xa63: u(0xa64, spw=3, msrc=6, lit=1, data=1, rot=54, alp=0x370),
        0xaaf: u(0xab1, msrc=10, rot=22, alp=0x124, but=27),
        0xab1: u(0xaad, spw=2, data=128, msrc=10, rot=22, alp=0x124),
        0xab3: u(0xb03, spw=2, data=128, msrc=10, rot=22, alp=0x132, misc=1),
        # Fill using the replicated byte in TEMP5. Alternate byte and
        # aligned longword paths according to VA and remaining count.
        0xb03: u(0xb44, 0x25, data=152, rot=22, alp=0x3e4, but=14),
        0xb44: u(0xab5, size=2, data=128, rot=28, alp=0x3c0, but=27),
        0xab5: u(0xb06, spw=3, msrc=9, lit=1, data=3, rot=48, alp=0x370),
        0xb06: u(0xb08, spw=3, data=128, rot=22, alp=0x3e4),
        0xb08: u(0xb0a, spw=2, msrc=9, alp=0x3c, data=128),
        0xb0a: u(0xab8, 6, spw=2, size=2, data=130, rot=28, alp=0x3c0),
        0xab8: u(0xb0f, 0x2e, msrc=5, rot=22, alp=0x124, bus=24, size=2),
        0xb0f: u(0xa9e, 6, spw=2, size=2, data=130, rot=28, alp=0x3c2, but=45),
        0xa9e: step(0xab8, 2),
        0xa9f: step(0xb10, 2),
        0xb10: u(0xb48, spw=3, lit=1, rot=48, alp=0x120, data=3, but=41),
        0xb49: u(0xab7, spw=2, data=128, rot=22, alp=0x126),
        0xab7: u(0xb45, spw=3, msrc=9, rot=22, alp=0x370),
        0xb45: u(0xb04, 0x2e, msrc=5, rot=22, alp=0x124, bus=24),
        0xb04: u(0xb46, spw=2, data=128, rot=57, alp=0x3d2, but=40),
        0xb46: step(0xb44, 0, 14),
        0xb47: step(0xaad, 0),
        # PC-relative deferred address, used by the final bootstrap JMP.
        # OS.ADD deferred displacement, CMT098 pp.1106-1107.
        0x12a: u(0x4d2, 0x25, msrc=23, rot=32, spw=3, alp=0x150, size=3, data=51<<3),
        0x129: u(0x4d2, 0x20, msrc=23, rot=32, alp=0x164, data=54<<3),
        0x4d2: u(1, msrc=18, rot=22, alp=0x125, size=2, bus=16, but=1),
        # The shared CMPC3 entry ends with a branch on the opcode.
        0xa38: u(0xa3c, size=2, alp=0x200, data=10),
        0xa3c: u(0xaf0, spw=2, size=3, rot=22, alp=0x325, data=128, but=41),
        0xaf0: u(0xa56, but=25),
        0xaf1: u(0xab6, msrc=2, size=2, data=152),
        0xab6: u(0xa3a, alp=0x37c, but=27),
        0xa3a: u(0xb3c, but=16),
        0xa3b: u(0xac4, spw=3, msrc=8, alp=0x210, data=16),
        0xac4: u(0xac6, msrc=8, size=2, data=152, alp=0x30),
        0xac6: u(0xa52, alp=0x37c, but=27),
        0xa52: u(0xb3c, but=16),
        # Forward. Align the destination before the longword loop.
        0xb3c: u(0xa50, rot=22, alp=0x3e4, data=152, but=14),
        0xa50: u(0xa95, size=2, rot=28, alp=0x3c0, data=128, but=27),
        0xa51: read_pc(0xa5b, 0),
        0xa5b: write(0xadc, 0),
        0xadc: u(0xb3e, spw=2, data=128, rot=57, alp=0x3d2, but=40),
        0xb3e: step(0xa50, 0, 14),
        0xb3f: step(0xb40, 0),
        0xa95: u(0xade, spw=3, msrc=9, data=3, lit=1, rot=48, alp=0x370),
        0xa97: u(0xa51, spw=3, msrc=9, rot=22, alp=0x370),
        0xade: u(0xae0, spw=3, data=128, rot=22, alp=0x3e4),
        0xae0: u(0xae8, spw=2, msrc=9, alp=0x3c, data=128),
        0xae8: u(0xa58, 6, spw=2, size=2, data=130, rot=28, alp=0x3c0, but=11),
        0xa58: read_pc(0xa78, 2),
        0xa78: write(0xaea, 2),
        0xaea: u(0xa92, 6, spw=2, size=2, data=130, rot=28, alp=0x3c2, but=45),
        0xa92: step(0xa58, 2, 11),
        0xa93: step(0xaec, 2),
        0xaec: u(0xb40, spw=3, lit=1, rot=48, alp=0x120, data=3, but=41),
        0xb41: u(0xa97, spw=2, data=128, rot=22, alp=0x126),
        0xb40: u(0xb48, spw=2, msrc=26, data=136, rot=22, alp=0x124),
        # Overlap with destination above source. Walk backwards.
        0xa53: u(0xacb, spw=2, msrc=8, data=136, rot=22, alp=0x124),
        0xacb: u(0xacc, spw=2, data=152, alp=0x390),
        0xacc: u(0xace, 0x25, spw=3, msrc=4, data=152, rot=57, alp=0x3d0),
        0xace: u(0xb38, 0x24, msrc=8, data=54<<3, rot=2, alp=2, but=16),
        0xb38: u(0xa48, spw=3, msrc=6, lit=1, data=2, rot=54, alp=0x370, but=11),
        0xa48: read_pc(0xa4b, 0),
        0xa4b: write(0xad2, 0),
        0xad2: u(0xad4, 0x24, rot=2, alp=0x202, data=54<<3),
        0xad4: u(0xb3a, spw=2, data=128, rot=57, alp=0x3d0, but=40),
        0xb3a: u(0xa48, 0x25, spw=3, msrc=4, data=54<<3, rot=2, but=11),
        0xb3b: u(0xaad, 0x25, spw=3, msrc=4, data=54<<3, rot=2, but=23),
        # Restore PC from PCBACK and the high byte of R2.
        **{a: u(0xaad, spw=2, data=128, rot=22, alp=0x372, but=23) for a in (0xb48, 0xa56)},
        0xaad: u(0xaa5, spw=2, data=160, rot=22, alp=0x370, push=1),
        0xaa5: u(0xaaa, spw=3, data=144, size=2, rot=10, alp=0x370),
        0xaae: u(0xaf8, misc=28, spw=2, data=144, rot=22, alp=0x370, but=16),
        0xaf8: u(0, spw=2, data=168, rot=22, alp=0x370, but=4),
    }
