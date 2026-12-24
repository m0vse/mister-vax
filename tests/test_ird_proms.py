"""Recovery scope and ROM revision checks for the native decode subset."""
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'scripts'))
from ird_proms import install,pins,validate_control_store,catalog,recovered_entries


class DecodeRecoveryTest(unittest.TestCase):
    def test_only_documented_entries_change(self):
        with tempfile.TemporaryDirectory() as temporary:
            target=Path(temporary);(target/'rom').mkdir()
            originals={}
            for part in ('hi','mid','lo'):
                name='nm_irdx_'+part+'.hex'
                shutil.copy2(ROOT/'comet-rtl/rom'/name,target/'rom'/name)
                originals[name]=(target/'rom'/name).read_text().split()
            report=install(target)
            indices={int(row['index'],16) for row in report['entries']}
            self.assertEqual(len(indices),1160)
            self.assertEqual({i>>3 for i in indices},{int(r['opcode'],16) for r in catalog()['instructions']})
            for name,before in originals.items():
                after=(target/'rom'/name).read_text().split()
                self.assertEqual(len(after),2048)
                self.assertTrue(all(a==b for i,(a,b) in enumerate(zip(before,after)) if i not in indices))
            # Independent DPM18 pin values for the listing's MOV-register
            # entry 00F1 and INC entry 0243.
            self.assertEqual(pins(0xf1,0),(9,1,12))
            self.assertEqual(pins(0x243,1),(12,7,9))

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
