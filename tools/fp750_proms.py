"""Pack L0001 programmer reads, with physical D0 in bit zero of each byte."""
from argparse import ArgumentParser
from pathlib import Path

# MP01269 PDF p.10 parts list, pp.27-30 socket and ROM byte numbers.
# Ordered low byte to high byte, independent of socket numbering.
STORE = ("E15", "E16", "E17", "E19", "E20", "E22", "E23", "E21", "E18", "E24")
PARTS = {socket: (f"23-{43+i:03}D2-00", 512) for i, socket in enumerate(STORE)}
PARTS.update({
    "E56": ("23-053D2-00", 512),
    "E32": ("23-074B1-00", 256),
    "E37": ("23-328A1-00", 32),
    "E41": ("23-626A2-00", 256),
})


def pack(source, output):
    chips = {}
    for socket, (part, size) in PARTS.items():
        path = source / f"{socket}.bin"
        data = path.read_bytes()
        if len(data) != size:
            raise ValueError(f"{path} ({part}) needs {size} bytes, got {len(data)}")
        chips[socket] = data
    output.mkdir(parents=True, exist_ok=True)
    with (output / "fp_store.hex").open("w", encoding="ascii") as out:
        for word in zip(*(chips[s] for s in reversed(STORE))):
            print(bytes(word).hex(), file=out)
    # Preserve unused bits in raw files. Discard unconnected pins here.
    for socket, name, mask in (("E56", "opcode", 63), ("E32", "ird", 63),
                               ("E37", "butctrl", 255), ("E41", "sign", 15)):
        with (output / f"fp_{name}.hex").open("w", encoding="ascii") as out:
            for byte in chips[socket]:
                print(format(byte & mask, "x" if mask == 15 else "02x"), file=out)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="directory with E15.bin etc.")
    parser.add_argument("output", type=Path, help="destination for five readmemh files")
    args = parser.parse_args()
    pack(args.source, args.output)
