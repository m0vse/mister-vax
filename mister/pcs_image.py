"""Prepare private MiSTer power-up contents from the verified CON03 cartridge."""
import hashlib
from pathlib import Path
import sys

CON03 = "bf65be20fe6841a86ed9360c4c61ee4ec0016a45d2201c0736dbff56a96a1149"


def prepare(tape, directory):
    if hashlib.sha256(tape).hexdigest() != CON03:
        raise ValueError("expected CON03 with PCS750.BIN at blocks 152-173")
    data = tape[152 * 512:174 * 512]
    # PCSLOD programs flags LSB first, followed by four low-to-high
    # slices per row. NEXT inversion belongs to the PCS18 read path.
    flags = [str((byte >> i) & 1) for byte in data[:1024] for i in range(8)]
    (directory / "pcs_flags.hex").write_text("\n".join(flags) + "\n")
    words = [int.from_bytes(data[i:i+10], "little") for i in range(1024, len(data), 10)]
    for bank in range(4):
        (directory / f"pcs{bank}.hex").write_text(
            "".join(f"{(word >> (20 * bank)) & 0xfffff:05x}\n" for word in words))


if __name__ == "__main__":
    prepare(Path(sys.argv[1]).read_bytes(), Path(sys.argv[2]))
