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
        0x893: u(0x89c, 0x24, msrc=26, rot=28, size=1, alp=0x100, misc=2),
        0x89c: imm(0x8a5, 0, 0x34),
        0x8a5: u(0x8ac, 0x32, misc=0x14),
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
        0xa36: u(0x971, msrc=29, alp=0x202, rot=2, data=54 << 3, but=0x1b),
        0x973: imm(1, 0, m=29, but=2),
        0x88a: imm(0x8ab, 8, m=9, write=True),
        0x8ab: u(0x8bc, msrc=9, spw=2, data=9 << 3, rot=22, alp=0x124),
        0x8bc: u(0xfe1, 4, spw=2, data=12 << 3),
        0xfe1: imm(0xe4f, 144, 0x16, shift=16, misc=0x14),
        0xe4f: u(0x8af, 4, spw=2, data=12 << 3, misc=0x13),
        0x8af: imm(0x8c0, 31, 0, shift=16),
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
