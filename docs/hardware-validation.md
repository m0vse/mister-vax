# Hardware validation reports

On 2026-12-22 the project owner reported that the tests worked on a physical
MiSTer using the previously supplied diagnostic image. The latest delivered
bundle at that point was `13acd0f`; the report did not identify individual
checks or an exact RBF filename.

That report predates the original-ROM-console image `4d3d452`. Its hardware
checklist is included with that package for a separate test report.

## Tape 1 uninterrupted DPM pass, 24 December 2026

The owner supplied the [MiSTer terminal transcript](../tests/ka750/transcripts/c354f9a-tape1.txt)
after the launcher selected `VAX750_20261224_c354f9a.rbf`. The transcript
is preserved with normalized line endings. The FPGA revision is inferred
from deployment order as the DEC monitor prints only DEC revision levels.

On BE-S029O-DE, `RDM> TE/C` followed by one `MIC>DI` ran ECKAA V08.05
and DPM(L0002) V09.01 from 01 through E8. All 221 applicable tests
completed with no reported error. The monitor explicitly skipped DE–E8
because the optional FP750 was absent, printed `END OF PASS 01` and
returned to `MIC>`. This includes the 1F to 20 handoff, 8F and 98.
The panel selected boot device A and HALT. The reported microcode and
hardware revisions were 5F and FF.

[Quartus run 51579702249](https://github.com/m0vse/mister-vax/actions/runs/51579702249)
produced the deployed RBF with SHA-256
`9f50e6dfc8d81191de0287bdc1923ebfe541d93a7919d931e7cc8ea22c7d3a08`.
The fit used 21,886 of 41,910 ALMs and 233 of 553 RAM blocks. Worst
setup and hold slack were +0.190 ns and +0.247 ns respectively.

## Tape 2 uninterrupted MIC pass, 24 December 2026

The owner's [second MiSTer transcript](../tests/ka750/transcripts/c354f9a-tape2.txt)
records `RDM> TE/C` and one `MIC>DI` on BE-S030M-DE. As with tape 1,
the image attribution follows deployment order. ECKAA V08.05 ran
MIC(L0003) V07.03 from 01 through 92, all 146 markers in sequence.
Test 7C reported an L0011 controller with eight 256 KB slots (2 MB).
Tests 81–88 announced the start and finish of both arrays. Test 92
reported `WCS NOT INSTALLED`, as expected for this configuration. The
monitor printed `END OF PASS 01` and returned to `MIC>` with no errors.
This verifies the absence indication. An installed WCS remains untested.

## Two-megabyte configuration and live media, 24 December 2026

On 497024a one uninterrupted DI on each cartridge reached END OF PASS 01.
Tape 1 skipped the eleven optional FP750 checks. Tape 2 detected L0011,
eight 256 KB boards, and completed arrays 0 and 1. With 8 MB test 81
reported 0116 at 000AC094 on loop 2, matching the RTL simulation.

On 5d97d33 the SSH launcher started with an empty live drive. After
depositing 12345678 into R0, inserting BE-S029O-DE.TAP preserved R0.
TE/C and DI TE:3 3 produced DPM 03. MIC remained responsive during
eject and insertion of BE-S030M-DE.TAP. Ctrl-D followed by TE/C and
DI TE:7C 7C then reported MIC L0011 with eight 256 KB boards.

## Dual-drive boot and write checks on 18829f3

The physical MiSTer ran `VAX750_20261224_18829f3.rbf` with the SSH
launcher from `4b390fb`. All mounted images were on the SMB share.
Quartus reported setup slack +0.321 ns and hold slack +0.256 ns.

* The protected short DB0 test pack rejected WRITE DATA with ER1 0800.
* A disposable full RM80 on DB1 accepted 128 longwords from 75000000
  through 7500007F at LBN 30. MBA status was 2000 and the drive address
  advanced to 0100. The 512 bytes read directly on the NAS had SHA-256
  `72bc6edfecc1ab1d26721f13d397c288f8459c63d62e25e5cdf9406dc3190dfb`.
  The VAX read the sector back into a different page and both endpoint
  longwords matched.
* Cold BOOT58 and VMB with R5=88 executed DB0-test.dsk and printed
  `VAX-11/750  DB0 BOOT OK`, then halted at 0000301F with code 06.
* With 8 MB, the protected installation volume in DB0 and a protected
  blank RP06 in DB1, R5=81 reached `SYSBOOT>`. SHOW PHYSICALPAGES
  returned 8192. Setting 16384 and checking with SHOW succeeded.
  CONTINUE printed the VAX/VMS V4.6 banner and halted at 8000481B
  with code 04, the same stop as the default page limit.
  Standalone BACKUP and installation remain unverified.
