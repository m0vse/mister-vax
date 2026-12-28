"""Synthetic CCS contents for the sequencer bench. No DEC ROM required."""
import sys
from ipr_image import ipr_program
from mapping_image import mapping_program
from pushr_image import pushr_program
from move_string_image import move_string_program
from insert_image import insert_program
from divide_image import divide_program
from decimal_image import crc_restart, crc_program, decimal_program, edit_program
from multiply_image import multiply_program
from string_image import string_program
from power_image import power_program
from xb_image import xb_program
from console_image import console_program, parser_program, register_program, physical_program, start_program


def encode(target, but=0, push=False, literal=False):
    word = target | (push << 14) | (but << 42) | ((3 if literal else 0) << 76)
    return add_parity(word)


def add_parity(word):
    # Assemble independent sets of field positions from DEFIN.MIC.
    even = {31, 32, *range(34, 71)}
    odd = set(range(78)) - even
    def parity(indices):
        return sum((word >> i) & 1 for i in indices) % 2
    return word | (parity(even) << 78) | ((1 - parity(odd)) << 79)


program = {
    0: encode(0x83f),
    0x83f: encode(0x1000, push=True),
    0x1000: encode(0x1400, push=True),
    0x1400: encode(1, but=3),
    0x1001: encode(0x3fc1, but=2),
    0x800: encode(0x400, but=2, literal=True),
    0x400: encode(0xc01, but=8),
    0xc03: encode(0, but=4),
    0x500: encode(1, but=1),
    0x501: encode(0x17ff, but=2, push=True),
    0x17ff: encode(1, but=2),
    0x2a: encode(0, but=2),
    0x16: encode(0, but=2),
    0x3f: encode(0, but=2),
}
def u(target, op=2, **fields):
    offsets = dict(push=14, fpa=16, bus=20, data=31, size=40, but=42, alp=48, rot=58, msrc=64, spw=69, misc=71, lit=76)
    fields.setdefault("bus", 7)  # DEFIN.MIC default. Zero requests READ.PHY.
    fields.setdefault("misc", 0x10)  # zero would clear FLAG0
    value = target | (op << 25)
    for field, operand in fields.items():
        value |= operand << offsets[field]
    return add_parity(value)


def init_rows():
    # Synthetic operations exercise the same register paths and call sites.
    # Unimplemented fields stay clear. These are not firmware words.
    def zero(target, op, but=0, **fields):
        return u(target, op, alp=0x3e4, rot=0x16, data=0x36 << 3, but=but, **fields)

    program = {
        0x81d: u(0x879, push=1, misc=2, spw=2, data=21 << 3, alp=0x370, rot=0x16),
        0x829: u(1, but=2, msrc=14, spw=3, alp=0x370, rot=0x39),
        0x81e: u(0x804, 0x24, lit=1, data=2, alp=0x370, rot=0x30, but=0x34),
        0x807: u(1, lit=1, data=0x16, alp=0x370, rot=0x30, msrc=12, spw=3),
        0x879: u(0x87c, lit=3, data=0x041f0000 ^ 0xffffffff),
        0x87c: u(0x868, 0, alp=0x3f4, rot=0x16, data=0x35 << 3),
        0x868: u(0x87a, 0x12, lit=1, push=1, data=128, misc=0x14, alp=0x370, rot=0x34),
        0x87a: zero(1, 0x24, 2, misc=1),
        0x869: u(0xbee, 0x16, alp=0x3e6, rot=0x16, data=0x36 << 3, misc=0x13),
        0xbee: zero(0x848, 0x25),
        0x848: u(0xe4c, 0x12, push=1, misc=0x13, lit=1, data=64, rot=0x34, alp=0x370),
        0x849: u(0xe4c, 0x25, push=1, misc=1, lit=1, data=128, rot=0x32, alp=0x372),
        0xe4c: u(0xe54, 0x28, lit=1, data=4, alp=0x310, rot=0x36, msrc=0x1b),
        0xe54: u(0xe54, 0x29, lit=1, data=4, alp=0x312, rot=0x36, but=0x0c),
        0xe55: u(0xe54, 0x28, lit=1, data=4, alp=0x310, rot=0x36, but=0x17, misc=9),
        0xe56: u(1, but=2),
        0x84a: zero(0x84d, 0x16, push=1),
        0x84d: u(0x87b, lit=1, push=1, data=4, alp=0x372, rot=0x36),
        0x87b: zero(1, 0x25, 2),
        0x84e: u(0x882, 0x2d, lit=1, data=4, alp=0x110, rot=0x30, msrc=0x1b),
        0x882: u(0x84e, lit=1, data=1, alp=0x302, rot=0x30, but=0x28),
        0x84f: u(1, but=2),
        0x84b: u(0x87d, 0x3c, alp=0x370, rot=0x16),
        0x87d: u(0x86a, 0xb, alp=0x370, rot=0x16),
        0x86a: u(0x87a, 0x38, lit=1, push=1, data=4, alp=0x370, rot=0x32),
        0x86b: u(0x7df, 0x14, bus=1, msrc=12, spw=3, lit=1, data=3, alp=0x370, rot=0x30),
        0x7df: u(0x7e0, lit=1, data=3, alp=0x372, rot=0x36),
        0x7e0: u(0x7e0, bus=3, alp=0x312, rot=0x39, but=0x28),
        0x7e1: u(0x7e2, 0x13, lit=1, data=128, alp=0x370, rot=0x34),
        0x7e2: u(0x7e3, 0x17, lit=1, alp=0x370, rot=0x34),
        0x7e3: u(0x7e4, 0x13, lit=1, data=64, alp=0x370, rot=0x34),
        0x7e4: u(0x87e, 0x17, alp=0x370, rot=0x16),
        0x87e: u(0x87f, 0x12, lit=1, data=192, alp=0x370, rot=0x34),
        0x87f: u(0x829, 0x16, lit=1, data=64, alp=0x370, rot=0x34, but=0x12),
    }
    program.update(console_program(u))
    program.update(parser_program(u))
    program.update(register_program(u))
    program.update(physical_program(u))
    program.update(power_program(u))
    program.update(xb_program(u))
    program.update(start_program(u))
    program.update(string_program(u))
    program.update(multiply_program(u))
    program.update(divide_program(u))
    program.update(decimal_program(u))
    edits = edit_program(u)
    assert not edits.keys() & program.keys()
    program.update(edits)
    crc = crc_program(u)
    assert not crc.keys() & program.keys()
    program.update(crc)
    # FRED and DRED expand short literals. MOVD writes MDR to DST.R+1.
    float_literals = {
        # FLOAT.MIC pp.274,291. CVTFD with register and memory results.
        0x01f: u(0x580, msrc=18, rot=16, alp=0x1c7, size=2, but=0x2a, misc=9),
        0x580: u(0xff8, alp=0x364, size=3),
        0x581: u(0xac, 0x27, msrc=2, spw=3, alp=0x3a4, size=3, data=0x1b0, but=0x24),
        0x582: u(0xac, 0x27, spw=2, rot=22, alp=0x370, size=3, data=16, but=0x24),
        0x583: u(0xac, 0x27, msrc=2, spw=3, alp=0x3a4, size=3, data=0x1b0, but=0x24),
        0x0ac: u(0x140, spw=2, rot=22, alp=0x370, size=3, data=24, but=24, misc=1),
        0x0ad: u(0x56f, 0x2e, msrc=2, spw=2, rot=22, alp=0x124, size=3, data=0x189, misc=12, bus=26),
        0x530: u(0x3f9, 0x2e, msrc=3, spw=2, rot=22, alp=0x124, size=2, data=0x1e8, but=4, bus=26),
        # CMT098 FLOAT.MIC pp.271–272
        0x331: u(0x578, msrc=1, rot=16, alp=0x370, size=3, but=0x2a),
        0x578: u(0xff8, alp=0x364, size=3),
        0x579: u(0x513, msrc=1, spw=2, rot=22, alp=0x124, size=3, data=16, misc=8),
        0x57a: u(0x513, 0x27, spw=2, rot=22, alp=0x370, size=3, data=16),
        0x57b: u(0x513, msrc=1, spw=2, rot=22, alp=0x124, size=3, data=16),
        0x513: u(0x180, msrc=18, spw=2, rot=14, alp=0x370, size=1, data=24, but=6),
        0x335: u(0x57c, msrc=1, rot=16, alp=0x370, size=3, but=0x2a),
        0x57c: u(0xff8, alp=0x364, size=3),
        0x57d: u(0x65c, msrc=1, alp=1, size=3, data=18, but=16),
        0x57e: u(0x3f9, msrc=2, size=3, data=0x1b2, but=4),
        0x57f: u(0x640, msrc=2, alp=1, size=3, data=10, but=16),
        0x640: u(0x674, alp=0x3a5, size=3, data=0x1b0, but=0x28),
        0x641: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, data=8, but=4),
        0x65c: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, but=4),
        0x65d: u(0x676, alp=0x3a5, size=3, data=0x1b0, but=0x28),
        0x674: u(0x3f9, alp=0x364, size=3, but=4),
        0x675: u(0x516, 0x23, msrc=18, rot=14, alp=0x370, size=1),
        0x516: u(0x3f9, msrc=18, alp=0x30, size=3, data=25, but=4),
        0x676: u(0x3f9, alp=0x364, size=3, but=4),
        0x677: u(0x518, 0x23, msrc=18, rot=14, alp=0x370, size=1),
        0x518: u(0x3f9, msrc=18, size=3, data=25, but=4),
        # CMT098 FLOAT.MIC pp.268–269
        0x0a6: u(0x570, msrc=18, rot=16, alp=0x370, size=3, but=0x2a, push=1),
        0x0a7: u(0x574, msrc=2, rot=16, alp=0x370, size=3, but=0x2a),
        0x570: u(0xff8, alp=0x364, size=3),
        0x571: u(0x1, msrc=2, spw=3, alp=0x3a4, size=3, data=0x1b0, but=2, misc=8),
        0x572: u(0x1, 0x27, msrc=2, spw=3, alp=0x3a4, size=3, data=0x1b0, but=2),
        0x573: u(0x1, msrc=2, spw=3, alp=0x3a4, size=3, data=0x1b0, but=2),
        0x574: u(0xff8, alp=0x364, size=3),
        0x575: u(0x558, msrc=18, size=2, data=18, but=16),
        0x576: u(0x3f9, msrc=18, alp=0x30, size=2, data=0x1b1, but=4),
        0x577: u(0x504, msrc=18, alp=0x30, size=2, data=18, but=16),
        0x504: u(0x3f9, alp=0x364, size=3, but=4),
        0x505: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, but=4),
        0x558: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, data=8, but=4),
        0x559: u(0x3f9, alp=0x364, size=3, but=4),
        0x4fc: u(0xff8, alp=0x364, size=3),
        0x4fd: u(0x3f9, 0x2e, msrc=18, spw=2, rot=22, alp=0x124, size=2, data=0x18a, but=4, bus=26),
        0x4fe: u(0x3f9, 0x2e, spw=2, rot=22, alp=0x370, size=2, data=0x18a, but=4, bus=26),
        0x062: u(0x52c, msrc=1, rot=16, alp=0x370, size=3, but=0x2a, push=1, misc=9),
        0x063: u(0x56f, 0x2e, msrc=1, spw=2, rot=22, alp=0x124, size=3, data=0x189, misc=12, bus=26),
        0x500: u(0xff8, alp=0x364, size=3),
        0x501: u(0x56f, 0x2e, msrc=1, spw=2, rot=22, alp=0x124, size=3, data=0x18a, misc=12, bus=26),
        0x502: u(0x503, 0x27, spw=2, rot=22, alp=0x370, size=3, data=8),
        0x325: u(0x50c, msrc=18, rot=16, alp=0x370, size=3, but=0x2a),
        0x50c: u(0xff8, alp=0x364, size=3),
        0x50d: u(0x4fa, 0x23, lit=1, msrc=18, rot=0x35, alp=0x134, size=3, data=8),
        0x50e: u(0x3f9, 0x2e, spw=2, rot=22, alp=0x370, size=2, data=0x189, but=4, bus=26),
        0x50f: u(0x4fa, 0x23, lit=1, msrc=18, rot=0x35, alp=0x134, size=3, data=8),
        0x4fa: u(0x3f9, 0x2e, msrc=18, spw=2, rot=22, alp=0x124, size=2, data=0x189, but=4, bus=26),
        0x52c: u(0xff8, alp=0x364, size=3),
        0x52d: u(0x1, lit=1, msrc=1, spw=3, rot=0x35, alp=0x134, size=3, data=8, but=2),
        0x52e: u(0x1, 0x27, spw=2, rot=22, alp=0x370, size=3, data=8, but=2, misc=9),
        0x52f: u(0x1, lit=1, msrc=1, spw=3, rot=0x35, alp=0x134, size=3, data=8, but=2),
        0x162: u(0x48e, msrc=23, alp=0x25, size=3, data=0x1b4),
        0x165: u(0x494, 0x20, msrc=23, spw=3, rot=0x20, alp=0x164, size=3, data=0x1b0),
        0x166: u(0x494, 0x25, msrc=23, spw=3, rot=0x20, alp=0x150, size=3, data=0x198),
        0x168: u(0x10e, 0x25, msrc=18, spw=3, alp=0x47, size=3, data=0x198),
        0x182: u(0x4ec, msrc=23, spw=2, rot=22, alp=0x124, size=3, data=12),
        0x185: u(0x17e, 0x20, msrc=23, spw=3, rot=0x20, alp=0x164, size=3, data=0x1b0),
        0x186: u(0x17e, 0x25, msrc=23, spw=3, rot=0x20, alp=0x150, size=3, data=0x198),
        # OS.FRED and OS.DRED, pp.1114–1115,1119, OS.RED p.1093.
        0x181: u(0x4e0, 0x25, spw=3, rot=22, alp=0x3e4, size=3, data=0x198),
        0x184: u(0x17e, 0x25, msrc=20, spw=2, rot=28, alp=0x3c0, size=3, data=0x198),
        0x187: u(0x17e, 0x25, msrc=23, spw=3, alp=0x24, size=2, data=0x1b4),
        0x161: u(0x48c, 0x25, msrc=18, spw=3, alp=0x47, size=3, data=0x198),
        0x164: u(0x494, 0x25, msrc=20, spw=2, rot=28, alp=0x3c0, size=3, data=0x198),
        0x167: u(0x494, 0x25, msrc=23, spw=3, alp=0x24, size=2, data=0x1b4),
        0x169: u(0x496, 0x20, msrc=23, spw=3, rot=0x20, alp=0x164, size=3, data=0x1b0),
        0x16a: u(0x496, 0x25, msrc=23, spw=3, rot=0x20, alp=0x150, size=3, data=0x198),
        0x16b: u(0x4ba, 0x25, msrc=18, spw=3, alp=0x47, size=3, data=0x198),
        # OS.DRED deferred operands, pp.1120–1121.
        0x189: u(0x4ea, 0x20, msrc=23, spw=3, rot=0x20, alp=0x164, size=3, data=0x1b0),
        0x18a: u(0x4ea, 0x25, msrc=23, spw=3, rot=0x20, alp=0x150, size=3, data=0x198),
        0x18b: u(0x4e7, 0x25, spw=3, rot=22, alp=0x3e4, size=3, data=0x198),
        0x4ea: u(0x4e6, alp=0x364, size=2, bus=16),
        0x188: u(0x17e, 0x25, spw=3, rot=22, alp=0x3e4, size=3, data=0x198),
        0x4ec: u(0x140, 0x23, msrc=23, alp=0x24, size=3, data=0x1b4),
        0x160: u(0x1, 0x23, msrc=18, spw=3, alp=0x47, size=3, data=0x198, but=1),
        0x180: u(0x4e9, msrc=1, spw=3, rot=22, alp=0x3e4, size=3, data=0x198),
        0x4e9: u(0x1, 0x23, spw=3, rot=22, alp=0x3e4, size=3, data=0x1f8, but=1),
        0x329: u(0x564, msrc=18, rot=16, alp=0x370, size=3, but=0x2a),
        0x32d: u(0x564, msrc=1, rot=16, alp=0x370, size=3, but=0x2a),
        0x564: u(0xff8, alp=0x364, size=3),
        0x565: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, data=8, but=4),
        0x566: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, data=4, but=4),
        0x567: u(0x3f9, 0x5, lit=1, rot=0x30, alp=0x370, size=3, but=4),
        0x183: u(0x4b8, op=47, alp=0x370, rot=48, lit=1, spw=3, size=3, but=17),
        0x4b8: u(0x4e8, alp=0x370, rot=30, msrc=18, spw=2, size=3, data=8),
        0x4e8: u(0x140, op=39, alp=0x364, size=3),
        # FLOAT.MIC pp.262–265. MDR <- Q, D branches on IR<2:0>.
        0x30d: u(0x311, op=35, alp=0x3a4, size=3, data=432),
        0x315: u(0x060, op=35, alp=0x3a4, size=3, data=432, but=25),
        0x31d: u(0x325, op=35, alp=0x3a4, size=3, data=432),
        0x60: u(0x500, alp=0x370, rot=16, msrc=1, size=3, misc=9, but=42),
        0x503: u(0x56f, op=46, bus=26, alp=0x124, rot=22, msrc=1, spw=2, size=3, data=394, misc=12),
        0x56f: u(0x530, op=34, alp=0x364, size=3, but=23),
        0x532: u(0x3f9, op=46, bus=26, alp=0x124, rot=22, msrc=18, spw=2, size=2, data=488, but=4),
        0x163: u(0x4de, op=47, alp=0x125, rot=22, msrc=18, spw=3, size=3),
        0x4de: u(1, op=35, alp=0x370, rot=30, msrc=18, size=3, but=1),
        0x311: u(0x4fc, alp=0x370, rot=16, msrc=18, size=3, but=42),
        0x4ff: u(0x3f9, op=46, bus=26, alp=0x124, rot=22, msrc=18, spw=2, size=2, data=394, but=4),
    }
    assert not float_literals.keys() & program.keys()
    program.update(float_literals)
    # CMT098 pp.951,953,964. FD with no WCS enters IE.FAULT via SCBB+10.
    fd_fault = {
        # CM clear through register destination, and MOV indirect
        # source address check (KA750 TD tables 2-17 and 2-20).
        # CM two-operand memory forms. Save the first MDR in Q.
        0x2e2: u(0x14a0, 0x25, rot=22, alp=0x3e4, data=51<<3, size=3, but=33),
        0x14a0: u(1, msrc=18, rot=22, alp=0x125, size=3, bus=20, but=1),
        0x149a: u(1, msrc=18, rot=22, alp=0x125, size=3, bus=16, but=1),
        0x3df: u(0x722, msrc=18, alp=0xb0, size=3, data=2),
        0x3de: u(0x722, 0x2e, msrc=18, alp=0x80, size=3, data=2, bus=24),
        0x3dd: u(0x722, 0x2e, msrc=18, alp=0x90, size=3, data=1, bus=24),
        # Compatibility previous-space transfers through R6.
        0x0d7: u(0x1668, rot=22, alp=0x3e4, data=0xb0, size=3, but=10),
        0x1668: u(0x146c, 0x25, msrc=20, spw=2, rot=28, alp=0x3c0, data=0xb0, size=1, but=46),
        0x146c: u(0x722, 0x2e, rot=22, alp=0x3e4, data=0x199, size=1, bus=24),
        0x3e9: u(0x14ca, 0x25, msrc=27, alp=0x47, data=0xb0, size=3, but=10),
        0x14ca: u(0x1494, msrc=21, spw=2, rot=28, alp=0x3d0, data=0xb0, size=1, bus=16, but=19),
        0x1494: u(0x1470, 0x25, alp=0x3a4, data=0x1b0, size=3),
        0x1470: u(0x722, 0x2e, msrc=18, spw=1, rot=22, alp=0x124, data=0x189, size=1, bus=26),
        # SWAB writes the entire word before testing its low byte.
        0x3db: u(0x144c, msrc=18, spw=2, rot=24, alp=0x370, size=3),
        0x144c: u(0x1462, 0x2e, spw=1, rot=14, alp=0x371, data=0x188, size=1, bus=26),
        0x1462: u(0x3f9, alp=0x3a4, data=0x1b1, but=4),
        # CMODE.MIC ROL, register and autoincrement forms.
        0x0a5: u(0x143e, 0x23, rot=22, alp=0x3e4, data=0x198, size=3),
        0x143e: u(0x1441, msrc=18, rot=22, alp=0x1dd, size=3),
        0x1441: u(0x1444, 0x27, alp=0x364, data=0x198, size=3, but=46),
        0x1444: u(0x3f9, msrc=18, spw=1, rot=3, alp=0x90, data=0x18a, size=3, but=4),
        0x2e4: u(0x14a2, 0x25, msrc=18, alp=0x47, data=0x198, size=3, but=33),
        0x14a2: u(0x14d7, msrc=21, rot=28, alp=0x3d2, data=0x198, size=3, bus=20),
        0x14d7: u(1, spw=1, rot=22, alp=0x324, data=0x198, size=1, but=1),
        0x3d8: u(0x1449, msrc=18, rot=22, alp=0x1dd, size=3),
        0x1449: u(0x144d, 0x27, alp=0x364, size=3),
        0x144d: u(0x722, 0x2e, msrc=18, spw=1, rot=3, alp=0x90, data=0x18a, size=3, bus=26),
        # CMODE.MIC p.1013. Keep ASL at its DEC address so the
        # board image merge also detects any boot fixture collision.
        0x077: u(0x1410, 0x23, rot=22, alp=0x3e4, data=0x198, size=3),
        0x1410: u(0x1418, msrc=18, spw=3, rot=22, alp=0x1e4, data=0x198, size=3, but=46),
        0x1418: u(0x3f9, 0x2e, spw=1, rot=22, alp=0x11c, data=0x18a, size=3, bus=26, but=4),
        # CM arithmetic right shift through the sign-extension order.
        0x071: u(0x1406, 0x23, rot=22, alp=0x3e4, data=0x198, size=3),
        0x1406: u(0x140a, 0x23, msrc=18, rot=32, alp=0x164, data=0x1b0, size=3),
        0x140a: u(0x140e, rot=59, alp=0x364, data=1, size=3, lit=1),
        0x140e: u(0x3f9, msrc=18, spw=1, rot=5, alp=0x370, data=0x189, size=3, but=4),
        # CM unary register paths, including carry input to ADC and SBC.
        0x061: u(0x314, 0x23, rot=0x16, alp=0x3e4, data=0x198, size=0x3, but=0x2e),
        0x314: u(0x3f9, 0x2e, msrc=0x12, spw=0x1, rot=0x16, alp=0x130, data=0x18a, size=0x3, bus=0x1a, but=0x4),
        0x091: u(0x1440, 0x2, msrc=0x1, spw=0x3, rot=0x16, alp=0x370, data=0x198, size=0x3, but=0x2e),
        0x1440: u(0x3f9, 0x2, msrc=0x1, spw=0x1, rot=0x3, alp=0x30, data=0x19a, size=0x3, but=0x4),
        0x08b: u(0x1438, 0x2, msrc=0x1, spw=0x3, rot=0x16, alp=0x370, data=0x198, size=0x3, but=0x2e),
        0x1438: u(0x3f9, 0x2, msrc=0x1, spw=0x1, rot=0x3, alp=0x10, data=0x199, size=0x3, but=0x4),
        0x067: u(0x32c, 0x23, rot=0x16, alp=0x3e4, data=0x198, size=0x3, but=0x2e),
        0x32c: u(0x3f9, 0x2, msrc=0x12, rot=0x16, alp=0x124, data=0x1, size=0x3, but=0x4),
        0x06b: u(0x334, 0x2, rot=0x16, alp=0x371, data=0x198, size=0x3, but=0x2e),
        0x334: u(0x3f9, 0x2, spw=0x1, rot=0x2, alp=0x3b0, data=0x19a, size=0x3, but=0x4),
        0x01b: u(0x30c, 0x23, rot=22, alp=0x3e4, size=3, but=46, data=51<<3),
        0x017: u(0x304, 0x23, rot=22, alp=0x3e4, size=3, but=46, data=51<<3),
        0x30c: u(0x3f9, 0x2e, msrc=18, spw=1, data=(49<<3)|1, rot=57, alp=0x100, size=3, bus=26, but=4),
        0x304: u(0x3f9, 0x2e, msrc=18, spw=1, data=(49<<3)|1, rot=57, alp=0x110, size=3, bus=26, but=4),
        0x013: u(0x2cc, alp=0x364, size=3, but=46, data=51<<3),
        0x2cc: u(0x3f9, 0x2e, spw=1, data=(49<<3)|1, rot=22, alp=0x370, size=3, bus=26, but=4),
        0x2fa: u(0x1478,0x25,msrc=20,spw=1,rot=28,alp=0x3c0,data=0x198,size=1,but=46,misc=9),
        0x1478: u(0x14b4,msrc=27,alp=0x24,data=0x1b0,size=3,but=10),
        0x14b4: u(0x1488,msrc=18,rot=22,alp=0x125,size=3,bus=16,but=20),
        0x148a: u(0x14c0,0x25,msrc=18,spw=3,alp=0x164,data=0x1b0,size=1,but=33),
        # CM.ASH positive shift with sign change and carry.
        0x3d3: u(0x1413, msrc=0x12, rot=0x2f, alp=0x24, data=0x1b0, size=0x3),
        0x1413: u(0x1429, msrc=0x1, spw=0x3, rot=0x16, alp=0x3e4, data=0x198, size=0x3),
        0x1429: u(0x141c, msrc=0x1, spw=0x3, rot=0x29, alp=0x164, data=0x1b0, size=0x3, but=0x37),
        0x141c: u(0x1416, msrc=0x1, spw=0x1, rot=0x29, alp=0x373, data=0x199, size=0x3),
        0x1416: u(0x3ee, rot=0x3d, alp=0x364, data=0x10, size=0x3, lit=0x1),
        0x3ee: u(0x14b2, spw=0x1, alp=0x2c7, data=0x18, size=0x3, but=0x37),
        0x14b2: u(0x1408, msrc=0x3, rot=0x20, alp=0x180, size=0x3, but=0x28),
        0x1408: u(0x1409, op=0x7, alp=0x364, data=0x1, size=0x3),
        0x1409: u(0x140c, rot=0x34, alp=0x320, data=0x1, size=0x3, but=0x29, lit=0x1),
        0x140d: u(0x1419, op=0x4, msrc=0x2, spw=0x3, alp=0x364, size=0x3),
        0x141d: u(0x1422, msrc=0x1, spw=0x1, rot=0x2a, alp=0x370, data=0x199, size=0x3),
        0x1422: u(0x17f7, msrc=0x12, rot=0x2f, alp=0x30, data=0x1b0, size=0x3),
        0x17f7: u(0x1405, msrc=0x1, rot=0x5, alp=0x370, size=0x3, but=0x1b),
        0x1405: u(0x3f9, alp=0x364, size=3, but=4),
        0x140c: u(0x3f9, alp=0x364, size=3, but=4),
        0x1407: u(0x1419, op=0x4, msrc=0x2, spw=0x3, alp=0x364, size=0x3),
        # CMODE.MIC ASHC uses GPR.R OR 1 for the low half.
        0x3d4: u(0x1428, msrc=0x12, rot=0x2f, alp=0x24, data=0x1b0, size=0x3),
        0x1415: u(0x1420, msrc=0x1, spw=0x2, rot=0x2a, alp=0x370, size=0x3, but=0x28, misc=0x8),
        0x1421: u(0x1433, msrc=0x4, spw=0x1, rot=0xe, alp=0x370, data=0x198, size=0x3),
        0x1424: u(0x1415, msrc=0x1, spw=0x2, rot=0x29, alp=0x370, data=0x21, size=0x2, but=0x2d),
        0x1425: u(0x1421, msrc=0x1, spw=0x2, rot=0x2a, alp=0x370, data=0x21, size=0x2, misc=0x9),
        0x1428: u(0x142c, msrc=0x1, spw=0x3, rot=0xa, alp=0x370, data=0x198, size=0x3),
        0x142c: u(0x1424, msrc=0x1, spw=0x3, rot=0x29, alp=0x24, data=0x1d8, size=0x3, but=0x37),
        0x1431: u(0x140c, rot=0x16, alp=0x3e4, size=0x3, but=0xa),
        0x1432: u(0x17f7, msrc=0x12, rot=0x2f, alp=0x30, data=0x1b0, size=0x3),
        0x1433: u(0x1430, msrc=0x4, spw=0x1, rot=0x16, alp=0x124, data=0x1d8, size=0x3, but=0x14),
        # CM.MUL and ASHC sign branches.
        0x3e0: u(0x1400, op=0x6, msrc=0x12, spw=0x2, rot=0x39, alp=0x1e0, data=0x33, size=0x3),
        0x1400: u(0x30, op=0x6, msrc=0x4, spw=0x3, rot=0x16, alp=0x3e4, data=0x199, size=0x3, but=0x2d, push=0x1),
        0x3fb: u(0x17f0, msrc=0x1, spw=0x3, alp=0x380, data=0x1b0, size=0x3),
        0x1404: u(0x142a, rot=0x1, alp=0x210, data=0x1b0, size=0x3, but=0x2d),
        0x142a: u(0x17f2, alp=0x224, data=0x1b0, size=0x3, but=0x28),
        0x142b: u(0x17f0, msrc=0x1, spw=0x3, alp=0x380, data=0x1b0, size=0x3, but=0x28),
        0x142d: u(0x14b1, spw=0x1, rot=0x16, alp=0x124, data=0x199, size=0x3),
        0x142e: u(0x1423, spw=0x1, rot=0x16, alp=0x324, data=0x199, size=0x3, misc=0x9),
        0x1451: u(0x3f9, op=0x0, msrc=0x2, rot=0x30, alp=0x124, data=0x8, size=0x3, but=0x4, lit=0x1),
        0x1452: u(0x3f9, op=0x0, msrc=0x2, rot=0x30, alp=0x124, data=0x1, size=0x3, but=0x4, lit=0x1),
        0x14b1: u(0x1485, msrc=0x1, spw=0x1, rot=0x16, alp=0x124, data=0x1da, size=0x3),
        0x17f0: u(0x142d, spw=0x3, rot=0x1, alp=0x230, data=0x1b0, size=0x3),
        0x17f1: u(0x142d, spw=0x3, rot=0x1, alp=0x230, data=0x1b0, size=0x3, misc=0x0),
        0x17f3: u(0x3fa, alp=0x39c, data=0x1b0, size=0x3, but=0x2d),
        0x1403: u(0x142e, rot=0x1, alp=0x210, data=0x1b0, size=0x3, but=0x2d),
        0x1417: u(0x1420, msrc=0x1, spw=0x2, rot=0x2a, alp=0x360, size=0x3, but=0x28),
        0x1420: u(0x1421, op=0x7, alp=0x364, data=0x1, size=0x3),
        0x1423: u(0x1485, msrc=0x12, spw=0x1, alp=0xa4, data=0x1da, size=0x3),
        0x142f: u(0x1423, spw=0x1, rot=0x16, alp=0x324, data=0x199, size=0x3),
        0x1430: u(0x1431, spw=0x2, rot=0x39, alp=0x3f4, size=0x3),
        0x1450: u(0x3f9, op=0x0, msrc=0x2, alp=0x24, data=0x1b0, size=0x3, but=0x4),
        0x1485: u(0x148b, op=0x4, msrc=0x2, spw=0x3, alp=0x364, size=0x3),
        0x148b: u(0x1450, msrc=0x2, spw=0x3, rot=0x38, alp=0x120, data=0x1f6, size=0x3, but=0x14, lit=0x1),
        0x1419: u(0x3f9, op=0x0, msrc=0x2, rot=0x30, alp=0x124, data=0x1, size=0x3, but=0x4, lit=0x1),
        0x13f: u(0x344, alp=0x364, data=0x198, size=0x3, but=0x2e),
        0x344: u(0x1, op=0x23, rot=0x16, alp=0x3e4, data=0x198, size=0x3, but=0x1),
        0x2e0: u(0x1, op=0x23, msrc=0x12, alp=0x47, data=0x198, size=0x3, but=0x1, misc=0xa),
        0x3e2: u(0x778, alp=0x364, size=0x3, but=0x12),
        0x77c: u(0x778, alp=0x364, data=0x198, size=0x3, but=0x2e),
        0x778: u(0x722, op=0x2e, msrc=0x12, spw=0x1, alp=0xb4, data=0x189, size=0x3, bus=0x1a),
        0x2df: u(0x14d5, msrc=0x12, rot=0x16, alp=0x125, size=0x3),
        0x14d5: u(0x14c0, op=0x23, msrc=0x17, alp=0x24, data=0x1b4, size=0x1),
        0x342: u(0x3f9, op=0x2e, msrc=0x12, spw=0x1, alp=0x10, data=0x189, size=0x3, bus=0x1a, but=0x4),
        0x14c0: u(1,alp=0x364,size=3,but=1),
        0x3ca: u(0x722,0x2e,spw=1,rot=22,alp=0x370,data=0x189,size=3,bus=26),
        0x2dd: u(0x149a,0x20,msrc=23,rot=32,alp=0x164,data=0x1b4,size=1,but=0x21),
        0x2fe: u(0x1484,alp=0x3e4,rot=22,data=0x198,size=3,but=0x2e,misc=9),
        0x2d2: u(0x149a, 0x25, rot=22, alp=0x3e4, data=51<<3, size=3, but=0x21),
        0x149b: u(0xfd9, alp=0x364, size=3),
        # Compatibility register MOV. Fig. 2-45 uses both specifiers
        # from one instruction word and performs one IRDx.
        0x2d0: u(1, 0x23, msrc=18, data=51<<3, alp=0x47, size=3, but=1, push=1),
        0x0c5: u(0x33c, msrc=18, data=51<<3, alp=0x125, rot=22, size=3, but=46),
        0x33c: u(0x3f9, 0x2e, spw=1, data=(49<<3)|1, alp=0x2c7, size=1, bus=26, but=4),
        # MISQUE.MIC pp.506,536,538. BPT and XFC set FLAG2.
        0x2c8: u(0xecd, 0x25, lit=1, msrc=14, rot=0x30, alp=0x110, size=3, data=20, misc=10),
        # KA750 TD Tables 2-63/64. Trace service vectors via SCBB+28.
        0x015: u(0xecd, 0x25, lit=1, msrc=14, rot=0x30, alp=0x110, size=3, data=0x28, misc=10, push=1),
        0x308: u(0xecd, 0x25, lit=1, msrc=14, rot=0x30, alp=0x110, size=3, data=0x2c, misc=10),
        0x3c0: u(0x7eb, op=47, alp=0x364, size=3),
        0x7eb: u(0x7fe, op=36, msrc=26, alp=0x100, size=3, rot=48, lit=1, data=1),
        0x7fe: u(0x7ff, alp=0x364, size=3, but=7),
        0x7ff: u(0x3c4, op=47, alp=0x364, size=3),
        0x3c4: u(0x3c2, msrc=18, rot=22, alp=0x125, size=3, but=39),
        0x3c3: u(0x3b0, alp=0x364, size=3),
        0x3b0: u(0xf64, msrc=14, rot=48, lit=1, data=16, alp=0x112, size=3, misc=10),
        0xf64: u(0xf5a, msrc=30, spw=2, alp=0x364, size=3, but=46, push=1),
        0xf66: u(0xecd, op=37, alp=0x210, size=3, data=432, push=1, misc=3),
    }
    assert not fd_fault.keys() & program.keys()
    program.update(fd_fault)
    # IANDE.MIC pp.966–969. Native interrupt stack and invalid PSL paths.
    returns = {
        0x3b8: u(0xfe4, op=37, alp=0x3e4, rot=22, data=240, size=3),
        0xfe4: u(0xfaf, op=37, bus=16, msrc=21, alp=0x3d0, rot=28, spw=2, data=240, size=2),
        0xfaf: u(0xfb4, bus=16, alp=0x124, rot=22, msrc=18, spw=2, size=2, data=64),
        0xfb4: u(0xfbc, msrc=21, alp=0x3d0, rot=28, spw=2, data=240, size=2),
        0xfbc: u(0xfbd, lit=3, data=0x3020ff00 ^ 0xffffffff),
        0xfbd: u(0xf7a, alp=32, msrc=18, data=424, size=3, but=40),
        0xf7a: u(0xff8, alp=0x364, size=3, misc=3),
        0xf7b: u(0xf89, alp=0x124, rot=22, msrc=18, size=3, but=27),
        0xf89: u(0xf68, op=55, bus=9, alp=0x124, rot=22, msrc=18, size=3, but=30),
        0xf69: u(0xf40, lit=1, msrc=15, spw=3, rot=0x30, alp=0x124, size=3, data=4, push=1),
        0xf79: u(0xf68, 0x3c, msrc=5, rot=14, alp=0x370, size=1),
        0xf68: u(0xf18, op=16, spw=3, alp=0x3e4, rot=22, msrc=9, data=240, size=3, but=30),
        0xf6a: u(0xff8, alp=0x364, size=3, misc=3),
        0xf1c: u(0xf86, alp=0x124, rot=22, msrc=9, spw=2, size=3, data=288, but=47),
        0xf86: u(0xfde, op=0, alp=36, msrc=18, data=432, size=3),
        0xfde: u(0xfdf, op=36, alp=0x3e4, rot=22, data=64, size=3),
        0xfdf: u(0xfe8, op=16, alp=0x364, but=30),
        0xfec: u(0x3f9, alp=0x364, size=3, but=4),
    }
    assert not returns.keys() & program.keys()
    program.update(returns)
    program.update(insert_program(u))
    program.update(move_string_program(u))
    program.update(ipr_program(u))
    mapped = mapping_program(u)
    assert not program.keys() & mapped.keys(), program.keys() & mapped.keys()
    program.update(mapped)
    restart = crc_restart(u)
    assert not restart.keys() & program.keys()
    program.update(restart)
    pushr = pushr_program(u)
    overlap = pushr.keys() & program.keys()
    assert not overlap, sorted(map(hex, overlap))
    program.update(pushr)
    # FLOAT.MIC scan p.400. Exercise paired register orders, separate
    # MBUS loads and FPAWAIT with synthetic control fields.
    for addr in (0x108, 0x111, 0x118, 0x11b, 0x11d, 0x161, 0x163, 0x168, 0x16b,
                 0x48e, 0x494, 0x496, 0x4c9, 0x4ca):
        program[addr] = add_parity((program[addr] & ((1<<78)-1)) | (1<<16))
    for three, reg, mem, store in ((False,0x35c,0x35d,0xdd),(True,0xdc,0xe6,0xe7)):
        assert not {reg,mem,store} & program.keys()
        for addr in (reg,mem):
            pair = addr == reg
            program[addr] = u(0x140 if three else store, msrc=18, size=3,
                              fpa=3 if pair else 1, push=three, but=6 if three else 0,
                              data=0x198 if pair else 0, rot=22 if pair else 0,
                              alp=0x3c0 if pair else 0x364)
        program[store] = u(0, 0x2e, spw=1, data=0x189, size=3, fpa=4,
                           bus=0x1a, lit=2, alp=0x364, but=4)
    # OS.FIDRED and OS.FIDMOD. Reuse the quad fetch routines with
    # the FPA orders enabled on both halves (scan pp.1127-1131).
    for addr in (0x4e3, 0x4e4, 0x4e5, 0x4ee):
        program[addr] = add_parity((program[addr] & ((1<<78)-1)) | (1<<16))
    interface = {
        0x1b0: u(0x4f3, misc=8, msrc=18, spw=3, alp=0x47, data=0x198, size=3, fpa=1),
        0x4f3: u(1, 0x23, rot=22, alp=0x3e4, data=0x1f8, size=3, but=1, fpa=1),
        0x1b8: u(0x4e3, 0x25, misc=0, spw=3, rot=22, alp=0x3e4, data=0x198, size=3),
        0x1c8: u(0x4f7, 0x25, spw=3, rot=22, alp=0x3e4, data=0x198, size=3),
        0x4f7: u(0x4ee, 0x22, msrc=18, spw=3, alp=0x125, rot=22, size=3, bus=20, fpa=1),
        0x1b3: u(1, 0x2f, misc=9, msrc=18, rot=22, alp=0x125, size=3, but=1, fpa=2),
        0x1b2: u(0x4f4, misc=8, msrc=23, spw=2, rot=22, alp=0x124, data=4, size=3),
        0x4f4: u(0x4f5, msrc=18, rot=22, alp=0x125, size=3, fpa=1),
        0x4f5: u(0x4f6, 0x23, msrc=23, alp=0x24, data=0x1b4, size=2),
        0x4f6: u(1, alp=0x364, size=3, but=1, fpa=1),
        0x4f8: u(0x4f1, msrc=18, rot=22, alp=0x125, size=2, bus=16, fpa=1),
        0x4f1: u(0x19e, 0x25, msrc=18, alp=0x24, data=0x1b0, size=3),
        0x4f2: u(0x4f1, msrc=21, spw=2, rot=28, alp=0x3d0, size=2, data=0x198, bus=16),
        # FLOAT.MIC p.404. Write result words, then request CC_FPA.
        0x36d: u(0x140, msrc=18, alp=0x364, size=3, fpa=1, but=6),
        0x36e: u(0x1ed, 0x2e, lit=2, spw=2, size=3, data=0x188, bus=26, fpa=4),
        0x1ec: u(0x1f2, 0x2e, lit=2, spw=2, size=3, data=0x188, bus=26, fpa=4, push=1, but=0x24),
        0x1ed: u(0, 5, lit=2, size=3, fpa=5, but=4),
        0x1f2: u(0x1f3, 0x22, size=3, alp=0x364),
        0x1f3: u(1, 0x2e, lit=2, spw=2, size=2, data=0x1e8, bus=26, fpa=4, but=2),
        # FLOAT.MIC p.403. The FPA compare returns flags only.
        0x36b: u(0x1e7, msrc=18, size=3, fpa=3, data=0x198, rot=22, alp=0x3c0),
        0x36c: u(0x1e7, msrc=18, size=3, fpa=1, alp=0x364),
        0x1e6: u(0x35f, push=1, msrc=18, size=3, fpa=3, data=0x198, rot=22, alp=0x3c0),
        0x1e7: u(0, data=2, size=3, fpa=4, lit=2, alp=0x364, rot=28, but=4),
        # FLOAT.MIC pp.401-402. Advance VA only for a memory result.
        0xf2: u(0xf3, 0x22, size=3, alp=0x364),
        0xf3: u(0, 0x2e, spw=2, data=0x1e8, size=2, fpa=4, bus=26, lit=2, but=4),
    }
    for three, reg, wb, mem in ((False,0xec,0x35f,0x35e),(True,0x367,0xfc,0x1da)):
        interface[reg] = u(wb, push=not three, msrc=18, size=3, fpa=3,
                           data=0x198, rot=22, alp=0x3c0)
        interface[wb] = u(0x140 if three else 1, push=three, but=6 if three else 2,
                          size=3, fpa=6, data=0x1f8, rot=22, alp=0x3c0)
        interface[mem] = u(0x140 if three else reg+1, push=three, but=6 if three else 0,
                           msrc=18, size=3, alp=0x364, fpa=1)
    for addr in (0xed,0xfd,0x1db):
        interface[addr] = u(0xf2, 0x2e, spw=1, data=0x189, size=3, fpa=4,
                            bus=26, lit=2, but=0x24)
    # OS.FIDRED and OS.FIDMOD reuse OS.QRED address generation.
    # Read clears FLAG0. Modify keeps it and checks write access.
    for mode in (1,4,5,6,7,9,10,11,13):
        base = program[0x170+mode] & ((1 << 78)-1)
        if mode in (1,11,13):
            base |= 1 << 16
        interface[0x1b0+mode] = add_parity(base & ~(31 << 71))
        target = {1:0x4ed, 9:0x4f8, 10:0x4f8, 11:0x4f2, 13:0x430}.get(mode,0x4f7)
        modify = (base & ~0x3fff) | target
        interface[0x1c0+mode] = add_parity(modify)
    interface[0x1be] = u(0x4e4, 0x22, size=3, alp=0x364, bus=16)
    interface[0x1ce] = u(0x4ee, 0x22, size=3, alp=0x364, bus=20)
    assert not program.keys() & interface.keys()
    program.update(interface)
    emit_rows(program)


def emit_rows(program, page=1):
    for address, value in program.items():
        mark = ""
        if address == 0x17fd:
            assert value >> 78 == 2, hex(value)
            value ^= 3 << 78
            mark = " # PAR1/1,PAR2/0"
        groups = f'{value:021X}'
        print(f'{page} U {address:04X},' + ','.join(groups[i:i+4] for i in range(0, 21, 4)) + mark)


if __name__ == '__main__':
    if sys.argv[1:] == ['--init']:
        init_rows()
    elif sys.argv[1:] == ['--crc-restart']:
        print('# Independent CRC restart microcode. Page 0 marks synthetic rows.')
        emit_rows(crc_restart(u), page=0)
    else:
        for address in range(6144):
            value = program.get(address, encode(address))
            if 0x600 <= address < 0x650:
                value ^= 1 << (address - 0x600)
            print(f'{value:020x}')
