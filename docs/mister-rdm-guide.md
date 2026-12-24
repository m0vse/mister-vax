# VAX-11/750 RDM and TU58 hardware test

Source: `@REVISION@` · [Successful build and regressions](@CI_URL@).
This package has passed synthesis-RTL simulation, fitting and timing checks;
it has not yet been tested on a physical MiSTer.

## Install and reach MIC>

### Remote use

Install `Scripts/vax750-ssh.sh` once. Each start or disk command selects the most
recently modified nonempty `_Computer/VAX750_*.rbf` or `_Computer/VAX750.rbf`.
The last filename in alphabetical order wins a timestamp tie. Run
`bash vax750-ssh.sh core` to check the selection without restarting.
For a network share, wait until CIFS has mounted before launching.
SSH launches default to 2 MB for diagnostics. Use `--ram 8` to launch
with 8 MB or `--ram saved` to follow the saved MiSTer setting. Neither
changes the saved configuration.
On the MiSTer over SSH, run these commands from a login with a terminal
(`ssh -tt -p 2222 root@MISTER_IP`).

```sh
cd /media/fat/Scripts
bash vax750-ssh.sh list
bash vax750-ssh.sh start --live BE-S029O-DE.TAP
# Wait for the cartridge label before pressing Ctrl+D.
bash vax750-ssh.sh console
```

The FPGA uses ttyS1 at 115200 8N1. Leave the UART free of MIDI and modem
services. Type Ctrl+D in picocom, wait for `RDM>`, then type `TE/C` and
press Enter. Exit with Ctrl+A then Ctrl+X. Reconnecting preserves CPU
state. The paper display and keyboard work at the same time.

### Changing cartridges without a reset

Launch once with `start --live` for an empty slot, or specify a cartridge
as above. In a second SSH session on the same MiSTer, run

```sh
cd /media/fat/Scripts
bash vax750-ssh.sh list
bash vax750-ssh.sh mount BE-S030M-DE.TAP
bash vax750-ssh.sh eject
```

Wait for the tape light to go out before changing media. Wait for the
new label before issuing another tape command. The loaded monitor stays
in memory. A swap does not run TE/C or any other command. Only start and
disk load a core. The same --live flag works with disk and the panel options.

MiSTer Main can change cartridges through F12. Its command FIFO can load
a core, but has no equivalent command for swapping an image in place.
For SSH swaps, `--live` keeps `games/VAX750/.live/live.tap` open on S0.
F12 shows `live.tap`. The launcher writes the next cartridge into the
inactive 256 KiB bank and verifies it before switching the selector at
LBN 1024. The core polls the selector about once a second. Selecting a
regular cartridge through F12 or using Backspace detaches the live slot.
The SSH mount command then fails without reloading. Without --live, S0
uses the raw cartridge filename. Older download-only builds can still use
`VAX_TU58_SLOT=F2` with start.

Extra raw 262144-byte
TU58 images go under `games/VAX750/Cartridges` with simple filenames
containing letters, digits, dots, underscores or hyphens.

### Local use

1. Extract the ZIP and copy `_Computer` and `games` to the root of your MiSTer SD card.
2. Launch `@RBF@`. In F12 → **TU58 cartridge**, select `BE-S029O-DE.TAP`
   from the supplied diagnostic cartridges. Its label appears inside the TU58 slot.
3. Keep the key switch at **Local** and wait for the VAX console prompt `>>>`.
4. Press **Ctrl+D**. The original ROM performs its memory checks, prints the CPU
   status and displays `RDM>`. Keyboard input can queue while it starts.
5. Type **TE/C** and press Enter. Wait for the tape transfer to finish. Success is:

   ```text
   RDM> TE/C

   MIC>
   ```

Use `TE/C` with either diagnostic cartridge. It loads ECKAA and waits for
a command at `MIC>`. Plain `TE` starts the diagnostics immediately.
The [KC750 Mini Reference Guide, printed p.6](https://manx-docs.org/collections/hcps/kc750rm2.pdf#page=12)
lists both forms. The preserved RDM ROM also reached `MIC>` after two
tape reads with `TE/D` in simulation on the DPM tape. This spelling is
undocumented, and the observation covers only entry to the prompt.
The FPGA does not parse that command or replace the firmware's file services.
The panel stays visible above the paper-style terminal. Normal text comes
only from the firmware; there are no command hints or decorative banners.

The core renders a native **1024×768, 4:3** display. F12 → **Console columns**
selects **80** (the larger default font) or **132** (the full line in a narrower
font). Both modes show 24 lines at the same text height; 132 columns use a narrower
horizontal pitch.
Changing width preserves existing text without reflowing it; future output
wraps at the selected width. These are display settings, not an LA34 serial
printer emulation or a change to the original monitor's output formatting.

## Run the WBUS Data Integrity test

At `MIC>`, type **DI TE:3 3** and press Enter. The original monitor loads
ECKAB from the inserted DPM cartridge and executes test 003 once. A successful
run prints the monitor/module versions, followed by:

```text
03,
MIC>
```

There should be no `?ERROR` or unexpected clock-stop message. This bounded
test range returns quietly; `END OF PASS` is not expected. CI checks all six
32-bit patterns through the original monitor and actual synthesis RTL, plus
a fault run that must produce error 005C. @NATIVE_DPM@ Test 001 probes the optional PCS board and checks the machine-check path
when the board is absent. The entire suite
with plain `DI` remains under development.

## Replace or eject a cartridge

F12 → **TU58 cartridge** accepts a raw 262,144-byte `.TAP` or `.BIN` image.
The package includes 20 preserved diagnostic/update and console cartridges in
`games/VAX750/Cartridges`. Cartridge contents are stored in the MiSTer DDR3 memory.

Changing media leaves the VAX console running. In RDM mode it restarts the RDM. The slot shows `LOADING`
until a complete image arrives. Recognized tapes show their printed ID;
other valid images show `USER TAPE`. The pinned MiSTer framework supplies no
full filename. CRC32 selects known labels; package SHA-256 hashes establish
source provenance. Incomplete, oversized or nonsequential downloads remain
unmounted, preventing partial media from appearing loaded.

Open **TU58 cartridge** and press Backspace with the search field empty to eject. Press
Ctrl+D to return to `RDM>`. Reload a cartridge before using tape commands.
A service reset preserves the cartridge contents. Reload the DPM TAP file to restore that cartridge after replacing it.

The DPM cartridge's ECKAA-to-MIC> sequence and bounded DPM diagnostics are
tested in CI. The MIC board cartridge `BE-S030M-DE.TAP` also loads the
identical ECKAA monitor and executes original ECKAC V07.03. At `MIC>`, run
`DI TE:1 C` to exercise the first twelve MIC diagnostics on 462f5f5 and
later images. These passed on MiSTer hardware.

On the DPM cartridge, `DI TE:1F 20` still gives 009A in test 20,
subtest 02. At the next `MIC>` prompt you can retry `DI TE:20 20`
without a reset. To avoid the error on the first attempt, run these
commands in the same session, waiting for `MIC>` after each one.

```text
DI TE:1F 1F
DI TE:72 72
DI TE:20 20
```

Test 72 issues an instruction fetch that clears the backup stack pointer.
The original monitor completed this sequence in simulation. The direct
1F–20 sequence remains open. Starting test 20 from a freshly loaded core
is also a verified option.

The remaining preserved tapes include VAX-native
diagnostics, console bootstrap media and PCS updates whose hardware support
is still in development.
See `evidence/cartridges.json` for source URLs, descriptions, lengths and hashes.

## Existing console and tests

The CPU console starts automatically. Use **Panel Reset** with the key at
**Local** to return to it. At `>>>`, Ctrl+D hands the terminal to the RDM.
Use **Service** for CPU smoke tests and register downloads. See
`VAX-CONSOLE-AND-SMOKE-TESTS.md` for the manual checks.

If startup fails, record the displayed text, cartridge ID and key setting.

The original TU58 protocol and RDM register definitions informed the interfaces.
Complete L0006 schematics remain unavailable, so the functional maintenance
boundary is not claimed as a complete electrical reconstruction.
