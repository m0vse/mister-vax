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

**The ULD is an intermediate file.** Preserve all twelve hex digits per word. MICRO2 emits high bits even above the declared 45-bit intermediate width. Truncating the output to 41 bits would lose information before physical placement. The assembly’s internal allocation step does not perform the [separate CVAX CALLOC passes](https://simh.trailing-edge.com/semi/ucode/cvax/alloc.com). The next step is to recover placement constraints from the MCR, allocate the addresses and apply fixups before checking the resulting U41 image against the chip specification. Matching production silicon and the separate CFPA implementation remain open.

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
