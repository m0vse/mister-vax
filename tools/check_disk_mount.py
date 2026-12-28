"""Check 512-byte writes across 4 KiB pages using one disposable file.

Run create and verify on the file server, write on the MiSTer. Use the
same unique filename under the two views of games/VAX750. Remove after
verification. Never use a disk image as the test file.
"""
import argparse
import os
from pathlib import Path
import re
import struct
import tempfile

PAGES = 512
SECTOR = 512
SIZE = PAGES * 8 * SECTOR


def pattern(lbn, changed):
    return struct.pack("<II", lbn, 0x12345678 if changed else 0x89ABCDEF) * 64


def create(path):
    with path.open("xb") as out:
        for lbn in range(PAGES * 8):
            out.write(pattern(lbn, False))
        out.flush()
        os.fsync(out.fileno())


def write(path):
    # Reading this file first on the client can prime the very cache
    # whose cold partial-page writes this test is intended to exercise.
    fd = os.open(path, os.O_RDWR | os.O_SYNC | os.O_NOFOLLOW)
    try:
        if os.fstat(fd).st_size != SIZE:
            raise ValueError("unexpected scratch file size")
        for page in range(PAGES):
            lbn = 8 * page + page % 8
            os.lseek(fd, SECTOR * lbn, os.SEEK_SET)
            if os.write(fd, pattern(lbn, True)) != SECTOR:
                raise IOError("short write")
    finally:
        os.close(fd)


def verify(path):
    bad = [0, 0]
    with path.open("rb") as src:
        for lbn in range(PAGES * 8):
            changed = lbn % 8 == lbn // 8 % 8
            if src.read(SECTOR) != pattern(lbn, changed):
                bad[changed] += 1
        if src.read(1):
            raise ValueError("scratch file grew")
    return tuple(bad)


def selftest():
    with tempfile.TemporaryDirectory() as d:
        path = Path(d) / "probe"
        create(path)
        assert verify(path) == (0, PAGES)
        write(path)
        assert verify(path) == (0, 0)
        with path.open("r+b") as out:
            out.seek(SECTOR)
            out.write(bytes(7 * SECTOR))
        assert verify(path) == (7, 0)
        print("PASS sector writes and detection of adjacent-sector corruption")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["create", "write", "verify", "selftest"])
    parser.add_argument("path", nargs="?", type=Path)
    args = parser.parse_args()
    if args.mode == "selftest":
        selftest()
    elif not args.path or not re.fullmatch(r"ka750-probe-[0-9a-f]{32}", args.path.name):
        parser.error("use ka750-probe- followed by 32 random lowercase hex digits")
    elif args.mode == "verify":
        errors = verify(args.path)
        print("Incorrect neighbouring sectors %d, incorrect targets %d" % errors)
        raise SystemExit(int(any(errors)))
    else:
        (create if args.mode == "create" else write)(args.path)
