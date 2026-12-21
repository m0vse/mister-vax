"""Original diagnostic 009: field insertion, actual decode and negative path."""
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from scripts.run_clock_diagnostic import compile_clock_bridge, original_test
from scripts.run_wbus_diagnostic import original_file
from scripts.run_opcode_diagnostic import RBUS_OPCODES, SubstituteOpcode
from tools.microcode.dcs import monitor_bit_map, unscramble
from tools.microcode.execute import OpcodeDecodeDiagnostic, DiagnosticFailure
from tools.microcode.rdm import RtlRdm
from tools.microcode.recover import parity

TAPE=ROOT/'downloads/tu58/BE-S029O-DE.TAP'


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp') and TAPE.exists(),
                     'Icarus and original tape required')
class OpcodeDecodeTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder=tempfile.TemporaryDirectory()
        cls.path=Path(cls.folder.name)
        cls.executable,cls.rtl=compile_clock_bridge(cls.path)
        cls.mapping,_=monitor_bit_map(original_file('ECKAA.EXE'))
        _,cls.overlay=original_test(9)

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def test_original_six_opcodes_field_preservation_parity_and_actual_decode(self):
        with RtlRdm(self.executable,self.path/'decode.log',cwd=self.rtl) as hardware:
            result=OpcodeDecodeDiagnostic(self.overlay,hardware,self.mapping).run()
            trace=hardware.microinstruction_trace()
        self.assertEqual(result['instructions'],54)
        self.assertEqual([r['received'] for r in result['comparisons']],['aaaaaaaa']*6)
        self.assertEqual([r['address'] for r in trace],list(range(0x1800,0x1804))*6)
        self.assertEqual([(int(r['word'],16)>>48)&0x3ff for r in trace[2::4]],list(RBUS_OPCODES))
        source=self.overlay.data
        start=self.overlay.stream_offset+0x49 # original LOAD_DCS source
        records=[source[start+i*11:start+(i+1)*11] for i in range(4)]
        original=unscramble(int.from_bytes(records[2][:10],'little'),self.mapping)
        changed=(0x3ff<<48)|(3<<78)
        for i,opcode in enumerate(RBUS_OPCODES):
            with self.subTest(opcode=hex(opcode)):
                loaded=[bytes.fromhex(r) for r in result['dcs_loads'][i]['records']]
                for word in (0,1,3):
                    self.assertEqual(loaded[word],records[word])
                self.assertEqual(loaded[2][10],records[2][10])
                modified=unscramble(int.from_bytes(loaded[2][:10],'little'),self.mapping)
                self.assertEqual(modified&~changed,original&~changed)
                self.assertEqual((modified>>48)&0x3ff,opcode)
                self.assertEqual(parity(modified),[0,1])
                cycle=result['opcode_cycles'][i]
                self.assertEqual(cycle['decode'],{'capture_count':i+1,'alpctl':opcode,
                    'alp_opcode':opcode,'rbus_l':0x55555555,'wbus':0xaaaaaaaa})
                self.assertEqual(cycle['holding'],0xaaaaaaaa)
                self.assertEqual(cycle['trace_address'],0x1803)
                self.assertEqual(cycle['stopped'],1)

    def test_wrong_final_opcode_passes_first_five_then_fails_original_comparison(self):
        with RtlRdm(self.executable,self.path/'wrong-opcode.log',cwd=self.rtl) as hardware:
            diagnostic=SubstituteOpcode(self.overlay,hardware,self.mapping)
            diagnostic.faulty_iteration=5
            with self.assertRaises(DiagnosticFailure):
                diagnostic.run()
            self.assertEqual(len(diagnostic.comparisons),6)
            self.assertTrue(all(c['passed'] for c in diagnostic.comparisons[:5]))
            self.assertEqual(diagnostic.pending_failure['expected'],'aaaaaaaa')
            self.assertEqual(diagnostic.pending_failure['received'],'ffffffff')
            self.assertEqual(diagnostic.opcode_cycles[-1]['decode']['alpctl'],0x364)
            self.assertEqual(diagnostic.opcode_cycles[-1]['decode']['wbus'],0xffffffff)

    def test_opcode_observation_before_capture_rejects_unknowns(self):
        with RtlRdm(self.executable,self.path/'unknown-decode.log',cwd=self.rtl) as hardware:
            hardware.initialize_clock_fixture()
            with self.assertRaisesRegex(RuntimeError,'Unknown/invalid DPM opcode capture'):
                hardware.opcode_state()
