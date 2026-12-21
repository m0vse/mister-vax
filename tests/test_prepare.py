"""Check four-state literal preservation across the actual upstream source."""
import re
import sys
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'scripts'))
from prepare import ROOT, normalize_literals, recovered_definitions

LITERAL = re.compile(r"(\d+)'([bBhH])([0-9a-fA-F_xXzZ?]+)")
def bits(match):
    width,radix,digits = int(match[1]),match[2].lower(),match[3].replace('_','').lower()
    result=''
    for digit in digits:
        size=1 if radix=='b' else 4
        result += digit.replace('?','z')*size if digit in 'xz?' else format(int(digit,16), f'0{size}b')
    extension = result[0] if result[0] in 'xz' else '0'
    return (extension*width+result)[-width:]

class PrepareTest(unittest.TestCase):
    def test_four_state_values_preserved(self):
        samples = ["8'b000_x", "8'h0z", "8'b___01_01", "2'b__00", "5'b__z", "4'h0000"]
        samples += [p.read_text() for p in (ROOT/'comet-rtl/src').rglob('*.v')]
        for text in samples:
            before=list(LITERAL.finditer(text));after=list(LITERAL.finditer(normalize_literals(text)))
            self.assertEqual(len(before),len(after))
            for a,b in zip(before,after):
                self.assertEqual(bits(a),bits(b),(a[0],b[0]))
    def test_recovered_encoding_ranges(self):
        definitions=recovered_definitions()
        self.assertIn("`define UC_MSRC_TEMP_R_P1 5'h11",definitions)
        self.assertIn("`define UC_MSRC_XB_PC_PC_I 5'h17",definitions)
        self.assertIn("`define UC_RSRC_ZERO_CLRRBSP 6'h37",definitions)
        self.assertEqual(definitions.count('`define'),19)

if __name__=='__main__': unittest.main()
