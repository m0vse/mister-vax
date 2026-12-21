"""Independent RDM interface behavior and fail-closed original-test execution."""
from dataclasses import replace
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from scripts.run_wbus_diagnostic import compile_bridge, original_test
from tools.microcode.execute import DiagnosticFailure, WbusDiagnostic
from tools.microcode.rdm import RtlRdm


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp'), 'Icarus required')
class RegisterTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder = tempfile.TemporaryDirectory()
        cls.path = Path(cls.folder.name)
        cls.executable = compile_bridge(cls.path)

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def setUp(self):
        self.hardware = RtlRdm(self.executable, self.path/'test.log')
        self.addCleanup(self.hardware.close)
        self.hardware.initialize_wbus_fixture()

    def read_wh(self):
        return bytes(self.hardware.read(0xf830+i) for i in range(4))

    def test_external_bus_capture_byte_order_and_hold(self):
        h = self.hardware
        # An external driver proves WH receives the bus rather than WD.
        h.command(5, 1, 0x89abcdef)
        h.write(0xf81d, 0x0d)
        self.assertEqual(self.read_wh(), bytes.fromhex('efcdab89'))
        h.command(5, 1, 0x12345678)
        self.assertEqual(self.read_wh(), bytes.fromhex('efcdab89'))
        h.write(0xf81d, 0x05)
        self.assertEqual(self.read_wh(), bytes.fromhex('efcdab89'))
        h.write(0xf81d, 0x0d)
        self.assertEqual(self.read_wh(), bytes.fromhex('78563412'))

    def test_wd_byte_enables_release_and_hold(self):
        h = self.hardware
        for i, value in enumerate(bytes.fromhex('efcdab89')):
            h.write(0xf82c+i, value)
        self.assertEqual(h.exchange(6), 'BUS ffffffff 0')
        h.write(0xf81d, 0x15)
        self.assertEqual(h.exchange(6), 'BUS 89abcdef 1')
        h.write(0xf81d, 0x1d)
        h.write(0xf81d, 0x05)
        self.assertEqual(h.exchange(6), 'BUS ffffffff 0')
        self.assertEqual(self.read_wh(), bytes.fromhex('efcdab89'))
        h.write(0xf82d, 0x01)
        self.assertEqual(self.read_wh(), bytes.fromhex('efcdab89'))
        h.write(0xf81d, 0x15)
        self.assertEqual(h.exchange(6), 'BUS 89ab01ef 1')
        h.initialize_wbus_fixture()
        self.assertEqual(h.exchange(6), 'BUS ffffffff 0')
        self.assertEqual(self.read_wh(), bytes(4))

    def test_unknown_bus_is_rejected(self):
        h = self.hardware
        for i in range(4):
            h.write(0xf82c+i, 255)
        h.write(0xf81d, 0x15)
        h.command(5, 1, 0)
        h.write(0xf81d, 0x1d)
        with self.assertRaisesRegex(RuntimeError, 'Unknown/invalid'):
            h.read(0xf830)

    def test_unknown_register_rejected(self):
        with self.assertRaises(RuntimeError):
            self.hardware.read(0xf834)

    def test_write_to_readonly_register_rejected(self):
        with self.assertRaises(RuntimeError):
            self.hardware.write(0xf830, 1)

    @unittest.skipUnless((ROOT/'downloads/tu58/BE-S029O-DE.TAP').exists(), 'Original tape required')
    def test_original_loop_and_unsupported_opcode(self):
        _, overlay = original_test()
        diagnostic = WbusDiagnostic(overlay, self.hardware)
        with self.assertRaisesRegex(DiagnosticFailure, 'budget'):
            diagnostic.run(budget=5)
        self.assertFalse(diagnostic.finished)
        raw = bytearray(overlay.data)
        raw[overlay.stream_offset+3] = 0 # replace INIT with unsupported LOAD_DCS
        damaged = replace(overlay, data=bytes(raw))
        with self.assertRaisesRegex(ValueError, 'Unsupported instruction LOAD_DCS'):
            WbusDiagnostic(damaged, self.hardware).run()
