"""Generate bounded EMODD/G and POLYD/G cases using SIMH's MicroVAX CPU."""

import argparse
import random
import re
import subprocess
import tempfile
from pathlib import Path


def cases():
    rng = random.Random(173)
    for g in (False, True):
        one = 0x4010 if g else 0x4080
        shift = 4 if g else 7

        def operand():
            exponent = rng.randint(-15, 15)
            return ((rng.getrandbits(48) << 16) | (rng.randrange(2) << 15)
                    | (one + (exponent << shift)) | rng.getrandbits(shift))

        for poly in (False, True):
            for index in range(160):
                a, b = operand(), operand()
                c = operand() if poly else rng.getrandbits(16 if g else 8)
                if index == 0:
                    a = b = one
                    c = one | 0x8000 if poly else (0x8000 if g else 0x80)
                elif index == 1 and poly:
                    a, b, c = one | (1 << 48), one, one | 0x8000
                yield g, poly, a, b, c


def commands(g, poly, a, b, c):
    # POLY R6,#1,(R11) evaluates a*b+c. EMOD R6,R10,R8,R2,R3
    # extends a by c, multiplies by b and splits the two results.
    code = [0xfd] if g else []
    code += [(0x54 if g else 0x74) + poly, 0x56]
    code += [1, 0x6b] if poly else [0x5a, 0x58, 0x52, 0x53]
    yield 'dep pc 1000'
    for j, value in enumerate(code + [0]):
        yield f'dep -b {4096+j:x} {value:x}'
    for low, high, value in [('r6', 'r7', b if poly else a), ('r8', 'r9', b),
                             ('2000', '2004', a), ('2008', '200c', c)]:
        yield f'dep {low} {value & 0xffffffff:x}'
        yield f'dep {high} {value >> 32:x}'
    yield f'dep r10 {c & 0xffff:x}'
    yield 'dep r11 2000'
    yield 'step 1'
    yield 'ex r0-r4'
    yield 'ex psl'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('simulator', help='SIMH MicroVAX executable')
    args = parser.parse_args()
    vectors = list(cases())
    with tempfile.TemporaryDirectory() as directory:
        script = Path(directory) / 'vectors.ini'
        with script.open('w') as out:
            for case in vectors:
                for line in commands(*case):
                    print(line, file=out)
            print('quit', file=out)
        output = subprocess.check_output([args.simulator, str(script)], text=True, timeout=60)

    steps = output.split('Step expired, PC:')[1:]
    if len(steps) != len(vectors):
        raise SystemExit(f'SIMH completed {len(steps)} of {len(vectors)} instructions')
    for step, (g, poly, a, b, c) in zip(steps, vectors):
        pc = int(step.split()[0], 16)
        regs = dict(re.findall(r'^(R[0-4]|PSL):\s+([0-9A-Fa-f]{8})\b', step, re.M))
        if pc != 0x1000 + (4 if poly else 6) + g or len(regs) != 6:
            raise SystemExit(f'Unexpected SIMH state {step[:300]}')
        result = ''.join(regs[r] for r in (['R1', 'R0'] if poly else ['R4', 'R3', 'R2']))
        print(int(g), int(poly), f'{a:016x} {b:016x} {c:016x}', result, regs['PSL'][-1])


if __name__ == '__main__':
    main()
