"""MOVC3 control fixture for byte, aligned longword and backward copies."""


def move_string_program(u):
    def read_pc(target, size):
        return u(target, spw=2, msrc=23, size=size, data=100, rot=22, alp=0x124)

    def write(target, size):
        return u(target, 0x2e, size=size, data=96, rot=22, alp=0x3e4, bus=24)

    def step(target, size, but=0):
        return u(target, 0x25, size=size, spw=2, data=152,
                 rot=57 if not size else 28, alp=0x3c0 if not size else 0x3d0, but=but)

    return {
        # PC-relative deferred address, used by the final bootstrap JMP.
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
