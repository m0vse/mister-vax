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
