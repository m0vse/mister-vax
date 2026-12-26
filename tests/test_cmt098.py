import contextlib
import io
import unittest

from tools.cmt098 import parse, recover


class ListingTest(unittest.TestCase):
    def test_word_and_page(self):
        self.assertEqual(parse("123 U 17FF, 0800,0000,0000,0000,0000,0"),
                         (123, 6143, 1 << 79))

    def test_forced_parity(self):
        row = "1 U 17FD,0400,0000,0000,0000,0000,0"
        mark = " # PAR1/1,PAR2/0"
        self.assertEqual(parse(row + mark)[2], 1 << 78)
        for bad in (row, row.replace("17FD", "17FE") + mark,
                    row.replace("0400", "0800") + mark, row[:-1] + "1" + mark):
            with self.assertRaises(ValueError):
                parse(bad)

    def test_parity_preserving_scan_errors(self):
        for row, expected in (
            ("643 U 1074,0880,7000,1031,8047,0107,B", "107B"),
            ("793 U 13C3,0085,23B7,0B0C,18E7,0108,A", "IP.TS"),
        ):
            bad = row[:-1] + "8" if expected == "107B" else row.replace("0B0C", "080C")
            parse(bad)  # Parity alone accepts both readings.
            with contextlib.redirect_stdout(io.StringIO()):
                recover([row], False, board=True)
                with self.assertRaisesRegex(ValueError, expected):
                    recover([bad], False, board=True)

    def test_reject_bad_input(self):
        good = "1 U 0000, 0800,0000,0000,0000,0000,0"
        for lines in ([good, good], [good.replace("0800", "1800")],
                      [good.replace("U 0000", "U 1800")],
                      [good[:-1] + "O"], [good[:-1] + "1"],
                      [good.replace("0800", "0C00")], []):
            output = io.StringIO()
            with contextlib.redirect_stdout(output), self.assertRaises(ValueError):
                recover(lines, False)
            self.assertEqual(output.getvalue(), "")


if __name__ == "__main__":
    unittest.main()
