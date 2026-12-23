import unittest
from scripts.terminal_font import compact_font


class CompactTerminalFontTest(unittest.TestCase):
    def test_printable_ascii_and_baseline(self):
        font=compact_font()
        self.assertEqual(len(font),1024)
        self.assertTrue(all(row<8 for row in font))
        self.assertEqual(font[32*8:33*8],bytes(8))
        self.assertEqual(list(font[65*8:66*8]),[2,5,7,5,5,0,0,0])
        self.assertNotEqual(font[65*8:66*8],font[97*8:98*8])
        for code in range(33,127):
            self.assertTrue(any(font[code*8:(code+1)*8]),chr(code))
