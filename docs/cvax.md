# CVAX and the VAXstation 3100

Start with the VAXstation 3100 Model 30 (KA42-A) and its built-in 1024 × 864 monochrome display. The first hardware milestones are the ROM banner, power-up tests and the T 60 circle and crosshatch pattern. DECwindows additionally needs a working OS, storage, input devices and display driver.

## CPU and microcode

[Bob Supnik's archive](https://simh.trailing-edge.com/dsarchive.html) has the [chip specification](https://simh.trailing-edge.com/semi/docs/cvaxspec.txt), [design specification](https://simh.trailing-edge.com/semi/docs/cvaxdesign.txt), [microcode documentation](https://simh.trailing-edge.com/semi/docs/cvaxudoc.txt), [sources](https://simh.trailing-edge.com/semi/cvax_ucode.html) and [tools](https://simh.trailing-edge.com/semi/ucode_tools.html). The design specification describes a 1,600 × 41-bit control store (8,200 bytes packed). The 45-bit assembly width in defin.mic is intermediate.

DEC MICRO2 1Q(01) assembled the 18 modules named in [b.com](https://simh.trailing-edge.com/semi/ucode/cvax/b.com), including [fpoint.mic](https://simh.trailing-edge.com/semi/ucode/cvax/fpoint.mic), omitted from the HTML index. The source defines CVAX.UREV = 6. Both passes completed with zero errors and warnings. All 1,590 logical words at 000–635 hex match between the listing and load file. The ULD body and all 571 listing lines containing `;=` placement annotations reproduced across fresh guest runs. Both are checked independently so a damaged placement directive fails verification even if the word values still agree.

## Reproduce the assembly

Use Python 3, Expect, a SIMH VAX-11/750 executable with TU and RQ support, and an installed VAX/VMS 4.7 RD54 development disk. The guest runs on a temporary copy of the supplied image, with a dedicated [CVAX] directory and no network or external disk writes. Use a clean image without prior CVAX2 outputs. A VMS installation kit alone is insufficient.

```sh
export CVAX_SIMH=/path/to/vax750
export CVAX_VMS_DISK=/path/to/development.dsk
python3 -B tools/microcode.py --model ka42a --fetch
make ka42a-verify
```

After the first fetch, `make ka42a` runs offline. With no environment variables, it reads `build/cvax/host/vax750` and `build/cvax/host/system.dsk`. The executable and all source inputs are checked against [inputs.tsv](../cpus/cvax/inputs.tsv). Keep DEC media, tools, sources and generated listings in the ignored local directories. The normal CI tests use synthetic inputs only.

The host concatenates the original source modules in DEC command order, pads 19,196 records to 128 bytes and supplies them and the assembler as separate read-only SIMH tapes. The guest assembles the combined input in VMS. The host reads ODS-2 variable records from the scratch disk, verifies both outputs, and writes these under `build/cvax/`.

| File | Purpose |
| --- | --- |
| `cvax2.uld` | Logical address and word records, followed by field definitions |
| `cvax2.mcr` | Assembly listing with source, allocation constraints and pass summaries |
| `assembly.json` | Module order and SHA-256 of the ULD after excluding the dated first line |
| `micro2.log` | Guest transcript including the MICRO2 completion message |
| `cvax2.u41` | DECSIM-style physical address and 41-bit word for each instruction in assembly order |
| `cvax2.map` | Logical to physical address translation and source labels |
| `cvax2.hex` | 1,600 dense 41-bit words for Verilog `$readmemh` |
| `cvax2.rows` | 200 word lines in ascending order, each with bit lines 0–327 from left to right |
| `allocation.json` | Branch counts, spare locations and artifact hashes |

## Physical control store

`make ka42a` runs MICRO2 and then the [local allocator](../cpus/cvax/calloc.py).
`make ka42a-allocate` rebuilds the physical outputs from an existing verified ULD and MCR without VMS.
`make ka42a-verify` recomputes and compares those outputs without changing them.
`make ka42a-test` also runs the [Icarus testbench](../tests/cvax_store_tb.v) against the real image.
CI uses generated test data.

`make ka42a-synth` checks Cyclone V memory mapping up to the LUT mapping stage.
Yosys 0.72 mapped this image to nine M10K blocks. Quartus fitting and timing remain unverified.

This implementation follows the [DEC allocation pipeline](https://simh.trailing-edge.com/semi/ucode/cvax/alloc.com)
for CVAX2 revision 6. It implements the directives used by that listing in Python.
The original PL/I and Pascal programs were consulted as source. No DEC-built U41 or mask dump was available for comparison.
The local first-fit algorithm can give different addresses to routines whose positions are flexible.
The ROM hash in the allocator checks reproducibility of this layout. It cannot establish a match to production silicon.

1. CALLOC1 rules recover 314 ALIGNLISTs, absolute positions and label relationships. Blank list entries leave slots available. Dispatch positions count only in the pattern's zero bits.
2. Fixed groups are reserved first. The allocator places related sets in 128-word pages, largest groups first among those with equal page choice. CALL must be followed by its return instruction on the same page because the hardware increments only seven bits (design spec §7.2.3).
3. Preserve all 12 hex digits from MICRO2 until encoding. The data path uses bits 44–17. The sequencer takes either an 11-bit physical jump or call destination, or a five-bit BCS and seven-bit page offset (§7.5). The verifier decodes the resulting MIB and checks all 848 jumps, 138 calls, 471 local transfers, 47 returns and 86 unconditional decodes.
4. CALLOC4 interleaves eight columns per bit. Even and odd addresses use adjacent word lines. The testbench independently reverses this mapping for all 65,600 cells and compares the [synchronous ROM](../cpus/cvax/cvax_store.v) against U41 at every microaddress.

The ROM samples the microaddress on a rising edge. Addresses 000–61F and 7E0–7FF select physical words.
The gap 620–7DF returns zero per §8. Ten spare implemented words are zero-filled by local convention.
POWERUP is at 000, SPEC.SH.LIT at 080, and IE.IID.STALL at 7FE. This is a standalone CPU component.
Microsequencer execution, CFPA and the KA42-A board remain separate work.

The [research inventory](cvax-references.tsv) records SHA-256, size and source URL for the archived references and firmware.

## Boards and firmware

| Target | Firmware | Hardware evidence |
|---|---|---|
| KA42-A, M30/M40 | ka42a_orig.bin, 256 KiB, V1.3 | [Maintenance guide](https://bitsavers.trailing-edge.com/pdf/dec/vax/3100/EK-285AA-MG-001_Vaxstation_3100_Maintenance_Guide_198902.pdf) and [MP02793 service prints](https://bitsavers.trailing-edge.com/pdf/dec/vax/3100/MP02793_PV3100_Jan89.pdf). Complete circuit coverage unverified |
| KA42-B, M38/M48 | ka42b_orig.bin, 256 KiB, V1.5 | [NetBSD model comparison](https://www.netbsd.org/docs/Hardware/Machines/DEC/vax/full.html) and [SIMH board logic](https://github.com/simh/simh/blob/76ffa0377bad16046f6d5e45027587b31e3f873a/VAX/vax420_sysdev.c) |
| KA655, MicroVAX 3800/3900 | ka655_orig.bin, 128 KiB | [CPU technical manual](https://bitsavers.trailing-edge.com/pdf/dec/vax/655/EK-KA655-TM-001_KA655_CPU_Module_Technical_Manual_Jan89.pdf) covers CFPA, both caches, memory controller, system support and Q-bus. [Maintenance manual](https://bitsavers.trailing-edge.com/pdf/dec/vax/655/EK-306A-MG-001_655Mnt_Mar89.pdf) |

Each patched KA42 image differs by three bytes and ignores 8-plane graphics test failures. KA655X differs by 796 bytes and changes diagnostics and memory limits. The manifest also lists storage and graphics option firmware. Only KA42-A was exercised.

[CVAX-60](https://simh.trailing-edge.com/semi/cvax.html) was an optical shrink. Model 38/48 and KA655 are natural follow-ons. Earlier KA650 systems and VAX 6200 also use CVAX, with different boards and buses. Model 76 uses Rigel.

## Reference run

Use a video-enabled SIMH vaxstation3100m30. From the directory containing ka42a_orig.bin, pass [console.ini](../models/ka42a/reference/console.ini) as the simulator argument. The test used SDL2 software video and the original ROM loaded explicitly. No disks are attached. SIMH executes VAX instructions independently of the DEC microcode.

## Observed Model 30 result

On Apple Silicon, SIMH at 76ffa037 with SDL 2.32.10 reached KA42-A V1.3 keyboard language selection after a 100 million instruction run with 16 MiB. The original ROM flagged tests F, E, D, C, B, 8, 5 and 1. This was a diskless startup with no saved NVRAM. The host build needed Clang -fwrapv on vax_fpa.c to get past a stall in op_cvtifdg. Interactive input, the alignment test and an OS desktop remain unverified.
