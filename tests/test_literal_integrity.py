"""Original test 008, long-literal field encoding, and real latch-retention fault."""
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from scripts.run_clock_diagnostic import compile_clock_bridge,original_test
from scripts.run_wbus_diagnostic import original_file
from scripts.run_literal_integrity_diagnostic import HoldAfterFirstLiteral, check_storage_fault
from tools.microcode.dcs import monitor_bit_map,insert_long_literal,unscramble
from tools.microcode.execute import LongLiteralIntegrityDiagnostic,DiagnosticFailure,PATTERNS
from tools.microcode.rdm import RtlRdm
from tools.microcode.recover import parity

TAPE=ROOT/'downloads/tu58/BE-S029O-DE.TAP'

@unittest.skipUnless(TAPE.exists(),'Tape required')
class LiteralFieldTest(unittest.TestCase):
    def test_field_insertion_preserves_controls_and_updates_parity(self):
        mapping,_=monitor_bit_map(original_file('ECKAA.EXE'))
        _,overlay=original_test(8)
        position=overlay.stream_offset+0x4c
        template=overlay.data[position:position+10]
        original=unscramble(int.from_bytes(template,'little'),mapping)
        modified_bits=(((1<<32)-1)<<31) | (3<<78)
        for pattern in (*PATTERNS,0,0xffffffff,0x12345678):
            encoded=insert_long_literal(template,pattern,mapping)
            word=unscramble(int.from_bytes(encoded,'little'),mapping)
            self.assertEqual((word>>31)&0xffffffff,pattern^0xffffffff)
            self.assertEqual(word&~modified_bits,original&~modified_bits)
            self.assertEqual(parity(word),[0,1])


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp') and TAPE.exists(),
                     'Icarus and original tape required')
class LiteralIntegrityTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder=tempfile.TemporaryDirectory()
        cls.path=Path(cls.folder.name)
        cls.executable,cls.rtl=compile_clock_bridge(cls.path)
        cls.mapping,_=monitor_bit_map(original_file('ECKAA.EXE'))
        _,cls.overlay=original_test(8)

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def test_six_patterns_execute_twenty_four_microinstructions(self):
        with RtlRdm(self.executable,self.path/'integrity.log',cwd=self.rtl) as hardware:
            result=LongLiteralIntegrityDiagnostic(self.overlay,hardware,self.mapping).run()
            self.assertEqual(result['instructions'],54)
            self.assertEqual(len(result['comparisons']),6)
            self.assertEqual(len(result['dcs_loads']),6)
            self.assertEqual([c['received'] for c in result['comparisons']],
                             [p.to_bytes(4,'little').hex() for p in PATTERNS])
            self.assertEqual([r['literal_register_l'] for r in result['pattern_cycles']],
                             [p^0xffffffff for p in PATTERNS])
            self.assertEqual([r['trace_address'] for r in result['pattern_cycles']],[0x1803]*6)
            self.assertEqual([r['address'] for r in hardware.microinstruction_trace()],
                             list(range(0x1800,0x1804))*6)

    def test_latch_must_update_between_patterns(self):
        with HoldAfterFirstLiteral(self.executable,self.path/'retention.log',cwd=self.rtl) as hardware:
            diagnostic=LongLiteralIntegrityDiagnostic(self.overlay,hardware,self.mapping)
            with self.assertRaises(DiagnosticFailure):
                diagnostic.run()
            self.assertEqual(len(diagnostic.comparisons),2)
            self.assertTrue(diagnostic.comparisons[0]['passed'])
            self.assertEqual(diagnostic.pending_failure['expected'],'55555555')
            self.assertEqual(diagnostic.pending_failure['received'],'aaaaaaaa')

    def test_storage_bit_two_reaches_wh_as_a_known_bit_error(self):
        executable,rtl=compile_clock_bridge(self.path,literal_faults=True)
        for value,expected,received in [(0,0xaaaaaaaa,0xaaaaaaae),
                                        (1,0x55555555,0x55555551)]:
            with self.subTest(value=value), RtlRdm(executable,self.path/'storage.log',cwd=rtl) as hardware:
                hardware.command(17,2,value)
                diagnostic=LongLiteralIntegrityDiagnostic(self.overlay,hardware,self.mapping)
                with self.assertRaises(DiagnosticFailure):
                    diagnostic.run()
                snapshot=check_storage_fault(diagnostic,2,value)
                self.assertEqual(snapshot['pattern'],expected)
                self.assertEqual(snapshot['holding'],received)
                self.assertEqual(len(diagnostic.comparisons),1 if value==0 else 2)
