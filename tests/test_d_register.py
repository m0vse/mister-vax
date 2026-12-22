"""Original 00D D storage, D-to-Q transfer and complete micro-word checks."""
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from scripts.run_clock_diagnostic import compile_clock_bridge,original_test
from scripts.run_wbus_diagnostic import original_file
from scripts.run_d_diagnostic import D_PATTERNS,D_OPCODES
from tools.microcode.dcs import monitor_bit_map,unscramble
from tools.microcode.execute import DRegisterDiagnostic,DiagnosticFailure
from tools.microcode.rdm import RtlRdm
from tools.microcode.recover import parity

TAPE=ROOT/'downloads/tu58/BE-S029O-DE.TAP'


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp') and TAPE.exists(),
                     'Icarus and original tape required')
class DRegisterTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder=tempfile.TemporaryDirectory()
        cls.path=Path(cls.folder.name)
        cls.executable,cls.rtl=compile_clock_bridge(cls.path)
        cls.mapping,_=monitor_bit_map(original_file('ECKAA.EXE'))
        _,cls.overlay=original_test(13)

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def test_original_three_patterns_through_d_q_and_wbus(self):
        with RtlRdm(self.executable,self.path/'d.log',cwd=self.rtl) as hardware:
            result=DRegisterDiagnostic(self.overlay,hardware,self.mapping).run()
            trace=hardware.microinstruction_trace()
        self.assertEqual(result['instructions'],30)
        self.assertEqual(len(result['comparisons']),3)
        self.assertEqual([r['address'] for r in trace],list(range(0x1800,0x1806))*3)
        start=self.overlay.stream_offset+0x40
        original=[self.overlay.data[start+i*11:start+(i+1)*11] for i in range(6)]
        for i,row in enumerate(result['pattern_cycles']):
            with self.subTest(iteration=i):
                pattern=D_PATTERNS[i]
                self.assertEqual(row['d_register'],pattern)
                self.assertEqual(row['d_storage_l'],pattern^0xffffffff)
                self.assertEqual(row['q_register'],pattern)
                self.assertEqual(row['holding'],pattern)
                self.assertEqual(row['trace_address'],0x1805)
                self.assertEqual(row['decode']['wbus'],pattern)
                self.assertEqual(tuple((int(r['word'],16)>>48)&0x3ff for r in trace[i*6+2:i*6+5]),D_OPCODES)
                loaded=[bytes.fromhex(r) for r in result['dcs_loads'][i]['records']]
                for j in (0,2,3,4,5):self.assertEqual(loaded[j],original[j])
                old=unscramble(int.from_bytes(original[1][:10],'little'),self.mapping)
                new=unscramble(int.from_bytes(loaded[1][:10],'little'),self.mapping)
                mask=(((1<<32)-1)<<31)|(3<<78)
                self.assertEqual(new&~mask,old&~mask)
                self.assertEqual(parity(new),[0,1])
                self.assertEqual(loaded[1][10],original[1][10])
                self.assertEqual([r['word'] for r in trace[i*6:i*6+6]],
                    [f'{unscramble(int.from_bytes(r[:10],"little"),self.mapping):020x}' for r in loaded])

    def test_active_low_d_storage_fault_reaches_q_and_original_comparison(self):
        for value,received,count in [(0,0xaaaaaaae,1),(1,0x55555551,2)]:
            with self.subTest(value=value), RtlRdm(self.executable,self.path/'d-bit.log',cwd=self.rtl) as hardware:
                hardware.command(30,2,value)
                diagnostic=DRegisterDiagnostic(self.overlay,hardware,self.mapping)
                with self.assertRaises(DiagnosticFailure):diagnostic.run()
                self.assertEqual(len(diagnostic.comparisons),count)
                self.assertTrue(all(r['passed'] for r in diagnostic.comparisons[:-1]))
                self.assertEqual(diagnostic.pending_failure['received'],received.to_bytes(4,'little').hex())
                row=diagnostic.pattern_cycles[-1]
                self.assertEqual(row['d_register'],received)
                self.assertEqual(row['d_storage_l'],received^0xffffffff)
                self.assertEqual(row['q_register'],received)
                self.assertEqual(row['literal_register_l'],row['pattern']^0xffffffff)

    def test_write_failure_and_d_to_q_failure_have_distinct_register_observations(self):
        for fault,dvalue,qvalue in [(0,0xffffffff,0xffffffff),(1,0xaaaaaaaa,0)]:
            with self.subTest(fault=fault), RtlRdm(self.executable,self.path/'d-control.log',cwd=self.rtl) as hardware:
                hardware.command(29,fault)
                diagnostic=DRegisterDiagnostic(self.overlay,hardware,self.mapping)
                with self.assertRaises(DiagnosticFailure):diagnostic.run()
                row=diagnostic.pattern_cycles[-1]
                self.assertEqual(row['d_register'],dvalue)
                self.assertEqual(row['q_register'],qvalue)
                self.assertEqual(row['literal_register_l'],0x55555555)
                self.assertEqual(diagnostic.pending_failure['received'],qvalue.to_bytes(4,'little').hex())
