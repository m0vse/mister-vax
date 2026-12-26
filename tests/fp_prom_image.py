"""Synthetic socket data for an INIT, dispatch and branch through L0001."""
from pathlib import Path
import sys

out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
# Explicit pin assignments keep the verification independent of the packer.
rom = {i: bytearray(512) for i in (15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 56)}
# FPA21 WCTRL 0x2a, pack on the initial word with A8 high,
# normalization address 0x5a, sticky address 0x050 (S5:2 = 2).
rom[6] = bytearray(256)
rom[6][0x2a] = 0xfd
rom[8] = bytearray(512)
rom[8][0x100] = 0xfd
rom[61] = bytearray(2048)
rom[62] = bytearray(2048)
rom[61][0x5a] = 0xfe
rom[62][0x5a] = 0xf5
rom[143] = bytearray(512)
rom[143][0x050] = 0xff
rom[32] = bytearray(256)
rom[37] = bytearray([0x48])*32
rom[41] = bytearray(256)
# Initial word takes 0x120, an IRD dispatch takes 0x1d5. The second
# word loads SIGNA from the sign PROM and then branches on the result.
for addr, dest in ((0x03f, 0x120), (0x1d5, 0x100), (0x100, 0x090)):
    rom[15][addr] = (dest & 255) ^ 63
    rom[16][addr] = 0xa0 | (dest >> 8)
    rom[19][addr] = 0x18
rom[23][0x03f] = 0x2c
rom[32][0x41] = 0xff ^ 0x15
rom[56][0x41] = 0xc5
rom[23][0x1d5] = 0x08
rom[16][0x100] |= 6
rom[37][3] = 0x47
rom[41][0x50] = 0xf4
# Distinct bytes to catch swaps even on unconnected data paths.
for k, socket in enumerate((15, 16, 17, 19, 20, 22, 23, 21, 18, 24)):
    rom[socket][0x91] = 0x10+k
for socket, data in rom.items():
    (out / f"E{socket}.bin").write_bytes(data)
