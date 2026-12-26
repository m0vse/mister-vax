"""Simulation-only BO.READ_SUB substitute for the gap after scan page 140."""
from pathlib import Path
from boot_gap import readback as fixture

source = Path('build/init.hex').read_text()
used = {int(line.split()[0][1:], 16) for line in source.splitlines()}
if used.intersection(fixture):
    raise ValueError('Readback fixture would replace an existing word')
Path('build/walk.hex').write_text(source + ''.join(
    f'@{addr:04X} {word:020X}\n' for addr, word in fixture.items()))
