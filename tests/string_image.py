"""Synthetic CHAR.MIC paths for the no-interrupt CMPC3 and LOCC/SKPC tests."""


def string_program(u):
    def copy(target, src, dst, op=2, **kw):
        return u(target, op, msrc=src, spw=2, data=dst << 3, rot=22, alp=0x124, **kw)

    def advance(target, size, **kw):
        return u(target, 0x25, spw=2, data=19 << 3, size=size,
                 rot=28 if size else 57, alp=0x3d0 if size else 0x3c0, **kw)

    return {
        # CHAR.MIC pp.546,578,584–585. CMPC5 shares the operand
        # fetch with MOVC5 and the common prefix loop with CMPC3.
        0xa3d: u(0xb52, spw=2, rot=22, alp=0x300, size=2, data=129, but=0x28),
        0xaca: u(0xb26, spw=3, msrc=12, lit=1, rot=48, alp=0x370, data=8),
        0xb26: u(0xa88, spw=2, msrc=10, rot=22, alp=0x126, size=2, data=128, but=45),
        0xa89: u(0xac8),
        0xa62: copy(0xad1, 10, 4, size=3, but=27),
        0xad1: u(0xb53, spw=2, misc=1, msrc=10, alp=0x10, size=3, data=128),
        0xad3: u(0xac8, misc=1, alp=0x202, size=3, data=32),
        # CHAR.MIC pp.585–589. Compare the excess of the first or
        # second source to TEMP5. Both paths use 4-byte chunks and
        # back up PC to locate a differing byte.
        0xa88: u(0xb37, lit=1, msrc=6, spw=3, rot=54, alp=0x370, data=2, push=1),
        0xa8a: u(0xb2e, 0x24, msrc=27, alp=0x24, data=54<<3),
        0xb2e: u(0xb33, spw=2, rot=22, alp=0x332, data=128),
        0xb33: u(0xb99, lit=1, msrc=6, spw=3, rot=54, alp=0x370, data=4),
        0xa8b: u(0xaaa, misc=28, spw=3, data=144, size=2, rot=10, alp=0x370, push=1),
        0xa8c: u(0xb54, spw=3, msrc=2, data=136, rot=22, alp=0x3e4),
        0xad5: u(0x147c, msrc=26, rot=22, alp=0x124, but=14),
        0xad6: copy(3,26,17,but=2),
        0xb60: copy(3,26,17,but=2),
        0xb98: u(3, spw=2, msrc=26, data=136, rot=57, alp=0x110, but=2),
        0xb9a: u(0xac8, spw=2, rot=22, alp=0x370, data=128),
        0xae6: u(0xb9a, spw=2, msrc=26, data=152, rot=57, alp=0x110),
        0xae2: copy(0xb9a,26,19), 0xb66: copy(0xb9a,26,19),
        0x173b: u(0, spw=2, rot=57, alp=0x312, data=128, but=2),
        **{a: u(0xb98, alp=0x3e6, data=54<<3) for a in (0xada,0x173a)},
        **{a: u(t, lit=1, rot=48, alp=0x300, data=4, but=27, misc=m)
           for a,t,m in ((0xb37,0xad5,16),(0xb99,0xae1,1))},
        **{a: u(t, msrc=23, data=45, alp=0x140, but=45)
           for a,t in ((0xad7,0xada),(0xadf,0xada),(0x147d,0x173a))},
        **{a: u(0xae6, msrc=23, data=45, alp=0x170, but=45) for a in (0xae3,0xaeb)},
        **{a: u(t, msrc=23, data=45, size=2, alp=fn, but=40)
           for a,t,fn in ((0x147c,0xb5e,0),(0xb62,0xb5e,0),
                          (0xae1,0xb64,0x30),(0xb68,0xb64,0x30))},
        **{a: u(t, spw=2, rot=57, alp=0x312, data=128, but=41)
           for a,t in ((0xadb,0xad6),(0xae7,0xae2))},
        **{a: u(t, 0x24, msrc=26, lit=1, rot=48, data=4, alp=0x100)
           for a,t in ((0xb5e,0xad7),(0xb64,0xae3))},
        **{a: u(t, spw=2, rot=28, alp=0x302, size=2, data=128, but=41)
           for a,t in ((0xb5f,0xb60),(0xb65,0xb66))},
        **{a: u(t, rot=28, alp=0x3c0, size=2, data=128, but=27)
           for a,t in ((0xb61,0xadd),(0xb67,0xae9))},
        0xadd: u(0xb62), 0xae9: u(0xb68),
        # MATCHC, CHAR.MIC pp.553–555. Park the object in R2/R3
        # and use PC to fetch the source, sharing LOCC and CMPC3.
        0x3b6: u(0x120, spw=2, msrc=18, data=8, alp=0x1e4, rot=22, size=1, but=6),
        0x320: copy(0x100,18,2,push=1,but=6),
        0x321: u(0x120, msrc=18, data=54<<3, alp=0x166, size=1, push=1, but=6),
        0x322: u(0xa8e, spw=2, msrc=1, rot=22, alp=0x125, data=145, misc=29, size=1, push=1),
        0x323: copy(0xaa2,18,17,0x24,push=1,misc=11),
        0xaa2: copy(1,2,19,0x25,but=2),
        0x324: u(0x3eb, spw=2, rot=22, alp=0x324, data=128),
        0x3eb: u(0xb7a, alp=0x3a4, data=54<<3, but=40),
        0xab2: u(0xab4, spw=2, msrc=8, alp=0x20, data=144),
        0xab4: u(4, spw=2, msrc=12, alp=0x24, data=144, but=2),
        # pp.597–600. Reject an object longer than the source,
        # fetch its first byte and stage the restart offset.
        0xb7a: u(0xba1, alp=0x280, but=45, size=2),
        0xba3: u(0x3ec, 0x24, msrc=26, alp=0x10, data=128),
        0x3ec: copy(0x3ed,27,17),
        0x3ed: u(0xb78, rot=22, alp=0x3e6, data=54<<3),
        0xb7b: copy(0xb78,27,17),
        0xb78: copy(0xaa5,26,19,misc=28,push=1),
        0xb79: u(0xb9c, spw=2, msrc=1, rot=22, alp=0x1e4, size=1, data=128),
        0xb9c: u(0, spw=2, rot=22, alp=0x324, data=144, but=4),
        0xba1: u(0xb9e, spw=3, msrc=12, lit=1, rot=48, alp=0x370, data=7),
        0xb9e: u(0xb9f, spw=3, msrc=8, lit=1, rot=58, alp=0x370, data=0x13f),
        0xb9f: u(0xb9d, bus=16),
        0xb9d: u(0xa90, spw=2, msrc=18, rot=22, alp=0x1e4, data=43, but=44),
        0xa90: u(0xab2, spw=3, msrc=12, lit=1, rot=49, alp=0x370, data=4, push=1),
        0xa94: u(0xaf6, spw=3, msrc=12, lit=1, rot=48, alp=0x370, data=6),
        0xaf5: u(0xb00, spw=3, msrc=10, rot=22, alp=0x3e7, data=128, but=40),
        0xb00: u(0xbcd, spw=3, msrc=6, lit=1, rot=54, alp=0x370, data=1),
        0xb01: copy(0xaa5,26,19,misc=8,push=1),
        0xbcd: u(0xb76, spw=2, msrc=1, rot=22, alp=0x127, data=128),
        0xb76: u(0xa99, msrc=10, data=8, misc=0, but=27),
        0xa99: u(0xab2, spw=3, msrc=12, lit=1, rot=49, alp=0x370, data=8, push=1),
        0xa9d: u(0xa39, spw=3, msrc=12, lit=1, rot=48, alp=0x370, misc=11),
        0xa9b: u(0xaa5, spw=3, msrc=2, rot=22, alp=0x3e4, data=136, misc=8, push=1),
        0xa9c: u(0xb7d, spw=2, msrc=10, alp=0x10, data=16),
        # Mismatch retries start one byte after the candidate.
        0xb55: u(0xb7c, rot=22, alp=0x3e4, data=129, misc=29, size=2, but=40),
        0xb7c: u(0xba2, alp=0x3b1, data=128),
        0xba2: u(0xb77, spw=2, alp=0x380, data=136),
        0xb77: u(0xba4, 0x24, spw=2, rot=57, alp=0x3c0, data=136),
        0xba4: u(0xba5, 0x25, spw=2, alp=0x380, data=152),
        0xba5: u(0xba1, spw=2, msrc=10, rot=57, alp=0x110, data=128),
        0xb7d: copy(0xb02,2,19),
        0xb02: copy(0xb7e,27,17,misc=28,but=16),
        0xb7e: u(0, spw=2, msrc=10, data=144, alp=0x80, but=4),
        0xb7f: u(0xb1b, spw=2, msrc=1, rot=22, alp=0x124, data=129),
        0xb1b: u(0, spw=2, rot=22, alp=0x370, data=144, but=4),
        # LOCC, CHAR.MIC pp.552,554,594. Borrow the instruction stream
        # for byte reads, holding the return PC in Q until the exit.
        0x3b5: u(0x100, spw=2, msrc=18, data=40, rot=22, alp=0x1e4, but=6),
        0x30a: u(0x120, push=1, msrc=18, size=1, data=54<<3, alp=0x166, but=6),
        0x30b: u(0xae4, misc=29, msrc=26, rot=22, alp=0x125),
        0xae4: copy(0xa9a, 18, 17, 0x24, push=1),
        0xa9a: u(0xaa0, spw=3, msrc=5, size=2, rot=14, alp=0x124),
        0xaa0: u(1, spw=3, msrc=5, size=1, rot=14, alp=0x124, but=2),
        0xae5: u(0xa46, spw=3, msrc=12, lit=1, rot=48, alp=0x370, data=6, but=25),
        0xa46: u(0xaf6, spw=2, size=1, rot=22, alp=0x300, data=129, but=40),
        **{a: u(0xafa, msrc=23, data=44, alp=0x140, but=45) for a in (0xaf6, 0xb74)},
        0xafa: u(0xb72, spw=2, size=1, rot=57, alp=0x3d2, data=129, but=41),
        0xafb: u(0xaf5, 0x24, spw=2, msrc=26, data=136, rot=57, alp=0x110, but=25),
        0xb72: copy(0xaf5, 26, 17, misc=28, but=25),
        0xb73: u(0xb74, but=44),
        0xaf7: u(2, 0x24, misc=28, alp=0x3a4, data=54<<3),
        # SKPC uses the CMPC5 fill loop (CHAR.MIC pp.586–587,595).
        0xa47: u(0xafc, spw=2, rot=22, alp=0x300, size=1, data=0x81, but=0x28),
        0xafc: u(0xad5, lit=1, rot=0x30, alp=0x300, size=3, data=4, but=27, push=1, misc=1),
        0xafd: u(0x2, 0x24, alp=0x3a4, size=3, data=0x1b0, misc=28),
        0xaff: u(0xafd, rot=22, alp=0x3e4, size=1, data=0x81),
        # Save length and both addresses, then use PC as the source pointer.
        0x3ae: u(0x120, spw=2, msrc=18, data=8, size=1, alp=0x1e6, rot=22, but=6),
        0x302: copy(0x120, 18, 2, push=1, but=6),
        0x303: u(0xa64, msrc=6, spw=3, lit=1, rot=54, data=1, alp=0x370),
        0xa64: u(0xa6c, misc=29, spw=2, data=18<<3, rot=22, alp=0x370),
        0xa6c: copy(0xa8e, 18, 19, 0x25, push=1),
        0xa8e: copy(0xa96, 26, 4),
        0xa96: u(0xa98, msrc=25, spw=2, data=32, alp=0x30),
        0xa98: u(1, msrc=4, spw=2, data=18<<3, rot=14, alp=0x3e4, but=2),
        0xa6d: u(0xa45, msrc=9, spw=3, rot=22, alp=0x370),
        0xa45: u(0xa54, msrc=12, spw=3, rot=22, alp=0x370),
        0xa54: copy(0xa38, 2, 17, 0x24, but=0x19),
        0xa39: u(0xb52, spw=2, rot=22, alp=0x300, size=2, data=129, but=0x28),
        0xb52: copy(0xa70, 27, 19, but=14),
        # If aligned with four bytes available, compare longwords.
        0xa70: u(0xa79, data=128, size=2, rot=28, alp=0x3c0, but=27),
        **{addr: u(0xa80, msrc=23, spw=2, data=108, size=2, rot=22, alp=0x124) for addr in (0xa79, 0xa81)},
        0xa80: u(0xb2c, bus=16, size=2),
        0xb2c: u(0xb56, msrc=18, data=105, size=2, alp=0x30, but=0x28),
        0xb57: u(0xb58, spw=2, data=128, size=2, rot=28, alp=0x3c2, but=0x29),
        0xb58: advance(0xb53, 2),
        0xb59: u(0xacd, data=128, size=2, rot=28, alp=0x3c0, but=27),
        0xacd: advance(0xa81, 2),
        0xacf: advance(0xa71, 2),
        # Replay a mismatched longword as bytes to locate the first difference.
        0xb56: u(0xa71, 0x24, msrc=26, lit=1, rot=48, data=4, alp=0x100),
        **{addr: u(0xa7a, msrc=23, spw=2, data=104, rot=22, alp=0x1e4)
           for addr in (0xa71, 0xa7b)},
        # p.1406 assigns line 23768 to B2B. B28 is the unpack path.
        0xa7a: u(0xb2b, bus=16),
        0xb2b: u(0xb5a, msrc=18, data=105, alp=0x170, but=0x28),
        0xb5b: u(0xb5c, spw=2, data=128, rot=57, alp=0x3d2, but=0x28),
        0xb5c: advance(0xa70, 0, but=14),
        0xb5d: advance(0xb53, 0),
        # Restore the instruction stream from PCBACK and the saved byte count.
        0xb5a: u(0xa60, 0x24, msrc=26, spw=2, data=136, rot=57, alp=0x110, but=23, size=3),
        0xa60: u(0xac8),
        0xb53: copy(0xac8, 26, 17, but=23, size=3),
        0xac8: u(0xaaa, misc=28, spw=3, data=144, size=2, rot=10, alp=0x370, push=1),
        0xaaa: u(0xab0, spw=3, lit=1, rot=48, data=63, alp=0x120),
        0xab0: u(1, 0x24, msrc=25, alp=0x10, but=2),
        0xac9: u(0xb54, but=19, spw=3, msrc=2, data=136, rot=22, alp=0x3e4),
        0xb54: u(0, spw=2, data=144, rot=22, alp=0x324, but=4),
    }
