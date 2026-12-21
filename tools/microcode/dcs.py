"""Recover the RDM bit permutation from the hash-verified monitor binary."""
from .diagnostics import require


def monitor_bit_map(monitor):
    # ECKAA OWN STORAGE, pp.65-66: unique prefix in DCS_BIT_MAP.
    # Includes a leading 68, which OCR can incorrectly transcribe as 08.
    anchor = bytes([68,26,30,70,29,69,0,1,2,3,4,5,6,7,25,35])
    require(monitor.count(anchor) == 1, 'Monitor DCS bit-map signature not unique')
    offset = monitor.index(anchor)
    mapping = list(monitor[offset:offset+80])
    require(sorted(mapping) == list(range(80)), 'DCS bit map is not an 80-bit permutation')
    return mapping, offset


def scramble(word, mapping):
    return sum(((word >> bit) & 1) << wire for bit, wire in enumerate(mapping))


def unscramble(word, mapping):
    return sum(((word >> wire) & 1) << bit for bit, wire in enumerate(mapping))


def set_micro_parity(word):
    """ECKAA CALC_PARITY: even group A, odd group B in a logical word."""
    from .recover import GROUP1, GROUP2
    # Even group A and odd group B; these are input micro-word parity bits,
    # not a host-computed substitute for any diagnostic hardware observation.
    word &= ~((1 << 78) | (1 << 79))
    if bin(word & GROUP1).count('1') % 2:
        word |= 1 << 78
    if not bin(word & GROUP2).count('1') % 2:
        word |= 1 << 79
    return word


def insert_long_literal(record, value, mapping):
    """ECKAA SA01PAT/INSERT_FIELD: complement into bits31..62, then parity."""
    require(len(record) == 10 and 0 <= value < (1 << 32), 'Invalid long-literal field')
    word = unscramble(int.from_bytes(record, 'little'), mapping)
    field = ((1 << 32)-1) << 31
    word = (word & ~field) | (((~value) & 0xffffffff) << 31)
    return scramble(set_micro_parity(word), mapping).to_bytes(10, 'little')
