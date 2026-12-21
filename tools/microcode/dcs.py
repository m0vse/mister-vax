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
