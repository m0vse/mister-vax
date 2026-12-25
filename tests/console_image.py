"""Synthetic microoperations for the panel-to-serial integration test.

Use only the fields consumed by the RTL. Bus timing and unused destinations
are intentionally omitted. This is not an image for a physical control store.
"""


def console_program(u):
    def imm(target, value, op=2, m=0, write=False, shift=0, **kw):
        return u(target, op, lit=1, data=value, rot=0x30 + (-shift // 4 % 8),
                 alp=kw.pop('alp', 0x370), msrc=m, spw=3 if write else 0, **kw)

    def send(value, repeat=False):
        return imm(0x9f4, value, m=5, write=True, push=1, misc=0x14 if repeat else 0)

    def get_status(target, dest):
        return u(target, 0x1e, msrc=dest, spw=3)

    def poll(target, src):
        return imm(target, 128, m=src, shift=16, alp=0x120, but=0x29)

    def rotate(target, **kw):
        return u(target, msrc=7, spw=3, data=7 << 3, alp=0x370, rot=8, **kw)

    return {
        # Save adjusted PC and print CR/LF, PC, spaces and halt code.
        1: imm(0xc9a, 192, 0x12, shift=16),
        0xc9a: imm(0x884, 144, 0x16, shift=16),
        0x884: imm(0x885, 0, 0x12),
        0x885: get_status(0x893, 5),
        0x893: u(0x89c, 0x24, msrc=26, data=31 << 3, spw=2, rot=28, size=1, alp=0x100, misc=2),
        0x89c: imm(0x8a5, 0, 0x34),
        0x8a5: u(0x8ac, 0x32, misc=0x14, spw=2, data=13 << 3),
        0x8ac: imm(0x9f4, 13, m=5, write=True, push=1, misc=0x13),
        0x8ad: u(0x88c, msrc=26, spw=2, data=7 << 3, rot=22, alp=0x124),
        0x88c: imm(0xa29, 8, m=10, write=True, push=1),
        0x88d: send(32, True),
        0x88e: u(0x888, msrc=12, spw=2, data=7 << 3, rot=14, alp=0x370),
        0x888: imm(0xa29, 2, m=10, write=True, push=1),
        # Hexadecimal conversion and digit loop.
        0xa29: rotate(0x9f0),
        0x9f0: u(0xa2a, msrc=7, spw=2, data=5 << 3, alp=0x370, rot=15),
        0x9f1: u(1, but=2),
        0xa2a: imm(0x961, 10, m=5, alp=0x100, but=0x1b),
        0x961: imm(0x9f2, 55, m=5, write=True, alp=0x110),
        0x963: imm(0x9f2, 48, m=5, write=True, alp=0x110),
        0x9f2: rotate(0x9f4, push=1),
        0x9f3: u(0x9f0, msrc=10, spw=3, alp=0x100, rot=28, but=0x28),
        # Ready polling, transmit, CR expansion and repeats.
        0x9f4: imm(0x9f6, 64, 0x12, shift=16),
        0x9f5: imm(1, 1, 8, but=2),
        0x9f6: get_status(0xa2b, 11),
        0x9f7: imm(0xa2c, 0, 0x12),
        0xa2b: poll(0x9f6, 11),
        0xa2c: u(0x88b, 0x16, alp=0x370, msrc=5, rot=14, size=1, but=0x12),
        0x88b: imm(0x9f8, 13, m=5, alp=0x100, but=0x28),
        0x9f8: u(0x9f4, but=0x0c),
        0x9f9: imm(0x9f4, 10, m=5, write=True),
        # Clear indexed temps and save status before the prompt.
        0x889: imm(0x971, 10, m=29, alp=0x352, push=1),
        0x971: u(0xa35, spw=2, data=48 << 3, rot=22, alp=0x370),
        0xa35: u(0x16b6, spw=3, msrc=16, rot=22, alp=0x370, push=1),
        0x16b6: imm(1, 192, 0x12, shift=16, but=2),
        0xa36: u(0x971, msrc=29, misc=0, alp=0x202, rot=2, data=54 << 3, but=0x1b),
        0x973: imm(1, 0, m=29, but=2),
        0x88a: imm(0x8ab, 8, m=9, write=True),
        0x8ab: u(0x8bc, msrc=9, spw=2, data=9 << 3, rot=22, alp=0x124),
        0x8bc: u(0xfe1, 4, spw=2, data=12 << 3),
        0xfe1: imm(0xe4f, 144, 0x16, shift=16, misc=0x14),
        0xe4f: u(0x8af, 4, spw=2, data=12 << 3, misc=0x13),
        0x8af: imm(0x8c0, 31, 0, shift=16, misc=4),
        0x8c0: send(13),
        0x8c1: imm(0xfe7, 6, m=12, alp=0x134, but=0x28),
        0xfe7: imm(0x8d0, 192, 0x12, shift=16, but=0x1a),
        0x8d0: imm(0x897, 0, 0x34),
        0x897: send(62, True),
        0x898: u(0x9ea, push=1),
        0x9ea: u(0x9fa, push=1),
        0x9fa: imm(0x9f4, 1, 8, push=1),
        0x9fb: imm(0x964, 128, 0x12, shift=16),
        0x964: get_status(0x966, 5),
        0x966: poll(0x964, 5),
        0x965: imm(0x8c6, 0, 0x12),
        0x8c6: get_status(0xa2d, 5),
        0xa2d: u(0x923, msrc=5, spw=3, rot=14, size=1, alp=0x370),
        0x923: imm(0xa2e, 127, m=5, write=True, alp=0x120),
    }


def parser_program(u):
    def compare(target, char, but=0x28):
        return u(target, msrc=5, alp=0x134, rot=0x30, data=ord(char), lit=1, but=but)

    def select(flags):
        return u(0x934, msrc=6, spw=3, lit=1, rot=0x38, data=flags, alp=0x370, push=1)

    return {
        # Fold ASCII letters, check control characters and accumulate input.
        0xa2e: u(0x9fc, msrc=5, lit=1, data=64, rot=0x30, alp=0x120, but=0x28),
        0x9fc: u(0x9fd, msrc=5, spw=3, lit=1, data=223, rot=0x30, alp=0x120),
        0x9fd: u(0xeca, msrc=5, lit=1, data=21, rot=0x30, alp=0x100, but=0x28),
        0xeca: u(0x968, msrc=5, lit=1, data=16, rot=0x30, alp=0x100, but=0x28),
        0x968: u(1, msrc=7, spw=3, data=5 << 3, alp=0x150, but=2),
        0x9eb: compare(0x9ec, '_'),
        0x9ec: u(0x95c, msrc=5, data=54 << 3, alp=0x26, but=0x11),
        0x95c: u(2, but=2),
        # Clear command buffers and restore the saved memory mode.
        0x89a: u(0x971, msrc=29, misc=0, lit=1, data=3, rot=0x30, alp=0x352, push=1),
        0x89b: u(0x81f, msrc=12, spw=3, lit=1, data=8, rot=0x31, alp=0x370, push=1),
        0x81f: u(0x825, 0x13, lit=1, data=192, rot=0x34, alp=0x370),
        0x825: u(0x1728, 0x1f, msrc=6, spw=3, but=0x10),
        0x1728: u(3, 0x17, msrc=6, lit=1, data=383, rot=0x3c, alp=0x120, but=2),
        0x89e: u(0x8ae, 0x30, data=13 << 3, rot=22, alp=0x3e4),
        0x8ae: compare(0x890, 'E'),
        0x890: compare(0x8a8, 'D'),
        0x891: select(0x108),
        0x8a8: compare(0x8cc, 'H'),
        0x8cc: compare(0x8dc, 'N'),
        0x8dc: compare(0x900, 'S'),
        0x900: compare(0x920, 'C'),
        0x901: select(0x157),
        0x921: select(0x14f),
        0x8a9: select(0x110),
        0x8cd: select(0x12f),
        0x934: u(0x9ea, push=1),
        0x936: compare(0x976, '/', 0x29),
        0x977: compare(0x978, ' ', 0x29),
        0x979: compare(0x97a, '\r', 0x29),
        0x97a: u(0x8b0, msrc=6, data=6 << 3, alp=0x370, rot=9, but=8, misc=12),
        0x8b0: u(0x982, alp=0x124, rot=22, but=0x29),
        0x8b1: u(0x986, 0x30, msrc=8, rot=14, alp=0x370, but=0x10),
        0x8b2: u(0x8af, 0x24, data=31 << 3, size=1, rot=28, alp=0x3d0),
    }


def register_program(u):
    def immediate(target, val, m, alp=0x370, **kw):
        return u(target, lit=1, rot=0x30, data=val, msrc=m, alp=alp, **kw)

    def switch(target, letter):
        return immediate(target, ord(letter), 5, 0x134, but=0x29)

    def bound(target, char):
        return immediate(target, ord(char), 5, 0x100, but=0x1b)

    def from_m(target, m, r, **kw):
        return u(target, rot=22, alp=0x124, msrc=m, data=r << 3, spw=2, **kw)

    def from_r(target, r, m, **kw):
        return u(target, rot=22, alp=0x3e4, msrc=m, data=r << 3, spw=3, **kw)

    def index(target):
        return u(target, rot=22, alp=0x3e4, msrc=29, data=1 << 3)

    def spaces():
        return immediate(0x9f4, 32, 5, spw=3, misc=0x15, push=1)

    program = {
        # Select register space, then collect address and optional data.
        0x976: u(0x97c),
        0x97c: u(0x948, push=1),
        0x948: u(0x9ea, push=1),
        0x94a: switch(0x9a6, 'P'),
        0x9a7: switch(0x9a8, 'V'),
        0x9a9: switch(0x9aa, 'G'),
        0x9aa: u(0x9be, msrc=6, rot=28, alp=0x120, but=0x28),
        0x9bf: u(0x9c0, msrc=6, spw=3, rot=28, alp=0x124),
        0x9c0: immediate(0x934, 2, 8, spw=3, push=1),
        0x978: u(0x97e, but=0x13),
        0x97e: u(0x8a0, msrc=6, rot=28, size=2, alp=0x120, but=0x28),
        0x8a1: u(0x910, msrc=6, spw=3, rot=28, size=2, alp=0x124, push=1),
        0x8a0: immediate(0x8e0, 8, 6, 0x120, but=0x28),
        0x8e1: immediate(0x910, 8, 6, 0x124, misc=8, spw=3, push=1),
        0x8a3: u(0x936, push=1),
        0x8e3: u(0x936, push=1),
        0x910: u(0x9ea, push=1),
        0x912: bound(0x8ed, '0'),
        0x8ed: bound(0x8f5, ':'),
        0x8f5: bound(0x905, 'A'),
        0x905: bound(0x915, 'G'),
        0x917: u(0xa20, msrc=5, spw=2, rot=15, alp=0x370, data=4 << 3),
        0xa20: immediate(0x9d6, 9, 4, 0x110, spw=3, but=0x10),
        0x8f7: u(0x9d6, msrc=5, spw=2, rot=15, alp=0x370, data=4 << 3, but=0x10),
        0x8ef: u(0x9dc, but=0x10),
        # Examine and deposit use the same indexed register selector.
        0x983: u(0x8cf, 0x25, msrc=7, data=1 << 3, rot=22, alp=0x3e6, spw=3),
        0x8cf: from_m(0x938, 8, 8, but=9),
        0x93a: index(0x8e5),
        0x8e5: u(0x8ee, msrc=1, spw=2, rot=15, alp=0x370, data=7 << 3),
        0x8ee: immediate(0x8f0, ord('G'), 10, spw=3),
        0x8f0: u(0x906, 0x23, rot=22, alp=0x3e4, data=0x33 << 3),
        0x906: from_r(0x8f6, 9, 9, misc=0x14),
        0x8f6: u(0x8ff, spw=2, data=9 << 3, rot=28, size=2, alp=0x35c, misc=0x13),
        0x8ff: u(0x8f8, spw=2, data=10 << 3, msrc=7, rot=28, alp=0x110),
        0x987: u(0x988, rot=22, alp=0x124, but=0x29),
        0x989: from_m(0x93c, 8, 8, misc=3, but=9),
        0x93e: index(0x944),
        0x944: u(0x94b, spw=2, data=10 << 3, msrc=1, rot=28, alp=0x110),
        0x94b: from_m(0x8af, 3, 0x33),
        # Format space, address and data.
        0x8f8: immediate(0x9f4, 13, 5, spw=3, push=1),
        0x8f9: spaces(),
        0x8fa: from_m(0x9f4, 10, 5, push=1),
        0x8fb: spaces(),
        0x8fc: immediate(0xa29, 8, 10, spw=3, push=1),
        0x8fd: spaces(),
        0x8fe: from_r(0x9a4, 9, 10),
        0x9a4: from_m(0xa29, 18, 7, push=1),
        0x9a5: from_m(0x8af, 9, 9),
    }
    for buf, append, inc, done in [(0, 0x9db, 0xa1f, 0x9e0), (2, 0x9d9, 0xa1e, 0x9de)]:
        program[0x9d6 + buf//2] = immediate(append-1, 8, buf, 0x134, but=0x29)
        program[append] = u(inc, msrc=buf+1, spw=3, rot=8, alp=0x3e4, data=4 << 3)
        program[inc] = u(0x910, msrc=buf, spw=3, rot=2, alp=0x10, data=54 << 3)
        program[0x9dc + buf//2] = u(done, msrc=buf, rot=22, alp=0x124, but=0x28)
        program[done] = u(2, but=2)
    return program


def physical_program(u):
    return {
        # Select physical space and turn off translation.
        0x9a6: u(0x9b6, msrc=6, rot=28, alp=0x120, but=0x28),
        0x9b7: u(0xa0a, msrc=6, spw=3, rot=28, alp=0x124),
        0xa0a: u(0x9b8, 0x30, rot=22, alp=0x370),
        0x9b8: u(0x934, spw=3, msrc=8, rot=22, data=54 << 3, alp=0x3e4, push=1),
        # Deposit an aligned longword, then advance the default address.
        0x93c: u(0x937, 0x25, spw=2, msrc=1, data=7 << 3, rot=22, alp=0x124),
        0x937: u(0x8d0, spw=2, msrc=9, data=9 << 3, rot=22, alp=0x124, but=8),
        0x8d8: u(0x943, 0x2e, msrc=3, rot=22, alp=0x124, bus=0x18, size=2),
        0x943: u(0x8af, spw=2, msrc=7, data=10 << 3, rot=28, size=2, alp=0x110),
        # Read into MDR while calculating the next address from D.
        0x938: u(0x8da, spw=3, msrc=10, data=ord('P'), lit=1, rot=0x30, alp=0x370),
        0x8da: u(0x8df, 0x30, msrc=8, rot=14, alp=0x370),
        0x8df: u(0x8c0, spw=2, msrc=9, data=9 << 3, rot=22, alp=0x124, but=8),
        0x8c8: u(0x8f8, spw=2, data=10 << 3, rot=28, size=2, alp=0x310, bus=0x10),
    }


def start_program(u):
    def imm(dst, value, op=2, **kw):
        return u(dst, op, lit=1, data=value, rot=kw.pop("rot", 0x30), alp=kw.pop("alp", 0x370), **kw)

    # Command dispatch, START initialization, saved PC and PSL restore.
    return {
        0x8b4: imm(0x94f, 64, msrc=3, spw=3, rot=0x34, misc=2),
        0x8b5: u(0x940, but=0x10, misc=8),
        0x94f: u(0x953, 0, data=12 << 3, alp=0x3f4, rot=0x16),
        0x940: u(0x941, msrc=3, spw=3, alp=0x3e4, rot=0x16, data=31 << 3),
        0x941: u(0x879, msrc=3, spw=2, alp=0x124, rot=0x16, data=31 << 3, push=1, misc=10),
        0x82d: imm(1, 13, msrc=6, spw=3, but=2),
        0x942: imm(0x953, 64, msrc=3, spw=3, rot=0x34, misc=2),
        0x953: u(0x98a, 0x24, data=31 << 3, rot=0x16, alp=0x3e4, misc=0x14),
        0x98a: imm(0x9f4, 0, 0x34, msrc=12, spw=3, misc=0x13, push=1),
        0x98b: imm(0x946, 192, 0x12, rot=0x34, but=0x10),
        0x946: u(0x947, 0x30, data=13 << 3, rot=0x16, alp=0x3e4),
        0x947: u(0x945, 0x16, msrc=3, rot=0x16, alp=0x124, but=0x32),
        0x945: u(0x831),
        0x80e: u(0x811, lit=3, data=0xf28000 ^ 0xffffffff),
        0x811: u(0x82e, spw=3, rot=22, alp=0x3e4, data=0x35 << 3),
        0x82e: u(0x82b, push=1, spw=2, rot=22, alp=0x124, data=17 << 3),
        0x82b: u(0x721, lit=1, msrc=12, spw=3, rot=0x31, alp=0x370, data=0x28),
        0x721: u(0x7dd, 0x34, lit=1, rot=0x32, alp=0x370, data=6),
        0x7dd: u(0x833, 0x30, lit=1, rot=0x32, alp=0x370, data=1),
        0x833: u(0x852, 0x25, spw=3, rot=22, alp=0x3e6, data=0x36 << 3),
        0x852: u(0x834, lit=1, msrc=1, spw=3, rot=0x36, alp=0x370, data=64),
        0x837: u(0x834, lit=1, msrc=1, spw=3, rot=0x30, alp=0x100, data=1, but=0x28),
        0x834: u(0x837, 0x25, spw=2, rot=28, alp=0x3d0, size=2, bus=0x10),
        0x835: u(0x82c, 0x25, spw=2, msrc=18, rot=28, alp=0x3c0, size=2),
        0x82c: u(0x871, 0x2e, push=1, bus=0x18, size=2, data=0x36 << 3, rot=22, alp=0x3e5),
        0x82a: u(0x871, 0x2e, push=1, bus=0x18, size=2, rot=0x39, alp=0x371),
        0x828: u(0x83a, lit=1, rot=0x30, data=1, alp=0x371),
        0x838: u(0x83a, data=0x36 << 3, alp=0x39d, but=0x28),
        0x83a: u(0x871, 0x2e, push=1, bus=0x18, size=2, data=0x36 << 3, alp=0x3a4),
        0x83b: u(0x83f, lit=1, rot=0x38, data=0x1fe, alp=0x371),
        0x83d: u(0x83e, data=0x36 << 3, alp=0x399, rot=0x0c, but=0x0a),
        0x83f: u(0x871, 0x2e, push=1, bus=0x18, size=2, data=0x36 << 3, alp=0x3a4),
        0x83e: u(0x839, lit=1, msrc=5, rot=0x36, spw=3, push=1, data=2, alp=0x310),
        0x839: u(0x7de, lit=1, msrc=12, spw=3, rot=0x31, alp=0x370, data=0x48, misc=0),
        0x82f: u(0x813, lit=3, data=0xffe000 ^ 0xffffffff),
        0x813: u(0x818, spw=3, rot=22, alp=0x3e4, data=0x35 << 3),
        0x818: u(0x814, spw=2, msrc=0, rot=22, alp=0x124, but=0x33, data=0x90),
        **{0x814+i: u(0x817, 0x24, lit=1, msrc=26, data=0x30-i*16, rot=0x37, alp=0x110)
           for i in range(3)},
        0x817: u(0x830, msrc=23, rot=0x39, alp=0x1f4, size=1, data=4, but=0x29),
        0x830: u(1, lit=1, msrc=12, spw=3, rot=0x30, alp=0x370, data=0x14),
        0x831: imm(0x81a, 0, msrc=12, spw=3, push=1),
        0x81a: u(1, but=3),
        0x832: u(0x722),
        0x722: u(0, but=4),
        # OS.RED sources, then MOVL to register and next IRD1.
        # Register destinations for ADDL2/3 and SUBL2/3.
        0x237: u(0, msrc=18, spw=1, size=3, data=(0x33 << 3) | 1, alp=0x10, but=4),
        0x23d: u(0, 0x2e, msrc=18, spw=1, size=3, data=(0x31 << 3) | 1, alp=0x90, bus=0x1a, but=4),
        0x251: u(0, msrc=18, spw=1, size=3, data=(0x33 << 3) | 2, alp=0x30, but=4),
        0x25b: u(0, 0x2e, msrc=18, spw=1, size=3, data=(0x31 << 3) | 2, alp=0x80, bus=0x1a, but=4),
        0x100: u(1, 0x23, msrc=18, spw=3, data=0x33 << 3, alp=0x47, size=3, but=1),
        0x103: u(1, 0x2f, msrc=18, spw=3, rot=22, alp=0x125, size=3, but=1),
        0x102: u(0x48e, msrc=23, data=(0x36 << 3) | 4, alp=0x25, size=3),
        0x48e: u(1, 0x23, msrc=18, spw=3, alp=0xc7, size=3, but=1),
        0x0f1: u(0, 0x2e, msrc=18, spw=1, data=(0x31 << 3) | 2, size=3,
                 rot=22, alp=0x124, bus=0x1a, but=4),
        # OS.RED and OS.WRT2 register deferred. MOVL.MEM sources Q.
        # Deferred addressing. Preserve the previous MDR before dereferencing.
        **{base+9: u(dst, 0x20, msrc=23, spw=3, rot=32, alp=0x164, size=3, data=0x36 << 3)
           for base,dst in ((0x100,0x496),(0x150,0x4dd))},
        **{base+10: u(dst, 0x25, msrc=23, spw=3, rot=32, alp=0x150, size=3, data=0x33 << 3)
           for base,dst in ((0x100,0x496),(0x150,0x4dd))},
        **{base+11: u(dst, 0x25, msrc=18, spw=3, data=0x33 << 3, alp=0x47, size=3)
           for base,dst in ((0x100,0x4ba),(0x150,0x4db))},
        **{src: u(dst, bus=0x10, spw=2, msrc=21, rot=28, alp=0x3d0, size=2, data=0x33 << 3)
           for src,dst in ((0x4ba,0x49a),(0x4db,0x4dc))},
        **{src: u(dst, bus=0x10, msrc=18, alp=0x125, rot=22, size=2)
           for src,dst in ((0x496,0x49a),(0x4dd,0x4dc))},
        0x49a: u(0x10e, 0x25, msrc=18, size=3, data=0x36 << 3, alp=0x24),
        # OS.WRT1 scales the index before reading the base (pp.1096–97,1111).
        0x14d: u(0x410, spw=3, rot=23, alp=0x370, size=3, data=51<<3, but=7),
        0x411: u(0x4bf, 37, alp=16, size=3, data=51<<3),
        0x414: u(0x41e, 35, msrc=20, spw=2, rot=28, alp=0x3c0, size=3, data=51<<3),
        0x415: u(0x4c0, 32, msrc=23, rot=32, alp=0x164, size=3, data=54<<3),
        0x416: u(0x41e, 35, msrc=23, rot=32, alp=0x150, size=3, data=51<<3),
        0x417: u(1, 37, msrc=23, alp=16, size=2, data=4, but=1),
        0x418: u(1, 37, alp=16, size=3, data=51<<3, but=1),
        0x419: u(0x4c1, 32, msrc=23, rot=32, alp=0x164, size=3, data=54<<3),
        0x41a: u(0x4c1, 37, msrc=23, rot=32, alp=0x150, size=3, data=51<<3),
        0x41b: u(0x4c2, 37, rot=22, alp=0x3e4, size=3, data=51<<3),
        0x41e: u(1, 37, msrc=18, alp=16, size=3, but=1),
        0x4bf: u(1, msrc=21, spw=2, rot=28, alp=0x3d0, size=3, data=51<<3, but=1),
        0x4c0: u(1, 37, msrc=27, alp=16, size=3, but=1),
        0x4c1: u(0x41e, bus=16, alp=0x364, size=2),
        0x4c2: u(0x41e, bus=16, msrc=21, spw=2, rot=28, alp=0x3d0, size=2, data=51<<3),
        0x14b: u(0x4db, 0x25, spw=3, rot=22, alp=0x3e4, size=3, data=51<<3),
        0x4dc: u(1, 0x25, msrc=18, size=3, data=0x36 << 3, alp=0x24, but=1),
        0x108: u(0x10e, 0x25, msrc=18, spw=3, data=0x33 << 3, alp=0x47, size=3),
        # OS.RED index and OS.BOA, CMT098 pp.1092,1094–1095.
        # OS.WRT2 saves the source in Q across the deferred pointer read.
        0x15d: u(0x420, msrc=18, spw=3, data=51<<3, alp=0x47, but=7),
        0x421: u(0x4c4, 0x23, rot=22, alp=0x3e4, size=3, data=0x198),
        0x424: u(0x42e, 0x23, msrc=20, spw=2, rot=28, alp=0x3c0, size=3, data=0x198),
        0x4c4: u(0x42e, msrc=21, spw=2, rot=28, alp=0x3d0, size=3, data=0x198),
        0x425: u(0x4c3, 0x20, msrc=23, rot=0x20, alp=0x164, size=3, data=0x1b0),
        0x426: u(0x42e, 0x23, msrc=23, rot=0x20, alp=0x150, size=3, data=0x198),
        0x427: u(0x42e, 0x23, msrc=23, alp=0x24, size=2, data=0x1b4),
        0x428: u(0x42e, 0x23, rot=22, alp=0x3e4, size=3, data=0x198),
        0x42a: u(0x4c5, 0x25, msrc=23, rot=0x20, alp=0x150, size=3, data=0x198),
        0x4c3: u(0x1, 0x25, msrc=27, rot=23, alp=0x110, size=3, but=1),
        0x42b: u(0x4c6, 0x25, rot=22, alp=0x3e4, size=3, data=0x198),
        0x4c6: u(0x42e, msrc=21, spw=2, rot=28, alp=0x3d0, size=2, data=0x198, bus=16),
        0x429: u(0x4c5, 0x20, msrc=23, rot=32, alp=0x164, data=54<<3),
        0x4c5: u(0x42e, size=2, bus=16),
        0x42e: u(1, 0x25, msrc=18, rot=23, size=3, alp=0x110, but=1),
        0x11d: u(0x400, msrc=18, spw=3, data=51<<3, alp=0x47, but=7, push=1, size=3),
        0x10d: u(0x400, msrc=18, spw=3, data=51<<3, alp=0x47, but=7, push=1),
        0x405: u(0x4bc, 0x20, msrc=23, rot=32, alp=0x164, data=54<<3),
        0x404: u(0x40e, 0x23, msrc=20, rot=28, alp=0x3c0, spw=2, data=51<<3, size=3),
        0x406: u(0x40e, 0x23, msrc=23, rot=32, alp=0x150, data=51<<3),
        0x407: u(0x40e, 0x23, msrc=23, size=2, alp=0x24, data=(54<<3)|4),
        0x408: u(0x40e, 0x23, rot=22, alp=0x3e4, data=51<<3),
        0x409: u(0x4bd, 0x20, msrc=23, rot=32, alp=0x164, data=54<<3),
        0x40a: u(0x4bd, 0x25, msrc=23, rot=32, alp=0x150, data=51<<3),
        0x4bd: u(0x40e, size=2, bus=0x10),
        0x40e: u(1, 0x25, msrc=18, rot=23, size=3, alp=0x110, but=2),
        0x4bc: u(1, 0x25, msrc=27, rot=23, size=3, alp=0x110, but=2),
        0x10e: u(1, bus=0x10, size=3, but=1),
        0x158: u(1, 0x25, msrc=18, spw=3, data=0x33 << 3, alp=0x47, size=3, but=1),
        0xee: u(0, 0x2e, spw=1, data=(0x31 << 3) | 2, size=3, alp=0x2c7, bus=0x1a, but=4),
        # Pointer update, displacement and absolute modes.
        0x101: u(0x48c, 0x25, msrc=18, spw=3, data=0x33 << 3, alp=0x47, size=3),
        0x48c: u(1, bus=0x10, spw=2, msrc=21, rot=28, alp=0x3d0, size=3, data=0x33 << 3, but=1),
        0x151: u(0x4d3, 0x25, msrc=18, spw=3, data=0x33 << 3, alp=0x47, size=3),
        0x4d3: u(1, spw=2, msrc=21, rot=28, alp=0x3d0, size=3, data=0x33 << 3, but=1),
        0x494: u(1, bus=0x10, msrc=18, spw=3, alp=0x125, rot=22, size=3, but=1),
        0x1bf: u(0, msrc=18, spw=1, rot=57, alp=0x13c, size=3, data=(51<<3)|2, but=4),
        0x1af: u(0, 0x2e, rot=2, alp=0x380, size=3, data=(54<<3)|2, bus=24, but=4),
        0x1d0: u(0, msrc=18, spw=1, rot=22, alp=0x130, size=3, data=(51<<3)|1, but=4),
        0x1cf: u(0, 0x2e, alp=0x380, size=3, data=(54<<3)|1, bus=24, but=4),
        # OS.QRED register pair. Save the low half before advancing RNUM.
        # OS.QRED literal, CMT098 pp.1116,1118.
        0x173: u(0x4e2, 0x2f, msrc=18, spw=3, rot=22, alp=0x125, size=3),
        0x4e2: u(0x4e8, msrc=18, spw=2, rot=22, alp=0x124, size=3, data=8),
        # OS.QRED indexed, OS.BOA-QUAD and shared exits pp.1095,1100–1101,1117.
        0x17d: u(0x430, msrc=18, spw=3, alp=0x47, size=3, data=0x198, but=7, push=1),
        0x431: u(0x4bb, 0x23, rot=22, alp=0x3e4, size=3, data=0x198),
        0x434: u(0x40e, 0x23, msrc=20, spw=2, rot=28, alp=0x3c0, size=3, data=0x198),
        0x435: u(0x4bc, 0x20, msrc=23, rot=0x20, alp=0x164, size=3, data=0x1b0),
        0x436: u(0x40e, 0x23, msrc=23, rot=0x20, alp=0x150, size=3, data=0x198),
        0x437: u(0x40e, 0x23, msrc=23, alp=0x24, size=2, data=0x1b4),
        0x438: u(0x40e, 0x23, rot=22, alp=0x3e4, size=3, data=0x198),
        0x439: u(0x4bd, 0x20, msrc=23, rot=0x20, alp=0x164, size=3, data=0x1b0),
        0x43a: u(0x4bd, 0x25, msrc=23, rot=0x20, alp=0x150, size=3, data=0x198),
        0x43b: u(0x4be, 0x25, rot=22, alp=0x3e4, size=3, data=0x198),
        0x4bb: u(0x40e, msrc=21, spw=2, rot=28, alp=0x3d0, size=3, data=0x198),
        0x4be: u(0x40e, msrc=21, spw=2, rot=28, alp=0x3d0, size=2, data=0x198, bus=16),
        0x170: u(0x4df, spw=3, msrc=1, data=51<<3, rot=22, alp=0x3e4),
        0x4df: u(1, 0x23, spw=3, msrc=18, data=63<<3, alp=0x47, but=1),
        # PC-relative OS.QRED followed by MOVQ with either destination.
        # OS.QRED absolute (CMT098 p.1116).
        0x177: u(0x4e3, 0x25, msrc=23, spw=3, alp=0x24, size=2, data=(54<<3)|4),
        0x178: u(0x4e3, 0x25, msrc=0, spw=3, rot=22, alp=0x3e4, data=51<<3),
        0x17a: u(0x4e5, 0x25, msrc=23, spw=3, size=3, alp=0x150, rot=32, data=51<<3),
        0x4e5: u(0x4e6, msrc=18, size=2, rot=22, alp=0x125, bus=16),
        0x4e6: u(0x17e, 0x25, msrc=18, size=3, alp=0x24, data=54<<3),
        0x17e: u(0x4e4, 0x22, size=3, bus=16),
        0x22a: u(0x4a4, 0x2e, spw=2, size=3, rot=22, alp=0x370, bus=26, data=49<<3, but=36),
        0x4a4: u(0x4a5, 0x22),
        0x4a5: u(0, 0x2e, spw=2, size=2, rot=22, alp=0x370, bus=26, data=(61<<3)|1, but=4),
        0x171: u(0x4e0, 0x25, msrc=18, spw=3, size=3, alp=0x47, data=51<<3),
        0x4e0: u(0x4e4, 0x22, msrc=21, spw=2, size=3, alp=0x3d0, rot=28, bus=16, data=51<<3),
        0x176: u(0x4e3, 0x25, msrc=23, spw=3, size=3, alp=0x150, rot=32, data=51<<3),
        0x175: u(0x4e3, 0x20, msrc=23, spw=3, size=3, alp=0x164, rot=32, data=54<<3),
        0x4e3: u(0x4e4, 0x22, msrc=18, spw=3, size=3, alp=0x125, rot=22, bus=16),
        0x4e4: u(1, msrc=18, spw=1, size=2, alp=0x124, rot=22, bus=16, data=8, but=1),
        0x1e5: u(0x4a0, 0x2e, msrc=1, spw=2, size=3, alp=0x124, rot=22, bus=26, data=(49<<3)|1, but=36),
        0x4a0: u(0x41f, 0x22),
        0x4a1: u(0, 0x2e, msrc=18, spw=2, size=2, alp=0x124, rot=22, bus=26, data=(61<<3)|2, but=4),
        0x41f: u(0, 0x2e, size=2, alp=0x3a4, bus=24, data=(54<<3)|2, but=4),
        0x154: u(0x150, 0x25, msrc=20, rot=28, spw=2, data=51<<3, alp=0x3c0, size=3),
        # IANDE.MIC pp.948,953. Push the arithmetic fault code.
        0xf67: u(0xfa7, 0x25, spw=2, rot=28, alp=0x3c0, size=2, data=0xf0),
        0xfa7: u(0xef4, 0x2e, lit=1, msrc=11, rot=0x30, alp=0x120, size=2, data=15, bus=24),
        # IANDE.MIC p.952. Reserved operand and floating overflow faults.
        0xff8: u(0xf64, lit=1, msrc=14, rot=0x30, alp=0x112, size=3, data=24, but=15, misc=10),
        0xffb: u(0xfab, lit=1, msrc=11, spw=3, rot=0x30, alp=0x370, size=3, data=8, misc=2),
        0xfab: u(0xf64, lit=1, msrc=14, rot=0x30, alp=0x112, size=3, data=0x34, but=15),
        # FLOAT.MIC pp.287–288,384. CVTDF and DSIGNSET.
        0x341: u(0x546, 0x23, alp=0x3a4, size=3, data=0x1b0),
        0x546: u(0x588, msrc=1, spw=2, rot=16, alp=0x370, size=3, data=0x28, but=0x2a),
        0x588: u(0xff8, alp=0x364, size=3),
        0x589: u(0x58c, lit=1, msrc=18, rot=0x35, alp=0x120, size=3, data=8, but=0x29, misc=8),
        0x58a: u(0x3f9, 0x2e, spw=2, rot=22, alp=0x370, size=2, data=0x189, but=4, bus=26),
        0x58b: u(0x58c, lit=1, msrc=18, rot=0x35, alp=0x120, size=3, data=8, but=0x29),
        0x58c: u(0x3f9, 0x2e, msrc=1, spw=2, rot=22, alp=0x124, size=2, data=0x189, but=4, bus=26),
        0x58d: u(0x6d8, msrc=1, spw=3, rot=25, alp=0x370, size=3, data=0x1b0, but=16, push=1),
        0x58e: u(0x515, lit=1, msrc=1, spw=3, rot=0x30, alp=0x110, size=3, data=0x80, but=27),
        0x515: u(0x54f, spw=2, rot=23, alp=0x370, size=2, data=8),
        0x517: u(0x548, spw=1, rot=0x39, alp=0x3c0, size=1, data=0x28),
        0x548: u(0x686, lit=1, msrc=5, rot=0x36, alp=0x120, size=1, data=0xff, but=0x29),
        0x686: u(0x54f, spw=2, rot=23, alp=0x370, size=1, data=8),
        0x687: u(0xffb, alp=0x364, size=3),
        0x54f: u(0x58c, msrc=1, spw=3, rot=26, alp=0x324, size=3, data=0x28),
        0x6d8: u(0x1, lit=1, rot=0x30, alp=0x372, size=3, but=2),
        0x6d9: u(0x1, lit=1, rot=0x35, alp=0x372, size=3, data=8, but=2),
        # FLOAT.MIC pp.276–277,290. Exact integer conversions.
        0x0b2: u(0x140, msrc=18, spw=2, rot=0x39, alp=0x1e0, size=3, data=16, but=6, push=1),
        0x339: u(0x584, 0x27, msrc=2, spw=3, alp=16, size=3, data=0x1b0, but=0x2d),
        0x679: u(0x53d, 0x23, msrc=2, rot=11, alp=0x370, size=3, data=0x1b0),
        0x53d: u(0x678, 0x23, msrc=18, rot=14, alp=0x370, size=1),
        0x509: u(0x56f, 0x2e, msrc=2, spw=2, rot=22, alp=0x124, size=3, data=0x189, misc=12, bus=26),
        # FLOAT.MIC pp.276–277,290. Base CPU CVTLF through OS.WRT2.
        0x0bc: u(0x584, msrc=2, spw=3, alp=0x3a4, size=3, data=0x1b0, but=0x2d, push=1),
        0x0bd: u(0x527, lit=1, msrc=2, spw=3, rot=0x30, alp=0x110, size=3, data=0x100),
        0x527: u(0xb3, msrc=5, spw=3, rot=1, alp=16, size=3, data=0x1b0),
        0x0b3: u(0x688, lit=1, msrc=5, spw=3, rot=0x30, alp=0x110, size=3, data=0x81, but=16, misc=9),
        0x584: u(0x587, msrc=2, rot=0x27, alp=0x24, size=3, data=0x1b0),
        0x585: u(0x508, alp=0x364, size=3, but=0x23, misc=9),
        0x586: u(0x584, msrc=2, spw=3, alp=0x30, size=3, data=0x1b0, misc=8),
        0x587: u(0x678, msrc=2, spw=3, rot=4, alp=0x370, size=3, data=0x1b0, but=0x23),
        0x678: u(0x1, msrc=5, spw=3, rot=0x2c, alp=0x370, size=3, but=2),
        0x688: u(0x508, msrc=2, spw=3, rot=26, alp=0x370, size=3, data=0x28, but=0x23),
        0x689: u(0x550, lit=1, rot=0x35, alp=0x372, size=3, data=8),
        0x550: u(0x508, msrc=2, spw=3, rot=26, alp=0x324, size=3, data=0x28, but=0x23),
        0x508: u(0x3f9, 0x2e, msrc=2, spw=2, rot=22, alp=0x124, size=3, data=0x189, but=4, bus=26),
        0x150: u(1, msrc=18, spw=3, alp=0x125, rot=22, size=3, but=1),
        **{base+4: u(dst, 0x25, msrc=20, spw=2, rot=28, alp=0x3c0, data=0x33 << 3, size=3)
           for base,dst in ((0x100,0x494),(0x150,0x150))},
        **{base+5: u(dst, 0x20, msrc=23, rot=32, alp=0x164, size=3, data=0x36 << 3)
           for base,dst in ((0x100,0x494),(0x150,0x150))},
        **{base+6: u(dst, 0x25, msrc=23, rot=32, alp=0x150, size=3, data=0x33 << 3)
           for base,dst in ((0x100,0x494),(0x150,0x150))},
        **{base+7: u(dst, 0x25, msrc=23, alp=0x24, size=2, data=(0x36 << 3) | 4)
           for base,dst in ((0x100,0x494),(0x150,0x150))},
        # OS.MOD Rn, CNT0 with no new operand, then CCOP1.
        # OS.MOD saves the source in Q and reads the destination into MDR.
        **{src: u(dst, 0x25, msrc=18, data=0x33 << 3, alp=0x47, size=3)
           for src,dst in ((0x111,0x4c8),(0x118,0x11e))},
        0x114: u(0x4c9, 0x25, spw=2, size=3, rot=0x1c, data=0x33 << 3, alp=0x3c0),
        0x115: u(0x4c9, 0x20, msrc=23, rot=0x20, data=0x36 << 3, alp=0x164, size=3),
        0x116: u(0x4c9, 0x25, msrc=23, rot=0x20, data=0x33 << 3, alp=0x150, size=3),
        0x117: u(0x4c9, 0x25, msrc=23, size=2, data=(0x36 << 3) | 4, alp=0x24),
        # OS.MOD p.1103. Save the source before fetching the pointer.
        0x11a: u(0x4ca, 0x25, msrc=23, rot=32, data=51<<3, alp=0x150, size=3, spw=3),
        0x4ca: u(0x4cb, msrc=18, rot=22, alp=0x125, size=2, bus=16),
        0x4cb: u(0x11e, 0x25, msrc=18, alp=0x24, size=3, data=54<<3),
        0x11e: u(1, bus=0x14, size=3, but=1),
        0x4c8: u(1, spw=2, rot=0x1c, data=0x33 << 3, alp=0x3d0, size=3, bus=0x14, but=1),
        0x4c9: u(1, msrc=18, rot=0x16, alp=0x125, size=3, bus=0x14, but=1),
        0x292: u(0xcd4, lit=1, msrc=18, rot=0x36, alp=0x120, size=3, data=0xff, but=0x28, push=1),
        0x293: u(0x2, 0x1, msrc=18, alp=0x24, size=3, data=8),
        0x29e: u(0xcd4, lit=1, msrc=18, rot=0x36, alp=0x120, size=3, data=0xff, but=0x28, push=1),
        0x29f: u(0x2, 0x1, msrc=18, alp=0x3c, size=3, data=8),
        0xcd4: u(0xff8, alp=0x364, size=3, misc=3),
        0xcd5: u(0x1, 0x4, msrc=1, spw=3, alp=0x364, size=3, but=2),
        0x26e: u(0x3f9, msrc=18, spw=2, rot=3, alp=0x30, size=3, data=0x199, but=4),
        0x271: u(0x464, 0x2e, msrc=18, rot=3, alp=0x80, size=3, misc=12, bus=24),
        0x464: u(0x3f9, msrc=18, rot=3, alp=0x80, size=3, data=1, but=4),
        0x22e: u(0, msrc=18, spw=2, size=3, data=0x33 << 3, rot=3, alp=0x10, but=4),
        0x231: u(0x45f, 0x2e, msrc=18, size=3, rot=3, alp=0x90, bus=0x18, misc=12),
        0x45f: u(0, msrc=18, size=3, rot=3, alp=0x90, but=4),
        # Unaligned read/write trap handlers. Issue both CMI references
        # and replay the original microinstruction with BUS suppressed.
        0x21: u(0x17fa, 0x24, msrc=26, rot=0x16, alp=0x124),
        0x17fa: u(0x1520, 0x22, bus=2, misc=13),
        0x1520: u(0x1768, bus=6, misc=5),
        # MM.MIC pp.718,978–980. Probe the next page before writing.
        0x1339: u(0x1767, 0x18, rot=22, alp=0x3e4, size=3, data=0xf8),
        0x133d: u(0x161c, 0x1c, spw=2, alp=0x364, data=0xf8, but=30, bus=29),
        0x027: u(0x15f4, 0x26, msrc=19, spw=2, rot=22, alp=0x124, size=3, data=0x178),
        0x15f4: u(0x133d, 0x25, lit=1, msrc=27, rot=0x30, alp=0x110, size=3, data=8, push=1),
        0x15f5: u(0x1339, 0x2a, rot=22, alp=0xe4, size=3, data=0x178, bus=10),
        0x161c: u(0x1618, msrc=27, spw=2, rot=22, alp=0x124, size=3, data=0x78, push=1),
        0x161d: u(0x1582, 0x25, lit=1, msrc=27, rot=0x30, alp=0x100, size=3, data=8),
        0x161e: u(0x17f6, msrc=27, spw=2, rot=22, alp=0x124, size=3, data=0x138),
        0x161f: u(0x176a, 0x25, lit=1, msrc=27, rot=0x30, alp=0x100, size=3, data=8),
        0x176a: u(0x1390, 0x2a, rot=22, alp=0xe4, size=3, data=0x178, bus=12),
        0x1390: u(0x1, 0x22, alp=0x364, size=3, but=2, misc=12),
        0x17f6: u(0x1583, 0x25, lit=1, msrc=27, rot=0x30, alp=0x100, size=3, data=8),
        0x25: u(0x1766, bus=12, push=1),
        0x1766: u(0x10, 0x22, msrc=27, rot=0x16, alp=0x124, but=2),
        0x35: u(0x1767, bus=10),
        0x1767: u(0x1768, 0x24, msrc=26, data=0x36 << 3, alp=0x24),
        0x1768: u(0, 0x25, lit=1, msrc=27, rot=0x30, alp=0x100, data=4, but=2, misc=0x1b),
        # PUSHL and OS.ADD displacement, PC-relative and register deferred.
        0x206: u(0x42f, 0x25, msrc=20, spw=2, size=2, rot=28, alp=0x3c0, data=30 << 3),
        0x42f: u(0, 0x2e, msrc=18, size=2, rot=22, alp=0x124, data=2, bus=0x18, but=4),
        0x125: u(0x4d0, 0x20, msrc=23, spw=3, rot=32, alp=0x164, size=3, data=0x36 << 3),
        0x127: u(0x4d1, msrc=23, spw=3, rot=32, size=2, alp=0x150, data=(54<<3)|4),
        0x126: u(0x4d1, msrc=23, spw=3, rot=32, alp=0x150, size=3, data=0x33 << 3),
        # OS.ADD-READ.INC.4, including JMP @(SP)+ in block zero.
        0x12b: u(0x4d4, 0x25, msrc=18, spw=3, size=3, data=51<<3, alp=0x47),
        0x4d4: u(1, msrc=21, spw=2, size=2, data=51<<3, alp=0x3d0, rot=28, bus=16, but=1),
        0x124: u(0x4cf, msrc=18, spw=3, rot=22, alp=0x125),
        0x4cf: u(1, 0x23, msrc=20, data=51<<3, size=3, spw=2, rot=28, alp=0x3c0, but=1),
        # OS.ADD immediate source, base store before the TU58 patch.
        0x122: u(0x4cd, msrc=18, rot=22, alp=0x125, size=3),
        0x4cd: u(0x4ce, 0x23, msrc=26, spw=3, alp=0x24, data=54<<3, size=3),
        0x4ce: u(0x140, msrc=23, alp=0x364, data=4, size=3),
        0x121: u(0x4d3, 0x23, msrc=18, spw=3, size=3, data=51<<3, alp=0x47),
        0x128: u(1, 0x23, msrc=18, spw=3, alp=0x47, data=0x33 << 3, but=1),
        0x4d0: u(0x12e, msrc=18, rot=22, alp=0x125),
        0x4d1: u(1, 0x23, msrc=18, alp=0x47, but=1),
        0x12d: u(0x400, msrc=18, spw=3, data=51<<3, alp=0x47, but=7, push=1),
        0x12e: u(1, 0x23, msrc=27, alp=0x24, data=0x36 << 3, but=1),
        0x0a: u(0x3f9, msrc=18, alp=0xa0, size=3, data=2, but=4),
        0x4e: u(0x3f9, msrc=18, alp=0x20, size=3, data=(51<<3)|2, but=4),
        # AOBLSS and AOBLEQ with a register index.
        # Register-index ACB. Hold the word displacement in D through
        # the index update and both signed comparisons.
        # CONTRL.MIC pp.467–468. Memory-index ACB.
        0x28f: u(0x110, msrc=1, spw=3, alp=0x2c7, size=3, but=24, push=1),
        0x290: u(0x75c, msrc=23, rot=0x20, alp=0x166, size=1, data=0x1b4, but=0x22),
        0x75c: u(0x752, 0x2e, msrc=18, spw=3, alp=0x90, size=3, data=2, bus=24),
        0x75d: u(0x752, 0x2e, msrc=18, spw=3, alp=0x90, size=3, data=1, bus=24),
        0x752: u(0x731, alp=0x3a4, size=3, data=0x1b0, but=0x2d),
        0x731: u(0x751, alp=0x30, size=3, data=8, but=0x2d),
        0x733: u(0x751, size=3, data=8, but=0x2d),
        0x39f: u(0x28c, msrc=23, rot=32, alp=0x166, data=(54<<3)|4, size=1, but=34),
        0x28c: u(0x754, msrc=18, spw=2, alp=16, data=(51<<3)|2, size=3),
        0x28d: u(0x754, msrc=18, spw=1, alp=16, data=(51<<3)|1, size=3),
        0x754: u(0x755, msrc=18, rot=22, alp=0x124, size=3, but=45),
        0x755: u(0x751, alp=0x3b0, data=51<<3, size=3, but=45),
        0x757: u(0x751, alp=0x380, data=51<<3, size=3, but=45),
        0x751: u(0x722, 0x2c, alp=0x224, data=54<<3),
        0x753: u(0, alp=0x364, but=4),
        # REMQUE register and memory entries, pp.520–521.
        0x3ab: u(0xd05, 0x25, spw=2, msrc=18, alp=0x124, rot=22, data=16, size=3),
        0x2a2: u(0x1798, spw=2, msrc=27, rot=22, alp=0x124, data=32, push=1, size=3),
        0x2a3: u(0xd05, 0x25, spw=3, msrc=2, alp=0x3a4, data=54<<3, size=3),
        0xd05: u(0xcd8, 0x22, alp=0x364, bus=16, size=2),
        0xcd8: u(0x1798, 0x25, spw=2, msrc=18, rot=28, alp=0x110, bus=16,
                 size=2, data=24, push=1),
        0xcd9: u(0xd06, 0x25, spw=2, msrc=18, rot=22, alp=0x124, data=8, size=3, misc=12),
        0xd06: u(0xcda, 0x2e, spw=2, msrc=3, rot=28, alp=0x100, data=24, bus=24, size=2),
        0xcda: u(0xd04, 0x25, lit=1, msrc=3, rot=48, alp=0x110, data=4, push=1, size=3),
        0xcdb: u(0xd07, 0x25, lit=1, msrc=4, rot=48, alp=0x110, size=3),
        0xd07: u(0xd08, 0x2e, spw=2, msrc=2, rot=22, alp=0x124, data=49<<3, bus=26, size=2),
        0xd08: u(0xd09, msrc=3, data=9, size=2),
        0xd09: u(0, msrc=2, data=10, size=2, but=4),
        # INSQUE. MISQUE.MIC pp.518–519. Keep both calls to the
        # shared link writer and all three longword permission probes.
        0x3aa: u(0xcc0, 0x25, spw=3, msrc=1, alp=0x3a4, size=3, data=54<<3),
        0xcc0: u(0x1798, 0x25, lit=1, rot=48, msrc=1, data=4, alp=0x110, size=3, push=1),
        0xcc1: u(0x1798, 0x25, spw=2, msrc=18, rot=22, data=2<<3, alp=0x124, size=3, push=1),
        0xcc2: u(0xcd6, bus=16, size=2, alp=0x364),
        0xcd6: u(0x1798, 0x25, spw=2, msrc=18, rot=28, data=3<<3, alp=0x110, size=2, push=1),
        0xcd7: u(0xd01, 0x25, lit=1, rot=48, msrc=1, alp=0x110, misc=12, size=3),
        0xd01: u(0xd02, 0x2e, bus=24, msrc=18, rot=22, alp=0x124, spw=2, data=4<<3, size=2),
        0xd02: u(0xd03, 0x22, alp=0x364, size=3),
        0xd03: u(0xcc4, 0x2e, bus=24, msrc=2, rot=22, alp=0x124, size=2),
        **{a: u(0xd04, 0x25, lit=1, rot=48, msrc=m, alp=0x110, push=1, size=3)
           for a,m in ((0xcc4,3),(0xcc5,2))},
        0xd04: u(1, 0x2e, bus=24, msrc=1, rot=22, alp=0x124, size=2, but=2),
        0xcc6: u(0, msrc=4, data=(2<<3)|1, size=2, but=4),
        0x1798: u(0x16a4, bus=29, size=2, alp=0x364, but=30),
        0x16af: u(1, but=2, size=3, alp=0x364),
        0x3a1: u(0x75e, msrc=23, rot=32, alp=0x166, data=(54<<3)|4, but=0x24),
        0x75e: u(0x75b, 0x2e, bus=24, alp=0x100, rot=57, msrc=18, spw=3, data=2, size=3),
        0x75b: u(0x740, alp=0xb0, but=0x35, size=3),
        0x75f: u(0x756, spw=2, data=(51<<3)|2, rot=0x39, alp=0x3c0, size=3),
        0x756: u(0x740, msrc=18, data=51<<3, size=3, but=0x35),
        **{a: u(0x722, 0x2c, alp=0x224, data=54<<3) for a in range(0x740,0x743)},
        **{a: u(0, but=4) for a in range(0x743,0x746)},
        # SOB displacement, decrement and conditional relative branch.
        0x3a2: u(0x766, msrc=23, rot=0x20, alp=0x165, data=(0x36 << 3) | 4),
        0x766: u(0x748, 0x2e, msrc=18, spw=1, rot=0x39, alp=0x112, size=3,
                 data=(0x31 << 3) | 2, bus=0x1a, but=0x35),
        **{a: u(0x722, 0x2c, alp=0x3a4, data=0x36 << 3) for a in (0x748,0x749,0x74b,0x761)},
        **{a: u(0x760, lit=1, rot=0x3a, data=0x17f, alp=0x300, but=0x28)
           for a in (0x74a,0x74c,0x74d)},
        0x760: u(0, but=4),
        0x08e: u(0, msrc=18, rot=22, alp=0x124, size=3, data=1, but=4),
        # CMP and BLBS/BLBC (INTLOG and CONTRL).
        0x052: u(0, msrc=18, size=3, data=1, alp=0xb0, but=4),
        0x06e: u(0, msrc=18, size=3, data=(0x33 << 3) | 1, alp=0, but=4),
        **{0x39d+i: u(0x74e, msrc=18, lit=1, rot=0x30, alp=0x120, data=1, but=0x28+i) for i in range(2)},
        0x74e: u(0x722, 0x2c, msrc=23, data=(0x36 << 3) | 4, rot=0x22, alp=0x150),
        0x74f: u(0x722, msrc=23, data=4),
        # CMT098 pp.461–463. Read the aligned word containing base+pos/8.
        0x0fe: u(0x732, 0x25, lit=1, msrc=27, rot=0x30, alp=0x138, size=3, data=3),
        0x0ff: u(0x286, msrc=18, spw=2, rot=29, alp=0x370, size=3, data=8, push=1),
        0x732: u(0x726, lit=1, rot=0x2b, alp=0x371, size=2, data=1, but=25, bus=19),
        0x72e: u(0x3f9, msrc=18, alp=0xa4, size=2, but=4, bus=27),
        0x72f: u(0x3f9, msrc=18, alp=0xb8, size=2, but=4, bus=27),
        0x73e: u(0x3f9, spw=2, alp=0x3a4, size=3, data=0x198, but=4),
        0x73f: u(0x3f9, spw=2, alp=0x3b8, size=3, data=0x198, but=4),
        0x0bf: u(0x286, push=1, spw=2, msrc=18, rot=0x1d, alp=0x370, data=8),
        0x0df: u(0x286, push=1, spw=2, msrc=18, rot=0x1d, alp=0x370, data=8),
        0x0de: u(0x726, lit=1, rot=0x2b, alp=0x371, data=1, but=0x19, bus=0x15),
        **{0x72a+i: u(0, msrc=18, alp=0xb8 if i>=2 else 0xa4, bus=0x19, size=2, but=4)
           for i in range(4)},
        0x286: u(0x130, msrc=18, rot=0x2f, alp=0x24, data=0x36<<3, but=0x18),
        0x135: u(0x13e, 0x20, msrc=23, spw=3, rot=32, alp=0x164, data=0x36<<3),
        0x13e: u(3, 0x23, msrc=27, alp=0x24, data=0x36<<3, but=1),
        0x287: u(0x3fff, 0x25, msrc=18, rot=0x3f, alp=0x10, data=8, but=2),
        0x0be: u(0x726, lit=1, rot=0x2b, alp=0x371, data=1, but=0x19, bus=0x11),
        **{0x726+i: u(0x724, msrc=18, alp=0xa0, but=0x29-i) for i in range(2)},
        0x724: u(0x728, msrc=23, data=4, but=0x19),
        0x725: u(0x728, 0x2c, msrc=23, data=(0x36 << 3) | 4, rot=0x22, alp=0x150, but=0x19),
        0x728: u(0, but=4),
        0x729: u(0, but=4),
        # VAX register bit branches, RSB and rotate.
        0x397: u(0x734, msrc=18, lit=1, rot=0x30, alp=0x138, data=31, but=0x28),
        0x735: u(0x750, msrc=18, rot=0x2f, alp=0x24, data=0x36 << 3),
        0x750: u(0x736, lit=1, rot=0x2b, alp=0x371, data=1, but=0x19),
        **{0x736+i: u(0x746, data=0x33 << 3, alp=0x3a0, but=0x29-i) for i in range(2)},
        0x746: u(0x738, msrc=23, data=4, but=0x19),
        0x747: u(0x738, 0x2c, msrc=23, data=(0x36 << 3) | 4, rot=0x22, alp=0x150, but=0x19),
        0x738: u(0, but=4),
        0x739: u(0, but=4),
        # CONTRL.MIC p.465. Both branch outcomes update the base.
        **{a: u(0, but=4, spw=2, data=51<<3, alp=0x3a4 if a<0x73c else 0x3b8)
           for a in range(0x73a,0x73e)},
        0x2a0: u(0x775, 0x25, rot=0x16, alp=0x3e4, data=30 << 3),
        0x775: u(0x396, bus=0x10, spw=2, rot=0x1c, alp=0x3d0, size=2, data=30 << 3),
        # JSB. Preserve the return PC before redirecting instruction fetch.
        0x3a4: u(0x772, msrc=26, spw=2, rot=22, alp=0x124),
        0x772: u(0x773, 0x24, msrc=18, alp=0x24, data=54<<3),
        0x773: u(0x774, 0x25, msrc=20, data=30<<3, size=2, spw=2, alp=0x3c0, rot=28),
        0x774: u(0x3f9, 0x2e, bus=0x18, size=2, alp=0x124, rot=22, but=4),
        0x396: u(0x722, 0x24, msrc=18, alp=0x24, data=0x36 << 3),
        # ASHL. Load PL from the count and save the input before
        # branching on the signed count and checking discarded sign bits.
        0x92: u(0x140, msrc=18, spw=2, rot=0x2f, alp=0xc7, data=3<<3, but=6, push=1),
        0x93: u(0x43e, 0x27, msrc=2, spw=3, lit=1, rot=0x3d, alp=0x2c7, data=32, but=0x19),
        # INTLOG.MIC pp.240–244. ASHQ counts -31 through +31.
        0x43f: u(0x480, msrc=3, rot=0x39, alp=0x120, but=55),
        0x480: u(0x47f, 46, misc=12, msrc=2, rot=35, alp=0x372, size=3, data=9, bus=26),
        0x47f: u(0x484, 34, spw=2, rot=22, alp=0x324, size=3, data=49<<3),
        0x484: u(0, 46, spw=2, msrc=2, rot=42, alp=0x370, size=2, data=61*8+2, bus=26, but=4),
        0x482: u(0x489, 46, misc=12, spw=2, msrc=1, rot=41, alp=0x370, size=3,
                 data=49*8+1, bus=26, but=55),
        0x489: u(0x48d, 34, msrc=2, rot=35, alp=0x371, data=8, but=27),
        0x48b: u(0x1e5, 35, msrc=2, rot=22, alp=0x125),
        **{a: u(0x498, msrc=2, rot=42, alp=op, but=41) for a,op in ((0x48d,0x370),(0x48f,0x360))},
        **{a: u(dst, 46, spw=2, alp=0x2c7, size=2, data=61*8+2, bus=26, but=but)
           for a,dst,but in ((0x498,0,4),(0x499,0x447,0))},
        0x43e: u(0x478, msrc=3, rot=0x39, alp=0x120, but=0x37),
        0x478: u(0x3f9, 0x2e, msrc=2, spw=2, rot=0x2a, alp=0x370, data=(49<<3)|1, bus=26, size=3, but=4),
        0x479: u(0x478, lit=1, rot=0x3b, data=33, alp=0x364),
        0x47a: u(0x47c, msrc=2, rot=0x29, alp=0x371, but=0x2d),
        0x47b: u(0x4b6, msrc=18, data=2<<3, alp=0x47, but=0x28),
        0x47d: u(0x4b4, msrc=3, data=54<<3, alp=0x164, but=0x28),
        **{a: u(0x4b6, msrc=2, rot=0x2a, alp=0x360 if a==0x47e else 0x370, but=0x28)
           for a in (0x47c, 0x47e, 0x4b4)},
        0x4b5: u(0x3f9, 0x2e, msrc=2, spw=2, rot=22, alp=0x124, data=(49<<3)|1, bus=26, size=3, but=4),
        0x4b6: u(0x447, 0x2e, spw=2, alp=0x2c7, data=(49<<3)|1, bus=26, size=3),
        0x4b7: u(0x3f9, 0x2e, spw=2, alp=0x2c7, data=(49<<3)|1, bus=26, size=3, but=4),
        0x447: u(0x3f9, 7, data=1, but=4),
        # BIS2 and BIS3 share the Q path. BIS3 memory saves the
        # computed result while OS.WRT1 resolves the effective address.
        0x277: u(0x3f9, msrc=18, spw=1, size=3, data=(51<<3)|2, alp=0x34, but=4),
        0x279: u(0x3f9, 0x2e, msrc=18, spw=1, size=3, data=(49<<3)|2, alp=0xb4, bus=26, but=4),
        0x8f: u(0x140, msrc=18, spw=1, size=3, data=10, alp=0xb4, but=0x18, push=1),
        0x90: u(0x3f9, 0x2e, msrc=1, size=3, rot=22, alp=0x124, bus=24, but=4),
        0x27f: u(0x3f9, msrc=18, spw=1, size=3, data=(51<<3)|2, alp=0x24, but=4),
        0x28b: u(0x3f9, 0x2e, msrc=18, spw=1, size=3, data=(49<<3)|2, alp=0xa4, bus=26, but=4),
        # Save an arithmetic result while OS.WRT1 resolves its address.
        0x4f: u(0x140, msrc=18, spw=1, data=9, size=3, alp=0x90, but=24, push=1),
        0x6f: u(0x140, msrc=18, spw=1, data=10, size=3, alp=0x80, but=24, push=1),
        **{a: u(0, 0x2e, msrc=1, size=3, rot=22, alp=0x124, bus=24, but=4)
           for a in (0x50, 0x70)},
        0xaf: u(0x140, msrc=18, spw=2, size=3, data=10, alp=0xa4, but=0x18, push=1),
        0xb0: u(0x3f9, 0x2e, msrc=1, size=3, rot=22, alp=0x124, bus=24, but=4),
        0x28e: u(0x3f9, msrc=18, spw=1, size=3, data=(51<<3)|2, alp=0x3c, but=4),
        0x291: u(0x3f9, 0x2e, msrc=18, spw=1, size=3, data=(49<<3)|2, alp=0xb8, bus=26, but=4),
        0xcf: u(0x140, msrc=18, spw=1, size=3, data=10, alp=0xb8, but=0x18, push=1),
        0xd0: u(0x3f9, 0x2e, msrc=1, size=3, rot=22, alp=0x124, bus=24, but=4),
        # EXTZV memory base, one aligned read, register destination.
        # CASE displacement selection (CMT098 pp.474–475).
        0x2af: u(0x100, spw=2, msrc=18, data=24, alp=0xb0, push=1, but=0x18),
        0x2b0: u(0x768, 6, msrc=18, data=26, size=3, alp=0x30),
        0x3a3: u(0x76a, spw=2, msrc=18, data=24, alp=0xb0),
        0x76a: u(0x768, 6, msrc=3, data=(51<<3)|2, size=3, alp=0),
        0x768: u(0x769, spw=2, msrc=3, rot=22, size=3, data=32, alp=0x1dc),
        0x769: u(0x758, 0x25, msrc=26, data=35, alp=0x10, but=0x21),
        0x758: u(0x762, msrc=18, spw=2, rot=22, data=8, alp=0x124, but=0x24),
        **{0x759+i: u(0x76b, msrc=18, spw=2, rot=22, data=8, alp=0x124, size=1, bus=16)
           for i in range(2)},
        0x76b: u(0x764, 0x2c, msrc=18, rot=32, data=54<<3, size=1, alp=0x164, but=0x24),
        0x762: u(0x76d, msrc=18, data=54<<3, size=3, alp=0x166),
        0x763: u(0x76c, msrc=2, spw=3, rot=22, data=51<<3, alp=0x3e4),
        0x76c: u(0x76d, msrc=2, data=54<<3, size=3, alp=0x166),
        0x76d: u(0x764, 0x2c, lit=1, rot=0x30, data=1, alp=0x31c, but=0x24),
        0x764: u(0, msrc=1, data=25, size=3, alp=0x30, but=4),
        0x765: u(0, msrc=3, data=(51<<3)|1, size=3, alp=0, but=4),
        # CMPZV shares the field extractor, then reads a comparison operand.
        # CMT098 p.441. CMPV sign extends the extracted field before the common compare.
        0x26f: u(0x17e8, msrc=18, rot=0x2d, alp=0x166, size=3, data=0x1b0, but=0x37, push=1, misc=10),
        0x270: u(0x250, msrc=2, spw=3, rot=3, alp=0x370, size=3),
        0x24f: u(0x17e8, msrc=18, misc=9, rot=0x2d, alp=0x166, data=54<<3, but=0x37, push=1, size=3),
        0x250: u(0, msrc=18, data=(2<<3)|1, size=3, alp=0x30, but=4),
        0x229: u(0x244, 6, msrc=18, rot=9, alp=0x118, data=11, but=0x14, size=2),
        0x236: u(0x36, 0x22, bus=17, alp=0x364, but=0x37),
        0x36: u(0x100, msrc=18, spw=2, rot=1, alp=0x370, data=2<<3, but=6),
        0x37: u(0x385, msrc=18, spw=2, data=2<<3, rot=22, alp=0x124, bus=17),
        0x385: u(0x100, msrc=18, spw=2, rot=0, alp=0x370, data=2<<3, but=6),
        **{0x245+i: u(0x254+8*i, msrc=2, spw=3, rot=6, alp=0x47, data=507, but=0x36, size=3)
           for i in range(2)},
        **{base+i: u(target, msrc=2, spw=3, rot=2 if i==0 else 0, alp=0x370, data=51<<3, but=6)
           for base,target in ((0x256,0x140),(0x25e,0x100)) for i in range(2)},
        # Variable-field search. Isolate the low bit and use PL_MSS.
        0x1ef: u(0x17e8, msrc=18, rot=0x2d, alp=0x166, size=3, data=0x1b0, but=0x37, push=1, misc=8),
        0x1f0: u(0x17e6, msrc=2, spw=2, rot=0x39, alp=0x100, size=3, data=24),
        0x17e6: u(0x266, 0x27, msrc=3, spw=3, alp=0x38, size=3, data=16, but=19),
        0x266: u(0x382, msrc=3, rot=0x27, alp=0x24, size=3, data=0x1b0),
        0x382: u(0x26c, rot=0x2c, alp=0x300, size=3, data=1),
        0xef: u(0x17e8, msrc=18, misc=8, rot=45, alp=0x166, data=54<<3, but=55, push=1, size=3),
        0x17ea: u(0x228, 0x27, misc=11, msrc=1, spw=3, rot=47, alp=0x3a4, data=54<<3, but=36),
        0xf0: u(0x17e4, msrc=3, spw=3, rot=22, alp=0x3f0, data=16),
        0x17e4: u(0x267, msrc=3, spw=3, alp=0x20, data=16),
        0x267: u(0x26c, msrc=3, rot=39, alp=0x24, size=3, data=(54<<3)|1, but=40),
        **{0x26c+i: u(0, 0x2e, bus=26, msrc=1, spw=2, rot=32+2*i,
                       alp=0x110, size=3, data=49<<3, but=4) for i in range(2)},
        # VFIELD.MIC pp.440,443–445. Signed extraction through PL.
        0x22f: u(0x17e8, msrc=18, rot=0x2d, alp=0x166, size=3, data=0x1b0, but=0x37, push=1),
        0x230: u(0x3f9, 0x2e, msrc=2, spw=2, rot=3, alp=0x370, size=3, data=0x18a, but=4, bus=26),
        0x244: u(0x248, msrc=2, spw=3, rot=6, alp=0x47, size=3, data=0x1fb, but=0x36),
        0x24a: u(0x3, msrc=2, spw=3, rot=0x26, alp=0x370, size=3, data=0x198, but=18),
        0x24b: u(0x3, msrc=2, spw=3, rot=0x24, alp=0x370, size=3, data=0x198, but=18),
        0x007: u(0x100, rot=0x2f, alp=0x230, size=3, data=0x1b0, but=6),
        0x003: u(0x140, rot=0x2f, alp=0x230, size=3, data=0x1b0, but=6),
        0x234: u(0x17e2, 0x22, alp=0x364, size=3, but=0x37, bus=17),
        0x17e2: u(0x3, msrc=18, spw=2, rot=0x25, alp=0x370, data=16, but=18),
        0x17e3: u(0x383, msrc=18, spw=2, rot=22, alp=0x124, size=3, data=16, bus=17),
        0x383: u(0x3, msrc=18, spw=2, rot=0x24, alp=0x370, data=16, but=18),
        0x20f: u(0x17e8, msrc=18, misc=8, rot=0x2d, alp=0x166, data=54<<3, but=0x37, push=1, size=3),
        0x210: u(0x3f9, 0x2e, msrc=2, spw=2, size=3, data=(49<<3)|2, rot=22, alp=0x124, bus=26, but=4),
        0x17e7: u(0x140, alp=0x364, size=3, but=6),
        0x17e9: u(0x130, msrc=1, spw=3, rot=0x2f, alp=0x3a4, size=3, data=0x1b0, but=24, push=1),
        0x17eb: u(0xff8, alp=0x364, size=3),
        0x17ec: u(0x17e5, msrc=2, spw=3, rot=22, alp=0x3e4, size=3, data=0x1b0, but=25),
        0x17ed: u(0x17e5, msrc=2, spw=3, rot=22, alp=0x3e4, size=3, data=0x1b0, but=25),
        0x17e5: u(0x100, alp=0x364, size=3, but=6),
        0x17e8: u(0x228, 0x27, msrc=1, spw=3, rot=0x2f, alp=0x3a4, data=54<<3, but=0x24),
        0x228: u(0x130, msrc=1, spw=2, rot=0x1d, alp=0x370, data=4<<3, but=0x18, push=1),
        0x22b: u(0x234, 0x25, msrc=18, rot=0x3f, alp=0x10, data=4<<3, but=0x14),
        0x235: u(0x17ee, 0x22, bus=17, alp=0x364, but=0x37),
        0x17ef: u(0x384, msrc=18, spw=2, data=2<<3, rot=22, alp=0x124, bus=17),
        0x384: u(0x140, msrc=18, spw=2, rot=0, alp=0x370, data=2<<3, but=6),
        0x141: u(0x4d3, 0x25, spw=3, data=51<<3, size=3, rot=22, alp=0x3e4),
        0x17ee: u(0x140, msrc=18, spw=2, rot=1, alp=0x370, data=2<<3, but=6),
        0x139: u(0x4d6, 0x20, msrc=23, spw=3, rot=32, alp=0x164, data=54<<3),
        0x13a: u(0x4d6, 0x25, msrc=23, spw=3, rot=32, alp=0x150, data=51<<3),
        0x4d6: u(3, size=2, bus=16, but=1),
        # INTLOG.MIC p.209. Narrow to register or memory, then check overflow.
        0x0ae: u(0x49c, 0x2e, bus=24, spw=3, alp=0x3a4, but=0x22, size=3, data=0x1b1),
        0x0ce: u(0x49e, msrc=18, spw=1, rot=22, alp=0x125, but=0x22, size=3, data=0x199),
        0x49c: u(0x40f, spw=3, rot=32, alp=0x1b4, size=3),
        0x49d: u(0x3f9, spw=3, rot=32, alp=0x1b4, size=3, data=2, but=4),
        0x49e: u(0x40f, spw=3, msrc=18, rot=32, alp=0x1b4, size=3),
        0x49f: u(0x3f9, spw=3, msrc=18, rot=32, alp=0x1b4, size=3, data=2, but=4),
        0x40f: u(0x3f9, spw=3, rot=22, alp=0x1e4, size=1, data=2, but=4),
        0x0e5: u(0x140, msrc=18, size=3, rot=32, alp=0x165, data=54<<3, but=6),
        # OS.VADD absolute, CMT098 p.1108. XB consumes a longword.
        0x137: u(0x4d5, msrc=23, spw=3, rot=32, size=2, alp=0x150, data=(54<<3)|4),
        0x136: u(0x4d5, msrc=23, spw=3, rot=32, alp=0x150, data=51<<3),
        0x131: u(0x4d9, 0x23, spw=3, rot=22, alp=0x3e4, size=3, data=0x198),
        0x134: u(0x3, 0x23, msrc=20, spw=2, rot=28, alp=0x3c0, size=3, data=0x198, but=1),
        0x13b: u(0x4d7, 0x25, spw=3, rot=22, alp=0x3e4, size=3, data=0x198),
        0x4d7: u(0x3, msrc=21, spw=2, rot=28, alp=0x3d0, size=2, data=0x198, but=1, bus=16),
        0x4d9: u(0x3, msrc=21, spw=2, rot=28, alp=0x3d0, size=3, data=0x198, but=1),
        0x138: u(3, 0x23, spw=3, rot=22, alp=0x3e4, data=51<<3, but=1),
        0x4d5: u(3, 0x23, rot=22, alp=0x3e4, but=1),
        0x00f: u(0x4a2, rot=0x2f, alp=0x3a4, data=54<<3),
        0x4a2: u(0x140, msrc=18, spw=2, rot=0x21, alp=0x370, data=10, size=3, push=1, but=24),
        0x4a3: u(0, 0x2e, msrc=1, rot=22, alp=0x124, size=3, bus=24, but=4),
        0x211: u(0x44e, rot=0x2f, alp=0x3a4, data=0x36 << 3),
        0x44e: u(0, msrc=18, spw=2, rot=0x21, alp=0x370, data=0x33 << 3, size=3, but=4),
        0x110: u(1, 0x23, msrc=18, spw=3, data=0x33 << 3, alp=0x47, size=3, but=1),
        # INTLOG.MIC p.216. ADAWI and its alignment check.
        0x247: u(0x3f9, msrc=18, spw=1, alp=16, size=3, data=0x19a, but=4),
        0x24e: u(0x4a6, msrc=27, alp=0x24, data=0x1b0, but=10),
        0x4a6: u(0x462, alp=0x364, size=3, bus=19),
        0x4a7: u(0xff8, alp=0x364, size=3),
        0x462: u(0x3f9, 0x2e, msrc=18, alp=0x90, size=3, data=2, but=4, bus=27),
        0x243: u(0, 0x2e, msrc=18, spw=1, data=(0x31 << 3) | 1, size=3,
                 rot=0x39, alp=0x100, bus=0x1a, but=4),
        0x265: u(0, 0x2e, msrc=18, spw=1, data=(0x31 << 3) | 1, size=3,
                 rot=0x39, alp=0x110, bus=0x1a, but=4),
        # Branch entries repeat across the specifier offset bits.
        **{0x58+i: u(0x722, 0x2f, but=0x2d) for i in range(8)},
        # BRW uses the word displacement path without stacking a return PC.
        **{0x98+i: u(0x730, 0x2f, msrc=23, spw=2, alp=0x1e4, rot=0x16, data=4) for i in range(8)},
        0x730: u(0x723, 0x23, msrc=18, alp=0x124, rot=0xa, size=2),
        # CMT098 pp.476-478. Save the PC after consuming all displacement bytes.
        **{0x1f8+i: u(0x76e, 0x2f, msrc=26, spw=2, alp=0x124, rot=0x16) for i in range(8)},
        **{0x218+i: u(0x770, 0x2f, msrc=23, spw=2, alp=0x1e4, rot=0x16, data=4) for i in range(8)},
        0x770: u(0x771, 0x23, msrc=18, alp=0x124, rot=0xa, size=2),
        0x771: u(0x76e, msrc=26, spw=2, alp=0x124, rot=0x16),
        0x76e: u(0x76f, 0x25, data=30 << 3, size=2, spw=2, alp=0x3c0, rot=0x1c),
        0x76f: u(0x723, 0x2e, bus=0x18, size=2, alp=0x124, rot=0x16),
        **{0x78+i: u(0x723, 0x2f) for i in range(8)},
        0x723: u(0x722, 0x2c, msrc=18, data=0x36 << 3, alp=0x164, rot=0x20, size=3),
        # One-byte NOP and privileged HALT, both entered after IRD1.
        0x300: imm(2, 1, 0x24, msrc=26, alp=0x100),
        2: u(0, but=4),
        0x310: u(0xc97, 4, msrc=1, spw=3),
        0xc97: imm(0xcb8, 3, msrc=1, rot=0x32, alp=0x120, but=0x28),
        0xcb9: imm(0xc98, 1, 0x24, msrc=26, alp=0x110),
        0xc98: imm(1, 6, spw=3, msrc=12, misc=13),
        0x8d1: imm(0x894, 1, msrc=29, misc=5, but=0x34),
    }
