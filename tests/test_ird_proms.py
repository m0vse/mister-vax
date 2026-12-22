"""Recovery scope and ROM revision checks for the native decode subset."""
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'scripts'))
from ird_proms import install,pins,validate_control_store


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
            self.assertEqual(len(indices),48)
            self.assertEqual({i>>3 for i in indices},{0x90,0xb0,0xd0,0x96,0xb6,0xd6})
            for name,before in originals.items():
                after=(target/'rom'/name).read_text().split()
                self.assertEqual(len(after),2048)
                self.assertTrue(all(a==b for i,(a,b) in enumerate(zip(before,after)) if i not in indices))
            # Independent DPM18 pin values for the listing's MOV-register
            # entry 00F1 and INC entry 0243.
            self.assertEqual(pins(0xf1,0),(9,1,12))
            self.assertEqual(pins(0x243,1),(12,7,9))

    def test_rejects_a_control_store_with_different_target_words(self):
        words=[0]*6144
        with self.assertRaisesRegex(ValueError,'revision mismatch'):validate_control_store(words)


if __name__=='__main__':unittest.main()
