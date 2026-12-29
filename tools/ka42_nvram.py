"""Create or inspect a KA42 watch battery image without modifying a guest disk."""
import argparse
from pathlib import Path

MAGIC = b"KA42NVR1"


def image(empty=False):
    # The V1.3 serial console's settings after SET BOOT DKA0, SET HALT 2.
    # Positions are watch register numbers. Slots 0..13 are file metadata.
    bank = bytearray(256)
    bank[:8] = MAGIC
    if not empty:
        bank[14:18] = bytes((0x62, 9, 0, 1))
        for offset in (19, 24, 27):
            bank[offset:offset + 2] = bytes((0xde, 0xff))
        bank[31] = 2
        bank[34:38] = bytes.fromhex("55 aa 33 0f")
        bank[46:53] = b"\x0b\x36\x04DKA0"
    return bytes(bank) + bytes(b ^ 255 for b in bank)


def check(data):
    if len(data) != 512 or not data.startswith(MAGIC):
        raise ValueError("expected a 512-byte KA42NVR1 image")
    if any(a ^ b != 255 for a, b in zip(data[:256], data[256:])):
        raise ValueError("damaged NVRAM image (inverted copy differs)")
    return data[14:256]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file", type=Path)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--empty", action="store_true", help="start with zeroed battery RAM")
    group.add_argument("--check", action="store_true", help="verify and display saved slots")
    args = parser.parse_args()
    try:
        if args.check:
            slots = check(args.file.read_bytes())
            print("Valid KA42NVR1 image, watch slots 0E..FF")
            print(slots.hex(" "))
        else:
            with args.file.open("xb") as out:
                out.write(image(args.empty))
    except (OSError, ValueError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
