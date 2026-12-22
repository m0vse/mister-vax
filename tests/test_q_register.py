"""Original 00C nested loops, actual Q storage/read paths and fault regressions."""
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from scripts.run_clock_diagnostic import compile_clock_bridge,original_test
from scripts.run_wbus_diagnostic import original_file
from scripts.run_q_diagnostic import Q_OPCODES
from tools.microcode.dcs import monitor_bit_map,unscramble
from tools.microcode.execute import QRegisterDiagnostic,DiagnosticFailure,PATTERNS
from tools.microcode.rdm import RtlRdm
from tools.microcode.recover import parity

TAPE=ROOT/'downloads/tu58/BE-S029O-DE.TAP'


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp') and TAPE.exists(),
                     'Icarus and original tape required')
class QRegisterTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder=tempfile.TemporaryDirectory()
        cls.path=Path(cls.folder.name)
        cls.executable,cls.rtl=compile_clock_bridge(cls.path)
        cls.mapping,_=monitor_bit_map(original_file('ECKAA.EXE'))
        _,cls.overlay=original_test(12)

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def test_original_six_patterns_three_opcodes_and_ninety_executed_words(self):
        with RtlRdm(self.executable,self.path/'q.log',cwd=self.rtl) as hardware:
            result=QRegisterDiagnostic(self.overlay,hardware,self.mapping).run()
            trace=hardware.microinstruction_trace()
        self.assertEqual(result['instructions'],168)
        self.assertEqual(len(result['comparisons']),18)
        self.assertEqual([r['address'] for r in trace],list(range(0x1800,0x1805))*18)
        start=self.overlay.stream_offset+0x5b
        original=[self.overlay.data[start+i*11:start+(i+1)*11] for i in range(5)]
        for i,row in enumerate(result['pattern_cycles']):
            with self.subTest(iteration=i):
                pattern=PATTERNS[i//3];opcode=Q_OPCODES[i%3]
                self.assertEqual((row['iteration'],row['opcode_iteration']),(i//3,i%3))
                self.assertEqual(row['q_register'],pattern)
                self.assertEqual(row['holding'],pattern)
                self.assertEqual(row['trace_address'],0x1804)
                self.assertEqual(row['decode']['alpctl'],opcode)
                self.assertEqual(row['decode']['alp_opcode'],opcode)
                self.assertEqual(row['decode']['wbus'],pattern)
                loaded=[bytes.fromhex(r) for r in result['dcs_loads'][i]['records']]
                for j in (0,2,4):self.assertEqual(loaded[j],original[j])
                for j,mask in [(1,((1<<32)-1)<<31),(3,0x3ff<<48)]:
                    old=unscramble(int.from_bytes(original[j][:10],'little'),self.mapping)
                    new=unscramble(int.from_bytes(loaded[j][:10],'little'),self.mapping)
                    self.assertEqual(new&~(mask|(3<<78)),old&~(mask|(3<<78)))
                    self.assertEqual(parity(new),[0,1])
                    self.assertEqual(loaded[j][10],original[j][10])
                self.assertEqual([r['word'] for r in trace[i*5:i*5+5]],
                    [f'{unscramble(int.from_bytes(r[:10],"little"),self.mapping):020x}' for r in loaded])

    def test_q_storage_bit_fault_passes_three_reads_then_fails_next_pattern(self):
        with RtlRdm(self.executable,self.path/'q-bit.log',cwd=self.rtl) as hardware:
            hardware.command(27,2,0)
            diagnostic=QRegisterDiagnostic(self.overlay,hardware,self.mapping)
            with self.assertRaises(DiagnosticFailure):diagnostic.run()
            self.assertEqual(len(diagnostic.comparisons),4)
            self.assertTrue(all(r['passed'] for r in diagnostic.comparisons[:3]))
            self.assertEqual(diagnostic.pending_failure['expected'],'55555555')
            self.assertEqual(diagnostic.pending_failure['received'],'51555555')
            self.assertEqual(diagnostic.pattern_cycles[-1]['q_register'],0x55555551)
            self.assertEqual(diagnostic.pattern_cycles[-1]['literal_register_l'],0xaaaaaaaa)

    def test_disabled_q_write_and_output_are_detected_by_original_comparison(self):
        for fault,received,qvalue in [(0,'00000000',0),(1,'ffffffff',0xaaaaaaaa)]:
            with self.subTest(fault=fault), RtlRdm(self.executable,self.path/'q-control.log',cwd=self.rtl) as hardware:
                hardware.command(26,fault)
                diagnostic=QRegisterDiagnostic(self.overlay,hardware,self.mapping)
                with self.assertRaises(DiagnosticFailure):diagnostic.run()
                self.assertEqual(diagnostic.pending_failure['received'],received)
                self.assertEqual(diagnostic.pattern_cycles[-1]['q_register'],qvalue)
                self.assertEqual(diagnostic.pattern_cycles[-1]['literal_register_l'],0x55555555)
