"""Synthetic PUSHR exercise for CI without a DEC firmware image."""


def pushr_program(u):
    # Always rescan the remaining mask after a store. The original listing
    # optimizes consecutive registers using additional bit tests.
    sp = 30 << 3
    dec = dict(rot=0x1c, alp=0x3c0, size=2, data=sp, spw=2)
    write = dict(bus=0x18, size=2, alp=0x3e4, rot=0x16)
    rows = {
        0x3a6: u(0xca2, data=sp, spw=3, alp=0x3e4, rot=0x16),
        0xca2: u(0xca8, 0x25, lit=1, data=60, rot=0x30, alp=0x100),
        0xca8: u(0xc90, bus=0x1d, but=0x1e, msrc=18, size=1, spw=2,
                 data=2 << 3, alp=0x1e4, rot=0x16),
        0xc9f: u(0xcb1, but=0x2d, msrc=18, size=1, alp=0x12d),
        0xcb3: u(0xccd, 0x25, **dec),
        0xccd: u(0xcb1, 0x2e, data=sp, rot=0x1c, alp=0x3d0, size=2, bus=0x18),
        0xcb1: u(0xca6, 0x25, **dec),
        0xca6: u(0xc35, 0x23, misc=11, lit=1, msrc=2, rot=0x3e, alp=0x120, data=63),
        0xc35: u(0xc4a, but=0x37, msrc=18, rot=0x27, alp=0x24, data=0x36 << 3),
        0xc4b: u(0xc00, but=8, rot=0x2c, alp=0x3dc),
        0xc4a: u(0xc48, but=0x13, msrc=3, spw=2, data=4 << 3, size=1, alp=0x164),
        0xc49: u(0, but=4, data=sp, size=2, spw=2, rot=0x1c, alp=0x3d0),
    }
    # CALLG and PUSHR share the mask scan. The frame sequence here
    # covers aligned stacks and a zero entry mask with no IV or DV.
    rows.update({
        0x3a5: u(0xc1b, 0x25, msrc=18, alp=0x24, data=0x36 << 3, misc=8),
        0xc1b: u(0xc1e, msrc=18, alp=0xc7, spw=2, but=0x19),
        0xc1e: u(0xc1c, msrc=6, spw=3, size=1, bus=0x10, data=sp, rot=22, alp=0x3e6, but=0xe),
        0xc1c: u(0xc23, 0x25, lit=1, rot=0x30, alp=0x300, data=68),
        0xc23: u(0xc4c, 4, msrc=3, spw=3, bus=0x1d, but=0x1e, lit=1, rot=0x3b, data=16),
        0xc4f: u(0xc3c, msrc=18, lit=1, rot=0x35, data=3, alp=0x120, but=0x28),
        0xc3d: u(0xc29, msrc=18, spw=2, rot=0x29, alp=0x370, data=4 << 3),
        0xc29: u(0xc3e, msrc=5, spw=3, alp=0xe4, data=4 << 3, size=1),
        0xc3e: u(0xc31, 0x25, spw=2, rot=28, alp=0x300, data=sp, size=2),
        0xc31: u(0xc33, 0x23, msrc=18, alp=0x164, size=1, data=0x36 << 3),
        0xc33: u(0xc35, 0x23, msrc=18, alp=0x120, lit=1, rot=0x3e, data=15),
        0xc48: u(0xc40, msrc=26, spw=2, data=7 << 3, rot=22, alp=0x124),
        0xc40: u(0xc85, 0x2e, msrc=7, bus=0x18, size=2, rot=22, alp=0x124, push=1),
        0xc41: u(0xc42, msrc=4, spw=3, lit=1, data=511, rot=0x31, alp=0x138),
        0xc42: u(0xc86, 0x2e, data=29 << 3, push=1, **write),
        0xc44: u(0xc45, 0x2e, data=28 << 3, **write),
        0xc45: u(0xc50, 0x25, but=0x10, **dec),
        0xc51: u(0xc85, 0x2e, msrc=4, bus=0x18, size=2, lit=1, rot=0x36, data=255, alp=0x138, push=1),
        0xc52: u(0xc37, 0x24, alp=0x3a4, data=0x36 << 3),
        0xc37: u(0xc39, msrc=27, spw=2, data=29 << 3, rot=22, alp=0x124),
        0xc39: u(0xc3b, msrc=3, spw=3, lit=1, rot=0x38, data=272, alp=0x120),
        0xc3b: u(0xc46, 0x2e, bus=0x18, size=2, lit=1, rot=0x30, alp=0x370),
        0xc46: u(0xc53, msrc=0, spw=2, rot=22, alp=0x124, data=28 << 3),
        0xc53: u(0xc54, msrc=23, data=(5 << 3) | 4, size=1, rot=22, alp=0x3e4, but=0x1b),
        0xc54: u(0, 0, msrc=3, data=0x36 << 3, alp=0x24, but=4),
        0xc85: u(1, 0x25, but=2, **dec),
        0xc86: u(2, 0x25, but=2, **dec),
    })
    for reg in range(14):
        rows[0xc00 + reg * 2] = u(0xc70 + reg, 0x2e, data=(16 + reg) << 3, **write)
        rows[0xc70 + reg] = u(0xc60 + reg, 0x25, **dec)
        rows[0xc60 + reg] = u(0xc35, 0x23, lit=1, msrc=18, rot=0x30 if reg < 10 else 0x3e,
                              alp=0x120, data=(1 << (reg if reg < 10 else reg - 8)) - 1)
    return rows
