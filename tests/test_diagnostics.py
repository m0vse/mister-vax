"""Validate overlay boundaries and reject damaged diagnostic media."""
from pathlib import Path
import sys
import unittest
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools.microcode.diagnostics import OPCODES, Overlay, read_module
from tools.microcode.media import rt11_files

class InstructionTest(unittest.TestCase):
    def decode(self, data):
        return Overlay(1, 0, 1, 'test', 0, data, b'', b'', b'').instruction()

    def test_dispatch_matches_assembled_table_addresses(self):
        self.assertEqual(OPCODES[36], 'END_PASS')
        self.assertEqual(OPCODES[38], 'LOAD_FIELD')
        self.assertEqual(OPCODES[40], 'LOAD_INDEX')
        self.assertEqual(OPCODES[56], 'ENABLE_STALL')
        for opcode in [1, 58, 60, 62]:
            with self.assertRaisesRegex(ValueError, 'Unknown opcode'):
                self.decode(bytes([opcode, 0]))

    def test_truncated_or_oversized_arguments(self):
        for data in [b'\x1a', b'\x1a\x01', b'\x1a\x11'+bytes(17)]:
            with self.assertRaises(ValueError):
                self.decode(data)

TAPE = ROOT/'downloads/tu58/BE-S029O-DE.TAP'
@unittest.skipUnless(TAPE.exists(), 'Firmware CI fetches original tape')
class OverlayTest(unittest.TestCase):
    def setUp(self):
        self.data = next(b for b, meta in rt11_files(TAPE.read_bytes())
                         if meta['name'] == 'ECKAB.EXE')

    def test_original_overlays(self):
        version, rows = read_module(self.data)
        self.assertEqual(version, 'V09.01')
        self.assertEqual(len(rows), 232)
        self.assertEqual(rows[0].offset, 256)
        self.assertEqual(len(rows[0].rtemp), 32)
        self.assertEqual(rows[0].cache, b'')
        self.assertEqual(len(rows[0].dcs), 38*11)
        self.assertEqual(rows[2].title, 'Wbus Data Integrity')
        self.assertEqual(rows[2].offset, 0x580)
        self.assertEqual(rows[2].instruction()['arguments'], '03')
        self.assertEqual(rows[-1].offset+rows[-1].records*128, 146688)

    def test_damage_rejected(self):
        # Directory lengths, preload lengths, record totals, identities and EOF
        # are independent checks; a damaged tape must not generate a catalog.
        mutations = [(0, 3), (10, 0), (0x102, 250),
                     (0x300, 4), (0x59a-1, 4), (146700, 1)]
        for offset, value in mutations:
            with self.subTest(offset=offset):
                damaged = bytearray(self.data)
                damaged[offset] = value
                with self.assertRaises(ValueError):
                    read_module(damaged)
        with self.assertRaisesRegex(ValueError, 'Truncated overlay'):
            read_module(self.data[:146600])
