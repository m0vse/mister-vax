"""Check FPA orders in the sparse control store before enabling board arithmetic."""
import sys
from pathlib import Path

# FLOAT.MIC pp.400-404 and shared operand fetch paths. Order zero
# also requires a populated word (e.g. the D destination increment).
ORDERS = {
    0: (0x0f2, 0x140, 0x148, 0x1b8, 0x1c8, 0x1f2, 0x4ef, 0xe28, 0xffe, 0xfff),
    1: (0x0e6, 0x108, 0x111, 0x118, 0x11b, 0x11d, 0x161, 0x163, 0x168, 0x16b, 0x16d,
        0x48e, 0x494, 0x496, 0x4c9, 0x4ca, 0x1b0, 0x1da, 0x35d, 0x35e, 0x36c, 0x36d,
        0x4e3, 0x4e4, 0x4ee, 0x4f3, 0x4f7),
    3: (0x0dc, 0x0ec, 0x1e6, 0x35c, 0x367, 0x36b),
    4: (0x0dd, 0x0e7, 0x0ed, 0x0f3, 0x0fd, 0x1db, 0x1e7, 0x1ec, 0x1f3, 0x36e),
    5: (0x1ed,),
    6: (0x0fc, 0x35f),
}


def check(path):
    words = {int(a[1:], 16): int(v, 16) for a, v in
             map(str.split, path.read_text().splitlines())}
    for order, addresses in ORDERS.items():
        for address in addresses:
            if address not in words:
                raise SystemExit(f"Missing FPA control word at {address:04X}")
            word = words[address]
            if word >> 16 & 15 != order or (order in (4, 5) and word >> 76 & 3 != 2):
                raise SystemExit(f"Unexpected FPA order or wait at {address:04X}")


if __name__ == "__main__":
    check(Path(sys.argv[1]))
