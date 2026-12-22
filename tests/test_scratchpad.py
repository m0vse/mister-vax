"""Original 00A execution and real scratchpad write/read boundary regressions."""
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from scripts.run_clock_diagnostic import compile_clock_bridge,original_test
from scripts.run_wbus_diagnostic import original_file
from tools.microcode.dcs import monitor_bit_map,unscramble
from tools.microcode.execute import ScratchpadOperationalDiagnostic,DiagnosticFailure
from tools.microcode.rdm import RtlRdm

TAPE=ROOT/'downloads/tu58/BE-S029O-DE.TAP'


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp') and TAPE.exists(),
                     'Icarus and original tape required')
class ScratchpadTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder=tempfile.TemporaryDirectory()
        cls.path=Path(cls.folder.name)
        cls.executable,cls.rtl=compile_clock_bridge(cls.path)
        cls.mapping,_=monitor_bit_map(original_file('ECKAA.EXE'))
        _,cls.overlay=original_test(10)

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def test_original_words_write_real_rtmp0_and_read_it_on_rbus(self):
        with RtlRdm(self.executable,self.path/'scratchpad.log',cwd=self.rtl) as hardware:
            result=ScratchpadOperationalDiagnostic(self.overlay,hardware,self.mapping).run()
            state=hardware.scratchpad_state()
            self.assertEqual(result['instructions'],12)
            self.assertEqual(result['comparisons'][0]['received'],'33333333')
            self.assertEqual(state,{'write_count':1,'rtmp0':0x33333333,'wd':0x33333333,
                'holding':0x33333333,'write_address':0,'write_enables':0,'write_data':0x33333333})
            trace=hardware.microinstruction_trace()
            self.assertEqual([row['address'] for row in trace],list(range(0x1800,0x1804)))
            start=self.overlay.stream_offset+0x37
            records=[self.overlay.data[start+i*11:start+(i+1)*11] for i in range(4)]
            self.assertEqual(result['dcs_loads'][0]['records'],[r.hex() for r in records])
            self.assertEqual([r['word'] for r in trace],
                [f'{unscramble(int.from_bytes(r[:10],"little"),self.mapping):020x}' for r in records])
            self.assertEqual(hardware.opcode_state()['rbus_l'],0xcccccccc)
            self.assertEqual(hardware.opcode_state()['wbus'],0x33333333)
            self.assertEqual(result['micro_execution'][-1]['trace_address'],0x1803)
        # DPM17 receives DINH from MIC07; neither boundary may declare an output.
        for name in ('dpath.v','msid.v'):
            text=(self.rtl/'src/dpm'/name).read_text()
            self.assertRegex(text,r'input\s+gen_dest_inh_l,')
        self.assertNotRegex((self.path/'compile.log').read_text(),r'gen_dest_inh_l.*coerced to inout')

    def test_wd_drive_fault_is_stored_in_sram_before_original_comparison(self):
        with RtlRdm(self.executable,self.path/'wd-fault.log',cwd=self.rtl) as hardware:
            hardware.command(21,2,1) # 33333333 -> 33333337 before actual RAM write
            diagnostic=ScratchpadOperationalDiagnostic(self.overlay,hardware,self.mapping)
            with self.assertRaises(DiagnosticFailure):
                diagnostic.run()
            state=hardware.scratchpad_state()
            self.assertEqual(state['rtmp0'],0x33333337)
            self.assertEqual(state['holding'],0x33333337)
            self.assertEqual(state['wd'],0x33333333)
            self.assertEqual(diagnostic.pending_failure['received'],'37333333')

    def test_destination_inhibit_and_missing_mic_boundary_prevent_write(self):
        for fault in (13,14):
            with self.subTest(fault=fault), RtlRdm(self.executable,self.path/'inhibit.log',cwd=self.rtl) as hardware:
                hardware.command(4,fault)
                diagnostic=ScratchpadOperationalDiagnostic(self.overlay,hardware,self.mapping)
                with self.assertRaises(DiagnosticFailure):
                    diagnostic.run()
                self.assertEqual(diagnostic.pending_failure['received'],'00000000')
                # No valid write snapshot exists; inspect only storage and count.
                fields=hardware.exchange(20).split()
                self.assertEqual(fields[1],'00000000')
                self.assertEqual(fields[4],'0')
