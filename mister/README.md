# Experimental MiSTer target

This target runs the independent KA750 CPU. Keep a known working core
for RDM diagnostics. This target starts with the HALT action, 2 MiB
of RAM and a 20 MHz system clock. The 80-column display mirrors the
CPU UART. Input currently requires the HPS UART at 115200 baud, 8N1.
The original panel graphics, keyboard and RDM are absent.

## Build and test

Use Quartus 17.0.2 for Cyclone V. From the project root, clone the
MiSTer template once. The preparation script extracts revision
`d6324f239f43d3b357ddcd82326e10533e32af6e` and retains its licence.

```sh
git clone https://github.com/MiSTer-devel/Template_MiSTer.git build/template
make mister-test
dir=$(sh mister/prepare.sh build/template "$CONTROL_ROWS" "$DD_ROM")
(cd "$dir" && ../board-test/run-board +dd)
(cd "$dir" && quartus_sh --flow compile VAX750)
```

The first test uses synthetic control words and a generated pattern for
the boot ROM. It drives the board wrapper with a model of HPS image
mounts, stalled DDR and a serial input. It checks the initial prompt,
cartridge ejection, a physical deposit, START and R5 after HALT.

The last three commands require private firmware inputs. Set
`CONTROL_ROWS` to the recovered CMT098 listing rows accepted by
`tools/cmt098.py` and `DD_ROM` to the 1024-byte DD bootstrap checked by
the script. Missing control words receive invalid parity. For VMS tests
include the reconstructed CRC restart rows from
`python3 -B tests/control_image.py --crc-restart`. The optional
`+dd` check executes the bootstrap through the first TU58 directory
request. Add `+tape=/absolute/path/to/CON03.TAP` alongside `+dd` to
serve all 159 sector requests at the board clock ratios and compare the
VMB memory image against the cartridge. The output file is `output_files/VAX750.rbf` inside the generated
directory. Treat it as containing firmware.

## Console check

The board uses the [MiSTer core DDR3 window](https://github.com/MiSTer-devel/SGIIndy_MiSTer/blob/master/docs/reference/mister-integration.md)
at 30000000 hex. On initial configuration the loader places the DD
bootstrap at FA00 in 128 accepted 64-bit writes. This reproduces the
testbench preload while the original BO.BOOT_SUB copy is incomplete.
CPU reset retains RAM and media. Reconfigure the FPGA if guest software
overwrites the bootstrap.

At the console, use carriage return after each command.

```
D/P 200 5507D0
S 200
E/G 5
```

Expect PC 00000204 with halt code 06 and R5 equal to 00000007.
For the DD test, mount a 256 KiB CON03 cartridge via F12. Use a
disposable disk copy for DUA0 because guest writes can reach the image.
Select CPU reset, wait for the prompt and enter the following commands.

```
D/G E 0200
S FA02
```

The first bootstrap character is `@`. The TU58 directory starts at
block 6. The disk units appear as DUA0 and DUA1. These steps exercise
the DD entry directly while automatic boot remains under development.
