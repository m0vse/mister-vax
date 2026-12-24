"""Read page-numbered CMT098.MCX U rows. Never guess unclear OCR digits."""
import argparse
import re
from collections import defaultdict

ROW = re.compile(r'^\s*(\d+)\s+U\s+([0-9A-F]{4})\s*,' +
                 r'\s*([0-9A-F]{4})\s*,' * 5 + r'\s*([0-9A-F])(?:\s|$)', re.I)


def parse(line):
    match = ROW.match(line)
    if not match:
        raise ValueError("format")
    page, address, *groups = match.groups()
    address = int(address, 16)
    raw = int(''.join(groups), 16)
    if address >= 6144 or raw >> 80:
        raise ValueError("outside base PROM")
    # PAR1 even, PAR2 odd. The printed final digit carries NEXT<3:0>.
    even = sum((raw >> bit) & 1 for bit in (31, 32, *range(34, 71), 78))
    # UVERFY.MIC p.1162 explicitly forces both parity bits at MV.CS.PARITY.
    # Require an annotated transcription and both faulty groups. Never
    # infer an exception from an OCR error or repair the stored bits.
    odd = bin(raw).count('1') - even
    if line.rstrip().endswith(' # PAR1/1,PAR2/0'):
        if address != 0x17fd or raw >> 78 != 1 or even % 2 != 1 or odd % 2:
            raise ValueError("forced parity")
    elif even % 2 or odd % 2 != 1:
        raise ValueError("parity")
    return int(page), address, raw


def recover(lines, survey):
    rows = defaultdict(list)
    for number, line in enumerate(lines, 1):
        if not line.strip() or line.startswith('#'):
            continue
        try:
            page, address, word = parse(line)
        except ValueError as exc:
            if survey:
                continue
            raise ValueError(f"line {number}: {exc}") from exc
        rows[address].append((page, word))
    if not rows:
        raise ValueError("no usable rows")
    if survey:
        print("address\tpage\tword\toccurrences")
        for address, entries in sorted(rows.items()):
            for page, word in entries:
                print(f"{address:04X}\t{page}\t{word:020X}\t{len(entries)}")
        return
    for address, entries in rows.items():
        if len(entries) != 1:
            raise ValueError(f"duplicate address {address:04X}")
    for address, entries in sorted(rows.items()):
        print(f"@{address:04X} {entries[0][1]:020X}")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("listing", type=argparse.FileType("r"))
    parser.add_argument("--survey", action="store_true",
                        help="report OCR candidates only, never generate a ROM")
    args = parser.parse_args()
    try:
        recover(args.listing, args.survey)
    except ValueError as error:
        parser.error(str(error))
