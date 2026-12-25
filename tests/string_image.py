"""Synthetic CHAR.MIC paths for the no-interrupt CMPC3 test."""


def string_program(u):
    def copy(target, src, dst, op=2, **kw):
        return u(target, op, msrc=src, spw=2, data=dst << 3, rot=22, alp=0x124, **kw)

    def advance(target, size, **kw):
        return u(target, 0x25, spw=2, data=19 << 3, size=size,
                 rot=28 if size else 57, alp=0x3d0 if size else 0x3c0, **kw)

    return {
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
        0xa7a: u(0xb28, bus=16),
        0xb28: u(0xb5a, msrc=18, data=105, alp=0x170, but=0x28),
        0xb5b: u(0xb5c, spw=2, data=128, rot=57, alp=0x3d2, but=0x28),
        0xb5c: advance(0xa70, 0, but=14),
        0xb5d: advance(0xb53, 0),
        # Restore the instruction stream from PCBACK and the saved byte count.
        0xb5a: u(0xa60, 0x24, msrc=26, spw=2, data=136, rot=57, alp=0x110),
        0xa60: u(0xac8),
        0xb53: copy(0xac8, 26, 17),
        0xac8: u(0xaaa, misc=28, spw=3, data=144, size=2, rot=10, alp=0x370, push=1),
        0xaaa: u(0xab0, spw=3, lit=1, rot=48, data=63, alp=0x120),
        0xab0: u(1, 0x24, msrc=25, alp=0x10, but=2),
        0xac9: u(0xb54, spw=3, msrc=2, data=136, rot=22, alp=0x3e4),
        0xb54: u(0, spw=2, data=144, rot=22, alp=0x324, but=4),
    }
