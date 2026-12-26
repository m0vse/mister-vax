"""Synthetic mapped IRD1 exercising the MM.MIC branch and data paths."""


def mapping_program(u):
    def mid(dst, op=2, **kw):
        kw.setdefault('size', 3)
        return u(dst, op, **kw)

    def save(dst, src, reg, op=2, **kw):
        return mid(dst, op, msrc=src, rot=22, alp=0x124, spw=2, data=reg<<3, **kw)

    def restore(dst, reg, op=0x25, **kw):
        return mid(dst, op, rot=22, alp=0x3e4, data=reg<<3, **kw)

    def length(dst, reg):
        return mid(dst, msrc=27, alp=0x3f0, rot=13, data=reg<<3, size=2, but=45)

    def index(dst, reg, but=0):
        return mid(dst, 0x25, msrc=27, alp=0x3d0, rot=12, data=reg<<3, but=but)

    def check(dst, bus):
        return mid(dst, msrc=18, rot=17, alp=0x370, spw=2, data=14<<3, bus=bus, but=30)

    return {
        # MPRCHM.MIC pp.862,872. Enable, flush and resume IRD1.
        0xdf8: mid(0xe91, 0x34, lit=1, rot=50, alp=0x370),
        0xe91: mid(0xe94, 0x30, msrc=1, rot=14, alp=0x370, size=0),
        0xe94: mid(0xe78, 0x24, msrc=26, rot=22, alp=0x124),
        # MM.GET.BUT.PTE pp.984,993–995. Save VA and MDR, probe both
        # sides of a page boundary, refill and retry the interrupted IRD1.
        0x29: save(0x15fc, 27, 15, but=32),
        0x15fd: mid(0x1781, 0x25, msrc=26, alp=0x10, data=54<<3),
        0x1781: mid(0x165e, alp=0x364, bus=31, size=0, but=30),
        0x165e: save(0x1620, 18, 38, but=11),
        0x165f: save(0x1782, 18, 38, 0x22),
        0x1782: mid(0x166e, alp=0x364, bus=31, size=0, but=30),
        0x166e: mid(0x1620, alp=0x364, but=11),
        0x1620: save(0x15d8, 27, 39, push=1, but=27),
        0x1626: check(0x1634, 22),
        0x1627: check(0x1634, 22),
        # MM.MIC p.994 and IANDE.MIC p.945. Fault on IRD1.
        0xfb1: u(0xf50, lit=1, msrc=14, rot=0x30, alp=0x112, size=3, data=0x24),
        0x1635: u(0xfb1, lit=1, msrc=11, spw=3, rot=0x30, alp=0x370, size=3),
        0x1634: u(0xf4e, lit=1, msrc=11, spw=3, rot=0x30, alp=0x370, size=3),
        0xf4e: u(0xf50, lit=1, msrc=14, rot=0x30, alp=0x112, size=3, data=0x20),
        0x1624: u(0xf4e, alp=0x364, size=3),
        0x1625: u(0xfb1, alp=0x364, size=3),
        0x1637: restore(0x1784, 39),
        0x1784: restore(0x1785, 14, 0x28, msrc=27),
        0x1785: restore(0x166f, 38, 0x23),
        0x166f: mid(0x1783, 0x24, msrc=26, rot=22, alp=0x124),
        0x1783: restore(0, 15, but=3),
        # MSRC XB operand miss. Probe PC then PC+4, refill and
        # retry with the saved VA and MDR (MM.MIC pp.981-982,985).
        0x22: save(0x1581, 27, 15),
        0x1581: mid(0x176c, 0x25, msrc=26, alp=0x10, data=54<<3, push=1),
        0x176c: mid(0x162e, alp=0x364, bus=31, size=0, but=30),
        0x162e: save(0x15c0, 18, 38, but=11),
        0x162f: save(0x176d, 18, 38, 0x22),
        0x176d: mid(0x163e, alp=0x364, bus=31, size=0, but=30),
        0x163e: mid(0x15c0, alp=0x364, but=11),
        0x1582: restore(0xfb5, 38, 0x23),
        0x1583: restore(0xfb0, 38, 0x23),
        0x1584: restore(0, 38, 0x23, but=2),
        # MM.PRB.WRITE.LONG and the trailing byte probe on a
        # refill (CMT098 pp.1003–1005,1008).
        # Approximate PUSHR probe, MS.PUSHR.PRB p.511.
        0xc9c: save(0x1618, 27, 15, push=1),
        0x16a4: save(0x1618, 27, 15, push=1),
        0x1618: save(0x15e0, 18, 38, push=1),
        # MM.MIC pp.1003,1005,1008. Restore MDR on write-probe
        # TNV before taking the fault with the original VA.
        0x1619: restore(1, 38, 0x23, but=2),
        0x16a5: mid(0xf61, alp=0x364),
        0x16bc: save(0x1618, 27, 15, push=1),
        0x16bd: mid(0xf61, alp=0x364),
        0x161a: restore(2, 38, 0x23, but=2),
        0x161b: restore(3, 38, 0x23, but=2),
        0x16a7: mid(0x163c, spw=2, msrc=27, rot=57, alp=0x110, data=15<<3),
        0x163c: mid(0x179a, 0x25, spw=2, rot=28, alp=0x3d0, data=15<<3, size=2, push=1),
        0x179a: mid(0x16bc, alp=0x364, bus=29, size=0, but=30),
        # CMT098 p.1005 MM.PRB.WRITE.NR saves the denied VA
        # in R[MM.TEMP3] before entering IE.ACV.
        0x16be: save(0xf5d, 27, 39),
        0x16bf: mid(1, alp=0x364, but=2),
        0x163d: mid(0x1793, spw=2, rot=28, alp=0x3c0, data=15<<3, size=2),
        0x1793: mid(1, 0x25, rot=57, alp=0x3c0, data=15<<3, but=2),
        # MM.MIC pp.984,986,988 and IANDE.MIC pp.946,962–963.
        # Return a write TNV, restore the VA and MDR, and roll back
        # before entering the common exception path at SCBB + 0x24.
        0x1601: u(0x15c5, lit=1, msrc=11, spw=3, rot=0x30, alp=0x370, size=3, data=4),
        0x15c5: u(0x1, 0x25, rot=22, alp=0x3e4, size=3, data=0x78, but=2),
        0x15d5: u(0x15c5, lit=1, msrc=11, spw=3, rot=0x30, alp=0x370, size=3),
        0x15f0: mid(0x15c4, lit=1, msrc=11, spw=3, rot=0x30, alp=0x370, data=4),
        0x15f1: u(0x15c5, lit=1, msrc=11, spw=3, rot=0x30, alp=0x370, size=3, data=4),
        0x15a3: u(0xfb0, 0x23, rot=22, alp=0x3e4, size=3, data=0x130),
        0xfb0: u(0xf5d, msrc=12, rot=22, alp=0x124, size=3, but=27),
        0x15a2: u(0xfb5, 0x23, rot=22, alp=0x3e4, size=3, data=0x130),
        0xfb5: u(0xf61, msrc=12, rot=22, alp=0x124, size=3, but=27),
        0xf61: u(0xf50, lit=1, msrc=14, rot=0x30, alp=0x112, size=3, data=0x24, but=15),
        0xf50: u(0xf5a, msrc=30, spw=2, alp=0x364, size=3, but=0x2e, push=1),
        0xf52: u(0xfad, msrc=6, spw=3, rot=22, alp=0x3e4, size=3, data=0x138, push=1, misc=2),
        0xf53: u(0xf48, 0x25, spw=2, rot=28, alp=0x3c0, size=2, data=0xf0),
        0xfad: u(0xecd, 0x25, alp=0x210, size=3, data=0x1b0, misc=3),
        # Same-mode kernel exception and two TNV parameters (pp.912–915,946).
        # Move MS.DEC.SP to 12ff to avoid the PUSHR fixture.
        0xecd: u(0xee8, 0x4, msrc=8, spw=3, alp=0x364, size=3, but=26, misc=18),
        0xee8: u(0xed6, lit=1, msrc=8, spw=3, rot=0x3a, alp=0x120, size=3, data=4, misc=0),
        0xed6: u(0xeda, lit=1, msrc=8, spw=3, rot=0x34, alp=0x124, size=3, data=0xc0, misc=13),
        0xeda: u(0xeea, 0x3, alp=0x364, size=3),
        0xef0: u(0xedb, 0x10, msrc=9, spw=3, rot=22, alp=0x3e4, size=3, data=0xf0, but=30, misc=9),
        0xf53: u(0xf48, 0x25, spw=2, rot=28, alp=0x3c0, size=2, data=0xf0),
        0xf48: u(0x12ff, 0x2e, msrc=6, rot=22, alp=0x124, size=2, push=1, bus=24),
        0xf49: u(0xef4, 0x2e, msrc=11, rot=22, alp=0x124, size=2, but=16, bus=24),
        0xedb: u(0xf28, 0x10, msrc=10, spw=3, rot=22, alp=0x3e4, size=3, data=0x100, but=30),
        0x12ff: u(0x1, 0x25, msrc=20, spw=2, rot=28, alp=0x3c0, size=2, data=0xf0, but=2),
        # POPR stack probe miss (CMT098 pp.513 and 1009).
        0xcac: save(0x1628, 27, 15, push=1),
        0xcad: u(0xf61, alp=0x364, size=3),
        0xcae: u(0xf5d, msrc=27, spw=2, rot=22, alp=0x124, size=3, data=0x138),
        0xcbd: mid(0xcc7, msrc=18, spw=2, rot=22, alp=0x1e4, misc=23, size=1),
        0x1629: restore(1, 38, 0x23, but=2),
        0xcbc: save(0x1628, 27, 15, push=1),
        0x1628: save(0x15c0, 18, 38, push=1),
        # An inaccessible page above the stack forces a second
        # probe calculated from the actual register mask (pp.512-515).
        0x15d4: mid(0x15c4, spw=3, msrc=11, lit=1, rot=48, alp=0x370),
        0x15c4: restore(2, 15, but=2),
        0x162a: restore(2, 38, 0x23, but=2),
        0xcbe: mid(0xcc7, msrc=18, spw=2, rot=22, alp=0x1e4, misc=23, size=1),
        0xcc7: mid(0xcba, rot=39, alp=0x24, data=54<<3, but=55),
        0xcbb: mid(0xcc7, spw=3, misc=19, lit=1, rot=43, alp=0x138, data=1),
        0xcba: mid(0xccb, 12, spw=3, alp=0x364),
        # Relocate the final two count steps to avoid a fixture collision.
        0xccb: mid(0x12fc, spw=3, lit=1, rot=48, alp=0x120, data=31),
        0x12fc: mid(0x12fd, spw=3, lit=1, rot=48, alp=0x130, data=30),
        0x12fd: mid(1, spw=3, rot=12, alp=0x1c, but=2),
        0xcd1: mid(0xcb0, spw=3, lit=1, rot=48, alp=0x100, data=2),
        0xcb0: mid(0xcb2, 0x25, alp=0x10, data=30<<3),
        0xcb2: mid(0xcac, bus=31, alp=0x364, but=30),
        0xcaf: restore(0xcb4, 30, misc=12),
        0x162b: restore(3, 38, 0x23, but=2),
        # MM.READ.TBMISS pp.982,986,989–990. Return to the read
        # with VA and MDR restored and the new page resident.
        0x2a: save(0x1591, 27, 15),
        0x1591: save(0x15c0, 18, 38, push=1, but=11),
        # MM.MIC pp.982–983 and IANDE.MIC p.946. Saved read intent.
        0x1592: u(0x3fc, 0x34, lit=1, rot=0x32, alp=0x370, size=3, data=1, but=26),
        # MM.MIC p.983. Undo READ.SECOND's VA+4 and clear STACK FLAG.
        0x3fd: u(0x3fc, 0x25, lit=1, msrc=27, rot=0x30, alp=0x100, size=3, data=4, misc=5),
        0x3ff: u(0x3fe, 0x25, lit=1, msrc=27, rot=0x30, alp=0x100, size=3, data=4, misc=5),
        0x3fc: u(0xfa5, 0x32, spw=2, alp=0x364, size=3, data=0x70),
        0xfa5: u(0xf37, rot=10, alp=0x370, size=2, data=0x70, but=8),
        0xf37: u(0x15a1, 0x23, rot=22, alp=0x3e4, size=3, data=0x130),
        0xf3f: u(0xfb5, 0x23, rot=22, alp=0x3e4, size=3, data=0x130),
        # P0 length violation and IE.READ.ACV (pp.944–945,997).
        0x1593: u(0x3fe, 0x34, lit=1, rot=0x32, alp=0x370, size=3, data=1, but=26),
        0x3fe: u(0xfa4, 0x32, spw=2, alp=0x364, size=3, data=0x78),
        0xfa4: u(0x1777, rot=10, alp=0x370, size=2, data=0x78, but=8),
        0x1777: u(0x177f, lit=1, msrc=11, spw=3, rot=0x30, alp=0x124, size=3, data=4),
        0x177f: u(0xf80, 0x23, rot=22, alp=0x3e4, size=3, data=0x130),
        0xf80: u(0xf5d, msrc=12, rot=22, alp=0x124, size=3, but=27),
        0xf5d: u(0xf50, lit=1, msrc=14, rot=0x30, alp=0x112, size=3, data=0x20, but=15),
        0x15d1: u(0x4, lit=1, msrc=11, spw=3, rot=0x30, alp=0x370, data=1, but=2),
        0x1594: restore(0, 38, 0x23, but=2),
        0x15c0: save(0x15d8, 27, 39, push=1, but=27),
        0x15c6: check(0x15d4, 22),
        0x15c7: check(0x15d4, 22),
        0x15d7: restore(0x1770, 39, bus=23),
        0x1770: restore(0x1611, 14, 0x28, msrc=27),
        0x1611: restore(0x1610, 15, but=11),
        0x1610: mid(3, 0x24, msrc=26, alp=0x24, data=54<<3, but=2),
        # MM.WRITE.TBMISS pp.984,987–989. Write back M before
        # installing the translation for a clean system page.
        0x2b: save(0x15a1, 27, 15),
        0x15a1: save(0x15e0, 18, 38, push=1, but=11),
        0x15a4: restore(0, 38, 0x23, but=2),
        0x15e0: save(0x15d8, 27, 39, push=1, but=27),
        # MM.MIC p.987. Include write intent in the access violation.
        0x15e4: u(0x15c4, lit=1, msrc=11, spw=3, rot=0x30, alp=0x124, size=3, data=4),
        0x15e5: u(0x15c5, lit=1, msrc=11, spw=3, rot=0x30, alp=0x124, size=3, data=4),
        # MM.MIC pp.988–989,991–992. Write a process PTE via a
        # modified system page, or reconstruct its physical address
        # when the system PTE itself is clean.
        0x15e7: check(0x1600, 18),
        0x1603: u(0x1648, rot=22, alp=0x3e4, data=0x1b0, but=30, bus=30),
        0x164b: u(0x1771, msrc=13, spw=3, alp=0x3a4, size=3, data=0x1b0),
        0x164f: u(0x176e, 0x2a, lit=1, msrc=18, rot=0x32, alp=0x124, size=3, data=4, bus=14),
        0x1771: u(0x1772, msrc=27, rot=22, alp=0x125, size=3),
        0x1772: u(0x1773, 0x25, msrc=27, rot=12, alp=0x3d0, size=3, data=0x160),
        0x1773: u(0x1774, 0x34, lit=1, rot=0x32, alp=0x370, size=3),
        0x1774: u(0x1775, 0x30, rot=22, alp=0x370, size=3),
        0x1775: u(0x1776, 0x25, lit=1, msrc=27, rot=0x30, alp=0x138, size=3, data=3),
        0x1776: u(0x1778, msrc=18, spw=2, rot=22, alp=0x124, size=3, data=0x70, bus=2),
        0x1778: u(0x1779, 0x30, rot=0x39, alp=0x370, size=3),
        0x1779: u(0x177a, 0x23, msrc=18, rot=17, alp=0x370, size=3),
        0x177a: u(0x177b, 0x25, alp=0x3a4, size=3, data=0x1b0),
        0x177b: u(0x177c, lit=1, msrc=18, rot=0x30, alp=0x139, size=3, data=0x1ff),
        0x177c: u(0x177d, 0x25, lit=1, msrc=27, rot=0x30, alp=0x120, size=3, data=0x1ff),
        0x177d: u(0x177e, 0x25, msrc=27, alp=0xa4, size=3),
        0x177e: u(0x1780, 0x23, msrc=13, alp=0x47, size=3, data=0x70),
        0x1780: u(0x15f3, msrc=18, spw=2, rot=17, alp=0x370, size=3, data=0x70),
        0x15e6: check(0x15f0, 18),
        0x15f3: mid(0x176e, 42, msrc=18, lit=1, rot=50, alp=0x124, data=4, bus=8),
        0x176e: mid(0x176f, 35, msrc=18, lit=1, rot=50, alp=0x124, data=4),
        0x176f: mid(0x1607, msrc=18, spw=2, data=14<<3, rot=17, alp=0x370),
        0x1607: restore(0x1770, 39, bus=23),
        0x15f7: restore(0x1770, 39, bus=23),
        # MM.GET.PTE pp.996–1000. Base PROM path without PCS redirects.
        # MM.MIC p.996. VA<31:30> = 11 takes the ACV return.
        0x15db: u(0x4, lit=1, msrc=11, spw=3, rot=0x30, alp=0x370, data=1, but=2),
        0x15da: length(0x15c1, 45),
        # MM.MIC p.997. Outside SLR, report the length violation.
        0x15c1: u(0x4, lit=1, msrc=11, spw=3, rot=0x30, alp=0x370, data=1, but=2),
        0x15c3: index(0x1786, 44),
        0x1786: mid(0x1787, 0x34, lit=1, rot=50, alp=0x370),
        0x1787: mid(0x1788, 0x30, rot=22, alp=0x370),
        0x1788: mid(0x1789, 0x25, lit=1, msrc=27, rot=48, alp=0x138, data=3),
        0x1789: mid(0x178a, alp=0x364, bus=2),
        0x178a: mid(6, 0x30, rot=57, alp=0x370, but=2),
        0x15d8: length(0x15d1, 41),
        0x15d9: length(0x15e1, 43),
        0x15d3: index(0x15f8, 40, 27),
        0x15e3: u(0x4, lit=1, msrc=11, spw=3, rot=0x30, alp=0x370, data=1, but=2),
        0x15e1: index(0x15f8, 42, 27),
        0x15fa: restore(0x167c, 54, 2, size=0, bus=30, but=30),
        0x167c: save(0x178d, 27, 14, bus=31),
        0x178d: length(0x1609, 45),
        0x160b: index(0x178e, 44),
        0x178e: mid(0x178f, alp=0x364, bus=0),
        0x178f: restore(0x1790, 14),
        0x1790: mid(0x1791, msrc=18, rot=17, alp=0x370, spw=2, data=14<<3),
        0x1791: check(0x169c, 23),
        # MM.MIC p.1000. The system PTE covering the process page
        # table can fail the SLR, kernel read access or validity check.
        0x1609: u(0x4, lit=1, msrc=11, spw=3, rot=0x30, alp=0x370, size=3, data=3, but=2),
        0x169c: u(0x4, lit=1, msrc=11, spw=3, rot=0x30, alp=0x370, size=3, data=2, but=2),
        0x169d: u(0x5, lit=1, msrc=11, spw=3, rot=0x30, alp=0x370, size=3, data=2, but=2),
        0x169f: restore(0x167f, 14, 0x28, msrc=27, bus=31),
        0x167f: mid(0x178b, 0x25, lit=1, msrc=27, rot=48, alp=0x138, data=3, bus=31),
        0x178b: mid(0x178c, bus=2, alp=0x364),
        0x178c: mid(7, msrc=18, spw=2, data=14<<3, rot=17, alp=0x370, but=2),
    }
