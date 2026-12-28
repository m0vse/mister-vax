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
    0x872: u(0x17e0, msrc=18, alp=0xf4, but=0x29),
    0x17e0: u(0x3e, but=2),
    0x17e1: u(0x17e1),
}

boot = {
    **readback,
    # CMODE.MIC pp.1013–1022 owns 1416–1435. Use the vacated
    # map and bootstrap orders plus FILLER.MIC p.1176 instead.
    # Keep the saved PC in TEMP2 across the map loop. Return -2.
    0xbbd: read(0x7f4, 5, spw=2, data=30 << 3),
    0x7f4: u(0x839, push=1),
    0x7f2: u(0xba0),
    # Restore cache operation. Map the 248 KiB below the UNIBUS I/O
    # page to consecutive 512-byte frames via the standard UI750.
    0x7de: u(0x840, 0x30, lit=1, rot=0x32, alp=0x370, data=0),
    0x840: load(0x841, 0xf30800),
    0x841: save(0x842, 0, 0x25),
    0x842: u(0x844, lit=1, rot=0x32, data=128, msrc=3, spw=3, alp=0x370, size=3),
    0x844: immediate(0x846, 1, 496, 0x370),
    0x846: read(0x845, 3, 0x2e, bus=24, size=2),
    0x845: immediate(0x850, 0, 4, op=0x25),
    0x850: immediate(0x851, 3, 1),
    0x851: immediate(0x846, 1, 1, 0x100, 0x28),
    0x847: u(0x3e, but=2),  # return from 083E to 083C
    # Copy four 256-byte ROMs. TEMP0 and TEMP2 advance independently.
    0x83c: load(0x853, 0xf20400),
    0x853: save(0x843, 0),
    # ZLIT24 shifts FA left by eight bits.
    0x843: u(0x84c, lit=1, rot=0x36, data=250, msrc=2, spw=3, alp=0x370, size=3),
    0x84c: immediate(0x854, 1, 256, 0x370),
    0x854: read(0x7f3, 0, 0x25),
    0x7f3: u(0x7f5, bus=16, size=2),
    0x7f5: read(0xff7, 2, 0x25),
    0xff7: read(0xffa, 18, 0x2e, bus=24, size=2),
    0xffa: immediate(0x873, 0, 4),
    0x873: immediate(0x86c, 2, 4),
    0x86c: immediate(0x854, 1, 1, 0x100, 0x28),
    # Delay PC until the last write so prefetch sees the new header.
    0x855: u(0x836, 0x24, lit=1, rot=0x36, data=250, alp=0x370, size=3),
    0x836: read(1, 5, spw=2, data=30 << 3, but=2),
}

if __name__ == '__main__':
    emit_rows(boot, page=0)
