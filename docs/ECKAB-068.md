# ECKAB 068 with the L0008 patch control store

The original BE-S029O-DE cartridge still gives error 014B in subtest 01.
It is important to test with PCS installed. The missing-device path at
150$ checks NXM and bypasses the RAM sweep.

## Reproduction

Use SHA-256 `fc278e5e362d0d0e1c4ba754627420ed43ac8b1f7ec80ee8d8c6f908ae203518`.
From the halted independent KA750 enter Ctrl-D, then `TE/C`, then
`DI TE:68 68`. The monitor reports ECKAA V08.05 and ECKAB V09.01.
The same fault follows 01–67 in plain DI. Hexadecimal offsets below
are zero-based in this particular image.

## Evidence

* DEC ECKAB3.MAR listing, fiche 3 frames N7 through C8, lines
  1140–1144 and 1209–1284. Routine 60$ contains 18 eleven-byte
  entries starting at 1134A. Numbering repeats 0A. The two records
  carrying DCS.ADDR_0 are actually at indices 0C and 11.
* LOADDCS at 1125C specifies 11 hex entries. The original monitor
  advances the F801 pointer through 10 to 11. FETCH at 11261 selects
  0C, which returns the pointer to zero before the VA setup. READ.PHY
  then sees F0C000, the write-enable register following the last data
  longword. CSTRP records 0028. This also happens with a complete
  physical base PROM.
* Changing only the count and starting pointer in a private copy
  produces 015D. The first read returns 000AAAAA and the XOR against
  RTEMP0 is zero. Order 07 uses BUT 28 with NEXT 1800. DEC KA750
  Technical Description, PDF page 80, specifies that a zero result
  asserts address bit 0. 1801 is the programmed clock-stop address.
  Thus a *matching* word stops the check at F08000.
* The end comparison uses RTEMP3 (F0BFFC) before incrementing VA.
  Order 02 saves the current VA in WH. The monitor expects F0C000
  at line 1160. Simply expecting F0BFFC instead would also accept a
  data mismatch at the last location.

## Experiments

These are separate diagnostic images for analysis. Neither the production
cartridge nor the RTL has been changed to recognize this routine. A pass
with an edited diagnostic does not prove a pass with the original.

With the full routine loaded, FETCH 0D, BUT 29 (WX.NE.0) at order 07,
and the expected address reduced to F0BFFC, a simulation checked six
patterns at 4,096 addresses each. All 24,576 XORs were zero. Because
of the final-address ambiguity this is only a trace observation.

A second engineering copy retains the original expected address and
all six patterns. It loads 12 hex orders starting at index 00 and
starts execution at 0D. Order 07 branches on mismatch. Orders 08
and 09 advance VA and save it in WH after that check. Order 0A tests
against RTEMP7 (F0C000), and 0B is a no-op. The existing 0C loop
and 11 setup return remain in place. The copy's SHA-256 is
`4aebb006964a4bbb6cd1a3ddd40572f67bfb1e91a1af76d1c8bd247eddf74fec`.

On the independent KA750 with complete base PROM, the monitor returned
to MIC after all 24,576 data comparisons succeeded. With bit 0 inverted
only on the last PCS data read at F0BFFC in an isolated simulation,
the same monitor reported 015D, WH F0BFFC instead of F0C000, and
000AAAAB instead of 000AAAAA. The fault injection is absent from the
project RTL. This variant is experimental, not a DEC release.
