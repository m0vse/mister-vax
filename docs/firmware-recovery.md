# KA750 firmware recovery — updated 2026-12-22

## Current status

**The complete upstream physical ROM dump is now pinned and integrated. Full CPU microverify and system boot have not run.**

[`firmware/ka750-rom.json`](../firmware/ka750-rom.json) pins upstream commit
`f5d656919dd4c72097fea48af48490cbb3dd844a`. Its unmodified image contains
6144 80-bit words. Verification checks its exact SHA-256, every word's parity
(preserving the deliberate 17FD exception), and all twelve independently
scan-verified fragment words. This verifies provenance, coverage, parity and
those twelve words; it is not independent validation of every dump word.
The upstream working image changes 07DF, 080F and 084D; execution uses the
unmodified image.

The original ROM IN.INIT routine at 0879 now returns to its DCS caller after
2979 microinstructions, including all 1024 cache-clear iterations, the 768-step
IORESET loop, and initialization of both TB banks (512 tags). It also passes
with the FPGA clocked-memory mapping. Original 06B then passes 124 comparisons
with the experimental request guard; removing the guard still fails. These
checks execute the ROM routine and monitor register sequence, not complete
power-up ROM flow, UBI/PCS/8085 boot or microverify. See [MiSTer fitting](mister-fit.md).

CI also verifies original diagnostic media, extracts the PCS update, and
tests all 1024 patch-store words against the two documented parity groups.
The PCS update remains separate from the base ROM and is not loaded by the
current CCS model.

The most useful new source is the user's [TU58 archive](https://iamvirtual.ca/VAX11/VAX-11-software.html). `firmware/media.json` pins three original images by URL and SHA-256. They are downloaded into ignored `downloads/tu58/`; recovered files, a patch-store hex image and provenance reports are written under `reports/firmware/`.

```sh
python3 scripts/inspect_media.py --fetch
python3 scripts/inspect_rom.py --fetch
python3 scripts/run_rom_initialization.py
python3 -m unittest discover -s tests -v
```

## Interactive ROM console

The [original console bring-up](rom-console.md) now runs the ROM parser through
functional CON/TOK register interfaces. A maintenance bootstrap calls IN.INIT
and enters CN.TYPE.PC; native execution verifies the real prompt and register
deposit/examine round trips against the unmodified ROM. The same interaction
is mandatory in the sampled MiSTer fit workflow. This is not complete original
power-up initialization, memory sizing or microverify. The optional RDM 8085
is separate from the normal CPU-microcoded console.

## Original binaries recovered

| Cartridge | Extracted content |
| --- | --- |
| BE-S029O-DE, Micro DPM | ECKAA.EXE diagnostic monitor; ECKAB.EXE datapath diagnostics; ECKAF.EXE |
| BE-S030M-DE, Micro MIC | ECKAA.EXE monitor; ECKAC.EXE memory-interconnect diagnostics; ECKAF.EXE |
| BE-T538D-DE, Micro Patch | PCS750.BIN;11, from the PCS750KIT Files-11 volume |

The diagnostic tapes use a single-segment RT-11 directory. The patch tape is an ODS-2 volume. The extractor validates primary-header checksums and retrieval-map bounds; it does not carve a payload based only on recognizable bytes. This intentionally limited ODS-2 reader scans file headers in the pinned image rather than implementing a general filesystem/path resolver. Unsupported formats fail explicitly.

The patch file is 11264 bytes: 1024 bitmap bytes plus 1024 packed 80-bit words. This matches the layout described by the original [4.3BSD loader](https://retro11.de/ouxr/43bsd/usr/src/sys/stand/boot.c.html), which loads bitmap bits and then four 20-bit chunks per microword. Little-endian bit order is used. All 1024 words pass the documented parity tests. The bitmap has ten zero bits. The experimental L0008 model treats these as patch requests on the source microwords.

Extracted DEC payload SHA-256:

`25aa985e6c7c68dddbe03a1179c9f3033cd6fcd298ea9c34e24f76c7e1be0542`

The tape's command procedure identifies CMT098. A separate [NetBSD pcs750.bin.uue](https://github.com/NetBSD/src/blob/trunk/sys/arch/vax/stand/pcs/pcs750.bin.uue) was also inspected. Its decoded contents differ by 212 bytes and five of its words fail these parity checks. Its revision, intentional exceptions or integrity are not established here; it is not substituted for the DEC image.

The DPM executable contains named tests for control-store bus integrity, clocks, ALK/ALP operation, register paths and scratchpads. It is a stream of diagnostic pseudo-instructions interpreted by the RDM’s 8085 monitor, rather than VAX machine code or a CCS ROM image. The monitor can load diagnostic microwords without the base CPU ROM. Hardware execution still requires the RDM controls. See [DPM diagnostic bring-up](dpm-diagnostics.md) for the checked tape format and current CI scope.

## The cassette recollection

DEC's [11/750 revision-control document](https://pbx.sh/files/comet/1175xrva.txt) explicitly identifies TU58 Tape #3, BE-T538A-DE, as containing PCS updates. A machine with L0008 but without the update tape could still run revision 94; loading the tape enabled later microcode revisions. Thus the cassette contains important microcode, but it does not replace the entire base PROM store.

## Loading revision 98

DEC's [revision matrix](https://pbx.sh/files/comet/1175xrva.txt) lists
microcode 096/097 with system revisions 50/58, 098 with 60/68 and
098/099 with 70/78/7C and 80/88/8C for VMS 4.x. The VMS 4.0 minimum
of 098 specifically addresses CI750 systems without UDA50s. For an
RH750 disk boot, compare the same kit and boot flags before and after
loading the patch. Check the SID again after the boot attempt to confirm
the overlay remained active.

The cold console reports `02005FFF` from `E/I 3E`. In the SID the byte
`5F` means revision 95 decimal. The low byte is the independent hardware
revision setting. The original CON05 cartridge contains exactly the
same CMT098 payload as BE-T538D-DE. Mounting that cartridge alone leaves
the base ROM selected.

The experimental PCS path uses CMI longword writes to enable bitmap
programming at F0C000, transfer 8192 entries at F00000, disable bitmap
programming and transfer four 20-bit slices per word at F08000. A final
write to F08000 sets bit 31. Reset disables the overlay. CMI reads at
F08000–F0BFFC return the original 20-bit slices, including the high
NEXT polarity stored by DEC. The bitmap and control register remain
write-only.

The model selects patch space on the branch following a marked ROM
address. It complements the eight high NEXT bits as the stored words
are read. This polarity is inferred from the return addresses in the
DEC payload. For example, 0EBB redirects to 2BF6, which supplies the
revision literal 62 and rejoins the SID routine at 0FF1. This example
does not establish the behavior of every patch path.

After preparing the sampled FPGA project, run
`PYTHONPATH=. python3 scripts/check_pcs_load.py`. The bench places an
82-byte VAX program and the packed file in main memory. The real CPU
executes EXTZV to unpack the file, and the bench checks each CMI transfer,
the patch fetch and the change in SID. To reproduce the load manually,
`python3 scripts/pcs_console.py` prints commands for BOOT58 with CON05
mounted. Use an idle machine as the program overwrites RAM starting at
2000 and loads the file at 4000. After HALT, use `E/I 3E` at the CPU
console and check for `020062FF`.

On MiSTer build `f576fce`, the cold SID was `02005FFF`. The CON05
loader halted at `00002052  06` and the SID changed to `020062FF`.
A second `B/800`, VMB on RH750 DB0 with R5=81 and 8 MiB RAM, and
`CONTINUE` at SYSBOOT printed the VAX/VMS V4.6 banner. After the halt
at `80025202  06`, the SID still read `020062FF`. Revision 95 on
`e7e8097` halted at the same PC. This confirms persistence across that
software bootstrap. A core reset still clears the overlay.

### Reproducing the patched boot

With the clocked MiSTer project prepared and CON05 available, run

```sh
python3 scripts/probe_native_boot.py --cmt098 --db0 --checkpoint --fast-tape \
  --budget 300000000 --require-rom-copy --require-tape-data --require-directory-copy
```

This optional test types the BOOT58 load and deposit commands and checks
12,291 CPU writes against the hash-verified tape file. It requires a
revision 98 SID, a second `B/800` with PCS enabled, a byte comparison
of VMB and execution from a synthetic DB0. Replace `--db0` with the
local VMS kit options in [the RH750 guide](rh750-boot.md) for a VMS
trial. The packed fixture used by the shorter test is never deposited
directly into RAM in this mode.

### Choosing a revision for VMS 4.x

The console prints hexadecimal. In the SID returned by `E/I 3E`, the
byte immediately before the final hardware byte is the CPU microcode
revision. Cold `5F` means decimal 95 and patched `62` means decimal 98.

The [11/750 revision control table](https://gunkies.org/wiki/VAX-11/750_%26_VAX-11/751_Revision_Control)
lists 96 and 97 for some VMS 4.x configurations. Its VMS 4.0 note
specifies a minimum of 98 for CI750 systems without UDA50s. That note
does not establish a minimum for the RH750 and RP06 combination.

Use CMT098 for patched V4.6 hardware trials and retain a cold run as
a control. On build `07bce9c` both reached the V4.6 banner and halted
at `80004288  04`. See the [queue checks](rh750-boot.md) for the
earlier fault in that run.

## Existing upstream artifacts

In [issue 1](https://github.com/peterbjornx/comet-rtl/issues/1#issuecomment-3568307652), Peter Bosch said on 2025-11-23 that he was doing all-up testing with the microcode self-test, and that some work remained uncommitted on his hard drive. This is evidence that usable self-test inputs existed in his development environment, not proof of a complete public ROM release.

The initial search checked main, ROM history, public tags/releases, three
public forks and the separate microcode/OCR repositories before the complete
dump became available. The [artifact request](upstream-artifact-request.md)
was posted with the user's authorization. The later upstream ROM commit
listed above supersedes that initial missing-ROM finding.

Bob Supnik's [semiconductor archive](https://simh.trailing-edge.com/semi/) contains MICRO2 tools and later VAX microcode. Its published MICRO2 executable runs under VAX/VMS; the available index does not provide KA750 firmware.

## Bitsavers checks

The main domain returned HTTP 403 for several binary directories; the [trailing-edge mirror](https://bitsavers.trailing-edge.com/bits/DEC/) worked when requested with a normal client User-Agent.

- `/pdf/dec/vax/750/`: original hardware documents and revision-98 microfiche.
- `/bits/DEC/vax/`: contains 11/785 CIB and VCB02 PROM archives, plus software subdirectories; no KA750 base ROM was found in this index.
- `/bits/DEC/pdp11/firmware/`, `/bits/DEC/pdp11/xxdp/`, neighboring diagnostic and mixed-media indexes: no KA750 base ROM found in the inspected entries.
- `/bits/DEC/vax/vms/VMS_3.x/` and `VMS_4.x/`: operating-system media and some TU58 updates. These larger distributions have not been exhaustively unpacked.

This is a record of targeted checks, not a claim that every Bitsavers file has been searched.

## Scan-based recovery fallback

The complete scan has 1427 PDF pages. The upstream OCR repository contains only 223 pages with a large gap. Internet Archive supplies an older OCR transcript of the full scan. Native macOS Vision accurate/fast passes were run over PDF pages 133–1190.

`tools/microcode/recover.py` retains 81-bit encoded words, records OCR glyph substitutions, distinguishes source agreement from single-source candidates, and checks data parity. It does **not** emit a supposedly verified full ROM. OCR agreement can share errors, and parity does not protect the printed microaddress. Conflicting addresses and unresolved words must be checked against the scan or a trusted binary.

`firmware/microverify-bus-fragment.json` contains twelve words manually checked against PDF pages 1135–1136 (printed pages 1128–1129). They cover the first walking-one R/W-bus datapath section, its error branches and exit. Unit tests check parity, single-bit-error detection across all 80 data bits, and selected branch targets. This fragment is not a complete ROM or a complete self-test.

The scan is pinned by SHA-256 `f67b07718b5899a96900dec2ecc9a29005b8e72e04b709cd2c1c050f296369b6`. Revision 98 declares an 81-bit word including PATCH at bit 80; the physical data/parity portion remains 80 bits. The printed final nibble is part of the word, not a checksum. Unknown words and the extra bit must not be discarded or filled with invented values.

## Power-up revision

The [DEC 11/750 revision guide](https://pbx.sh/files/comet/1175xrva.txt)
identifies SID bits 15 through 8 as the microcode revision. On the
physical MiSTer with build `18829f3`, the original console returned
`02005FFF` for `E/I 3E`. This gives revision **95** (hex 5F), also
reported by ECKAB B4. The low byte FF comes from the hardware revision
switches. The build manifest selects the unmodified 6144-word dump
in `firmware/ka750-rom.json`. No CMT098 patch is applied on power-up.

## Next gates

1. Verify the loaded patch on the physical FPGA and exercise the
   remaining marked branches with the original diagnostic media.
2. Check the default VMS bootstrap path for automatic PCS loading.
3. Run full microverify in CI with explicit failure-address detection,
   missing-word rejection and bounded execution. A timeout or partial trace
   must never count as success.
4. Complete UBI/console, memory and peripheral integration for system boot.

## Intentional parity exception required by diagnostic 0DC

The original ECKAB 0DC description (PDF pp.1296–1297 of the
[ECKAB source listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAB-9.2__11-750_DPM___MICRO_DIAG__EP-ECKAB-DL-9.2__JUN_1987_bw.pdf#page=1296))
states that the CPU control store deliberately contains a parity error at
17FD. The scan expects to stop two addresses later, at 17FF. A complete ROM
recovery must preserve and verify this exception against the correct hardware
revision; blindly correcting every parity mismatch would invalidate that test.
The physical dump includes 17FD, and its verification requires this to be the
sole parity exception. A 0DC pass is not yet claimed. See the
[comparison-failure report](dpm-comparison-failures.md).

On `e0477a0` the patched DB0 simulation completed with 118 TU58 reads.
It verified the CMT098 transfer, SID and VMB copy, printed
`VAX-11/750  DB0 BOOT OK` and halted at 301F. This checks the synthetic
boot sector separately from VMS startup.
