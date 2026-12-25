"""DIVP operand processing and single-digit quotient paths for the sequencer bench."""


def decimal_program(u):
    def length(target, temp):
        return u(target, push=1, spw=2, msrc=18, rot=57, alp=0x1e0,
                 but=6, size=1, data=temp*8)

    def copy(target, src, dest, **fields):
        return u(target, spw=2, msrc=src, rot=22, alp=0x124,
                 size=3, data=dest*8, **fields)

    def literal(target, temp, value=0, alp=0x370, **fields):
        return u(target, spw=3, msrc=temp, lit=1, rot=48, alp=alp,
                 size=3, data=value, **fields)

    def move_va(target, delta):
        return u(target, 0x25, msrc=27, lit=1, rot=48,
                 alp=0x110 if delta>0 else 0x100, size=3, data=abs(delta))

    def read(target, size):
        return u(target, alp=0x364, bus=16, size=size)

    def save_temp(size, rot=14, alp=0x370):
        return u(0x108a, 7, spw=2, msrc=18, rot=rot, alp=alp,
                 but=44, size=size, data=387)

    def swap(target, temp, size=3, **fields):
        return u(target, spw=3, msrc=temp, rot=24, alp=0x370, size=size, **fields)

    def test_byte(target, index, mask=0xff):
        return u(target, msrc=16, lit=1, rot=(48,54,52,50)[index], alp=0x120,
                 size=3, data=mask, but=41)

    def pack(target, src, dest, size, **fields):
        return u(target, spw=2, msrc=src, rot=14, alp=0x3e4, size=size, data=dest*8, **fields)

    def bcd(target, temp, add=False, status=False, **fields):
        return u(target, 6 if status else 2, spw=3, msrc=temp, rot=int(temp!=8),
                 alp=0x14 if add else 4, size=2, data=temp*8+2*status, **fields)

    return {
        # DS.READ special entry for CMPP4, p.791.
        0x105f: u(0x105d, 0x25, rot=2, alp=0x210, size=3, data=8),
        # CMPP4 length comparison and excess digit scan, pp.640–647.
        0x3b9: u(0x120, msrc=18, spw=2, rot=0x39, alp=0x1e0, size=1, data=8, but=6),
        0x27c: u(0x100, msrc=18, spw=2, rot=22, alp=0x124, size=3, data=16, but=6, push=1),
        0x27d: u(0x120, msrc=18, spw=2, rot=0x39, alp=0x1e0, size=1, data=24, but=6, push=1),
        0x27e: u(0x10da, 0x7, msrc=1, alp=0x26, size=3, data=27, but=0x2c),
        0x10da: u(0x10de, lit=1, rot=0x30, alp=0x338, size=3, data=31, but=0x28),
        0x10db: u(0xf70, alp=0x364, size=3, but=0x2b, push=1),
        0x10de: u(0xff8, alp=0x364, size=3),
        0x10df: u(0x1011, msrc=2, spw=2, rot=22, alp=0x124, size=3, data=0x88, misc=29),
        0x1011: u(0x10e8, msrc=18, spw=2, rot=22, alp=0x124, size=3, data=0x98, but=0x22),
        0x10e8: u(0x10fe, msrc=9, spw=3, rot=22, alp=0x3e4, size=3, data=24, but=10),
        0x10e9: u(0x1031, msrc=1, spw=2, rot=22, alp=0x118, size=3, data=0x30),
        0x10fe: u(0x101a, 0x5, lit=1, rot=0x30, alp=0x370, size=3),
        0x10ff: u(0x101a, 0x5, lit=1, rot=0x30, alp=0x370, size=3, data=1),
        0x101a: u(0x1028, msrc=8, spw=3, rot=22, alp=0x3e4, size=3, data=8),
        0x1028: u(0x1112, msrc=9, spw=2, rot=22, alp=0x124, size=3, data=0x40),
        0x1031: u(0x1036, msrc=3, spw=2, rot=22, alp=0x118, size=3, data=0x38),
        0x1036: u(0x1078, 0x8, msrc=6, size=2, data=0x38, but=0x2d),
        0x1078: u(0x104d, msrc=26, spw=2, rot=22, alp=0x124, size=3, data=0x80, misc=8),
        0x1079: u(0x1060, 0x8, msrc=1, alp=26, size=3, data=0x1b0),
        0x107a: u(0x103c, msrc=26, spw=2, rot=22, alp=0x124, size=3, data=0x80, misc=0),
        0x103c: u(0x1046, 0x24, rot=22, alp=0x3e4, size=3, data=0x98),
        0x1046: u(0x10ae, 0x8, msrc=7, size=3, data=0x30),
        0x104d: u(0x10ae, 0x24, rot=22, alp=0x3e4, size=3, data=0x88),
        0x1060: u(0x106b, msrc=2, spw=3, rot=22, alp=0x3e4, size=3, data=0x98),
        0x106b: u(0x106e, msrc=8, spw=3, rot=22, alp=0x3e4, size=3, data=8),
        0x106e: u(0x100e, msrc=1, spw=3, rot=22, alp=0x3e4, size=3, data=0x88),
        0x1074: u(0x107b, msrc=7, alp=1, size=3, data=0x30),
        0x107b: u(0x106b, msrc=2, spw=3, alp=0x390, size=3, data=0x98),
        0x107e: u(0x1086, msrc=8, spw=3, rot=22, alp=0x3e4, size=3, data=24),
        0x1086: u(0x108e, msrc=2, spw=3, rot=22, alp=0x3e4, size=3, data=0x98),
        0x108e: u(0x109f, msrc=6, alp=1, size=3, data=0x38),
        0x109f: u(0x100e, msrc=1, spw=3, alp=0x390, size=3, data=0x88),
        0x10ae: u(0x1102, lit=1, msrc=12, spw=3, rot=0x30, alp=0x370, size=3, data=18),
        0x1102: u(0x111a, msrc=23, alp=0x164, data=0x1b4, but=0x29),
        0x1103: u(0x1110, 0x24, rot=22, alp=0x3e4, size=3, data=0x80, but=16),
        0x1110: u(0x1074, 0x8, msrc=1, alp=26, size=3, data=0x1b0),
        0x1111: u(0x107e, 0x8, msrc=3, alp=26, size=3, data=0x1b0),
        0x111a: u(0x1102, alp=0x364, size=3, but=12),
        0x111b: u(0x111e, 0x24, rot=22, alp=0x3e4, size=3, data=0x80, but=16),
        0x111e: u(0x10b0, 0x25, msrc=7, alp=16, size=3, data=0x98),
        0x111f: u(0x10b0, 0x25, msrc=6, alp=16, size=3, data=0x88),
        0x10b0: u(0x10c4, spw=2, rot=22, alp=0x370, data=0x90, bus=16),
        0x10c4: u(0x1126, 0x6, msrc=18, rot=22, alp=0x124, size=3, but=16, misc=28),
        0x1126: u(0x10a9, spw=2, rot=22, alp=0x370, size=3, data=0x83, but=0x2d),
        0x1127: u(0x10a1, spw=2, rot=22, alp=0x370, size=3, data=0x83, but=0x2d),
        0x10a1: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, but=4),
        0x10a3: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, data=8, but=4),
        0x10a9: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, data=8, but=4),
        0x10ab: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, but=4),
        # CMPP3 uses MOVP operand fetch and DS.READ, pp.633–638.
        0x100e: u(0x1042, lit=1, msrc=12, spw=3, rot=0x30, alp=0x370, size=2, data=20, but=0x2c),
        0x1040: u(0x1061, 0x5, lit=1, rot=0x30, alp=0x370, size=2, but=0x2d),
        0x1041: u(0x1064, msrc=3, spw=2, rot=22, alp=0x124, size=3, data=0x50, but=0x29, push=1, misc=3),
        0x1042: u(0x105d, 0x25, rot=2, alp=0x210, size=3, data=0x88, but=25, push=1),
        0x1043: u(0xf70, alp=0x364, size=3, but=0x2b, push=1),
        0x1064: u(0x107c, msrc=4, spw=2, rot=22, alp=0x124, size=3, data=0x58, but=0x29),
        0x1065: u(0x107d, msrc=4, spw=2, rot=22, alp=0x124, size=3, data=0x58, misc=11),
        0x107c: u(0x108c, msrc=5, spw=2, rot=22, alp=0x124, size=3, data=0x60, but=0x29),
        0x107d: u(0x108d, msrc=5, spw=2, rot=22, alp=0x124, size=3, data=0x60, misc=11),
        0x108c: u(0x10a4, msrc=6, spw=2, rot=22, alp=0x124, size=3, data=0x68, but=0x29),
        0x108d: u(0x1049, msrc=6, spw=2, rot=22, alp=0x124, size=3, data=0x6b, but=0x2d, misc=11),
        0x10a4: u(0x1049, alp=0x364, size=3, data=3, but=0x2d),
        0x10a5: u(0x1049, alp=0x364, size=3, data=3, but=0x2d, misc=11),
        0x1049: u(0x1015, 0x8, msrc=8, alp=26, size=3, data=0x1b0, but=25, misc=1),
        0x104b: u(0x1015, 0x8, msrc=8, alp=26, size=3, data=0x1b0, but=25, misc=9),
        0x1015: u(0x105d, 0x25, rot=2, alp=0x210, size=3, data=0x98, misc=2),
        0x1017: u(0x105d, 0x25, rot=2, alp=0x210, size=3, data=16, misc=2),
        0x1061: u(0x10ac, msrc=3, alp=4, size=2, data=0x50, but=0x29, misc=0),
        0x1063: u(0x10ac, msrc=3, alp=4, size=2, data=0x50, but=0x29, misc=8),
        0x10ac: u(0x10b4, msrc=4, rot=1, alp=4, size=2, data=0x58, but=0x29),
        0x10ad: u(0x10b5, msrc=4, rot=1, alp=4, size=2, data=0x58, misc=10),
        0x10b4: u(0x10bc, msrc=5, rot=1, alp=4, size=2, data=0x60, but=0x29),
        0x10b5: u(0x10bd, msrc=5, rot=1, alp=4, size=2, data=0x60, misc=10),
        0x10bc: u(0x10c2, 0x6, msrc=6, rot=1, alp=4, size=2, data=0x6a, but=0x29),
        0x10bd: u(0x10c2, 0x6, msrc=6, rot=1, alp=4, size=2, data=0x6a, misc=10),
        0x10c2: u(0x106d, spw=2, rot=22, alp=0x370, size=3, data=0x93, but=0x2d),
        0x10c3: u(0x106d, spw=2, rot=22, alp=0x370, size=3, data=0x93, but=0x2d, misc=10),
        0x106d: u(0x1020, spw=2, rot=22, alp=0x370, size=3, data=0x80, but=22, misc=28),
        0x106f: u(0x102c, spw=2, rot=22, alp=0x370, size=3, data=0x80, but=23, misc=28),
        0x102c: u(0x3f9, alp=0x364, size=3, but=4),
        0x102e: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, data=8, but=4),
        0x1020: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, data=4, but=4),
        0x1021: u(0x10c6, alp=0x364, size=3, but=19),
        0x1022: u(0x10c6, 0x5, lit=1, rot=0x30, alp=0x370, size=3, data=8, but=19),
        0x1023: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, data=4, but=4),
        0x1024: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, data=8, but=4),
        0x1025: u(0x3f9, alp=0x364, size=3, but=4),
        0x1026: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, data=8, but=4),
        0x1027: u(0x3f9, alp=0x364, size=3, but=4),
        0x10c6: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, data=4, but=4),
        0x10c7: u(0x3f9, alp=0x364, size=3, but=4),
        # MOVP and shared packed reads and writes, pp.628–630,791,795–796,801–809.
        0x3b7: u(0x120, msrc=18, spw=2, rot=0x39, alp=0x1e0, size=1, data=8, but=6),
        0x312: u(0x120, 0x8, msrc=1, alp=26, data=0x1b0, but=6, push=1),
        0x313: u(0x1018, lit=1, msrc=1, rot=0x30, alp=0x138, size=3, data=31, but=0x28),
        0x1018: u(0xff8, alp=0x364, size=3),
        0x1019: u(0x1044, spw=2, alp=0x2c7, size=3, data=0x88, but=0x25, misc=29),
        0x1044: u(0x1006, msrc=18, spw=2, rot=22, alp=0x124, size=3, data=0x98, misc=1),
        0x1045: u(0x1004, msrc=18, spw=2, rot=22, alp=0x124, size=3, data=0x98, but=25, misc=9),
        0x1006: u(0x1004, 0x5, lit=1, rot=0x30, alp=0x370, size=3, data=1, but=25),
        0x1004: u(0x100d, msrc=8, spw=3, rot=22, alp=0x3e4, size=3, data=8),
        0x1005: u(0x100e, msrc=8, spw=3, rot=22, alp=0x3e4, size=3, data=8),
        0x100d: u(0x101c, lit=1, msrc=12, spw=3, rot=0x30, alp=0x370, size=2, data=17, but=0x2c),
        0x101b: u(0x1001, 0x8, msrc=8, rot=0x39, alp=0x129, size=3, data=3, but=0x21),
        0x101c: u(0x105d, 0x25, rot=2, alp=0x210, size=3, data=0x88, push=1),
        0x101d: u(0xf70, alp=0x364, size=3, but=0x2b, push=1),
        0x1001: u(0x1051, lit=1, msrc=3, spw=3, rot=0x32, alp=0x124, size=3, data=12, misc=3),
        0x1003: u(0x1051, lit=1, msrc=3, spw=3, rot=0x32, alp=0x124, size=3, data=13, misc=11),
        0x1050: u(0x1008, msrc=8, rot=22, alp=0x11a, size=3, but=18),
        0x1051: u(0x12ce, 0x25, rot=22, alp=0x3e4, size=3, data=0x98, push=1, misc=10),
        0x1008: u(0x1000, alp=0x364, size=3, but=23, misc=1),
        0x1009: u(0x1008, 0x2e, lit=1, rot=0x30, alp=0x370, data=12, misc=3, bus=24),
        0x100c: u(0x1008, 0x25, alp=0x210, size=3, data=0x98, but=19),
        0x1000: u(0x138e, 0x1c, spw=2, alp=0x364, size=3, data=0x90),
        0x1002: u(0x1000, alp=0x364, size=3, misc=8),
        0x105d: u(0x13c1, lit=1, msrc=29, rot=0x30, alp=0x352, size=3, data=3, misc=0),
        0x12ce: u(0x179a, lit=1, msrc=29, rot=0x30, alp=0x352, size=3, data=3, push=1, misc=8),
        0x12cf: u(0x12d0, 0x7, msrc=27, spw=2, rot=2, alp=0x90, size=3, data=0x3b, but=0x2c),
        0x12d0: u(0x1120, 0x25, lit=1, msrc=7, rot=0x30, alp=0x100, size=3, data=4, but=13, misc=12),
        0x12d1: u(0xf70, alp=0x364, size=3, but=0x2b, push=1),
        0x13d9: u(0x1120, 0x25, lit=1, msrc=27, rot=0x30, alp=0x100, size=3, data=4, but=13),
        0x1120: u(0x12d6, 0x25, lit=1, msrc=27, rot=0x30, alp=0x110, size=3, data=3, but=0x25),
        0x1121: u(0x12e0, 0x25, lit=1, msrc=27, rot=0x30, alp=0x110, size=3, data=2, but=0x25),
        0x1122: u(0x12e8, 0x25, lit=1, msrc=27, rot=0x30, alp=0x110, size=3, data=3, but=16),
        0x1123: u(0x12ec, alp=0x364, size=3, but=0x25),
        0x1124: u(0x12d2, 0x2e, msrc=16, rot=22, alp=0x124, size=2, but=16, bus=24),
        0x1125: u(0x12d2, 0x2e, msrc=16, rot=22, alp=0x124, size=2, but=16, bus=24),
        0x12d2: u(0x12d4, msrc=16, rot=22, alp=0x124, size=3, but=0x29),
        0x12d3: u(0x12d4, lit=1, msrc=16, rot=0x32, alp=0x138, size=3, data=15, but=0x29, misc=0),
        0x12d4: u(0x13d9, msrc=29, rot=2, alp=0x212, size=3, data=0x1b0),
        0x12d5: u(0x13d9, msrc=29, rot=2, alp=0x212, size=3, data=0x1b0, misc=2),
        0x12d6: u(0x12da, lit=1, msrc=16, rot=0x32, alp=0x138, size=3, data=15, but=0x28),
        0x12d7: u(0x12d8, lit=1, msrc=16, rot=0x32, alp=0x138, size=3, data=0xff, but=0x29),
        0x12d8: u(0x12dc, spw=2, rot=10, alp=0x370, size=2, data=0x180, but=16),
        0x12c0: u(0x1110, alp=0x224, size=3, data=0x1b0, but=8),
        0x1113: u(0x1114, lit=1, msrc=4, spw=3, rot=0x30, alp=0x370, size=3),
        0x1114: u(0x1115, lit=1, msrc=5, spw=3, rot=0x30, alp=0x370, size=3),
        0x1115: u(0x1116, lit=1, msrc=6, spw=3, rot=0x30, alp=0x370, size=3),
        0x1116: u(0x3fff, lit=1, msrc=3, spw=3, rot=0x32, alp=0x138, data=15, but=2),
        0x12e1: u(0x12e4, msrc=16, rot=18, alp=0x100, size=3, but=0x29),
        0x12e4: u(0x12e6, 0x2e, msrc=16, rot=14, alp=0x370, size=1, but=16, bus=24),
        0x12e6: u(0x12f2, msrc=16, rot=18, alp=0x370, size=3, but=0x29),
        0x12f2: u(0x112c, lit=1, rot=0x30, alp=0x310, size=3, data=1, but=8),
        0x12f3: u(0x112c, lit=1, rot=0x30, alp=0x310, size=3, data=1, but=8, misc=2),
        0x112c: u(0x112d, msrc=5, spw=3, alp=0x24, size=3, data=0x20),
        0x112d: u(0x12f4, msrc=5, alp=0x24, size=3, data=0x30, but=0x29, misc=4),
        0x112e: u(0x12f4, msrc=6, rot=22, alp=0x124, size=3, but=0x29, misc=4),
        0x112f: u(0x3fff, alp=0x364, size=3, but=2, misc=4),
        0x12f4: u(0x3fff, alp=0x364, size=3, but=2),
        0x12f5: u(0x3fff, alp=0x364, size=3, but=2, misc=9),
        0x12e7: u(0x12e6, lit=1, msrc=16, spw=3, rot=0x32, alp=0x138, size=3, data=15, misc=0),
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
        # pp.792–795. Read from the sign end in groups of four bytes.
        0x1080: move_va(0x116a, 3),
        0x1081: move_va(0x117b, 2),
        0x1082: move_va(0x11a3, 2),
        0x1083: read(0x13cd, 2),
        0x1084: read(0x13ca, 2),
        0x116a: read(0x13c2, 0),
        0x13c2: u(0x13c3, 0x23, msrc=18, alp=0x164, data=432),
        0x13c3: save_temp(0),
        0x117b: read(0x13c4, 1),
        0x13c4: u(0x13c5, 0x23, msrc=18, alp=0x164, data=432, size=1),
        0x13c5: save_temp(1),
        0x11a3: read(0x13c6, 1),
        0x13c6: move_va(0x13c7, -1),
        0x13c7: u(0x11b8, spw=2, msrc=18, rot=14, alp=0x370, size=1, data=384),
        0x11b8: u(0x13c8, spw=3, msrc=16, rot=18, alp=0x370, bus=16),
        0x13c8: u(0x13c9, 0x23, msrc=18, alp=0x164, data=432),
        0x13c9: save_temp(2, 14, 0x3e4),
        0x13ca: move_va(0x13cb, -4),
        0x13cb: copy(0x13cc, 18, 48),
        0x13cc: u(0x1080, msrc=29, rot=2, alp=0x212, but=13, size=3, data=432),
        0x13cd: save_temp(3, 22, 0x124),
        # pp.795–797. Evaluate the sign, clear unused high temporaries.
        0x108a: u(0x12c0, 6, msrc=3, rot=24, alp=0x3e4, but=16, size=3, data=432),
        0x12c1: u(0x13ce, 6, rot=24, alp=0x3e4, size=3, data=432),
        0x13ce: u(0x1200, alp=0x224, but=9, size=3, data=432),
        **{0x1200+i: literal(target, 8, 8*(i+1))
           for i, target in enumerate((0x13cf, 0x13d0, 0x13d1, 0x12c2))},
        0x13cf: literal(0x13d0, 1),
        0x13d0: literal(0x13d1, 2),
        0x13d1: literal(0x12c2, 3),
        0x12c2: literal(0x12b4, 7, push=1),
        # pp.787,813. Swap bytes before and after the four-register
        # nibble shift that removes the sign from the packed magnitude.
        0x12b4: swap(0x13ef, 0, push=1),
        0x13ef: swap(0x13f0, 1),
        0x13f0: swap(0x13f1, 2),
        0x13f1: swap(1, 3, 0, but=2),
        **{entry: u(target, spw=2, msrc=src, rot=9, alp=0x370,
                    size=3, data=i*8, push=int(i==3))
           for i,(entry,target,src) in enumerate(((0x12b5,0x13ba,1), (0x13ba,0x13bb,2),
                                                  (0x13bb,0x12b6,3), (0x12b6,0x13ef,7)))},
        0x12b7: swap(1, 0, 0, but=2),
        # pp.797–799. Locate the first nonzero digit or take the zero exit.
        0x12c3: test_byte(0x12c4, 0),
        0x1204: test_byte(0x12c4, 0),
        0x12c4: test_byte(0x12c6, 1),
        0x12c6: test_byte(0x12c8, 2),
        0x12c8: test_byte(0x12ca, 3),
        0x12c7: literal(0x13d4, 8, 2, 0x100),
        0x12c9: literal(0x13d5, 8, 4, 0x100),
        0x12cb: literal(0x13d2, 8, 6, 0x100),
        0x12ca: literal(0x13d3, 8, 8, 0x100),
        0x13d3: u(0x1204, msrc=29, rot=2, alp=0x202, but=27, size=3, data=432),
        0x1207: u(4, 7, spw=3, msrc=25, rot=10, alp=0x1c7, misc=28, but=2, size=2, data=129),
        0x1094: u(0xfb9, 0x24, alp=0x190),
        **{entry: test_byte(0x12cc, i, 0xf0)
           for i,entry in enumerate((0x12c5,0x13d4,0x13d5,0x13d2))},
        0x12cc: u(0x13d6, spw=2, msrc=8, rot=57, alp=0x110, size=3, data=144),
        0x12cd: copy(0x13d6, 8, 18),
        0x13d6: copy(0x13d7, 0, 8),
        0x13d7: copy(0x13d8, 1, 9),
        0x13d8: u(0x1118, 7, spw=2, msrc=2, rot=22, alp=0x124, size=3, data=83, but=44),
        0x1118: copy(3, 3, 11, but=2),
        # pp.682–687. Borrow PC for the dividend, count bytes and
        # position a sign-bearing byte in the low packed temporary.
        0x1093: u(0x11fe, 0x24, rot=22, alp=0x3e4, size=3, data=19*8),
        0x11fe: u(0x1205, spw=2, msrc=5, rot=28, alp=0x118, size=1, data=12*8),
        0x1205: u(0x1099, rot=57, alp=0x3d2, size=3, data=18*8),
        0x1099: u(0x1224, spw=2, msrc=23, rot=22, alp=0x1e4, data=60, but=41),
        0x109a: u(0xf70, alp=0x364, push=1, but=43, size=3),
        0x1224: u(0x109a, spw=2, rot=57, alp=0x3d0, size=3, data=96, but=40),
        0x1225: u(0x1226, spw=2, rot=57, alp=0x3d0, misc=0, size=3, data=96, but=40),
        0x1227: literal(0x12f7, 4, 1),
        0x12f7: u(0x1165, lit=1, rot=48, alp=0x300, size=3, data=7, but=27),
        0x1167: u(0x12f8, msrc=29, lit=1, rot=48, alp=0x371, size=3),
        0x12f8: literal(0x12f9, 1),
        0x12f9: literal(0x12fa, 2),
        0x12fa: literal(0x12fb, 3),
        0x12fb: u(0x1170, msrc=4, size=3, data=144, but=27),
        0x1170: u(0x1174, rot=28, alp=0x318, but=9),
        0x1174: u(0x10c0, 7, spw=3, msrc=16, rot=10, alp=0x370, data=59, but=44),
        # pp.690–692. Remove the sign and save a four-longword
        # dividend. RNUM counts backwards while VA advances.
        0x10c0: u(0x1073, msrc=29, rot=2, alp=0x3b1, size=3, data=432, but=8),
        0x107f: u(0x1304, spw=2, rot=20, alp=0x370, size=3, data=104),
        0x1304: u(0x1180, rot=22, alp=0x3e4, size=3, data=96, but=40),
        0x1181: literal(0x12b4, 7, push=1),
        0x1182: u(0x1305, 0x25, rot=22, alp=0x3e4, size=3, data=240),
        **{0x1305+i: u(0x1306+i, spw=3, msrc=11-i, rot=22, alp=0x3e4, size=3,
                       data=(3-i)*8) for i in range(3)},
        0x1308: u(0x1185, spw=3, msrc=8, rot=22, alp=0x3e4, size=3, data=3, but=45),
        0x1185: literal(0x1309, 2, 1),
        0x1187: literal(0x1309, 2),
        0x1309: u(0x130a, spw=3, msrc=1, rot=10, alp=0x370, size=2, data=104),
        0x130a: u(0x1010, 0x25, msrc=27, lit=1, rot=48, alp=0x102, size=3, data=16),
        0x1010: u(0xf70, msrc=29, lit=1, rot=48, alp=0x371, size=3, data=11, push=1, but=43),
        0x100f: u(0x130b, 0x2e, bus=24, msrc=16, rot=22, alp=0x124, size=2),
        0x130b: u(0x1007, 0x22, msrc=29, rot=2, alp=0x3b1, size=3, data=432, but=8),
        0x1007: u(0x10d8, 7, spw=2, rot=22, alp=0x324, size=3, data=243, but=44),
        # pp.693–695. Use C for odd destination length and set
        # microprogram flags for the first quotient digit.
        0x10d8: u(0x130c, 0x25, rot=22, alp=0x3e4, size=3, data=168),
        0x130c: u(0x122e, spw=3, msrc=4, rot=23, alp=0x130, size=1, data=48, but=37),
        0x122e: literal(0x122f, 4, 1, 0x100),
        0x122f: u(0x1189, spw=3, msrc=4, alp=0x10, size=2, data=144, but=45),
        0x1189: u(0x1230, alp=0x364, size=3, but=37),
        0x118b: u(0x1230, msrc=4, rot=3, alp=0x10, data=432, but=10),
        0x1230: u(0x130d, 0x18, lit=1, rot=48, alp=0x370, size=3, data=5),
        0x1231: u(0x130d, 0x18, lit=1, rot=48, alp=0x370, size=3, data=12),
        0x130d: u(0x1068, rot=22, alp=0x3e4, size=2, data=32, but=45),
        0x1069: u(0x130f, spw=3, msrc=5, rot=22, alp=0x3e4, size=3, data=48),
        # pp.698,811,813. Save restart flags and offsets before the
        # first quotient digit. The step counter bounds repeated subtraction.
        0x130f: u(0x1310, msrc=27, alp=2, size=3, data=168),
        0x1310: u(0x1190, spw=2, alp=0x224, size=3, data=160),
        0x1190: pack(0x13f2, 2, 16, 2, push=1),
        0x13f2: u(1, 0x1c, spw=1, alp=0x364, data=128, but=2),
        0x1191: u(0x13e4, spw=3, msrc=26, size=3, data=152, misc=22, push=1),
        0x13e4: pack(0x13e5, 1, 18, 0),
        0x13e5: pack(0x13e6, 5, 18, 2),
        0x13e6: u(0x13e7, spw=2, msrc=4, rot=22, alp=0x1e4, data=24),
        0x13e7: pack(1, 3, 18, 1, but=2),
        0x1192: pack(0x1311, 0, 20, 2, misc=19),
        0x1311: u(0x1234, spw=3, msrc=12, lit=1, rot=48, alp=0x370, misc=19, size=2, data=11, but=44),
        0x1234: literal(0x1195, 0, misc=19),
        # pp.699–702. Subtract all four packed words. On borrow,
        # return through the interrupt check and add the divisor back.
        0x1195: bcd(0x1314, 8),
        0x1314: bcd(0xff2, 9),
        0xff2: bcd(0x7f6, 10, but=12),
        0x7f6: bcd(0x1236, 11, status=True, but=16),
        0x1236: literal(0x1237, 0, 15, 0x110),
        0x1237: u(0x1195, spw=3, rot=2, alp=0x10, size=3, data=435, but=45),
        0x1197: u(0xf70, push=1, alp=0x364, size=3, but=43),
        0x1196: bcd(0x1315, 8, add=True),
        0x1315: bcd(0x1316, 9, add=True),
        0x1316: bcd(0x1317, 10, add=True),
        0x1317: bcd(0x1238, 11, add=True, but=16),
        0x1238: literal(0x1318, 0, 16, 0x100, misc=8),
        0x1318: u(0x123a, msrc=5, rot=22, alp=0x124, size=3, but=40),
        0x123b: u(0x1199, msrc=4, rot=48, alp=0x110, lit=1, size=3, data=1, but=27),
        0x1199: u(0x131e, 6, msrc=1, alp=0x24, misc=0, size=3, data=432),
        # pp.707–709. Form the sign, store the final byte, restore PC and SP.
        0x131e: u(0x1246, msrc=0, rot=22, alp=0x124, misc=3, size=3, but=41),
        0x1246: literal(0x131f, 0, 12),
        0x1247: u(0x1248, msrc=4, lit=1, rot=48, alp=0x110, size=3, data=1, but=41),
        0x1249: literal(0x131f, 0, 12, 0x124, misc=2),
        0x131f: u(0x11ad, alp=0x364, size=3, data=3, but=45),
        0x11ad: u(0x124a, msrc=2, lit=1, rot=48, alp=0x120, size=3, data=1, but=41),
        0x11af: u(0x124a, msrc=2, lit=1, rot=48, alp=0x120, size=3, data=1, but=40),
        0x124a: u(0x1048, alp=0x364, misc=11, size=3, but=22),
        0x124b: u(0x1320, 0x2e, rot=22, alp=0x124, bus=24),
        0x1048: u(0x1320, 0x2e, lit=1, rot=48, alp=0x124, data=13, bus=24),
        0x104c: u(0x1320, 0x2e, rot=22, alp=0x124, misc=3, bus=24),
        0x1320: u(0x1321, spw=3, msrc=25, rot=10, alp=0x1c7, size=2, data=128),
        0x1321: u(0x1322, 0x24, alp=0x190),
        0x1322: u(0x1323, spw=2, rot=22, alp=0x370, size=3, data=160),
        0x1323: literal(0x1324, 0, 16),
        0x1324: u(0x1108, spw=2, alp=0x10, size=3, data=240),
        # Shared ASHP and CVTPL exits, pp.735,776–777.
        0x1108: u(0x138e, 0x1c, spw=2, alp=0x364, size=3, data=144),
        0x138e: u(0x138f, 5, rot=22, alp=0x3e4, size=3, data=144),
        0x138f: u(0x1349, spw=2, rot=22, alp=0x370, misc=28, size=3, data=144),
        0x1349: u(0x3f9, spw=2, rot=22, alp=0x370, size=3, data=128, but=4),
    }


def edit_program(u):
    """Exercise the MOVE 1 and END paths with a one-digit source."""
    def step(target, **kw):
        return u(target, alp=0x364, size=3, **kw)

    def read(target, src, dest, size=3, **kw):
        return u(target, alp=0x124, rot=22, msrc=src, spw=2,
                 size=size, data=8*dest, **kw)

    def imm(target, temp, value, alu=0x370, **kw):
        return u(target, lit=1, rot=48, msrc=temp, spw=3,
                 alp=alu, data=value, size=3, **kw)

    def compare(target, value):
        return u(target, lit=1, rot=48, alp=0x100, data=value, size=2, but=45)

    def inc(target, dest, **kw):
        return u(target, op=37, rot=28, alp=0x3d0, data=8*dest, spw=2, **kw)

    return {
        # Count and three addresses. Preserve the instruction stream in M2.
        0x3c1: u(0x14e8, alp=0x1f8, rot=48, msrc=18, size=1, data=31, lit=1, but=40),
        0x14e9: u(0x120, alp=0x1e4, rot=22, msrc=18, spw=2, size=1, data=8, but=6),
        0x2bc: imm(0x120, 12, 0, push=1, but=6),
        0x2bd: u(0x120, alp=0x3a4, msrc=2, spw=3, data=432, size=3, push=1, but=6),
        0x2be: u(0x14e4, alp=0x3d8, rot=22, msrc=3, spw=3, data=8, size=3),
        0x14e4: u(0x14f0, op=37, alp=16, msrc=3, data=16, size=3),
        0x14f0: read(0x1505, 18, 3, size=0, bus=16),
        0x1505: u(0x1508, alp=0x370, rot=14, msrc=18, spw=2, data=32),
        0x1508: u(0x1510, op=37, alp=36, msrc=2, data=432, size=3),
        0x1510: u(0x14ea, alp=0x3e4, rot=22, size=3, data=8, but=9),
        0x14eb: u(0x1518, alp=0x110, rot=57, msrc=2, spw=2, data=136, size=3),
        0x1518: read(0x152e, 1, 16),
        0x152e: read(0x154a, 3, 21),
        # Select sign, establish fill and save PC before scanning the pattern.
        0x154a: imm(0x1556, 2, 32),
        0x1556: step(0x1506, rot=24, msrc=4, but=55, misc=10),
        0x1506: imm(0x1566, 3, 12, op=5, misc=11),
        0x1507: imm(0x1558, 3, 4, op=5),
        0x1558: u(0x1573, alp=0x124, rot=54, msrc=2, spw=3, data=32, lit=1, size=3),
        0x1566: u(0x1573, alp=0x124, rot=54, msrc=2, spw=3, data=45, lit=1, size=3),
        0x1573: read(0x157a, 2, 18),
        0x157a: read(0x157e, 26, 2, misc=29),
        0x157e: u(0x158b, op=36, alp=0x2c7, spw=2, data=152, size=3),
        0x158b: step(0x14e2, op=4, msrc=8, spw=3),
        0x14e2: u(0x14e0, op=7, alp=0x1e4, rot=22, msrc=23, spw=2, data=7, but=44),
        0x14e0: u(0x14fb, alp=0x370, rot=9, size=3, but=8),
        0x14fb: compare(0x1509, 5),
        0x1509: compare(0x1519, 129),
        0x150b: u(0x1500, alp=0x3e4, rot=22, size=3, but=8),
        0x1519: compare(0x1529, 176),
        0x152b: u(0x150f, alp=0x3e4, rot=22, msrc=3, spw=3, size=3, but=8),
        0x151f: imm(0x151c, 3, 15, 0x120, but=40),
        # Fetch high nibble, choose fill or ASCII digit, store and loop.
        0x151c: step(0x1531),
        0x1531: step(0x15f2, push=1),
        0x15f2: u(0x1588, alp=0x3c0, rot=22, msrc=10, spw=3, data=128, size=2, but=45),
        0x1588: u(0x1526, alp=0x3d0, rot=57, spw=2, data=128, size=3, but=9),
        0x1526: inc(0x14e3, 17),
        0x14e3: u(0x15f6, bus=16, alp=0x364, rot=59, data=4, lit=1),
        0x15f6: u(0x1562, op=7, alp=0x370, rot=5, msrc=18, spw=2, size=3, data=43, but=44),
        0x1562: imm(1, 5, 15, 0x120, but=2),
        0x1532: u(0x1550, alp=0x120, rot=48, msrc=5, push=1, data=15, lit=1, size=3, but=40),
        0x1550: imm(0x15d2, 8, 1, 0x124, misc=8),
        0x1551: step(0x1560, but=16),
        0x15d2: u(0x1561, op=5, alp=0x138, rot=28, msrc=8, spw=3, size=2, misc=2),
        0x1560: u(0x1606, alp=0x3e4, rot=22, msrc=5, spw=3, data=144, size=3),
        0x1561: imm(0x1606, 5, 48, 0x110),
        0x1606: u(0x14f2, op=37, alp=0x3e4, rot=22, data=168, size=3),
        0x14f2: u(0x1570, op=46, bus=24, alp=0x124, rot=22, msrc=5, but=11),
        0x1570: inc(1, 21, but=2),
        0x1533: imm(0x1530, 3, 1, 0x100, but=41),
        0x1530: step(0x14e2),
        # Restore source, pattern address and instruction stream.
        0x1500: step(0x1633),
        0x1633: u(0x1578, alp=0x3e4, rot=22, data=128, size=3, but=40),
        0x1579: read(0x1636, 1, 16),
        0x1636: u(0x163b, alp=0x370, rot=22, spw=2, data=144, size=3),
        0x163b: u(0x1642, alp=24, msrc=1, spw=3, data=432, size=3),
        0x1642: u(0x1646, alp=48, msrc=1, spw=2, data=136, size=3),
        0x1646: u(0x164a, alp=0x110, rot=57, msrc=26, spw=2, data=152, size=3),
        0x164a: u(0x164e, op=36, alp=36, msrc=2, data=432, size=3, misc=28),
        0x164e: imm(0x150a, 8, 8, 0x138, but=18),
        0x150e: u(0x150a, op=0, alp=0x138, rot=50, msrc=8, data=8, lit=1, size=3),
        0x150a: u(0x3f9, alp=0x370, rot=22, spw=2, data=160, size=3, but=4),
    }


def crc_restart(u):
    """Independent microcode for the missing CR.CRC.RES listing.

    FLOAT.MIC p.420 describes the restart sequence. The location index
    on pp.1401,1403–1404 identifies the slots for lines 17602–17640.
    Only the entry and available slots are taken from the index.
    """
    return {
        0x278: u(0x6e0, spw=3, msrc=1, rot=10, alp=0x370, size=1, data=144),
        0x6e0: u(0x71b, spw=2, msrc=1, rot=22, alp=0x1e4, data=56),
        0x71b: u(0x719, spw=2, msrc=25, alp=0x10, data=56, size=3, push=1),
        0x71c: u(0x6e1, op=36, rot=22, alp=0x3e4, data=152, size=3),
        0x6e1: u(0x671, spw=3, msrc=2, rot=22, alp=0x3e4, data=144, size=3, but=27),
        # A stream fault retries the byte with the count already decremented.
        0x671: u(0x664, spw=2, msrc=2, rot=22, alp=0x1e4, data=144, size=1, misc=1),
        # A table fault retries both nibble lookups using the saved XOR.
        0x673: u(0x71d, spw=2, msrc=2, rot=22, alp=0x1e4, data=144, size=1, misc=9),
        0x71d: u(0x71e, spw=3, msrc=0, rot=22, alp=0x3e4, data=128, size=3),
        0x71e: u(0x668, msrc=0, rot=22, alp=0x125, size=3, misc=20),
    }


def crc_program(u):
    """FLOAT.MIC pp.421–423, byte stream, nibble lookup and fault packing."""
    def copy(target, src, dest, size=3, cc=0, **kw):
        return u(target, alp=0x124, rot=22, msrc=src, spw=2,
                 size=size, data=8*dest+cc, **kw)

    return {
        # CRC pack, FLOAT.MIC p.423 and IANDE.MIC p.959.
        0xfc3: u(0x717, msrc=26, spw=2, rot=22, alp=0x124, size=3, data=0x98),
        0x717: u(0x718, 0x24, rot=22, alp=0x3e4, size=3, data=0x38, misc=3),
        0x718: u(0x620, msrc=25, spw=2, alp=0x30, size=3, data=0x38, but=23),
        0x620: u(0xfe2, msrc=7, spw=2, rot=14, alp=0x3e4, size=1, data=0x90),
        0x622: u(0x71a, lit=1, msrc=7, spw=3, rot=0x35, alp=0x124, size=3, data=8),
        0x71a: u(0x620, spw=2, alp=0x2c7, size=3, data=0x80),
        0x381: copy(0x100, 18, 3, but=6),
        0x224: copy(0x100, 18, 1, push=1, but=6),
        0x225: u(0x120, alp=0x1e4, rot=22, msrc=18, spw=2, size=1, data=32, but=6, push=1),
        0x226: copy(0x719, 3, 17, misc=29, push=1),
        0x719: u(0x716, alp=0x370, rot=48, msrc=12, spw=3, size=3, lit=1, data=3),
        0x716: u(1, alp=0x364, rot=59, lit=1, data=2, but=2),
        0x227: copy(0x710, 26, 7),
        0x710: copy(0x720, 18, 19, op=36),
        0x720: u(0x711, op=5, alp=0x370, rot=48, lit=1, size=3),
        0x711: copy(0x712, 1, 16, size=2, cc=2),
        0x712: copy(0x6de, 4, 18, but=41),
        0x6df: u(0x664, alp=0x3d0, rot=57, spw=1, data=144, size=2, misc=1, but=44),
        0x664: u(0x715, alp=0x1e4, rot=22, msrc=23, spw=2, data=4),
        0x715: u(0x668, alp=0x35, spw=3, size=3, data=128, misc=20),
        0x668: u(0x66c, op=39, alp=0x370, rot=15, spw=2, size=3, data=16, misc=9, but=41, push=1),
        0x66d: u(0x66c, op=37, alp=0x3d0, rot=41, msrc=2, size=3, data=136, push=1),
        0x66c: u(2, alp=0x370, rot=9, msrc=18, spw=2, size=3, but=2),
        0x66f: u(2, bus=16, alp=0x364, size=2, but=2),
        0x66a: u(0x668, alp=0x34, msrc=18, spw=2, size=3, but=12),
        0x669: copy(0x6df, 0, 16, size=2, cc=2),
        0x666: copy(0x713, 26, 19, misc=28),
        0x713: u(0x6de, alp=0x370, rot=22, spw=2, size=3, data=144),
        0x6de: u(0x714, op=36, alp=0x3e4, rot=22, size=3, data=56, misc=28),
        0x714: u(0x3f9, alp=0x370, rot=22, spw=2, size=3, data=136, but=4),
    }
