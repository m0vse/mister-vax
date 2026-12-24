"""Synthetic CCS contents for the sequencer bench. No DEC ROM required."""
import sys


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
def init_rows():
    # Synthetic operations exercise the same register paths and call sites.
    # Unimplemented fields stay clear. These are not firmware words.
    def u(target, op=2, **fields):
        offsets = dict(push=14, bus=20, data=31, but=42, alp=48, rot=58, lit=76)
        value = target | (op << 25)
        for field, operand in fields.items():
            value |= operand << offsets[field]
        return add_parity(value)

    def zero(target, op, but=0):
        return u(target, op, alp=0x3e4, rot=0x16, data=0x36 << 3, but=but)

    program = {
        0x879: u(0x87c, lit=3, data=0x041f0000 ^ 0xffffffff),
        0x87c: u(0x868, 0, alp=0x3f4, rot=0x16, data=0x35 << 3),
        0x868: u(0x87a, 0x12, lit=1, push=1, data=128, alp=0x370, rot=0x34),
        0x87a: zero(1, 0x24, 2),
        0x869: zero(0xbee, 0x16),
        0xbee: zero(0x848, 0x25),
        0x86a: u(0x87a, 0x38, lit=1, push=1, data=4, alp=0x370, rot=0x32),
        0x86b: u(0x7df, bus=1),
    }
    for address, value in program.items():
        groups = f'{value:021X}'
        print(f'1 U {address:04X},' + ','.join(groups[i:i+4] for i in range(0, 21, 4)))


if __name__ == '__main__':
    if sys.argv[1:] == ['--init']:
        init_rows()
    else:
        for address in range(6144):
            value = program.get(address, encode(address))
            if 0x600 <= address < 0x650:
                value ^= 1 << (address - 0x600)
            print(f'{value:020x}')
