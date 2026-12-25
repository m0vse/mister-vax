"""Synthetic MOVZ, CLRL and console/TU58 processor register paths for public CI."""


def ipr_program(u):
    # OS.WRT1 preserves Q until the final destination operation.
    rows = {
        0x1de: u(0x140, msrc=18, size=3, alp=0x165, data=0x36 << 3, but=6),
        0x140: u(1, but=1),
        0x144: u(1, 0x25, msrc=20, spw=2, size=3, rot=0x1c, data=0x33 << 3, alp=0x3c0, but=1),
        0x145: u(1, 0x20, msrc=23, size=3, rot=0x20, data=0x36 << 3, alp=0x164, but=1),
        0x146: u(1, 0x25, msrc=23, size=3, rot=0x20, data=0x33 << 3, alp=0x150, but=1),
        0x147: u(1, 0x25, msrc=23, size=2, data=(0x36 << 3) | 4, alp=0x24, but=1),
        0x149: u(0x4da, 0x20, msrc=23, spw=3, rot=32, alp=0x164, size=3, data=54<<3),
        0x14a: u(0x4da, 0x25, msrc=23, spw=3, rot=32, alp=0x150, size=3, data=51<<3),
        0x4da: u(0x4dc, size=2, bus=16),
        0x148: u(1, 0x25, data=0x33 << 3, alp=0x3e4, rot=0x16, but=1),
        0x221: u(0, 0x2e, data=(0x31 << 3) | 2, spw=1, size=3, alp=0x370,
                 rot=0x16, bus=0x1a, but=4),
        # Select the IPR from MDR. Dispatch directly on the six low bits
        # since CI only exercises the implemented kernel I/O registers.
        # The common MFPR path initializes PL to 24 before dispatch
        # (MPRCHM.MIC p.856). IPL and console paths overwrite it.
        0xdeb: u(0x39b, lit=1, rot=59, alp=0x364, data=24, size=3),
        0x398: u(0xdeb, 0x10, msrc=18, spw=2, data=8, rot=0x16, alp=0x124, but=0x1e),
        0x39b: u(0xe00, 0x27, msrc=1, rot=0x16, alp=0x124, but=8),
        **{base+i: u(dest, op, lit=1, rot=0x34, alp=0x370, data=sel)
           for base,dest,op in ((0xe1c,0xeb0,0x13),(0xe20,0xeb1,0x12))
           for i,sel in enumerate((0x80,0,0x40))},
        0xeb0: u(0xeb2, 0x1f, lit=1, msrc=2, spw=3, rot=0x3d, data=8, alp=0x364),
        0xeb1: u(0xeb2, 0x1e, lit=1, msrc=2, spw=3, rot=0x3d, data=8, alp=0x364),
        # Index the page table registers through RNUM (MPRCHM.MIC p.856).
        **{0xe00+i: u(0xe58, msrc=29, data=8, rot=22, alp=0x3e4) for i in range(8,14)},
        0xe58: u(0xe59, msrc=2, spw=3, data=50<<3, rot=22, alp=0x3e4),
        0xe25: u(0xeb3, 0x34, lit=1, rot=50, alp=0x370, data=6, size=3),
        0xeb3: u(0xe98, 0x32, lit=1, msrc=2, spw=3, rot=61, alp=0x364, data=4, size=3),
        0xe38: u(0xeb4, 0x34, lit=1, rot=50, alp=0x370),
        0xeb4: u(0xe98, 0x32, lit=1, msrc=2, spw=3, rot=61, alp=0x364, data=1),
        0xeb2: u(0xe98, lit=1, rot=0x3b, data=16, alp=0x364),
        0xe98: u(0xe59, msrc=2, spw=2, data=2 << 3, rot=1, alp=0x370),
        0xe59: u(0x140, msrc=2, alp=0x125, rot=0x16, but=6),
        # MTPR IORESET. Hold IOINIT over 400 passes of the interrupt
        # check and decrement pair. No timer interrupt in this fixture.
        # MPRCHM.MIC pp.862,873. TBCK selects the SET V exit when
        # the low bit of the probe vector is one.
        0xe4d: u(0x3f9, msrc=12, rot=22, spw=3, alp=0x3e4, size=3, data=54<<3, but=4),
        0xdff: u(0x17fb, msrc=12, rot=22, alp=0x124, but=27),
        0x17fb: u(0x17fc, 0x25, alp=0x3a4, data=(54<<3)|2, size=2),
        0x17fc: u(0x17de, bus=31, but=30),
        0x17de: u(0xe4d, msrc=12, rot=22, alp=0x124, but=27),
        0x17df: u(0xe4d, 7, msrc=12, rot=22, alp=0x124, but=27),
        # TBIA calls the shared invalidate loop for process and
        # system addresses and reloads PC (MPRCHM.MIC pp.862,872).
        # MPRCHM.MIC pp.862,872. VA from Q, TB from ZERO, flush XB.
        0xdfa: u(0xe93, 0x25, bus=23, alp=0x3a4, data=54<<3, size=3),
        0xe93: u(0xe94, 0x28, msrc=27, rot=22, alp=0x3e4, data=54<<3, size=3),
        0xdf9: u(0xe48, 0x25, lit=1, misc=1, rot=48, alp=0x372, size=3),
        0xe48: u(0xe54, 0x28, push=1, lit=1, rot=54, msrc=27, alp=0x310, data=4, size=3),
        0xe49: u(0xe4c, 0x25, push=1, lit=1, misc=1, rot=50, alp=0x372, data=128, size=3, but=11),
        0xe4a: u(0xe78, 0x24, msrc=26, alp=0x24, data=54<<3, size=3),
        0xdf7: u(0xe79, lit=1, msrc=1, spw=3, rot=48, alp=0x370, data=400),
        0xe79: u(0x7e8, alp=0x364, bus=3, but=11),
        0x7e8: u(0xe78, lit=1, msrc=1, spw=3, rot=48, alp=0x100, data=1, bus=3, but=41),
        0xe78: u(0x17d9, misc=20, msrc=12, rot=22, alp=0x124, but=27),
        0x390: u(0x393, 0x10, msrc=18, spw=2, data=8, rot=0x16, alp=0x124, but=0x1e),
        # Page register path, MPRCHM.MIC pp.858–864. Use the same
        # RNUM setup for all kernel writes in this synthetic dispatch.
        0x393: u(0xdb6, msrc=29, rot=22, alp=0x3e4, data=8, size=3, but=46),
        0xdc8: u(0xdc4, spw=2, data=40<<3, alp=0x2c7, size=3, but=14),
        0xdca: u(0xdf0, spw=2, data=42<<3, alp=0x2d7, size=3, but=14),
        0xdcc: u(0xe30, spw=2, data=44<<3, alp=0x2d7, size=3, but=14),
        0xdf0: u(0xdf1, lit=1, rot=52, data=256, alp=0x310, size=3, but=27),
        0xe30: u(0xdf2, lit=1, rot=50, data=255, alp=0x320, size=3, but=40),
        **{a: u(0x17d9, misc=20, msrc=12, rot=22, alp=0x124, size=3, but=27)
           for a in (0xdc4,0xdf3)},
        0xdc9: u(0xd9e, lit=3, data=0x073fffff),
        0xdcb: u(0xd9e, lit=3, data=0x803fffff),
        0xd9e: u(0xdf4, msrc=1, data=53<<3, alp=0x20, size=3, but=40),
        0xdf5: u(0xda7, lit=1, msrc=1, spw=3, rot=50, alp=0x138, data=255, size=3),
        0xdcd: u(0xda8, lit=1, rot=59, data=22, alp=0x364, size=3),
        0xda8: u(0xe34, msrc=1, rot=3, alp=0x370, size=3, but=40),
        **{a: u(0xe78, msrc=1, spw=2, data=50<<3, rot=22, alp=0x124, size=3)
           for a in (0xda7,0xe35)},
        0xdb6: u(0xd9d, msrc=1, spw=3, data=0x36 << 3, alp=0x3a4),
        0xd9d: u(0xdc0, msrc=18, alp=0x124, rot=0x16, but=8),
        # CMT098 pp.860–861 and 876. IPL, RXCS/TXCS and SCBB.
        0xeea: u(0xeec, 7, bus=0, alp=0x364),
        0xeec: u(0xef0, spw=2, msrc=18, rot=22, alp=0x124, data=5<<3, but=9),
        # IE.RBS.RBACK. Save the depth and rewind for FIFO replay.
        0xed0: u(0xf5a, msrc=30, spw=2, alp=0x364, but=46, push=1),
        0xf5a: u(0xf74, 8, data=55<<3, rot=15, alp=0x370),
        0xf74: u(0xf04, msrc=28, spw=3, alp=0x364, but=46),
        0xf04: u(0xf74, spw=2, data=51<<3, rot=15, alp=0x3d0, but=12),
        0xf06: u(0xf74, spw=2, data=51<<3, rot=15, alp=0x3c0, but=12),
        0xf75: u(2, but=2),
        0xf5b: u(2, but=2),
        # CADR and MCESR use MEMSCAR selectors 6 and 8.
        0xde5: u(0xe40, rot=2, alp=0x380, data=54<<3, but=10),
        0xe41: u(0x87b, lit=1, rot=55, alp=0x372, data=64, push=1),
        0xe42: u(0xe45, 0x2d, msrc=27, lit=1, rot=48, data=4, alp=0x110),
        0xe45: u(0xe42, lit=1, rot=48, data=1, alp=0x302, but=40),
        **{a: u(0xe8b, 0x34, lit=1, rot=50, data=6, alp=0x370) for a in (0xe40,0xe43)},
        0xe8b: u(0x17d9, 0x30, msrc=1, rot=14, alp=0x370),
        0xde6: u(0xe8e, 0x34, lit=1, rot=50, data=8, alp=0x370),
        0xe8e: u(0xe8f, 0x32, spw=3, msrc=2),
        0xe8f: u(0x17d9, 0x30, msrc=2, rot=10, alp=0x138, data=8),
        # Timer reads, pp.877 and 880. Use the common synthetic MFPR exit.
        0xe18: u(0xe9e, 0xf, lit=1, msrc=2, spw=3, rot=0x3b, alp=0x364, size=3, data=16),
        0xe1a: u(0xe7b, 0xf, msrc=13, spw=3, alp=0x364, size=3),
        0xe9e: u(0xe9f, msrc=2, spw=3, rot=3, alp=0x370, size=3),
        0xe9f: u(0xea0, lit=3, data=0x7fffff3e),
        0xea0: u(0xe59, msrc=2, spw=3, alp=0x20, size=3, data=0x1a8),
        0xe7a: u(0xea1, msrc=2, spw=3, rot=10, alp=0x370, size=1, data=0x170),
        0xe7b: u(0xfb3, msrc=13, rot=14, alp=0x360, size=1, but=8, push=1),
        0xea1: u(0xea2, msrc=13, spw=1, rot=22, alp=0x124, size=1, data=16),
        0xea2: u(0xe59, lit=1, msrc=2, spw=3, rot=0x34, alp=0x100, size=3, data=1),
        # MPRCHM.MIC pp.860,866–867 and IANDE.MIC pp.954–955.
        0xdd8: u(0xe6d, 0xf, msrc=13, spw=3, alp=0x364, size=3),
        0xe6d: u(0xfb3, msrc=13, rot=14, alp=0x360, size=1, but=8, push=1),
        0xe6c: u(0xdea, lit=1, msrc=13, spw=3, rot=0x34, alp=0x120, size=3, data=0x100),
        0xdea: u(0xdec, alp=0x2d7, size=3),
        0xdec: u(0xdee, lit=1, msrc=2, spw=3, rot=0x30, alp=0x320, size=3, data=0xf1),
        0xdee: u(0xdf6, lit=1, rot=0x31, alp=0x322, size=3, data=8),
        0xdf6: u(0xe03, msrc=2, spw=3, rot=14, alp=0x324, size=1),
        0xe03: u(0xe78, 0xb, msrc=13, alp=0x24, size=3, data=16),
        0x014: u(0xf8f, 0x24, lit=1, msrc=25, rot=0x30, alp=0x100, size=3, data=2),
        0xf8e: u(0x3f9, alp=0x364, size=3, but=4),
        0xf8f: u(0xfe0, 0xf, msrc=13, spw=3, alp=0x364, size=3, push=1),
        0xfe0: u(0xfb3, msrc=13, rot=14, alp=0x360, size=1, but=8),
        0xfb3: u(0xfac, spw=1, rot=10, alp=0x370, size=1, data=0x170),
        0xfb7: u(0xf42, spw=1, rot=0x39, alp=0x3c0, size=1, data=0x170, but=0x2d),
        0xfbb: u(0xfb7, spw=1, rot=10, alp=0x370, size=1, data=0x170),
        0xfac: u(0xfb7, spw=1, rot=0x39, alp=0x3c0, size=1, data=0x170),
        0xf42: u(0x3fff, 0xb, lit=1, msrc=13, spw=3, rot=0x3c, alp=0x138, size=3, data=0x80, but=2),
        0xf43: u(0xf42, lit=1, msrc=13, spw=3, rot=0x34, alp=0x124, size=3, data=2),

        0xdd9: u(0xe0f, 15, msrc=13, spw=3, alp=0x364, size=3),
        0xe0f: u(0xfb3, msrc=13, rot=14, alp=0x360, size=1, push=1, but=8),
        0xfbf: u(0x3fff, alp=0x364, but=2, size=3),
        0xe0e: u(0xe04, 10, msrc=1, spw=3, alp=0x3a4, data=54<<3, size=3),
        0xe04: u(0xfef, msrc=2, spw=3, rot=22, alp=0x3e4, data=46<<3, size=3),
        # Relocate 0E0D around the synthetic MFPR SLR entry.
        0xfef: u(0xe29, msrc=1, spw=2, rot=22, alp=0x124, data=46<<3, size=3),
        0xe29: u(0xe2f, msrc=2, spw=1, rot=22, alp=0x124, data=46<<3, size=1),
        0xe2f: u(0xe2a, msrc=1, rot=14, alp=0x360, but=45, size=1),
        0xe2a: u(0xe78, 11, msrc=13, lit=1, rot=52, alp=0x120, data=0x43, size=3),
        0xe2b: u(0xe36, msrc=13, spw=3, lit=1, rot=50, alp=0x124, data=1, size=3),
        0xe36: u(0xe78, 11, msrc=13, lit=1, rot=52, alp=0x120, data=0x143, size=3),
        0xdd1: u(0xdaa, lit=3, data=0x3ffffe00 ^ 0xffffffff),
        0xdaa: u(0xe6a, data=53<<3, alp=0x3bc, but=0x28),
        0xe6b: u(0x17d9, msrc=14, spw=3, data=54<<3, alp=0x3a4),
        0xdd2: u(0x17d9, 0x3d, msrc=1, rot=0xe, size=1, alp=0x370),
        0xde0: u(0xe8a, 0x12, lit=1, rot=0x34, alp=0x370, data=0x80),
        0xde2: u(0xe8a, 0x12, lit=1, rot=0x34, alp=0x370, data=0x40),
        # Synthetic SID path. Exercise independent D and WBUS sources,
        # rotate the straps into the low byte and merge into TEMP2.
        0xe3e: u(0xebb, 0x11, lit=1, rot=0x32, data=2, alp=0x366, spw=3, msrc=1),
        0xebb: u(0xff6, rot=0xe, alp=0x370, spw=3, msrc=1, size=1),
        0xff6: u(0xff1, lit=1, rot=0x36, data=94, alp=0x324, spw=3, msrc=2),
        0xff1: u(0xe59, data=2<<3, msrc=1, rot=0x16, alp=0x124, spw=1),
        # MPRCHM.MIC pp.876,878–879. Extract PSL<20:16>.
        0xe12: u(0xe97, 4, lit=1, msrc=2, spw=3, rot=59, alp=0x364, data=16, size=3),
        0xe97: u(0xe98, lit=1, rot=61, alp=0x364, data=5, size=3),
        0xe11: u(0xe59, msrc=14, spw=2, data=2<<3, rot=22, alp=0x124),
        0xde3: u(0xe73, msrc=1, rot=0x13, alp=0x370),
        0xe73: u(0xe8a, 0x12, lit=1, rot=0x34, alp=0x370),
        0xe8a: u(0x17d9, 0x16, msrc=1, rot=0xe, size=1, alp=0x370),
        0xdde: u(0xe6e, msrc=1, rot=0x16, alp=0x124, but=0xa),
        0xddf: u(0xe67, 0x13, lit=1, rot=0x34, alp=0x370),
        0xe6f: u(0xe44, 0x13, lit=1, rot=0x34, alp=0x370, data=0xc0),
        0xe44: u(0xe4b, 0x1f, msrc=2, spw=3),
        0xe4b: u(0xe50, 0x17, msrc=2, lit=1, rot=0x34, alp=0x124, data=0x10),
        0xe50: u(0xe6e, 0x17, msrc=2, lit=1, rot=0x34, alp=0x124, data=0x40),
        0xe6e: u(0xe67, 0x13, lit=1, rot=0x34, alp=0x370, data=0x40),
        0xe67: u(0x17d9, 0x17, msrc=1, rot=0xe, size=1, alp=0x370),
        0x17d9: u(0, size=2, data=(0x36 << 3) | 2, alp=0x3a4, but=4),
    }
    return rows
