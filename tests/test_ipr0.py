"""Original 00B execution, bank isolation and data-path fault regressions."""
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from scripts.run_clock_diagnostic import compile_clock_bridge,original_test
from scripts.run_wbus_diagnostic import original_file
from scripts.run_scratchpad_diagnostic import check_ipr0_storage
from tools.microcode.dcs import monitor_bit_map,unscramble
from tools.microcode.execute import Ipr0OperationalDiagnostic,DiagnosticFailure
from tools.microcode.rdm import RtlRdm

TAPE=ROOT/'downloads/tu58/BE-S029O-DE.TAP'


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp') and TAPE.exists(),
                     'Icarus and original tape required')
class Ipr0Test(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder=tempfile.TemporaryDirectory()
        cls.path=Path(cls.folder.name)
        cls.executable,cls.rtl=compile_clock_bridge(cls.path)
        cls.mapping,_=monitor_bit_map(original_file('ECKAA.EXE'))
        _,cls.overlay=original_test(11)

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def test_original_words_write_and_read_ipr0_without_writing_other_banks(self):
        with RtlRdm(self.executable,self.path/'ipr0.log',cwd=self.rtl) as hardware:
            result=Ipr0OperationalDiagnostic(self.overlay,hardware,self.mapping).run()
            state=hardware.ipr0_state()
            check_ipr0_storage(state)
            self.assertEqual(result['instructions'],12)
            self.assertEqual(result['comparisons'][0]['received'],'33333333')
            self.assertEqual([state[k] for k in ('ipr_writes','rtmp_writes','gpr_writes','mtmp_writes')],[1,0,0,0])
            trace=hardware.microinstruction_trace()
            self.assertEqual([r['address'] for r in trace],list(range(0x1800,0x1804)))
            start=self.overlay.stream_offset+0x36
            records=[self.overlay.data[start+i*11:start+(i+1)*11] for i in range(4)]
            self.assertEqual(result['dcs_loads'][0]['records'],[r.hex() for r in records])
            self.assertEqual([r['word'] for r in trace],
                [f'{unscramble(int.from_bytes(r[:10],"little"),self.mapping):020x}' for r in records])
            self.assertEqual(hardware.opcode_state()['rbus_l'],0xcccccccc)
            self.assertEqual(hardware.opcode_state()['wbus'],0x33333333)
            self.assertEqual(result['micro_execution'][-1]['trace_address'],0x1803)

    def test_wd_fault_is_stored_in_ipr0_and_detected_by_original_comparison(self):
        with RtlRdm(self.executable,self.path/'wd-fault.log',cwd=self.rtl) as hardware:
            hardware.command(21,2,1)
            diagnostic=Ipr0OperationalDiagnostic(self.overlay,hardware,self.mapping)
            with self.assertRaises(DiagnosticFailure):
                diagnostic.run()
            check_ipr0_storage(hardware.ipr0_state(),0x33333337)
            self.assertEqual(diagnostic.pending_failure['received'],'37333333')

    def test_extra_selected_gpr_bank_is_rejected_even_when_tape_comparison_passes(self):
        with RtlRdm(self.executable,self.path/'bank-fault.log',cwd=self.rtl) as hardware:
            hardware.command(24,1) # force GPR selected alongside IPR
            result=Ipr0OperationalDiagnostic(self.overlay,hardware,self.mapping).run()
            self.assertTrue(result['comparisons'][0]['passed'])
            state=hardware.ipr0_state()
            self.assertEqual(state['gpr0'],0x33333333)
            self.assertEqual(state['gpr_writes'],1)
            with self.assertRaisesRegex(RuntimeError,'bank isolation'):
                check_ipr0_storage(state)
