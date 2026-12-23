"""Original CPU Clock diagnostic on the real DPM; no clock/status stubs."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from scripts.run_clock_diagnostic import compile_clock_bridge, original_test
from tools.microcode.execute import CpuClockDiagnostic
from tools.microcode.rdm import RtlRdm


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp'), 'Icarus required')
class ClockTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder = tempfile.TemporaryDirectory()
        cls.path = Path(cls.folder.name)
        cls.executable, cls.rtl = compile_clock_bridge(cls.path)

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def setUp(self):
        self.hardware = RtlRdm(self.executable, self.path/'test.log', cwd=self.rtl)
        self.addCleanup(self.hardware.close)
        self.hardware.initialize_clock_fixture()

    def test_rdm_trap_halt_latches_real_vector_and_releases(self):
        exe = self.path/'trap-halt.vvp'
        subprocess.run(['iverilog','-g2012','-s','rdm_trap_halt_tb','-o',str(exe),
                        str(ROOT/'tests/ka750/rdm_trap_halt_tb.sv'),
                        str(ROOT/'models/ka750/rdm/clock_registers.v')],
                       check=True,capture_output=True,text=True,timeout=30)
        result = subprocess.run(['vvp',str(exe)],check=True,capture_output=True,text=True,timeout=30)
        self.assertIn('PASS: RDM real trap-vector',result.stdout)

    def test_halt_and_run_status_follow_dpm_edges(self):
        h = self.hardware
        h.write(0xf802, 0x60)
        before = h.exchange(6).split()
        self.assertEqual(h.read_masked(0xf806, 0x80), 0x80)
        # DC LOW restarts actual DPM B CLOCK even with CLK CTRL still at HALT.
        h.write(0xf81e, 0x40)
        after = h.exchange(6).split()
        self.assertGreater(int(after[1]), int(before[1]))
        self.assertEqual(after[3:5], ['0', '1']) # MSEQ INIT L, DISABLE HI NEXT H
        self.assertEqual(h.read_masked(0xf806, 0x80), 0)

    def test_visibility_capture_holds_after_dc_low_release(self):
        h = self.hardware
        h.write(0xf81e, 0x40)
        h.write(0xf81e, 0x50)
        h.write(0xf81e, 0x40)
        h.write(0xf81e, 0)
        # Live MSEQ INIT has changed, but captured serial VBUS must not.
        self.assertEqual(h.exchange(6).split()[3], '1')
        values = h.read_visibility()
        self.assertEqual(values[28], 1)
        self.assertEqual(values[39], 0)
        self.assertIsNone(values[0]) # absent boards are not invented constants
        h.write(0xf81e, 0x10)
        h.write(0xf81e, 0)
        self.assertEqual(h.read_visibility()[39], 1)

    @unittest.skipUnless((ROOT/'downloads/tu58/BE-S029O-DE.TAP').exists(), 'Tape required')
    def test_original_test_and_unknown_selected_vbus(self):
        _, overlay = original_test(4)
        diagnostic = CpuClockDiagnostic(overlay, self.hardware)
        result = diagnostic.run()
        self.assertEqual(result['instructions'], 16)
        self.assertEqual(len(result['comparisons']), 3)
        self.assertEqual([r['passed'] for r in result['comparisons']], [True]*3)
        self.hardware.command(4, 5)
        with self.assertRaisesRegex(RuntimeError, 'Unknown DPM visibility bit 0x1c'):
            CpuClockDiagnostic(overlay, self.hardware).run()
