"""Synthetic control paths for INSV (VFIELD.MIC pp.446–449)."""


def insert_program(u):
    def rotate(target, src, dst, rot, **kw):
        return u(target, spw=2, msrc=src, rot=rot, data=dst<<3, alp=0x370, **kw)

    return {
        0x280: u(0x100, msrc=5, spw=3, data=54<<3, alp=0x3a6, but=6, push=1),
        0x281: u(0x298, msrc=18, data=54<<3, rot=45, alp=0x24, but=55, push=1),
        # VF.INSV1 p.447. Zero width still evaluates the base. The
        # two OS.VADD returns finish without touching the field.
        0x299: u(0x130, but=6, push=1, alp=0x364, size=3),
        0x29b: u(0xff8, alp=0x364, size=3),
        **{a: u(0x3f9, but=4, rot=57, alp=0x3c0, size=3, data=54<<3)
           for a in (0x29c, 0x29d)},
        # OS.VADD p.1109. Preserve the byte index in MTEMP0, then
        # call OS.BOA before the ordinary VA-to-MDR exit at 013E.
        0x13d: u(0x400, spw=3, rot=22, data=51<<3, alp=0x3e4, size=3, but=7, push=1),
        # Register base. OS.VADD tests position and returns at +4.
        0x130: u(4, 6, msrc=18, rot=9, alp=0x118, size=2, data=11, but=1),
        0x285: rotate(0x268, 0, 51, 6, but=54),
        # INSV restores GPR.R for positions above 31 before IE.OPER.FAULT.
        0x268: rotate(0xff8, 0, 51, 34, size=3),
        0x269: rotate(0xff8, 0, 51, 34, size=3),
        0x26a: u(0x27a, spw=3, msrc=5, rot=7, data=51<<3, alp=0x370, but=19),
        0x26b: rotate(0x38f, 5, 51, 35, misc=8),
        0x38f: rotate(0x395, 5, 5, 33),
        0x395: u(0x27a, spw=3, msrc=5, rot=36, data=63<<3, alp=0x370),
        0x27a: u(0x282, spw=3, msrc=5, rot=32, data=5<<3, alp=0x370, but=16),
        0x27b: u(0, spw=2, rot=22, data=51<<3, alp=0x324, but=4),
        **{a: u(0, spw=2, msrc=5, rot=22, data=dst<<3, alp=0x124, but=4)
           for a,dst in ((0x282,51),(0x283,63))},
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
