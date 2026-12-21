"""Single-tick/step module regression and full-DPM trace-register checks."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from scripts.run_clock_diagnostic import compile_clock_bridge, original_test
from tools.microcode.execute import CpuStepDiagnostic
from tools.microcode.rdm import RtlRdm


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp'), 'Icarus required')
class StepTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder = tempfile.TemporaryDirectory()
        cls.path = Path(cls.folder.name)
        cls.executable, cls.rtl = compile_clock_bridge(cls.path)

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def hardware(self):
        hardware = RtlRdm(self.executable, self.path/'step.log', cwd=self.rtl)
        self.addCleanup(hardware.close)
        hardware.initialize_clock_fixture()
        return hardware

    def test_csamr_does_not_populate_cstrp_without_m_clock(self):
        h = self.hardware()
        h.write(0xf804, 0xff)
        h.write(0xf805, 0x18)
        h.write(0xf802, 0xee)
        self.assertEqual(h.observe_step()['address'], 0x18ff)
        self.assertEqual(h.read_masked(0xf822, 255), 0)
        self.assertEqual(h.read_masked(0xf823, 63), 0)
        h.write(0xf802, 0xac)
        self.assertEqual(h.read_masked(0xf822, 255), 255)
        self.assertEqual(h.read_masked(0xf823, 63), 0x18)
        h.write(0xf802, 0xee)
        h.write(0xf804, 0x55)
        self.assertEqual(h.read_masked(0xf822, 255), 255)

    @unittest.skipUnless((ROOT/'downloads/tu58/BE-S029O-DE.TAP').exists(), 'Tape required')
    def test_original_step_overlay(self):
        h = self.hardware()
        result = CpuStepDiagnostic(original_test(5)[1], h).run()
        self.assertEqual(result['instructions'], 29)
        self.assertEqual(len(result['comparisons']), 3)
        ticks = [c for c in result['pulse_checks'] if c['command'] == 0xcc]
        step = [c for c in result['pulse_checks'] if c['command'] == 0xac]
        self.assertEqual([c['b_edges'] for c in ticks], [1, 1])
        self.assertEqual(sum(c['m_edges'] for c in ticks), 1)
        self.assertEqual((step[0]['b_edges'], step[0]['m_edges']), (2, 1))

    def module_regression(self, remove_fix=False):
        sac = (self.rtl/'src/dpm/sac/sac.v').read_text()
        if remove_fix:
            update = '    `FF_N( base_clk_h, clk_ctl_h, delay_clk_ctrl_reg_h )'
            self.assertEqual(sac.count(update), 1)
            sac = sac.replace(update, '')
        source = self.path/'sac-regression.v'
        source.write_text(sac)
        executable = self.path/'clkgen-regression.vvp'
        command = ['iverilog', '-g2012', '-I', str(self.rtl/'inc'), '-s', 'clkgen_step_tb',
                   '-o', str(executable), str(ROOT/'tests/ka750/clkgen_step_tb.v'),
                   str(source), str(self.rtl/'src/dpm/clkgen.v'),
                   str(self.rtl/'src/logic_ic/sn74s112.v')]
        subprocess.run(command, capture_output=True, check=True, text=True, timeout=30)
        return subprocess.run(['vvp',str(executable)], capture_output=True, text=True, timeout=10)

    def test_individual_clock_module_and_missing_update_regression(self):
        result = self.module_regression()
        self.assertEqual(result.returncode, 0, result.stdout+result.stderr)
        broken = self.module_regression(remove_fix=True)
        self.assertNotEqual(broken.returncode, 0)
        self.assertIn('single tick must produce exactly one B CLOCK pulse', broken.stdout)
