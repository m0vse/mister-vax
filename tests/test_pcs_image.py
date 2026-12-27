from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from mister import pcs_image


class PCSImageTest(unittest.TestCase):
    def test_programming_order(self):
        tape = bytearray(262144)
        start = 152 * 512
        tape[start] = 0x81
        tape[start + 1023] = 0x80
        slices = [0x12345, 0x6789a, 0xbcdef, 0xfedcb]
        row = sum(value << (20 * i) for i, value in enumerate(slices))
        tape[174 * 512 - 10:174 * 512] = row.to_bytes(10, "little")
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            with self.assertRaises(ValueError):
                pcs_image.prepare(tape, out)
            self.assertFalse(list(out.iterdir()))
            with patch.object(pcs_image, "CON03", pcs_image.hashlib.sha256(tape).hexdigest()):
                pcs_image.prepare(tape, out)
            flags = (out / "pcs_flags.hex").read_text().splitlines()
            self.assertEqual(len(flags), 8192)
            self.assertEqual([i for i, x in enumerate(flags) if int(x)], [0, 7, 8191])
            for i, value in enumerate(slices):
                words = (out / f"pcs{i}.hex").read_text().splitlines()
                self.assertEqual([int(x, 16) for x in words], [0] * 1023 + [value])
