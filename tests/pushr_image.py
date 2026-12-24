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
        0xca6: u(0xc35, 0x23, lit=1, msrc=2, rot=0x3e, alp=0x120, data=63),
        0xc35: u(0xc4a, but=0x37, msrc=18, rot=0x27, alp=0x24, data=0x36 << 3),
        0xc4b: u(0xc00, but=8, rot=0x2c, alp=0x3dc),
        0xc4a: u(0, but=4, data=sp, size=2, spw=2, rot=0x1c, alp=0x3d0),
    }
    for reg in range(14):
        rows[0xc00 + reg * 2] = u(0xc50 + reg, 0x2e, data=(16 + reg) << 3, **write)
        rows[0xc50 + reg] = u(0xc60 + reg, 0x25, **dec)
        rows[0xc60 + reg] = u(0xc35, 0x23, lit=1, msrc=18, rot=0x30 if reg < 10 else 0x3e,
                              alp=0x120, data=(1 << (reg if reg < 10 else reg - 8)) - 1)
    return rows
