"""Recovery scope and ROM revision checks for the native decode subset."""
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'scripts'))
from ird_proms import install,pins,ird1_pins,validate_control_store,recovered_entries,complete_entries,diagnostic_catalog


class DecodeRecoveryTest(unittest.TestCase):
    def test_complete_native_prom_images(self):
        with tempfile.TemporaryDirectory() as temporary:
            target=Path(temporary);(target/'rom').mkdir()
            for kind,parts in [('nm_ird1',('hi','lo')),('nm_irdx',('hi','mid','lo')),('cm_ird',('hi','mid','lo'))]:
                for part in parts:
                    name=f'{kind}_{part}.hex'
                    shutil.copy2(ROOT/'comet-rtl/rom'/name,target/'rom'/name)
            report=install(target)
            self.assertEqual((report['ird1_entries'],report['irdx_entries']),(1024,2048))
            self.assertEqual(report['cmt098_crosschecked_entries'],1160)
            self.assertEqual(report['compatibility_decode']['entries'],689)
            for kind,parts,pack in [('ird1',('hi','lo'),ird1_pins),('irdx',('hi','mid','lo'),pins)]:
                tables=[[int(v,16) for v in (target/'rom'/f'nm_{kind}_{part}.hex').read_text().split()] for part in parts]
                for index,address,inhibit in complete_entries(kind):
                    self.assertEqual(tuple(t[index] for t in tables),pack(address,inhibit))
            self.assertEqual(pins(0xf1,0),(9,1,12))
            self.assertEqual(pins(0x243,1),(12,7,9))
            self.assertEqual(ird1_pins(0x310,1),(12,13))

    def test_preserved_diagnostics_and_cmt098_agree(self):
        from recover_ird_diagnostics import reconstruct
        if not (ROOT/'downloads/tu58/BE-S029O-DE.TAP').exists():
            self.skipTest('Original diagnostic tape unavailable')
        self.assertEqual(reconstruct(),diagnostic_catalog())

    def test_documented_paths_and_fpa_polarity(self):
        entries={i:(a,inh) for i,a,inh,_ in recovered_entries()}
        # Independent transcription of CMT098 pp.245–247,251,253.
        for op in (0x80,0xa0,0xc0):
            self.assertEqual(entries[op*8+3],(0x237,0))
            self.assertEqual(entries[op*8+2],(0x110,0))
            self.assertEqual(entries[op*8+6],(0x23d,1))
        self.assertEqual(entries[0xc1*8+7],(0x23d,0))
        self.assertEqual(entries[0xc1*8+6],(0x4f,0))
        self.assertEqual(entries[0xc4*8+6],(0x297,1))
        self.assertEqual(entries[0xc4*8+4],(0x2a7,1))
        self.assertEqual(entries[0x7a*8+6],(0x4,1))
        self.assertEqual(entries[0x7a*8+4],(0x18,1))
        # MPRCHM.MIC p.884; IRD counter 1 dispatches MTPR, and MFPR
        # selects the documented FPA entry only when FPA ENABLED L is low.
        self.assertEqual(entries[0xda*8+3],(0x100,0))
        self.assertEqual(entries[0xda*8+7],(0x390,1))
        self.assertEqual(entries[0xdb*8+3],(0x398,1))
        self.assertEqual(entries[0xdb*8+1],(0x3c5,1))
        self.assertEqual(entries[0xbc*8+7],(0x3f8,1))
        # CONTRL.MIC pp.478–479, bit-branch operand dispatch.
        for opcode, memory in [(0xe0,0xbf),(0xe1,0xbf),(0xe2,0xdf),(0xe3,0xdf),
                               (0xe4,0xdf),(0xe5,0xdf),(0xe6,0xff),(0xe7,0xff)]:
            self.assertEqual(entries[opcode*8+3],(0x397,0))
            self.assertEqual(entries[opcode*8+2],(memory,0))
            self.assertEqual(entries[opcode*8+6],(0x287,1))
        self.assertEqual(entries[0xe8*8+3],(0x39d,1))
        self.assertEqual(entries[0xe9*8+2],(0x39e,1))
        self.assertEqual(entries[0xf5*8+3],(0x3a2,1))
        self.assertEqual(entries[0x9d*8+6],(0x28f,0))
        self.assertEqual(entries[0xf3*8+2],(0x110,0))
        self.assertEqual(entries[0xcf*8+7],(0x3a3,0))
        self.assertEqual(entries[0x17*8+2],(0x396,1))
        for opcode in (0xfa,0xfb):
            self.assertEqual(entries[opcode*8+3],(0x120,0))
            self.assertEqual(entries[opcode*8+6],(0x3a5,1))

    def test_rejects_a_control_store_with_different_target_words(self):
        words=[0]*6144
        with self.assertRaisesRegex(ValueError,'revision mismatch'):validate_control_store(words)


if __name__=='__main__':unittest.main()
