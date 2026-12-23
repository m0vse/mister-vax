"""Control-store pin wiring, actual DPM parity and original test 006 checks."""
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from scripts.run_clock_diagnostic import compile_clock_bridge, original_test
from scripts.run_wbus_diagnostic import original_file
from tools.microcode.dcs import monitor_bit_map, scramble, unscramble
from tools.microcode.execute import ControlStoreDiagnostic
from tools.microcode.rdm import RtlRdm


@unittest.skipUnless((ROOT/'downloads/tu58/BE-S029O-DE.TAP').exists(), 'Tape required')
class BitMapTest(unittest.TestCase):
    def test_monitor_and_rtl_pin_map_agree(self):
        mapping, offset = monitor_bit_map(original_file('ECKAA.EXE'))
        self.assertEqual(offset, 0xc84)
        text = (ROOT/'models/ka750/rdm/control_store_pins.v').read_text()
        rtl = {int(a): int(b) for a,b in re.findall(r'word\[(\d+)\] = physical_word\[(\d+)\]', text)}
        self.assertEqual(rtl, dict(enumerate(mapping)))
        for bit in range(80):
            self.assertEqual(unscramble(scramble(1 << bit, mapping), mapping), 1 << bit)
        damaged = bytearray(original_file('ECKAA.EXE'))
        damaged[offset+20] = damaged[offset+21]
        with self.assertRaisesRegex(ValueError, 'permutation'):
            monitor_bit_map(damaged)


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp'), 'Icarus required')
class ControlStoreTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder = tempfile.TemporaryDirectory()
        cls.path = Path(cls.folder.name)
        cls.executable, cls.rtl = compile_clock_bridge(cls.path)

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def hardware(self):
        h = RtlRdm(self.executable, self.path/'test.log', cwd=self.rtl)
        self.addCleanup(h.close)
        h.command(8)
        h.initialize_clock_fixture()
        return h

    def test_native_monitor_control_file_read_modify_write(self):
        exe = self.path/'control-file.vvp'
        subprocess.run(['iverilog','-g2012','-s','rdm_control_file_tb',
                        '-o',str(exe),str(ROOT/'tests/ka750/rdm_control_file_tb.sv'),
                        str(ROOT/'models/ka750/rdm/control_store.v')],
                       check=True,capture_output=True,text=True,timeout=30)
        result = subprocess.run(['vvp',str(exe)],check=True,capture_output=True,text=True,timeout=30)
        self.assertIn('PASS: DCS host control-file',result.stdout)

    def test_dcs_byte_order_control_file_and_word_increment(self):
        h = self.hardware()
        records = [bytes(range(11)), bytes(range(11,22))]
        h.load_dcs(0, records)
        h.write(0xf804, 0)
        h.write(0xf805, 0x18)
        h.write(0xf802, 0xe8)
        self.assertEqual(h.exchange(12), 'STORE 0a 09080706050403020100')
        h.write(0xf804, 1)
        self.assertEqual(h.exchange(12), 'STORE 15 14131211100f0e0d0c0b')
        h.write(0xf804, 2)
        self.assertIn('x', h.exchange(12).lower()) # uninitialized SRAM stays unknown

    @unittest.skipUnless((ROOT/'downloads/tu58/BE-S029O-DE.TAP').exists(), 'Tape required')
    def test_original_overlay_completes_all_five_subtests(self):
        h = self.hardware()
        mapping, _ = monitor_bit_map(original_file('ECKAA.EXE'))
        result = ControlStoreDiagnostic(original_test(6)[1], h, mapping).run()
        self.assertEqual(result['instructions'], 168)
        self.assertEqual([c['subtest'] for c in result['comparisons']], [1,2,3,4]+[5]*11)
        self.assertEqual(len(result['dcs_loads']), 15)
        self.assertTrue(all(c['passed'] for c in result['comparisons']))

    def parity_module(self, remove_fix=False):
        source = self.rtl/'src/dpm/dpath.v'
        text = source.read_text()
        if remove_fix:
            needle = 'par_h[1], ~cs_hnext_par_h, ubi_busf_par_h'
            self.assertEqual(text.count(needle), 1)
            text = text.replace(needle, 'par_h[1], cs_hnext_par_h, ubi_busf_par_h')
        copy = self.path/'dpath-regression.v'
        copy.write_text(text)
        sources = [p for p in sorted((self.rtl/'src/dpm').rglob('*.v')) if p != source]
        sources += sorted((self.rtl/'src/logic_ic').glob('*.v'))
        executable = self.path/'parity-module.vvp'
        command = ['iverilog','-g2012','-I',str(self.rtl/'inc'),'-s','dpm_parity_tb',
                   '-o',str(executable),str(ROOT/'tests/ka750/dpm_parity_tb.v'),str(copy)]
        subprocess.run(command+list(map(str,sources)), capture_output=True, text=True,
                       check=True, timeout=30)
        return subprocess.run(['vvp',str(executable)], cwd=self.rtl, capture_output=True,
                              text=True, timeout=20)

    def test_individual_parity_path_and_missing_q4_regression(self):
        fixed = self.parity_module()
        self.assertEqual(fixed.returncode, 0, fixed.stdout+fixed.stderr)
        original = self.parity_module(remove_fix=True)
        self.assertNotEqual(original.returncode, 0)
        self.assertIn('DPM parity mismatch', original.stdout)
