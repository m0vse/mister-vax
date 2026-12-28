"""Firmware-independent profile, tape, ODS-2 and MICRO2 regression tests."""
import hashlib
from pathlib import Path
import struct
import tempfile
import unittest
from unittest.mock import patch

from cpus.cvax import assemble
from tools.machine import ROOT, profile, sources


class Profiles(unittest.TestCase):
    def test_board_aliases(self):
        for model, board in [('vax-11-750', 'ka750'), ('vaxstation-3100-m30', 'ka42a')]:
            self.assertEqual(profile(model)['board'], board)
            self.assertEqual(profile(board)['name'], model)
            self.assertEqual(sources(board), sources(model))

    def test_machine_boundaries(self):
        files = sources('vax-11-750')
        self.assertEqual(len({p.name for p in files}), len(files))
        self.assertIn(Path('devices/tu58/ka750_tu58.v'), files)
        self.assertIn(Path('cpus/ka750/ka750_engine.v'), files)
        self.assertIn(Path('models/ka750/ka750_system.v'), files)
        self.assertFalse(any('cvax' in p.parts for p in files))
        workstation = profile('vaxstation-3100-m30')
        self.assertEqual(workstation['cpu'], 'cvax')
        self.assertTrue((ROOT / workstation['reference']).is_file())
        ka42 = sources('vaxstation-3100-m30')
        self.assertIn(Path('cpus/cvax/cvax_ibox.v'), ka42)
        self.assertIn(Path('devices/dz/ka42_dz.v'), ka42)
        self.assertIn(Path('models/ka42a/ka42a_io.v'), ka42)
        self.assertFalse(set(files).intersection(ka42))

    def test_tape_framing_and_overflow(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'input.tap'
            assemble.write_tape(path, [b'X'], 4)
            n = struct.pack('<I', 4)
            self.assertEqual(path.read_bytes(), n + b'X   ' + n + bytes(8))
            with self.assertRaises(ValueError):
                assemble.write_tape(path, [b'ABCDE'], 4)

    def test_file_header_and_odd_records(self):
        disk = bytearray(1024)
        disk[:2] = bytes([40, 100])
        disk[20] = 2
        disk[58] = 2
        disk[80:92] = b'CVAX2.ULD;1 '
        struct.pack_into('<HHH', disk, 28, 0, 1, 8)
        struct.pack_into('<HH', disk, 200, 0x4000, 1)
        struct.pack_into('<H', disk, 510, sum(struct.unpack('<255H', disk[:510])) & 65535)
        disk[512:520] = b'\x01\x00A\x00\x02\x00BC'
        self.assertEqual(assemble.records(disk, 'CVAX2.ULD'), b'A\nBC\n')
        disk[510] ^= 1
        with self.assertRaises(ValueError):
            assemble.records(disk, 'CVAX2.ULD')

    def test_cross_check_and_timestamp(self):
        # Include a high bit which would disappear if truncated to 45 bits.
        uld = b'; CVAX2.ULD MICRO2 DATE\n;RADIX 16\n;RTOL\n'
        uld += b''.join(b'[%03X]=800000000000\n' % i for i in range(1590)) + b'END\n'
        listing = b''.join(b'U %03X, 8000,0000,0000\t;\n' % i for i in range(1590))
        listing += b'Pass 1 warnings: 0\tPass 2 warnings: 0\nPass 1 errors: 0\tPass 2 errors: 0\n'
        expected = hashlib.sha256(uld.partition(b'\n')[2]).hexdigest()
        listing += b';= AT 080\n'
        annotations = hashlib.sha256(b';= AT 080').hexdigest()
        with patch.multiple(assemble, ULD_DIGEST=expected, ANNOTATION_DIGEST=annotations):
            result = assemble.verify(uld.replace(b'DATE', b'TOMORROW'), listing)
            self.assertEqual(result['words'], 1590)
            self.assertFalse(result['physical_addresses'])
            with self.assertRaisesRegex(ValueError, 'disagree'):
                assemble.verify(uld, listing.replace(b'8000', b'0000', 1))
            with self.assertRaisesRegex(ValueError, 'summary'):
                assemble.verify(uld, listing.replace(b'errors: 0', b'errors: 1'))
            with self.assertRaisesRegex(ValueError, 'annotations'):
                assemble.verify(uld, listing.replace(b'AT 080', b'AT 081'))
            with self.assertRaisesRegex(ValueError, 'reference'):
                assemble.verify(uld.replace(b'END', b'FIELD A\nEND'), listing)


if __name__ == '__main__':
    unittest.main()
