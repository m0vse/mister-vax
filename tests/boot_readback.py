"""Simulation-only BO.READ_SUB substitute for the gap after scan page 140."""
from pathlib import Path
from control_image import u

# The callers specify a longword read, expected data in Q and RETURN -2.
# A mismatch stops at a sentinel. No claim about the missing DEC fault path.
fixture = {
    0x871: u(0x15f0, bus=0x10, size=2),
    0x15f0: u(0x15f2, msrc=18, alp=0xf4, but=0x29),
    0x15f2: u(0x3e, but=2),
    0x15f3: u(0x15f3),
}
source = Path('build/init.hex').read_text()
used = {int(line.split()[0][1:], 16) for line in source.splitlines()}
if used.intersection(fixture):
    raise ValueError('Readback fixture would replace an existing word')
Path('build/walk.hex').write_text(source + ''.join(
    f'@{addr:04X} {word:020X}\n' for addr, word in fixture.items()))
