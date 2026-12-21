"""Schematic-defined ALP bypass and reproduction without the decoder repair."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'scripts'))
from prepare import prepare


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp'), 'Icarus required')
class AlpBypassTest(unittest.TestCase):
    def test_bmux_bypass_and_original_decoder_regression(self):
        rtl, _ = prepare('ka750')
        source = rtl/'src/dpm/alp/alpaludec.v'
        sources = [p for p in sorted((rtl/'src/dpm/alp').glob('*.v')) if p != source]
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)
            for repaired in (True, False):
                text = source.read_text()
                if not repaired:
                    anchor = '(~bcd_op_l) &\n\t\t(~dmove_h) &'
                    self.assertEqual(text.count(anchor), 1)
                    text = text.replace(anchor, '(~bcd_op_l) &')
                copy = path/'alpaludec.v'
                copy.write_text(text)
                executable = path/'alp.vvp'
                command = ['iverilog','-g2012','-I',str(rtl/'inc'),'-s','alp_bypass_tb',
                           '-o',str(executable),str(ROOT/'tests/ka750/alp_bypass_tb.v'),str(copy)]
                subprocess.run(command+list(map(str,sources)), capture_output=True,
                               text=True, check=True, timeout=30)
                result = subprocess.run(['vvp',str(executable)], capture_output=True,
                                        text=True, timeout=20)
                if repaired:
                    self.assertEqual(result.returncode, 0, result.stdout+result.stderr)
                    self.assertIn('8192 cases', result.stdout)
                else:
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn('ALP BMUX bypass mismatch', result.stdout)
