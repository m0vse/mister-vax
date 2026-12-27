"""Generate a 640 by 64 indexed fascia ROM. Indices 8–15 are live controls."""
from math import hypot
from pathlib import Path
import sys

out = Path(sys.argv[1])
glyph = bytes.fromhex(out.with_name("glyph.hex").read_text())
rom = bytearray(640 * 64)


def rect(x, y, w, h, color):
    assert 0 <= x <= x+w <= 640 and 0 <= y <= y+h <= 64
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


rect(4, 1, 632, 62, 2)
rect(6, 2, 628, 1, 4)
rect(6, 4, 628, 56, 1)
rect(2, 61, 636, 2, 3)
for i, ch in enumerate("digital"):
    rect(12+8*i, 25, 7, 14, 5)
    text(13+8*i, 28, ch, 1)
text(75, 25, "VAX 11/750", 5, 2)

# Cartridge face, label, activity lamp and the RDM annunciators.
rect(148, 18, 115, 27, 2)
rect(151, 20, 110, 22, 0)
rect(156, 24, 100, 14, 8)
# IDs correspond to tape_label.sv. Centre up to 11 characters in the slot.
labels = ['USER TAPE', 'BE-S029O-DE', 'BE-S030M-DE', 'BE-S198Q-DE', 'BE-S199T-DE', 'BE-S200I-DE',
          'BE-S201N-DE', 'BE-S202Q-DE', 'BE-S402S-DE', 'BE-S405G-DE', 'BE-T142G-DE', 'BE-T204N-DE',
          'BE-T285D-DE', 'BE-T300F-DE', 'BE-T536C-DE', 'BE-T538D-DE',
          'CON01', 'CON02', 'CON03', 'CON04', 'CON05']
with out.with_name("labels.hex").open("w") as f:
    for label in labels:
        for row in range(8):
            bits = 0
            for i, ch in enumerate(label):
                bits |= (glyph[8*ord(ch)+row] & 31) << (61-3*(11-len(label))-6*i)
            print(f"{bits:017x}", file=f)
text(156, 49, "TU58", 4)
disk(141, 31, 4, 0)
disk(141, 31, 2, 10)
for i, label in enumerate(("REMOTE", "FAULT", "TEST", "CARRIER")):
    text(269, 14+10*i, label, 3)
for x, name in [(330, "POWER"), (364, "RUN"), (397, "ERROR"), (431, "RESET")]:
    text(x-3*len(name), 14, name)
    disk(x, 33, 8, 0)
    disk(x, 33, 6, 3)
    disk(x, 33, 5, 11)

for x in (477, 535, 600):
    disk(x, 34, 13, 0)
    disk(x, 34, 11, 3 if x != 600 else 4)
    disk(x, 34, 9, 2)
text(465, 5, "BOOT", 4)
text(459, 13, "DEVICE", 4)
text(517, 5, "ACTION", 4)
text(591, 5, "KEY", 4)
for i, name in enumerate("ABCD"):
    text(451, 19+10*i, name, 12+i)
    rect(458, 22+10*i, 5, 1, 12+i)
    for j in range(8):
        rect(468+j, 33+round((2*i-3)*(9-j)/4), 2, 2, 12+i)
text(523, 14, "BOOT", 13)
text(501, 24, "R/B", 15)
text(501, 39, "HALT", 12)
text(526, 49, "R/H", 14)
text(585, 14, "LOCAL", 12)
text(566, 24, "SEC", 13)
text(566, 43, "OFF", 14)
text(615, 24, "R/S", 6)
text(615, 43, "REM", 15)
for i in range(2,10):
    rect(534, 33-i, 2, 2, 13)
    rect(534, 33+i, 2, 2, 14)
    rect(534-i, 33-i//2, 2, 2, 15)
    rect(534-i, 33+i//2, 2, 2, 12)
    rect(599, 33-i, 2, 2, 12)
    rect(599-i, 33-i//2, 2, 2, 13)
    rect(599-i, 33+i//2, 2, 2, 14)
    rect(599+i, 33-i//2, 2, 2, 6)
    rect(599+i, 33+i//2, 2, 2, 15)
disk(600, 34, 2, 5)
out.write_text("".join(f"{p:x}\n" for p in rom))
