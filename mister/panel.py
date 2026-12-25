"""Generate a 640 by 48 indexed fascia ROM. Indices 8–15 are live controls."""
from math import hypot
from pathlib import Path
import sys

out = Path(sys.argv[1])
glyph = bytes.fromhex(out.with_name("glyph.hex").read_text())
rom = bytearray(640 * 48)


def rect(x, y, w, h, color):
    assert 0 <= x <= x+w <= 640 and 0 <= y <= y+h <= 48
    for j in range(y, y+h):
        rom[j*640+x:j*640+x+w] = bytes([color])*w


def text(x, y, string, color=5, height=1):
    for ch in string:
        for row in range(7):
            for col in range(5):
                if glyph[8*ord(ch)+row] & (16 >> col):
                    rect(x+col, y+row*height, 1, height, color)
        x += 6


def disk(x, y, radius, color):
    for i in range(-radius, radius+1):
        for j in range(-radius, radius+1):
            if hypot(i, j) <= radius+0.3:
                rect(x+i, y+j, 1, 1, color)


rect(5, 2, 630, 44, 2)
rect(7, 3, 626, 1, 4)
rect(7, 5, 626, 39, 1)
for i, ch in enumerate("digital"):
    rect(17+8*i, 17, 7, 14, 5)
    text(18+8*i, 20, ch, 1)
text(82, 17, "VAX 11/750", 5, 2)

# The 11/750 bezel encloses the drive, red activity lamp and cartridge.
rect(153, 11, 123, 26, 2)
rect(154, 12, 121, 24, 1)
rect(170, 15, 101, 17, 0)
rect(173, 17, 95, 13, 8)
text(192, 20, "TU58 DATA", 9)
disk(162, 23, 4, 0)
disk(162, 23, 2, 10)
for x, name in [(304, "POWER"), (343, "RUN"), (381, "ERROR"), (420, "RESET")]:
    text(x-3*len(name), 10, name)
    disk(x, 29, 8, 0)
    disk(x, 29, 6, 3)
    disk(x, 29, 5, 11)

for x in (490, 546, 604):
    disk(x, 28, 13, 0)
    disk(x, 28, 11, 3 if x != 604 else 4)
    disk(x, 28, 9, 2)
text(475, 6, "BOOT", 4)
text(511, 6, "BOOT", 12)
text(511, 36, "HALT", 13)
text(589, 6, "LOCAL", 12)
text(566, 28, "SEC", 13)
for i, name in enumerate("ABCD"):
    text(449, 6+10*i, name, 12+i)
    rect(456, 9+10*i, 15 if i==0 else 18, 1, 12+i)
    for j in range(8):
        rect(481+j, 27+round((2*i-3)*(9-j)/4), 2, 2, 12+i)
for i in range(9):
    rect(545, 18+i, 2, 1, 12)
    rect(545, 29+i, 2, 1, 13)
    rect(603, 18+i, 2, 1, 12)
    rect(594+i, 27, 1, 2, 13)
disk(604, 28, 2, 5)
out.write_text("".join(f"{p:x}\n" for p in rom))
