# VAX-11/750 MiSTer — console and main RAM

Image: `@REVISION@`
Verified build: [CI run](@CI_URL@)
Core file: `@RBF@`

## Install and start

1. Extract the ZIP. Copy `_Computer` and `games` into the root of the MiSTer
   SD card, keeping existing files.
2. Select the supplied VAX750 RBF in the Computer menu.
3. In F12, set Key switch **Local**, Boot device **A**, Power-on action **Halt**.
4. Choose **Start VAX ROM console**. The menu closes automatically.

The original front-panel artwork stays at the top. Below it is a scrolling
terminal. After initialization, the actual CPU ROM should print:

```
00000000  03
>>>
```

This prompt comes from the unchanged VAX microcode. It is not a host-side
command interpreter. No extra ROM file needs loading. External SDRAM can
remain installed; CPU storage uses FPGA memory and main RAM uses MiSTer’s built-in DDR3.

[Combined panel and original-console preview](guide/rom-console-screen.png)

## Select and test RAM

F12 → **RAM** selects 128 KB, 256 KB, 512 KB, 1 MB, **2 MB (default)**,
4 MB, 8 MB or 14 MB. Changing size resets the guest and clears RAM; choose
**Start VAX ROM console** again afterward. Ordinary panel/service resets preserve
RAM. A console-start action waits for RAM initialization automatically.

Type these commands at `>>>`:

```text
D/P/L 1000 12345678
D/P/L 5000 89ABCDEF
E/P/L 1000
D/P/B 1001 AA
D/P/W 1002 BEEF
D/P/L 5000 89ABCDEF
E/P/L 1000
E/P/L 5000
```

The first examine should display `12345678`; the final two should display
`BEEFAA78` and `89ABCDEF`. The addresses deliberately force reads from RAM.
`/L` specifies longwords because the console remembers the last data width.

With **2 MB** selected, `E/P/L 200000` should report `?20` and return to
`>>>`. A following `E/P/L 1000` should still return `BEEFAA78`.
For another capacity, its first nonexistent byte address is the size in hex:

| RAM | First nonexistent address |
| --- | --- |
| 128 KB | `20000` |
| 256 KB | `40000` |
| 512 KB | `80000` |
| 1 MB | `100000` |
| 2 MB | `200000` |
| 4 MB | `400000` |
| 8 MB | `800000` |
| 14 MB | `E00000` |

## Interact with CPU registers

Type these commands on the MiSTer keyboard, pressing Return after each:

```
D/G 0 12345678
E/G 0
D/G 1 89ABCDEF
E/G 1
```

The examine commands should print:

```
      G      00000000      12345678
      G      00000001      89ABCDEF
```

Each command also returns the `>>>` prompt. These are actual CPU registers,
written and read through the original console microcode. Repeat `E/G 0` to
check that writing R1 preserved R0. Power-up register contents are unspecified;
always deposit before checking a particular value. Backspace and Ctrl/U can
edit/cancel a line. Shift and Ctrl keys are passed through the local terminal.

## Reset and diagnostics

**Core Reset (service)** leaves the console and returns to the readable
hardware diagnostic screen. **Start VAX ROM console** starts a fresh terminal
session and reruns console initialization. The console also stops when a
register-write file is loaded or CPU smoke tests are selected.

**Run CPU smoke tests** executes the existing six original microprograms.
Expect green **PASS — ALL 54 COMPARISONS**, CPU HALTED, and WH `0000FFFF`.
This remains a datapath smoke test, not the complete VAX CPU self-test.

The optional six `.RDM` CPU programs and eight register-inspection files are
included under `games/VAX750/Diagnostics/`. To check the panel reset lock:

1. From Local, service-reset and load `CPU/literal-aaaaaaaa.RDM` through
   **Load register writes**. WH should be `AAAAAAAA`.
2. Panel Reset in Local should clear WH. Reload the file after service Reset.
3. Choose Secure, then Panel Reset. WH should remain `AAAAAAAA`.
4. Service Reset must still clear WH while Secure. Off must extinguish POWER
   and hold the CPU reset; the MiSTer display remains available.

## Scope of this image

This is a maintenance entry to the real console: the original ECKAA
CMI-disable helper and ROM IN.INIT run, then the console's original entry point
is invoked. Full power-up microverify and memory sizing have not run.

CMI RAM supports physical-memory EXAMINE/DEPOSIT, byte/word writes and
nonexistent-memory error recovery. Boot devices, full UBI interrupts, PCS and
remote diagnostics remain unimplemented. Virtual memory, START, CONTINUE and
BOOT remain further bring-up work; service Reset recovers a stalled command.
ECC and memory-controller configuration registers are not implemented.
External UART routing is not implemented.

CI checks the real keyboard/ROM/CPU/console/terminal path, register and RAM round trips, partial writes, out-of-range recovery,
existing diagnostic comparisons, synthesis and analyzed internal timing. It
has not tested this RBF on a physical MiSTer. I/O timing against physical
peripherals remains incomplete; this is an experimental test image.

If the console fails, record the exact RBF name, panel lamps and last output
before resetting. If smoke tests fail, record the address, mask, expected and
received values on screen. Fill in `TEST-RESULTS.md` for a hardware report.

## Verify the download

From the directory containing the ZIP:

```
shasum -a 256 -c mister-vax-test-@SHORT@.zip.sha256
```

After extracting, enter the package directory and check its files with:

```
shasum -a 256 -c CHECKSUMS.sha256
```
