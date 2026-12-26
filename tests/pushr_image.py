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
        # MISQUE.MIC pp.510-511. Retry with the exact stack footprint.
        0xc9d: u(0xcc7, msrc=18, spw=2, rot=22, alp=0x1e4, size=1, misc=23),
        0xc9e: u(0xcc7, msrc=18, spw=2, rot=22, alp=0x1e4, size=1, misc=23),
        0xca9: u(0x179a, 0x25, alp=0x30, size=3, data=0xf0, push=1),
        0xcaa: u(0xcb1, but=0x2d, msrc=18, size=1, alp=0x12d),
        0xca8: u(0xc9c, push=1, bus=0x1d, but=0x1e, msrc=18, size=1, spw=2,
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
    # CALLG, CALLS and PUSHR share the mask scan. The frame sequence here
    # includes the two alignment branches on PCALL.MIC p.488.
    rows.update({
        0x3a5: u(0xc1b, 0x25, msrc=18, alp=0x24, data=0x36 << 3, misc=8),
        0xc1b: u(0xc1e, msrc=18, alp=0xc7, spw=2, but=0x19),
        0xc1e: u(0xc1c, msrc=6, spw=3, size=1, bus=0x10, data=sp, rot=22, alp=0x3e6, but=0xe),
        0xc1f: u(0xc20, msrc=6, spw=3, size=1, bus=0x10, data=sp, rot=22, alp=0x3e6, but=0xe),
        0xc1d: u(0xc1c, lit=1, msrc=2, spw=3, rot=0x30, alp=0x33a, size=3, data=3, misc=0),
        0xc21: u(0xc20, lit=1, msrc=2, spw=3, rot=0x30, alp=0x33a, size=3, data=3, misc=0),
        0xc20: u(0xc23, 0x25, lit=1, rot=0x30, alp=0x300, data=72),
        0xc3f: u(0xc2b, 0x25, size=2, rot=28, alp=0x3c0, data=sp),
        0xc2b: u(0xc2d, 0x2e, bus=0x18, size=2, rot=22, alp=0x124),
        0xc2d: u(0xc2f, spw=3, lit=1, rot=0x30, alp=0x300, data=8),
        0xc2f: u(0xc31, 0x25, spw=2, rot=22, alp=0x124, data=sp),
        0xc43: u(0xc42, msrc=4, spw=3, lit=1, data=2, rot=0x31, alp=0x124),
        0xc47: u(0xc53, size=2, msrc=6, spw=2, data=28 << 3, rot=28, alp=0x100),
        0xc1c: u(0xc23, 0x25, lit=1, rot=0x30, alp=0x300, data=68),
        0xc23: u(0xc4c, 4, msrc=3, spw=3, bus=0x1d, but=0x1e, lit=1, rot=0x3b, data=16),
        0xc4f: u(0xc3c, msrc=18, lit=1, rot=0x35, data=3, alp=0x120, but=0x28),
        0xc3d: u(0xc29, msrc=18, spw=2, rot=0x29, alp=0x370, data=4 << 3),
        0xc29: u(0xc3e, but=0x19, msrc=5, spw=3, rot=22, alp=0x3e4, data=4 << 3, size=1),
        0xc3e: u(0xc31, 0x25, spw=2, rot=28, alp=0x300, data=sp, size=2),
        0xc31: u(0xc33, 0x23, msrc=18, alp=0x164, size=1, data=0x36 << 3),
        0xc33: u(0xc35, 0x23, msrc=18, alp=0x120, lit=1, rot=0x3e, data=15),
        0xc48: u(0xc40, msrc=26, spw=2, data=7 << 3, rot=22, alp=0x124),
        0xc40: u(0xc85, 0x2e, msrc=7, bus=0x18, size=2, rot=22, alp=0x124, push=1),
        0xc41: u(0xc42, but=0x19, msrc=4, spw=3, lit=1, data=511, rot=0x31, alp=0x138),
        0xc42: u(0xc86, 0x2e, data=29 << 3, push=1, **write),
        0xc44: u(0xc45, 0x2e, data=28 << 3, **write),
        0xc45: u(0xc50, 0x25, but=0x10, **dec),
        0xc50: u(0xc87, lit=1, rot=0x3b, alp=0x364, size=3, data=30, push=1),
        0xc87: u(0x1, msrc=6, spw=2, rot=0x29, alp=0x3e4, size=3, data=0x20, but=2),
        0xc51: u(0xc85, 0x2e, msrc=4, bus=0x18, size=2, lit=1, rot=0x36, data=255, alp=0x138, push=1),
        0xc52: u(0xc37, 0x24, alp=0x3a4, data=0x36 << 3),
        0xc37: u(0xc39, msrc=27, spw=2, data=29 << 3, rot=22, alp=0x124),
        0xc39: u(0xc3b, msrc=3, spw=3, lit=1, rot=0x38, data=272, alp=0x120),
        0xc3b: u(0xc46, 0x2e, but=0x19, bus=0x18, size=2, lit=1, rot=0x30, alp=0x370),
        0xc46: u(0xc53, msrc=0, spw=2, rot=22, alp=0x124, data=28 << 3),
        0xc53: u(0xc54, msrc=23, data=(5 << 3) | 4, size=1, rot=22, alp=0x3e4, but=0x1b),
        0xc55: u(0xc54, lit=1, msrc=3, spw=3, rot=0x30, alp=0x124, size=3, data=0x20),
        0xc56: u(0xc54, lit=1, msrc=3, spw=3, rot=0x30, alp=0x124, size=3, data=0x80),
        0xc57: u(0xc54, lit=1, msrc=3, spw=3, rot=0x30, alp=0x124, size=3, data=0xa0),
        0xc54: u(0, 0, msrc=3, data=0x36 << 3, alp=0x24, but=4),
        0xc85: u(1, 0x25, but=2, **dec),
        0xc86: u(2, 0x25, but=2, **dec),
    })
    # Keep the synthetic mask helpers clear of DEC's queue and decimal routines.
    for reg in range(14):
        rows[0xc00 + reg * 2] = u(0x790 + reg, 0x2e, data=(16 + reg) << 3, **write)
        rows[0x790 + reg] = u(0x780 + reg, 0x25, **dec)
        rows[0x780 + reg] = u(0xc35, 0x23, lit=1, msrc=18, rot=0x30 if reg < 10 else 0x3e,
                              alp=0x120, data=(1 << (reg if reg < 10 else reg - 8)) - 1)
    # Physical POPR probe and low-to-high mask scan, including the
    # extra step which terminates the loop before R15 is consumed.
    rows.update({
        0x3a7: u(0xcab, spw=3, data=sp, alp=0x3e4, rot=22),
        0xcab: u(0xcd0, 0x25, lit=1, rot=0x30, data=59, alp=0x110),
        0xcd0: u(0xcbc, bus=0x1f, but=0x1e, push=1, size=3, alp=0x364),
        0xcbf: u(0xcb4, 0x25, rot=22, data=sp, alp=0x3e4, misc=12),
        0xcb4: u(0xcb6, msrc=1, spw=3, rot=0x39, alp=0x370),
        0xcb6: u(0xcb5, 8, msrc=18, size=1, rot=0x30, data=16, lit=1, alp=0x1c7),
        0xcb5: u(0xcd2, msrc=29, spw=2, data=1 << 3, rot=0x39, alp=0x3c0, but=12),
        0xcd2: u(0xcb5, data=0x36 << 3, rot=12, alp=0x399, but=0x1b),
        0xcb7: u(0xcc3, 0x25, bus=0x10, data=sp, size=2, spw=2, rot=28, alp=0x3d0),
        0xcc3: u(0xcb5, spw=2, msrc=18, rot=22, data=0x33 << 3, alp=0x124),
        0xcd3: u(0, but=4),
    })
    # RET on CALLG and CALLS frames. Each read uses the previous VA
    # while the register write consumes the preceding response.
    rows.update({
        # PCALL.MIC pp.489,498,503. Retry the probe using the saved mask.
        0xc4e: u(0xc25, msrc=18, spw=2, rot=22, alp=0x1e4, size=1, data=0x28, but=23, misc=19),
        0xc5e: u(0xc25, msrc=18, spw=2, rot=1, alp=0x370, size=3, data=0x28, but=23, misc=19),
        0xc27: u(0x1686, size=3, alp=0x364),
        0xc5d: u(0x7e5, msrc=18, spw=2, rot=1, alp=0x370, size=3, data=0x28, but=23),
        0x7e5: u(0xc25, msrc=5, spw=2, rot=22, alp=0x1e4, size=1, data=0x28, but=23, misc=19),
        0xc25: u(0xc95, lit=1, msrc=5, spw=3, rot=0x35, alp=0x138, size=3, data=15, misc=19),
        0xc95: u(0xc62, msrc=5, rot=0x27, alp=0x24, size=3, data=0x1b0, but=0x37),
        0xc62: u(0xc96, 0xc, msrc=5, spw=3, alp=0x364, size=3, misc=9),
        0xc63: u(0xc95, lit=1, msrc=5, spw=3, rot=0x2b, alp=0x138, size=3, data=1, misc=19),
        0xc96: u(0xc82, lit=1, msrc=5, spw=3, rot=0x30, alp=0x120, size=3, data=31, but=0x22),
        0xc83: u(0xc8a, 0x25, msrc=27, rot=23, alp=0x100, size=2, data=0x28),
        0x2b8: u(0xc88, 0x25, misc=22, spw=3, msrc=3, data=29 << 3, alp=0x3d0, rot=28, size=2),
        0xc88: u(0xc89, 0x25, bus=0x10, msrc=3, lit=1, rot=0x30, data=64, alp=0x110, size=2),
        0xc89: u(0xc60, msrc=18, lit=1, rot=0x32, data=32, alp=0x120, but=0x28),
        0xc60: u(0xc8a, 0x22, lit=1, rot=0x3d, data=12),
        0xc7f: u(0xc58, msrc=2, rot=22, alp=0x124, but=0x1b),
        0xc81: u(0xc92, 0x22, bus=16, size=2),
        0xc92: u(0xc93, spw=2, msrc=18, data=sp, rot=22, alp=0x1e4),
        0xc93: u(0xc80, spw=2, msrc=27, data=sp, rot=23, size=2, alp=0x110),
        0xc94: u(1, spw=2, msrc=18, data=51<<3, rot=22, alp=0x124, but=2),
        0xc61: u(0xc8a, lit=1, rot=0x3d, data=12),
        0xc8a: u(0xc5c, bus=0x1f, size=2, lit=1, rot=0x3b, data=16, but=0x1e),
        0xc5f: u(0xc8b, 0x25, msrc=3, size=2, rot=28, alp=0x110),
        0xc8b: u(0xc64, msrc=18, lit=1, rot=0x36, data=255, alp=0x120, but=0x28),
        0xc8e: u(0xc8f, 0x24, msrc=18, data=0x36 << 3, alp=0x24),
        0xc8f: u(0xc66, msrc=2, spw=2, rot=1, alp=0x370, data=6 << 3, but=0x29),
        0xc66: u(0xc58, msrc=2, rot=22, alp=0x124, but=0x1b),
        0xc59: u(0xc91, 0x25, msrc=27, spw=2, rot=28, alp=0x110, data=0xf0),
        0xc5a: u(0xc91, 0x25, msrc=27, spw=2, rot=28, alp=0x110, size=1, data=0xf0),
        0xc5b: u(0xc90, lit=1, msrc=27, spw=3, rot=0x30, alp=0x110, size=3, data=3),
        0xc90: u(0xc91, 0x25, spw=2, rot=22, alp=0x124, size=3, data=0xf0),
        0xc58: u(0xc91, spw=2, msrc=27, data=sp, rot=22, alp=0x124),
        0xc91: u(0xc80, msrc=2, lit=1, rot=0x32, data=32, alp=0x120, but=0x29),
        0xc80: u(0, 1, msrc=2, data=0x36 << 3, alp=0x24, but=4),
    })
    # Restore selected general registers in ascending order.
    for reg in range(12):
        addr = 0xc67 + 2*reg
        rows[addr] = u(addr+1, msrc=6, lit=1, rot=0x30 if reg<9 else 0x37,
                       data=1<<reg if reg<9 else 1<<(reg-8), alp=0x120, but=0x28)
        rows[addr+1] = u(0xc94, 0x22, push=1, msrc=29, lit=1, rot=0x30,
                         data=reg, bus=16, size=2, alp=0x370)
    for addr,reg,nxt in ((0xc65,2,0xc8c),(0xc8c,28,0xc8d),(0xc8d,29,0xc8e)):
        rows[addr] = u(nxt, 0x22, bus=0x10, size=2, spw=2, msrc=18, data=reg << 3, rot=22, alp=0x124)
    return rows
