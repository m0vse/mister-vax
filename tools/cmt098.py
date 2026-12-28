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
    validate_parity(address, raw, line.rstrip().endswith(" # PAR1/1,PAR2/0"))
    return int(page), address, raw


def validate_parity(address, raw, forced):
    # PAR1 even, PAR2 odd. The printed final digit carries NEXT<3:0>.
    even = sum((raw >> bit) & 1 for bit in (31, 32, *range(34, 71), 78))
    # UVERFY.MIC p.1162 explicitly forces both parity bits at MV.CS.PARITY.
    # Require an annotated transcription and both faulty groups. Never
    # infer an exception from an OCR error or repair the stored bits.
    odd = bin(raw).count('1') - even
    if forced:
        if address != 0x17fd or raw >> 78 != 1 or even % 2 != 1 or odd % 2:
            raise ValueError("forced parity")
    elif even % 2 or odd % 2 != 1:
        raise ValueError("parity")


def read_prom(stream):
    """Read a sequential base PROM without applying listing corrections."""
    words = stream.read().split()
    if len(words) != 6144:
        raise ValueError(f"expected 6144 PROM words, got {len(words)}")
    result = []
    for address, text in enumerate(words):
        if not re.fullmatch(r"[0-9A-Fa-f]{20}", text):
            raise ValueError(f"invalid PROM word at {address:04X}")
        raw = int(text, 16)
        try:
            validate_parity(address, raw, address == 0x17fd)
        except ValueError as error:
            raise ValueError(f"{error} at {address:04X}") from error
        result.append(raw)
    return result


# The scan makes B and 8 easy to confuse, and they differ by two bits.
# Both misreadings pass PROM parity. Check the symbolic listing as well
# when building the board image, leaving partial and synthetic rows usable.
def check_decimal(address, word):
    if address == 0x1074 and (word & 0x3fff) != 0x107b:
        raise ValueError("CMT098 pp.643–644: CMPP4 must continue at 107B")
    if address == 0x13c3 and ((word >> 42) & 63) != 0x2c:
        raise ValueError("CMT098 p.793: DS.READ byte path requires IP.TS")


def check_queue_recovery(rows):
    # IANDE.MIC scan 961, DECIMAL.MIC 758/643 and MISQUE.MIC 535.
    # QU.RESV.FIX must clear the software lock with WRITE.UL before
    # restoring the fault address and rolling back register effects.
    if 0x3ac not in rows:
        return
    for address, target, bus in (
        (0xfd3, 0x1297, 7), (0x1297, 0x1296, 7), (0x1296, 0x1052, 19),
        (0x1052, 0x105b, 27), (0x105b, 0xbfd, 7), (0xbfd, 0x4f5a, 7),
        (0xbff, 0xfe2, 7),
    ):
        word = rows.get(address, [(0, 0)])[0][1]
        if (word & 0x7fff, word >> 20 & 31) != (target, bus):
            raise ValueError(f"Missing or incorrect queue recovery path at {address:04X}")


def check_stack_probe(rows):
    # PCALL.MIC scans 489, 498 and 503. The ACV branch decrements
    # STEP once and tests FLAG1. The precise failure must fault.
    for probe, entry in ((0xc23, 0xc4e), (0xc8a, 0xc5e)):
        if probe not in rows:
            continue
        word = rows.get(entry, [(0, 0)])[0][1]
        if (word & 0x3fff, word >> 42 & 63, word >> 71 & 31) != (0xc25, 23, 19):
            raise ValueError(f"Missing or incorrect access check at {entry:04X}")
        if rows.get(0xc27, [(0, 0)])[0][1] & 0x3fff != 0x1686:
            raise ValueError("Missing precise stack access failure at 0C27")


def check_float_moves(rows):
    # FLOAT.MIC p.305 adds PL to the exponent during normalization.
    if 0x691 in rows and rows[0x691][0][1] >> 58 & 63 != 0x2c:
        raise ValueError("Incorrect normalization latch at 0691")
    # FLOAT.MIC pp.262–265. Each memory entry restores MDR from Q.
    # MOVD and MNEGD share the IR<2:0> branch back to 0060/0062.
    for register, memory, target, branch in ((0x311, 0x30d, 0x311, 0),
                                              (0x060, 0x315, 0x060, 25),
                                              (0x325, 0x31d, 0x325, 0)):
        if register not in rows:
            continue
        if memory not in rows:
            raise ValueError(f"Missing floating move entry at {memory:04X}")
        word = rows[memory][0][1]
        if (word & 0x7fff != target or word >> 42 & 63 != branch or
                word >> 25 & 63 != 35 or word >> 31 & 511 != 54 << 3 or
                word >> 48 & 1023 != 0x3a4):
            raise ValueError(f"Incorrect floating move entry at {memory:04X}")


def check_float_index(rows):
    # OS.FRED and OS.DRED indexed calls and read returns, OSR.MIC
    # pp.1108 and 1113. Missing base-store words cause parity traps.
    for start, target, finish in ((0x16d, 0x400, 1), (0x18d, 0x430, 0x4e4)):
        if (start & 0xff0) not in rows:
            continue
        for address, expected in ((start, target | 0x4000), (start+1, finish)):
            if address not in rows or rows[address][0][1] & 0x7fff != expected:
                raise ValueError(f"Missing or incorrect floating index path at {address:04X}")


def check_accs(rows):
    # MPRCHM.MIC 35114–5, 35551. A store supporting MTPR and MFPR
    # ACCS also needs PL=10 and the write of the rotated source.
    if 0x390 in rows and 0xe28 in rows:
        for address, word in ((0xde8, 0x1800EF64030504700E90), (0xe90, 0x8801177003002A700E78)):
            if address not in rows or rows[address][0][1] != word:
                raise ValueError(f"Missing or incorrect MTPR ACCS at {address:04X}")


def check_insert(rows):
    # VFIELD.MIC pp.446–447. A partial listing may have only the
    # common sizes. Don't install a board store with holes in this path.
    # VF.FFSFOUND p.437 uses PL/SL. OCR 8 for B preserves both parities
    # but selects RL.RM.PS or RL.RR.P instead of the latch.
    for address, rotate in ((0x26c, 0x2c), (0x26d, 0x2e)):
        if address in rows and rows[address][0][1] >> 58 & 63 != rotate:
            raise ValueError(f"Incorrect FFS/FFC latch at {address:04X}")
    # VIELD.MIC pp.442–443. VF.VSUB.REG checks for a position
    # outside the register before using the adjacent register.
    for entry, base in ((0x244, 0x248), (0x245, 0x254), (0x246, 0x25c)):
        if entry in rows:
            for address in (base, base + 1):
                if address not in rows or rows[address][0][1] != 0xC8000364030004700FF8:
                    raise ValueError(f"Missing or incorrect register field fault at {address:04X}")
    # VF.INSV.REG p.449 restores the rotated GPR on either fault path.
    if 0x285 in rows:
        for address in (0x268, 0x269):
            if address not in rows or rows[address][0][1] != 0x88408B7003CC04700FF8:
                raise ValueError(f"Missing or incorrect INSV rollback at {address:04X}")
    if 0x281 not in rows:
        return
    for address, target in ((0x281, 0x298), (0x299, 0x130), (0x29b, 0xff8),
                            (0x29c, 0x3f9), (0x29d, 0x3f9)):
        if address not in rows or rows[address][0][1] & 0x3fff != target:
            raise ValueError(f"Missing or incorrect INSV path at {address:04X}")


def check_console(rows):
    # CONSOL.MIC pp.159–160. CN.TRY.T tests B, then a blank line
    # falls through X, I and CR. The taken CR branch returns to CN.PROMPT.
    if 0x924 not in rows:
        return
    for address, target, literal in (
        (0x924, 0x928, ord("B")), (0x928, 0x92c, ord("X")),
        (0x92c, 0x930, ord("I")), (0x930, 0x8d6, 13),
        (0x8d7, 0x8af, None),
    ):
        if address not in rows:
            raise ValueError(f"Missing console Return path at {address:04X}")
        word = rows[address][0][1]
        if word & 0x3fff != target or (literal is not None and
                (word >> 31 & 511 != literal or word >> 42 & 63 != 0x28)):
            raise ValueError(f"Incorrect console Return path at {address:04X}")


def recover_cache_branch(rows):
    # IANDE.MIC scans 926 and 929. The mixed ROM/PCS listing prints
    # WX.EQ.0 -> 2B48 at 0F59. That is a direct NEXT into patch RAM,
    # even when PCS01 inhibits flag redirection. Reassemble the shared
    # MCESR test from DEC's PCS.IE.CHECK.FOR.CACHE continuation (2B6D).
    # This reconstructs behaviour, not a verified dump of the base PROM.
    if 0xf59 not in rows:
        return
    page, word = rows[0xf59][0]
    if page != 926 or word != 0x1809C920A3040470AB48:
        if (word & 0x3fff) >= 0x1800:
            raise ValueError("Unverified base ROM cache branch at 0F59")
        return
    for address, expected in ((0xf4b, 0x48690364030064700F59),
                              (0xbfa, 0xC60003643F0004700ED0),
                              (0xbfb, 0x9600CB70030268700BF7)):
        if rows.get(address, [(0, None)])[0][1] != expected:
            raise ValueError(f"Missing or incorrect cache check at {address:04X}")
    # WX.NE.0 selects 0BFB for a bus error, otherwise 0BFA.
    # Use DEC's complete 2B6D encoding including CLKX and parity.
    branch = 0x5809C920A70404700BFA
    rows[0xf59] = [(page, branch)]


# Additional CMT098 rows for incomplete local transcriptions. Keep any
# supplied rows and never extend an unrelated component-only store.
# Keys are the entry words which call each sequence. The two second
# references differ: 0034 uses BUS 0B, 15ED uses BUS 0A after a probe.
def complete_entries(rows):
    groups = {
        # IANDE.MIC scan 947, IE.ATCR saves the trap code before
        # continuing at IE.ARITH.TRP.
        0xf84: [(947, 0x011, 0x086B036403000E700F84)],
        # Same sheet, IE.FPTCR branches on the floating trap code.
        # Scan 952, IE.FPA.FAULT first loads the vector base.
        0xff8: [(947, 0x012, 0x486B0364230006700FF8),
                (952, 0x02c, 0x150EC112030C04700012),
                (952, 0xff9, 0x486B7370000004700F84)],
        # OS.ADD register mode enters the addressing mode exception.
        0x121: [(1105, 0x120, 0xC8000364030004700FDC),
                (951, 0xfdc, 0x150EC112030E04700F64)],
        # OS.SOB register mode fetches the displacement before CO.SOB-REG.
        0x3a2: [(1125, 0x1a0, 0x8817816500DA04700767),
                (472, 0x767, 0x0840E7D2D7CD04708748)],
        # IANDE.MIC scan 925, IE.RET.TO.CN.BT.MV. The console
        # memory exception returns to CN.ERROR with code 20.
        0xf7f: [(925, 0xef8, 0x1A67CB7003100470096C)],
        0x397: [
            (464, 0x734, 0xC8000364030004700FF8),
        ],
        0x390: [
            (862, 0xdfb, 0xC8005BE403A04A700E95),
            (862, 0xdfd, 0x4800339803D828700E78),
            (872, 0xe95, 0x88414770030404700E96),
            (872, 0xe96, 0x081B5BE4030450700E78),
            (878, 0xe3b, 0x48005BE403A04A700EB5),
            (878, 0xe3d, 0xC8615BE4039404700EB8),
            (883, 0xeb5, 0x085F5924030005F00EB6),
            (883, 0xeb6, 0xC8402F70030004700EB7),
            (883, 0xeb7, 0x88625BE4030004700DA6),
            (883, 0xeb8, 0x1801C110032E4A700EB9),
            (883, 0xeb9, 0x1862CB70034004000EBA),
            (883, 0xeba, 0xC852302C030804700DA6),

            (861, 0xddc, 0xD800D370034026700E67),
            (861, 0xde4, 0xC8000B803BD804708E76),
            (861, 0xde7, 0x9800CB70030268700E8E),
            (870, 0xe77, 0x1800CB700301E8700E8B),
        ],
        0x1766: [
            (976, 0x024, 0x48000364030004C05766),
            (976, 0x034, 0xC8000364030004B01767),
            (977, 0x026, 0x4853592403BC4C7015EC),
            (977, 0x15ec, 0x581BC11003044A70533D),
            (977, 0x15ed, 0x080058E403BC54A01339),
        ],
    }
    for caller, additions in groups.items():
        if caller not in rows:
            continue
        for page, address, word in additions:
            digits = f'{word:021X}'
            parse(f'{page} U {address:04X},' + ','.join(
                digits[i:i+4] for i in range(0, 21, 4)))
            rows.setdefault(address, [(page, word)])


def recover(lines, survey, board=False, fill=None):
    rows = defaultdict(list)
    for number, line in enumerate(lines, 1):
        if not line.strip() or line.startswith('#'):
            continue
        try:
            page, address, word = parse(line)
            if board:
                # CMT098 p.463 and DEFIN.MIC WCTRL<30:25>. A lost 5 in
                # 0559/055B changes WDR_WB.UR to 02 without changing parity.
                if 0x72a <= address <= 0x72f and (word >> 25) & 63 != 0x2a:
                    raise ValueError(f"{address:04X} bit write requires WDR_WB.UR")
                # IANDE.MIC pp.944,957. OCR can substitute 8 for B
                # without changing parity, aliasing ACV and interrupt entry.
                if address == 0x177f and word & 0x3fff != 0x0fb0:
                    raise ValueError("177F must branch to ACV at 0FB0")
                if address == 0x0f80 and (word & 0x7fff != 0x4f5a or (word >> 42) & 63 != 0x2e):
                    raise ValueError("0F80 requires rollback PUSH and RBSP check")
                check_decimal(address, word)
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
    if board:
        # DECIMAL.MIC 29565–29567 specifies SEXT(M[TEMP2]).
        if rows.get(0xd39) == [(725, 0x1802C138A10F84700D68)]:
            raise ValueError("0D39 CVTLP requires word sign extension (ALP 1F8)")
        # CHAR.MIC 24815, unpack saved VA delta from high half of PC.
        # 16 and 0E have equal parity but select zero and RR.16.
        if rows.get(0xb11) == [(605, 0x485A5B70010C04700BC1)]:
            raise ValueError("0B11 MOV restart requires M[PC].RR.16 (ROT 0E)")
        # CMODE.MIC pp.1013–1022. The old page-zero boot fixture
        # overwrote live ASL, ASH, ASHC and rotate instructions.
        for address in range(0x1416, 0x1436):
            if address in rows and rows[address][0][0] == 0:
                raise ValueError(f"Boot reconstruction overlaps CMODE at {address:04X}")
        complete_entries(rows)
        recover_cache_branch(rows)
        check_console(rows)
        check_accs(rows)
        check_insert(rows)
        check_stack_probe(rows)
        check_queue_recovery(rows)
        check_float_index(rows)
        check_float_moves(rows)
    if fill is not None:
        # Validate the entire source, including locations replaced by the listing.
        for address, word in enumerate(read_prom(fill)):
            rows.setdefault(address, [(None, word)])
        for address, entries in rows.items():
            validate_parity(address, entries[0][1], address == 0x17fd)
    for address, entries in sorted(rows.items()):
        print(f"@{address:04X} {entries[0][1]:020X}")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("listing", type=argparse.FileType("r"))
    parser.add_argument("--prom", action="store_true", help="read a complete sequential 80-bit PROM dump")
    parser.add_argument("--fill-prom", type=argparse.FileType("r"),
                        help="fill missing listing addresses from a complete parity-checked PROM")
    parser.add_argument("--survey", action="store_true",
                        help="report OCR candidates only, never generate a ROM")
    parser.add_argument("--board", action="store_true",
                        help="check transcription against known DECIMAL.MIC and CONSOL.MIC fields")
    args = parser.parse_args()
    try:
        if args.fill_prom and (args.prom or args.survey):
            parser.error("--fill-prom requires listing input without --survey")
        if args.prom:
            if args.survey or args.board:
                parser.error("--prom cannot be combined with listing options")
            for address, raw in enumerate(read_prom(args.listing)):
                print(f"@{address:04X} {raw:020X}")
        else:
            recover(args.listing, args.survey, args.board, args.fill_prom)
    except ValueError as error:
        parser.error(str(error))
