# Original RDM firmware and diagnostic TU58 boot

The Micro DPM/MIC cartridges use an **8085 monitor on the optional L0006
RDM**, rather than VAX instructions. The existing CI diagnostic runner
interprets their pseudo-operations on the host and exercises the actual DPM/MIC
RTL. It does not execute the original 8085 monitor or boot a cartridge.

## Recovered firmware

The [Datormuseum VAX-11/750 restoration page](http://www.datormuseum.se/computers/digital-equipment-corporation/vax-11-750.html)
links an [RDM Intel HEX dump](http://storage.datormuseum.se/u/96935524/Datormusuem/VAX11-750/RDM.hex)
and an [accompanying disassembly](http://storage.datormuseum.se/u/96935524/Datormusuem/VAX11-750/RDM.dis.txt).
The site describes repairing the RDM and running microdiagnostics using a
TU58 emulator at 19200 baud. Its memory map places ROM at 0000–1FFF and RAM
at 8000–B7FF. The disassembly is useful for navigation; it also decodes data
as instructions and is not an authoritative instruction-by-instruction listing.

`firmware/rdm-rom.json` pins the downloaded file and decoded binary separately:

| Property | Value |
| --- | --- |
| ROM bytes | 8192, complete 0000–1FFF coverage |
| Identification bytes at 1FEB | `2/1/81 V=26` |
| Decoded binary SHA-256 | `44de6ae6f8cdaef0ea14d2df139f2e2cf47fb8a8eebef85c1ad1d7636860d95d` |
| Reset bytes | `MVI A,C2; STA F81E; JMP 0043` |
| Service entry at 0040 | `JMP 1E98` |
| Startup checksum | Sum of all 8192 bytes, modulo 256, equals zero |

The checksum loop at 0062–0075 starts at 2000, decrements HL, and adds every
ROM byte before checking zero. The dump passes this check as well as every
Intel HEX record checksum. These establish consistency of the downloaded
image, not an independent physical redump or successful firmware execution.

Run `python3 scripts/inspect_rdm_rom.py --fetch`. This verifies the pinned
source, rejects incomplete/overlapping/out-of-range HEX records, and writes
`downloads/rdm/RDM.bin`, byte-oriented `RDM.mem`, and
`reports/firmware/rdm-rom.json`. CI runs this in the firmware job, including
negative tests for corrupted records. Original firmware remains in the download
cache rather than being committed to this repository.

## Monitor linkage

The original DPM tape already supplies `ECKAA.EXE` V08.05, 11776 bytes.
The [ECKAA V08.07 listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf)
documents the RDM `TE` and `TE/C` entry routes and the 8400 load address
(PDF pp.16 and 46–47). V08.05 bytes also start with a jump at 8400.
Version-specific internal addresses must be checked against the actual tape.

The tape binary contains `CALL 0040` followed by inline request blocks. The
recovered ROM's dispatcher reads the inline length and operation, consumes
arguments, and adjusts the return address (1E98–1EC6). A plain 8080 control-flow
walker that treats bytes after every CALL as instructions will misread these
blocks. Tape read/open routines explicitly depend on RDM system services
(listing PDF pp.71–73); loading ECKAA into RAM alone will not supply them.

## First hardware boot milestone

1. Integrate and verify an 8085 RTL core, RAM, register decoding, UARTs and
   interrupt behavior, using this original ROM. Reach the real `RDM>` prompt.
2. Supply a TU58 serial device model backed by the pinned DPM cartridge.
   Verify initialization, packets, checksums, error responses and tape reads.
3. Execute the original RDM loader and ECKAA monitor, reach `MIC>`, and run
   WBUS test 003 against the DPM. Compare its transactions/results with the
   existing diagnostic regression.
4. Integrate cartridge selection and terminal ownership into MiSTer, synthesize
   and fit, then test the same sequence on hardware.

No 8085 RTL core or complete RDM peripheral implementation is integrated yet.
The L0006 circuit drawings remain unavailable; the recovered ROM improves the
software evidence but does not replace schematic verification of electrical
timing. Direct monitor entry with supplied service stubs would be an intermediate
experiment, not the cartridge-boot milestone above.

This path concerns the RDM Micro DPM/MIC cartridges. Booting VAX-native
standalone diagnostics through the VAX console is a separate path and depends
on additional VAX instruction and I/O support.
