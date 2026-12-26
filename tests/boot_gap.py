"""Independent boot microcode for the gap after CMT098 scan page 140.

The callers and the first two steps of BO.INIT_UBA_MAPS survive in
INIT.MIC. Scratch allocation, map length, loop bodies and failure stop
are reconstruction choices. Page zero distinguishes these from DEC rows.
"""
from control_image import u, emit_rows


def load(target, value):
    return u(target, lit=3, data=value ^ 0xffffffff)


def save(target, temp, op=2):
    return u(target, op, spw=3, msrc=temp, rot=22, alp=0x3e4, data=0x35 << 3)


def immediate(target, temp, value, alp=0x110, but=0, op=2):
    return u(target, op, lit=1, msrc=temp, spw=3, rot=0x30, alp=alp, data=value, but=but)


def read(target, source, op=2, **fields):
    return u(target, op, msrc=source, rot=22, alp=0x124, **fields)


# Keep reconstructed loops clear of the original RPB search (pp.141–143).
# Compare the just-written longword with Q. Return -2 on success.
# Stop on a mismatch until the original machine-check path is recovered.
readback = {
    0x871: u(0x872, bus=16, size=2),
    0x872: u(0x1434, msrc=18, alp=0xf4, but=0x29),
    0x1434: u(0x3e, but=2),
    0x1435: u(0x1435),
}

boot = {
    **readback,
    # The map loop uses TEMP2 and returns at call site minus two.
    # Adapt BO.RESTART (CMT098 p.136) to this convention. Save the
    # verified restart PC in TEMP3 while mapping, then enter BO.IRD1.
    0xbbd: read(0x1431, 5, spw=2, data=30 << 3),
    0x1431: read(0x1432, 2, spw=2, data=3 << 3),
    0x1432: u(0x839, push=1),
    0x1430: read(0xba0, 3, spw=2, data=2 << 3),
    # Restore cache operation. Map the 248 KiB below the UNIBUS I/O
    # page to consecutive 512-byte frames via the standard UI750.
    0x7de: u(0x840, 0x30, lit=1, rot=0x32, alp=0x370, data=0),
    0x840: load(0x841, 0xf30800),
    0x841: save(0x842, 0, 0x25),
    0x842: load(0x843, 0x80000000),
    0x843: save(0x844, 2),
    0x844: immediate(0x846, 1, 496, 0x370),
    0x846: read(0x845, 2, 0x2e, bus=24, size=2),
    0x845: immediate(0x850, 0, 4, op=0x25),
    0x850: immediate(0x851, 2, 1),
    0x851: immediate(0x846, 1, 1, 0x100, 0x28),
    0x847: u(0x3e, but=2),  # return from 083E to 083C
    # Copy four 256-byte ROMs. TEMP0 and TEMP2 advance independently.
    0x83c: load(0x853, 0xf20400),
    0x853: save(0x854, 0),
    0x854: load(0x855, 0xfa00),
    0x855: save(0x1416, 2),
    0x1416: immediate(0x1418, 1, 256, 0x370),
    0x1418: read(0x141a, 0, 0x25),
    0x141a: u(0x141b, bus=16, size=2),
    0x141b: read(0x141c, 2, 0x25),
    0x141c: read(0x141d, 18, 0x2e, bus=24, size=2),
    0x141d: immediate(0x141e, 0, 4),
    0x141e: immediate(0x141f, 2, 4),
    0x141f: immediate(0x1418, 1, 1, 0x100, 0x28),
    # Delay PC until the last write so prefetch sees the new header.
    # TEMP5 holds SP from 083E. Return to DEC device selection at 082F.
    0x1419: load(0x1420, 0xfa00),
    0x1420: u(0x1421, 0x24, rot=22, alp=0x3e4, data=0x35 << 3),
    0x1421: read(1, 5, spw=2, data=30 << 3, but=2),
}

if __name__ == '__main__':
    emit_rows(boot, page=0)
