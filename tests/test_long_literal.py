"""Original four-word long-literal execution and control-file adapter checks."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from scripts.run_clock_diagnostic import compile_clock_bridge, original_test
from scripts.run_wbus_diagnostic import original_file
from tools.microcode.dcs import monitor_bit_map, unscramble
from tools.microcode.execute import LongLiteralDiagnostic
from tools.microcode.rdm import RtlRdm


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp'), 'Icarus required')
class LongLiteralTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder = tempfile.TemporaryDirectory()
        cls.path = Path(cls.folder.name)
        cls.executable, cls.rtl = compile_clock_bridge(cls.path)

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def test_control_file_adapter_independently(self):
        executable = self.path/'cf.vvp'
        subprocess.run(['iverilog','-g2012','-s','rdm_microcycle_tb','-o',str(executable),
                        str(ROOT/'models/ka750/rdm/microcycle_control.v'),
                        str(ROOT/'tests/ka750/rdm_microcycle_tb.v')], capture_output=True,
                       text=True, check=True, timeout=30)
        result = subprocess.run(['vvp',str(executable)], capture_output=True,text=True,timeout=10)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)

    @unittest.skipUnless((ROOT/'downloads/tu58/BE-S029O-DE.TAP').exists(), 'Tape required')
    def test_original_microinstructions_execute_and_remain_halted(self):
        mapping,_ = monitor_bit_map(original_file('ECKAA.EXE'))
        _,overlay = original_test(7)
        with RtlRdm(self.executable,self.path/'literal.log',cwd=self.rtl) as hardware:
            result = LongLiteralDiagnostic(overlay,hardware,mapping).run()
            self.assertEqual(result['instructions'],14)
            self.assertEqual([c['passed'] for c in result['comparisons']],[True,True])
            self.assertEqual(result['comparisons'][1]['received'],'55555555')
            trace = hardware.microinstruction_trace()
            self.assertEqual([r['address'] for r in trace],list(range(0x1800,0x1804)))
            records = result['dcs_loads'][0]['records']
            self.assertEqual([r['word'] for r in trace],
                             [f'{unscramble(int.from_bytes(bytes.fromhex(r)[:10],"little"),mapping):020x}'
                              for r in records])
            before = hardware.observe_step()
            hardware.write(0xf805,0) # advance reference oscillator while HALT remains selected
            after = hardware.observe_step()
            self.assertEqual(after['b_edges'],before['b_edges'])
            self.assertEqual(after['m_edges'],before['m_edges'])
            self.assertEqual(hardware.read(0xf830),0x55)
