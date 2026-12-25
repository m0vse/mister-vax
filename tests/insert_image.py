"""Synthetic control paths for INSV to memory (VFIELD.MIC pp.448–450)."""


def insert_program(u):
    def rotate(target, src, dst, rot, **kw):
        return u(target, spw=2, msrc=src, rot=rot, data=dst<<3, alp=0x370, **kw)

    return {
        0x280: u(0x100, msrc=5, spw=3, data=54<<3, alp=0x3a6, but=6, push=1),
        0x281: u(0x298, msrc=18, data=54<<3, rot=45, alp=0x24, but=55, push=1),
        0x284: rotate(0x386, 1, 6, 29),
        **{a: u(0x130, 0x27, misc=11 if a==0x29a else 16, msrc=1, spw=3,
                rot=47, alp=0x3a4, data=54<<3, but=6) for a in (0x298, 0x29a)},
        0x386: u(0x387, 0x25, spw=2, msrc=18, data=6<<3, rot=63, alp=0x10),
        0x387: u(0x42, bus=21, but=55),
        0x42: rotate(0x272, 18, 3, 5, but=19),
        0x272: rotate(0x38e, 5, 3, 7),
        0x273: u(0, 0x2a, alp=0x224, data=54<<3, bus=25, but=4),
        # Split field. Store the first word, then merge the remaining bits.
        0x43: u(0x389, 0x22, msrc=5, spw=2, rot=33, alp=0x370),
        0x389: rotate(0x38a, 18, 2, 5, bus=21),
        0x38a: u(0x38b, 0x25, msrc=6, alp=0x24, data=54<<3),
        0x38b: u(0x38c, 0x2a, msrc=5, data=2<<3, alp=0x370, rot=35, bus=25),
        0x38c: u(0x38d, 0x22, spw=2, msrc=18, rot=22, alp=0x124, data=3<<3),
        0x38d: rotate(0x38e, 0, 3, 36),
        0x38e: u(0, 0x2a, msrc=3, data=3<<3, alp=0x370, rot=32, bus=25, but=4),
    }
