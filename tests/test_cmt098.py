import contextlib
import io
import unittest

from tools.cmt098 import parse, recover


class ListingTest(unittest.TestCase):
    def test_word_and_page(self):
        self.assertEqual(parse("123 U 17FF, 0800,0000,0000,0000,0000,0"),
                         (123, 6143, 1 << 79))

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
