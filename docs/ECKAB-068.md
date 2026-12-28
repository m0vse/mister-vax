# ECKAB 068 and the L0008-YA patch control store

The original BE-S029O-DE cartridge passes test 68 in KA750 RTL simulation
with PCS installed. The former error 014B was caused by our CMI read
decoder. No cartridge change is required.

## Reproduce

Use BE-S029O-DE.TAP with SHA-256
`fc278e5e362d0d0e1c4ba754627420ed43ac8b1f7ec80ee8d8c6f908ae203518`.
From the halted KA750 press Ctrl-D, then enter `TE/C` and `DI TE:68 68`.
ECKAA V08.05 and ECKAB V09.01 should print `68,` and return to `MIC>`.
Use plain `DI` for an uninterrupted pass.

## DEC address decode

MP01390, PCS 750, May 1983, parts list sheet A3 (PDF page 8), item 39,
specifies W1 and W3 for the YA variant. W2 and W4 belong to YB.
On PCS05 (page 13), W1 connects E186 to E195. With patch flag selection
inactive, A15 qualifies the upper half of the F0 page. A14 is absent
from that select path. E196, E182 and E187 decode the mode write at
F0C000 separately. PCS06 latches the address. PCS07 selects the row
using A13 through A4, and PCS05 selects the slice with A3 and A2.

Consequently an aligned longword read of F0C000 in data mode reads
the same slice as F08000. The previous implementation rejected that
read as nonexistent memory, which left 0028 in CSTRP. The correction
covers the entire read window. Programming writes are unchanged.

## What the diagnostic checks

DEC ECKAB3.MAR, fiche 3, lines 1140–1160 and 1209–1284, describes
the write and compare routines. The trace of the original image shows
FETCH at 0C returning the DCS pointer to zero with VA already at
F0C000. WH retains that address. The corrected decoder supplies the
first slice and the XOR is zero, so BUT 28 selects 1801 (KA750
Technical Description, PDF page 80). The monitor accepts WH at F0C000.

In the isolated test we observed six compare orders, one for each
of 000AAAAA, 00055555, 00033333, 000F0F0F, 0000F0F0 and 000FFFFF.
This does not establish exhaustive readback by the original monitor.
The independent regression in `tests/pcs_tb.sv` programs all 4,096
longwords and checks both windows against address-dependent data.
It fails at F0C000 on the former decoder. It also checks the F10000
boundary. Earlier modified-cartridge experiments are excluded from
acceptance testing.
