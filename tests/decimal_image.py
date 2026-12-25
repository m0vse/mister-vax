"""DIVP operand fetch, validation and restart setup for the sequencer bench."""


def decimal_program(u):
    def length(target, temp):
        return u(target, push=1, spw=2, msrc=18, rot=57, alp=0x1e0,
                 but=6, size=1, data=temp*8)

    def copy(target, src, dest, **fields):
        return u(target, spw=2, msrc=src, rot=22, alp=0x124,
                 size=3, data=dest*8, **fields)

    return {
        # DECIMAL.MIC pp.649–650. Alternate word lengths and byte addresses.
        0x288: length(0x120, 1),
        0x294: copy(0x100, 18, 2, push=1, but=6),
        0x295: length(0x120, 3),
        0x296: u(0x1208, 7, spw=2, msrc=18, rot=22, alp=0x124, but=44, size=3, data=35),
        0x1208: u(0x100, msrc=1, alp=0x26, but=6, size=3, data=24),
        0x289: length(0x120, 5),
        0x28a: u(0x10ce, alp=0x226, size=3, data=40),
        0x10ce: u(0x120a, lit=1, rot=48, alp=0x338, but=40, size=3, data=31),
        0x120a: u(0xff8, alp=0x364, size=3),
        0x120b: copy(0x10d1, 2, 17, misc=29),
        0x10d1: copy(0x1029, 4, 19, but=25),
        0x102f: copy(0x11ec, 18, 21),
        # p.681. Pack PC delta in R0 and destination parity in C.
        0x11ec: u(0x11ee, 5, lit=1, spw=3, msrc=12, rot=48, alp=0x370, size=3),
        0x11ee: copy(0x11f0, 26, 16, misc=29),
        0x11f0: u(0x11f2, spw=2, msrc=25, alp=0x30, size=3, data=128),
        0x11f2: u(0x11f7, spw=2, rot=10, alp=0x370, data=128),
        0x11f7: u(0x1222, rot=22, alp=0x3e4, but=10, size=3, data=40),
        0x1223: u(0x1222, 5, lit=1, rot=48, alp=0x370, size=3, data=1),
        0x1222: u(0x11f8, spw=2, msrc=5, rot=22, alp=0x118, size=3, data=48),
        0x11f8: copy(0x11fa, 1, 4),
        0x11fa: copy(0x11fc, 3, 5),
        0x11fc: u(0x1091, 8, msrc=4, alp=0x1a, size=3, data=432),
        # pp.682,956. Check interrupt and timer service, then set VA.
        0x1091: u(0xf70, push=1, spw=2, msrc=4, rot=14, alp=0x370, but=43, size=1, data=160),
        0xf72: u(0x3fff, but=2, alp=0x364, bus=23),
        0x1090: u(0x13c0, 0x25, push=1, rot=2, alp=0x210, size=3, data=136),
        # pp.791–793. Divisor starts at TEMP0, with flag 0 set.
        0x13c0: u(0x13c1, misc=8, msrc=29, lit=1, rot=48, alp=0x372, size=3),
        0x13c1: u(0x1080, 0x25, msrc=27, lit=1, rot=48, alp=0x100, but=13, size=3, data=4),
        0x1080: u(0x116a, 0x25, msrc=27, lit=1, rot=48, alp=0x110, size=3, data=3),
        0x116a: u(0x13c2, alp=0x364, bus=16),
        0x13c2: u(0x13c3, 0x23, msrc=18, alp=0x164, data=432),
        0x13c3: u(0x108a, 7, spw=2, msrc=18, rot=14, alp=0x370, but=32, data=387),
    }
