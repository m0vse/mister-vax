"""Check F conversions and extended multiply against exact integer arithmetic."""
from pathlib import Path
import random
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


def emodf(a, extension, b):
    """Calculate an exact product of two normal VAX F numbers and split it."""
    def significand(word):
        return (1 << 23) | ((word & 127) << 16) | (word >> 16)

    # Retain the high 32 product bits before restoring the binary point.
    product = ((significand(a) << 8) | extension) * significand(b)
    high = product >> 24
    scale = ((a >> 7) & 255) + ((b >> 7) & 255) - 2 * 128 - 32
    negative = ((a ^ b) >> 15) & 1
    if scale < 0:
        whole, remainder = divmod(high, 1 << -scale)
    else:
        whole, remainder = high << scale, 0
    if negative:
        whole = -whole
    flags = 0 if -(1 << 31) <= whole < (1 << 31) else 2
    fraction = 0
    if remainder:
        exponent = 128 + remainder.bit_length() + scale
        rounded = ((remainder << (32 - remainder.bit_length())) + 128) >> 8
        if rounded >= 1 << 24:
            exponent += 1
            rounded >>= 1
        if exponent < 1:
            flags |= 1
        else:
            fraction = ((negative << 15) | (exponent << 7) |
                        ((rounded >> 16) & 127) | ((rounded & 65535) << 16))
    return whole & 0xffffffff, fraction, flags


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp'), 'Icarus required')
class FloatingPointTest(unittest.TestCase):
    def test_cvtfi(self):
        rng = random.Random(751)
        vectors = []
        for mode, width in enumerate((8, 16, 32, 32)):
            for exp in range(1, 256):
                for sign in (0, 1):
                    fraction = rng.getrandbits(23)
                    operand = ((fraction & 65535) << 16) | (sign << 15) | (exp << 7) | (fraction >> 16)
                    numerator = ((1 << 23) | fraction) << exp
                    quotient, remainder = divmod(numerator, 1 << 152)
                    if mode == 3 and remainder >= (1 << 151):
                        quotient += 1
                    value = -quotient if sign else quotient
                    limit = 1 << (width - 1)
                    dest = value & (2 * limit - 1)
                    nzv = (4 if dest >= limit else 2 if dest == 0 else 0) | int(not -limit <= value < limit)
                    vectors.append(f"check_integer({mode},32'h{operand:x},32'h{value & 0xffffffff:x},{nzv});")
        self.run_vectors(vectors)

    def test_emodf(self):
        rng = random.Random(750)
        vectors = []
        for index in range(1500):
            # Concentrate half the cases around an in-range integer split.
            def operand():
                exponent = rng.randrange(1, 256) if index < 700 else rng.randrange(115, 150)
                return (rng.getrandbits(17) << 15) | (exponent << 7) | rng.getrandbits(7)

            a, b, extension = operand(), operand(), rng.getrandbits(8)
            args = a, b, extension, *emodf(a, extension, b)
            vectors.append("check_emod(" + ",".join(f"'h{x:x}" for x in args) + ");")
        self.run_vectors(vectors)

    def run_vectors(self, vectors):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            (folder/'emod_vectors.vh').write_text('\n'.join(vectors))
            exe = folder/'check'
            subprocess.run(['iverilog', '-g2012', '-DEMOD_VECTORS', '-I', str(folder),
                            '-s', 'f_add_tb', '-o', str(exe),
                            str(ROOT/'tests/ka750/f_add_tb.sv'),
                            str(ROOT/'models/ka750/fpa/f_add.sv')], check=True, timeout=30)
            subprocess.run(['vvp', str(exe)], check=True, timeout=30)
