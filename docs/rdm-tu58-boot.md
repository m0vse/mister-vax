# Original RDM firmware and diagnostic TU58 boot

The [original RDM console regression](rdm-console.md) now exercises corrected
8085 interrupts, four UARTs and command entry using the preserved ROM.
The [native TU58 regression](rdm-tu58.md) adds the cartridge protocol and
original loader, executing ECKAA through its `MIC>` prompt with the DPM RTL
attached. Running native monitor diagnostic commands remains the next step.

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
3. Execute the original RDM loader and ECKAA monitor and reach `MIC>`
   (now covered by the native TU58 regression). Next, run WBUS test 003
   against the DPM and compare its results with the existing regression.
4. Integrate cartridge selection and terminal ownership into MiSTer, synthesize
   and fit, then test the same sequence on hardware.

An existing 8085 core now runs the ROM's initial memory checks in a simulation
fixture, described below. No complete RDM peripheral implementation or MiSTer
RDM CPU integration is present yet.
The L0006 circuit drawings remain unavailable; the recovered ROM improves the
software evidence but does not replace schematic verification of electrical
timing. Direct monitor entry with supplied service stubs would be an intermediate
experiment, not the cartridge-boot milestone above.

This path concerns the RDM Micro DPM/MIC cartridges. Booting VAX-native
standalone diagnostics through the VAX console is a separate path and depends
on additional VAX instruction and I/O support.

## Existing FPGA CPU candidates

Initial source review and local testing, December 2026:

| Candidate | Evidence and current suitability |
| --- | --- |
| [apullin/xls_8085](https://github.com/apullin/xls_8085), FSM `i8085` | README declares MIT. At commit `c8f100dbbd8be6ecffc90a6ea565bad28c8ff620`, `make test-i8085` passes 60 tests locally. Provides RIM/SIM, serial signals and interrupt interfaces. Leading candidate for a ROM execution experiment; no independent complete conformance claim. |
| [malisaber/8085-Core](https://github.com/malisaber/8085-Core) | MIT-licensed VHDL, multiplexed bus and interrupt logic. ALU explicitly leaves DAA as a stub, so it needs work before acceptance as a general 8085. |
| [debtanu09/my8085](https://github.com/debtanu09/my8085) | MIT, but explicitly limited to 18 instructions. Insufficient for the RDM firmware. |
| [swarupJU/MicroP8085](https://github.com/swarupJU/MicroP8085) | Apache-2.0, educational subset; documented lack of interrupts prevents direct RDM use. |
| [scottlbaker/8085-SOC](https://github.com/scottlbaker/8085-SOC) | Describes a running FPGA SoC, but the inspected repository contains README/license and bitmaps without reusable CPU RTL. |
| [AMU-MTECH/8085-fpga](https://github.com/AMU-MTECH/8085-fpga) | Despite its repository name, the supplied design describes an 8080/vm80a. Additional 8085 behavior would be needed. |

Reusing a core is the preferred route. Its native tests are an initial filter;
acceptance must also cover the original ROM, interrupt acceptance/masking,
stack byte addressing, peripheral wait behavior and fault detection. The
candidate FSM exposes a separate two-byte stack-write port, so the RDM adapter
must support odd as well as even stack addresses. A read-only firmware audit
and a passing CPU unit suite do not establish a working RDM board.

## Original ROM startup regression

`python3 scripts/run_rdm_startup.py --fetch` fetches the pinned FSM core and
its upstream README, verifying each file against `firmware/rdm-cpu.json`.
The `rdm-startup` CI job runs the same test. CPU sources are cached under
`downloads/rdm-cpu/`, without changing or committing them here.

The baseline starts the actual core at reset address 0000 with the unchanged
8192-byte ROM. Behavioral RAM covers 8000–B7FF and initially contains A5;
the fixture never sets CPU registers or substitutes firmware instructions.
Registered memory reads and byte-addressed stack writes connect the core.
The ROM executes its initial RAM test, full additive checksum and patterned
RAM tests, reaching 00A2 after 17,019,402 core clock cycles locally. That
address is the call to the next initialization routine, before peripherals
are initialized. Successful execution must visit both patterned-test entry
points and the checksum success path, and leave startup status 00 at 8000.

Two fault runs exercise the original firmware's failure paths: a flipped
bit in ROM byte 1FFF must produce status FE, and a read fault at RAM 9400
must produce status FF. These are diagnostic status bytes at this checkpoint,
not a claim that an error message has appeared on a terminal.

Only the two initial maintenance/control writes are accepted before stopping;
other unmapped accesses fail. UARTs, interrupt sources and DPM connections
are not modeled. The reported cycle count is for the candidate FSM interface,
not physical 8085 T-state timing. Reports and simulator logs are under
`reports/diagnostics/rdm-startup/`. This regression establishes an initial
ROM-on-RTL execution milestone, not a working `RDM>` prompt or TU58 boot.

Source review of the unmodified upstream core found a qualification issue beyond this startup test: the
FSM wrapper checks `int_req` only in its halted paths, and those paths do not
drive a return-address stack write. Its normal instruction path does not
accept interrupts. The downstream corrections and
architectural regressions are described in [RDM console](rdm-console.md). The same repository's `j8085`
variant has a separate interrupt path with a stack write; that implementation
needs independent testing before use. Running its upstream suite at the same
pinned commit produces **64 passes and 2 failures**, tests 65 and 66: a POP
followed by an immediate register use reads stale data. The tests themselves
identify this as a known forwarding bug. The Makefile pipelines simulator
output through `tail`, and the bench finishes normally even on test failures,
so the shell exit status alone does not establish success. No repair or full
qualification of that variant is claimed. The upstream feature description
alone is insufficient evidence of interrupt correctness.
