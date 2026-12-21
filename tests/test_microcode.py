"""Firmware transcription, error detection and real-media extraction checks."""
import json
from pathlib import Path
import sys
import unittest
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from tools.microcode.recover import parse_line,parity
from tools.microcode.media import ods_file,pcs_image,rt11_files,sha256

class MicrocodeTest(unittest.TestCase):
    def test_reviewed_fragment(self):
        source=json.loads((ROOT/'firmware/microverify-bus-fragment.json').read_text())
        for address,value in source['words81'].items():
            w=int(value,16)
            self.assertLess(w,1<<80)
            self.assertEqual(parity(w),[0,1],address)
            # Both physical parity groups must detect every single bit error.
            for bit in range(80):self.assertNotEqual(parity(w^(1<<bit)),[0,1])
        self.assertEqual(int(source['words81']['179d'],16)&0x3fff,0x179e)
        self.assertEqual(int(source['words81']['164c'],16)&0x3fff,0x03ef)
        self.assertEqual(int(source['words81']['165c'],16)&0x3fff,0x03ef)
    def test_patch_bit_is_separate_from_data_parity(self):
        w=int('0d86bdb7003030470179e',16)
        self.assertEqual(parity(w),parity(w^(1<<80)))
        record=parse_line('U 179D, 1D86,BDB7,0030,3047,0179,E')
        self.assertEqual(record['patch'],1)
        self.assertEqual(record['word81'],'1d86bdb7003030470179e')
    def test_ocr_substitutions_are_not_certification(self):
        record=parse_line('U 179D, 0D86,BDB7,0O30,3047,0179,E')
        self.assertTrue(record['substituted'])
        self.assertEqual(record['parity'],[0,1])
        self.assertIsNone(parse_line('U 179D, unreadable'))

@unittest.skipUnless((ROOT/'downloads/tu58/BE-T538D-DE.TAP').exists(),'Source media not fetched; firmware CI job fetches and tests it')
class MediaTest(unittest.TestCase):
    def setUp(self):
        self.image=(ROOT/'downloads/tu58/BE-T538D-DE.TAP').read_bytes()
    def test_original_pcs_payload(self):
        data,meta=ods_file(self.image,'PCS750.BIN')
        self.assertEqual(meta['header_lbn'],18)
        self.assertEqual(meta['extents'],[{'lbn':41,'blocks':22}])
        self.assertEqual(sha256(data),'25aa985e6c7c68dddbe03a1179c9f3033cd6fcd298ea9c34e24f76c7e1be0542')
        words,report=pcs_image(data)
        self.assertEqual(report['parity_checked_words'],1024)
        self.assertEqual(len(report['bitmap_zero_addresses']),10)
        bad=bytearray(data);bad[1024]^=1
        with self.assertRaisesRegex(ValueError,'parity'):pcs_image(bad)
    def test_damaged_header_not_accepted(self):
        bad=bytearray(self.image);bad[18*512+200]^=1
        with self.assertRaisesRegex(ValueError,'checksummed'):ods_file(bad,'PCS750.BIN')
    def test_microdiagnostic_catalogs(self):
        for media,target in [('BE-S029O-DE','ECKAB.EXE'),('BE-S030M-DE','ECKAC.EXE')]:
            files=rt11_files((ROOT/'downloads/tu58'/(media+'.TAP')).read_bytes())
            names={m['name'] for _,m in files}
            self.assertIn('ECKAA.EXE',names)
            self.assertIn(target,names)
            self.assertTrue(all(m['bytes']==m['blocks']*512 for _,m in files))

if __name__=='__main__':unittest.main()
