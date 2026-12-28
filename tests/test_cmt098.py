import contextlib
import io
import unittest
from pathlib import Path

from tools.cmt098 import check_accs, check_queue_recovery, check_console, check_stack_probe, check_float_index, check_float_moves, check_insert, parse, recover


class ListingTest(unittest.TestCase):
    def test_cvtlp_length(self):
        with self.assertRaisesRegex(ValueError, "0D39 CVTLP"):
            recover(["725 U 0D39,0180,2C13,8A10,F847,00D6,8"], False, board=True)
        with contextlib.redirect_stdout(io.StringIO()):
            recover(["725 U 0D39,0180,2C1F,8A10,F847,00D6,8"], False, board=True)

    def test_mov_unpack(self):
        with self.assertRaisesRegex(ValueError, "0B11 MOV restart"):
            recover(["605 U 0B11,0485,A5B7,0010,C047,00BC,1"], False, board=True)
        with contextlib.redirect_stdout(io.StringIO()):
            recover(["605 U 0B11,0485,A3B7,0010,C047,00BC,1"], False, board=True)

    def test_boot_overlap(self):
        with self.assertRaisesRegex(ValueError, "overlaps CMODE at 1418"):
            recover(["0 U 1418,0880,0592,4000,04A7,0141,A"], False, board=True)

    def test_bit_write_control(self):
        for addr in range(0x72a, 0x730):
            op = "0559" if addr < 0x72e else "055B"
            prefix = ("0481,200A" if addr < 0x72c else "0081,200B")
            if addr >= 0x72e:
                prefix = "0C81,200A" if addr == 0x72e else "0881,200B"
            alu = "4120" if addr in (0x72a, 0x72b, 0x72e) else "8120"
            row = f"463 U {addr:04X},{prefix},{alu},{op},003F,9"
            wrong = row.replace(",055", ",005")
            parse(wrong)
            with self.subTest(addr=addr), contextlib.redirect_stdout(io.StringIO()):
                recover([row], False, board=True)
                with self.assertRaisesRegex(ValueError, "WDR_WB.UR"):
                    recover([wrong], False, board=True)

    def test_interrupt_rollback_address_alias(self):
        for row, reason in [
            ("944 U 177F,0880,05BE,4039,8467,00F8,0", "ACV"),
            ("944 U 0F80,0880,C592,46F0,0047,00F5,D", "rollback"),
        ]:
            parse(row)
            with self.assertRaisesRegex(ValueError, reason):
                recover([row], False, board=True)
            with contextlib.redirect_stdout(io.StringIO()):
                recover([row.replace("F8", "FB")], False, board=True)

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

    def test_queue_recovery(self):
        rows = {0x3ac: [(0, 0)]}
        for address, target in ((0xfd3, 0x1297), (0x1297, 0x1296), (0x1296, 0x1052),
                                (0x1052, 0x105b), (0x105b, 0xbfd), (0xbfd, 0x4f5a),
                                (0xbff, 0xfe2)):
            bus = {0x1296: 19, 0x1052: 27}.get(address, 7)
            rows[address] = [(0, target | bus << 20)]
        check_queue_recovery(rows)
        for address in rows.keys() - {0x3ac}:
            damaged = rows.copy()
            del damaged[address]
            with self.assertRaisesRegex(ValueError, f"{address:04X}"):
                check_queue_recovery(damaged)
        with self.assertRaisesRegex(ValueError, "1052"):
            check_queue_recovery(rows | {0x1052: [(0, 0x105b | 24 << 20)]})

    def test_stack_probe(self):
        for probe, entry in ((0xc23, 0xc4e), (0xc8a, 0xc5e)):
            word = 0xc25 | 23 << 42 | 19 << 71
            rows = {probe: [(0, 0)], entry: [(0, word)], 0xc27: [(0, 0x1686)]}
            check_stack_probe(rows)
            for damaged in (0, word ^ 1, word ^ (1 << 42), word ^ (1 << 71)):
                with self.assertRaisesRegex(ValueError, f"{entry:04X}"):
                    check_stack_probe(rows | {entry: [(0, damaged)]})
            del rows[0xc27]
            with self.assertRaisesRegex(ValueError, "0C27"):
                check_stack_probe(rows)

    def test_float_index_returns(self):
        for entry, call, finish in ((0x160, 0x4400, 1), (0x180, 0x4430, 0x4e4)):
            rows = {entry: [(0, 0)], entry+13: [(0, call)], entry+14: [(0, finish)]}
            check_float_index(rows)
            with self.assertRaisesRegex(ValueError, f"{entry+13:04X}"):
                check_float_index(rows | {entry+13: [(0, call & 0x3fff)]})
            del rows[entry+14]
            with self.assertRaisesRegex(ValueError, f"{entry+14:04X}"):
                check_float_index(rows)

    def test_normalization_position(self):
        check_float_moves({0x691: [(305, 0x2c << 58)]})
        with self.assertRaisesRegex(ValueError, "0691"):
            check_float_moves({0x691: [(305, 0x20 << 58)]})

    def test_float_memory_entries(self):
        restore = (0x3a4 << 48) | (54 << 34) | (35 << 25)
        for target, entry in ((0x311, 0x30d), (0x060, 0x315), (0x325, 0x31d)):
            rows = {target: [(0, 0)]}
            word = restore | target | ((25 if entry == 0x315 else 0) << 42)
            check_float_moves(rows | {entry: [(0, word)]})
            with self.assertRaisesRegex(ValueError, f"{entry:04X}"):
                check_float_moves(rows)
            for bit in (1, 25, 34, 42, 48):
                with self.assertRaisesRegex(ValueError, f"{entry:04X}"):
                    check_float_moves(rows | {entry: [(0, word ^ (1 << bit))]})

    def test_field_rollback_and_latches(self):
        restore = 0x88408B7003CC04700FF8
        rows = {0x285: [(446, 0x268)], 0x268: [(449, restore)], 0x269: [(449, restore)],
                0x26c: [(437, 0x2c << 58)], 0x26d: [(437, 0x2e << 58)]}
        check_insert(rows)
        for address in (0x268, 0x269, 0x26c, 0x26d):
            with self.assertRaisesRegex(ValueError, f"{address:04X}"):
                check_insert(rows | {address: [(0, rows[address][0][1] ^ (3 << 60))]})

    def test_accs_write(self):
        rows = {0x390: [(0, 0)], 0xe28: [(0, 0)]}
        for address, word in ((0xde8, 0x1800EF64030504700E90), (0xe90, 0x8801177003002A700E78)):
            with self.assertRaisesRegex(ValueError, f"{address:04X}"):
                check_accs(rows)
            rows[address] = [(0, word)]
        check_accs(rows)

    def test_field_fault_targets(self):
        for entry, base in ((0x244, 0x248), (0x245, 0x254), (0x246, 0x25c)):
            rows = {entry: [(442, base)]}
            for address in (base, base + 1):
                with self.assertRaisesRegex(ValueError, f"{address:04X}"):
                    check_insert(rows)
                rows[address] = [(443, 0xC8000364030004700FF8)]
            check_insert(rows)

    def test_insert_dispatch(self):
        rows = {0x281: [(0, 0x298)], 0x299: [(0, 0x130)], 0x29b: [(0, 0xff8)],
                0x29c: [(0, 0x3f9)], 0x29d: [(0, 0x3f9)]}
        check_insert(rows)
        for address in (0x299, 0x29b, 0x29c, 0x29d):
            with self.assertRaisesRegex(ValueError, f"{address:04X}"):
                check_insert({k: v for k, v in rows.items() if k != address})

    def test_console_memory_error(self):
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            recover(["925 U 0F7F,0480,C592,4230,0047,00EF,8"], False, board=True)
        self.assertIn("@0EF8 1A67CB7003100470096C", output.getvalue())

    def test_console_return_path(self):
        def compare(char, target):
            return [(0, 0x28 << 42 | ord(char) << 31 | target)]

        rows = {0x924: compare("B", 0x928), 0x928: compare("X", 0x92c),
                0x92c: compare("I", 0x930), 0x930: compare("\r", 0x8d6),
                0x8d7: [(0, 0x8af)]}
        check_console(rows)
        with self.assertRaisesRegex(ValueError, "0930"):
            check_console(rows | {0x930: compare("\n", 0x8d6)})
        del rows[0x928]
        with self.assertRaisesRegex(ValueError, "0928"):
            check_console(rows)

    def test_cold_cache_check(self):
        listing = Path(__file__).with_name("cache_check.rows").read_text().splitlines()

        def image(lines, board=True):
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                recover(lines, False, board)
            return {int(a[1:], 16): int(w, 16)
                    for a, w in map(str.split, out.getvalue().splitlines())}

        raw = image(listing, False)
        rom = image(listing)
        self.assertEqual(raw[0xf59] & 0x3fff, 0x2b48)
        self.assertEqual([a for a in rom if rom[a] != raw[a]], [0xf59])
        branch = rom[0xf59]
        self.assertEqual(branch, 0x5809C920A70404700BFA)  # DEC 2B6D
        self.assertEqual(branch >> 42 & 63, 0x29)  # WX.NE.0
        for error in (0, 1):
            dest = (branch & 0x3fff) | error
            self.assertEqual(dest, 0xbfa + error)
            self.assertEqual(rom[dest] & 0x3fff, (0xed0, 0xbf7)[error])
        for i in (0, 2, 3):
            with self.assertRaisesRegex(ValueError, "cache check"):
                image(listing[:i] + listing[i+1:])
        with self.assertRaisesRegex(ValueError, "Unverified"):
            image([line.replace("926 U 0F59", "925 U 0F59") for line in listing])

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
