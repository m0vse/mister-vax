"""Synthetic CCS contents for the sequencer bench. No DEC ROM required."""
def encode(target, but=0, push=False, literal=False):
    word = target | (push << 14) | (but << 42) | ((3 if literal else 0) << 76)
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
for address in range(6144):
    value = program.get(address, encode(address))
    if 0x600 <= address < 0x650:
        value ^= 1 << (address - 0x600)
    print(f'{value:020x}')
