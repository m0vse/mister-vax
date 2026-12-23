# VAX-11/750 MiSTer test image

**Start here.** This is an experimental CPU/front-panel test image for a
DE10-Nano MiSTer. It runs six short long-literal microprograms through the
actual DPM, MIC, control store and RDM interface. A VAX console prompt,
operating-system boot and a complete on-board CPU self-test are not available.

Image source: `@REVISION@`  
Verified build: [source CI run](@CI_URL@)  
Core file: `@RBF@`

## 1. Install and start

1. Extract the ZIP on your computer. Open its `mister-vax-test-…` folder.
2. Merge its `_Computer` and `games` folders into the root of your MiSTer SD
   card. On MiSTer Linux that root is normally `/media/fat`. Preserve the
   existing contents of those folders. Keep the guide and evidence on your
   computer for reference.
3. Select the supplied VAX750 `.rbf` from MiSTer's Computer menu.
4. Open the OSD, normally **F12**. Set **Boot device → A**,
   **Power-on action → Halt**, **Key switch → Local** and
   **Display → Front panel**. Saved MiSTer settings may override initial defaults.
5. Select **Core Reset (service)** once, then close the OSD.

The ROM is embedded in the RBF; no external ROM or tape file is needed.
The SDRAM module can remain fitted. This configuration uses on-chip memory
and does not require an SDRAM setting. Keyboard/OSD control is sufficient.

## 2. Initial panel check

Compare the display with the [RTL-rendered panel preview](guide/front-panel.png).
POWER should be green, ERROR unlit, and the selected positions A / Halt / Local
highlighted. RUN is deliberately gray: console program-mode state is not yet
implemented. Tape activity and remote FAULT/TEST/CARRIER indicators remain inactive.

Use the OSD to cycle Boot device A/B/C/D and all four Power-on action choices.
Check that the matching positions are highlighted. These selections reach the
DPM contacts; Boot and Restart selections do not currently start a VAX boot.
Return to A / Halt / Local for the CPU checks.

## 3. Run the CPU smoke tests

1. In the OSD choose **Display → Bus monitor**.
2. Choose **Key switch → Local**, then **Core Reset (service)** before each
   new CPU program. Leave the key in Local while loading files.
3. Choose **Load register writes** and load a file from
   `games/VAX750/Diagnostics/CPU/`. Close the OSD and allow two seconds to settle.
4. Read the fifth horizontal band, the **host-readback/status** row, using
   the [bus-monitor reference](guide/bus-monitor.svg). The rightmost eight
   displayed bit positions are the readback byte. Green is 1; dark is 0.
5. Record the byte against the table below. The program selects WH byte 0
   automatically after loading.

| CPU program | Expected WH, 32 bits | WH byte 0 / 1 / 2 / 3 | Initial visible byte, bit 7 → 0 |
| --- | --- | --- | --- |
| `literal-aaaaaaaa.RDM` | `AAAAAAAA` | `AA AA AA AA` | `10101010` |
| `literal-55555555.RDM` | `55555555` | `55 55 55 55` | `01010101` |
| `literal-33333333.RDM` | `33333333` | `33 33 33 33` | `00110011` |
| `literal-0f0f0f0f.RDM` | `0F0F0F0F` | `0F 0F 0F 0F` | `00001111` |
| `literal-00ff00ff.RDM` | `00FF00FF` | `FF 00 FF 00` | `11111111` |
| `literal-0000ffff.RDM` | `0000FFFF` | `FF FF 00 00` | `11111111` |

WH is the hardware WBUS holding register. These patterns exercise loading the
long-literal micro-order, its data path onto WBUS, capture into WH and stopping
at the end of the downloaded microprogram. The core does not display an
automatic PASS message. Use the host-readback row for the recorded results;
the other rows show live buses.

### Check all four bytes and the stop location

After a CPU program, use **Load register writes** again to load files from
`games/VAX750/Diagnostics/Inspect/`. **Keep the captured result: perform these
inspection loads without resetting or loading another CPU program.** The
three-byte selector files only select read-only register addresses; they do
not execute another microprogram or change the holding register.

| Inspection file | Expected readback / check |
| --- | --- |
| `wh-byte-0.RDM` | Byte 0 in the CPU table, least significant byte |
| `wh-byte-1.RDM` | Byte 1 |
| `wh-byte-2.RDM` | Byte 2 |
| `wh-byte-3.RDM` | Byte 3, most significant byte |
| `clock-status.RDM` | Bit 7 is 1, meaning stopped; bit 0 is not part of this check |
| `execute-pointer.RDM` | `C4` (pointer `04`, clock controls `11` in bits 7–6) |
| `trace-low.RDM` | `03` |
| `trace-high.RDM` | `18`; together with trace-low this is `1803` |

The status row also shows PARITY at bit 11, STOPPED at bit 10, B clock at bit 9
and M clock at bit 8. STOPPED should be green after the program. ERROR/PARITY
should remain clear. The running-clock levels are observations, not pass bits.

Repeat all six programs, resetting before each CPU program and inspecting all
four bytes before the next reset. In particular, the final two programs share
byte 0; their other bytes distinguish the 32-bit results.

## 4. Verify front-panel reset and key behavior

Use `literal-aaaaaaaa.RDM` as a visible nonzero CPU-state marker. Select
`wh-byte-0.RDM` after any other inspection so the displayed byte is `AA`.

1. **Local reset:** with Key switch Local, load the AA program, then select
   **Panel Reset**. WH readback should clear to `00`. Switch to Front panel
   to check that the ERROR lamp is clear.
2. **Secure lock:** return to Local, service-reset and reload the AA program.
   Set Key switch Secure and select **Panel Reset**. WH should remain `AA`.
   If necessary return to Bus monitor; changing the display does not reset WH.
3. **Service reset while locked:** while still Secure, select
   **Core Reset (service)**. WH should clear to `00`. This is the maintenance
   reset and deliberately remains available when the virtual panel is locked.
4. **Remote positions:** Remote and Remote-Secure should highlight their
   respective key positions and illuminate REMOTE. Remote permits Panel Reset;
   Remote-Secure locks it. Repeat the AA marker check to verify each case.
   A remote control connection is not implemented.
5. **Off:** choose Key switch Off. POWER should extinguish and the guest CPU
   should stay reset, with WH zero. Video and the MiSTer OSD remain available.
   Return to Local, restore A / Halt, then service-reset before another CPU test.

## 5. Record the result

Fill in `TEST-RESULTS.md`, including the displayed bytes for every pattern,
the reset/lock results and a photo of the Bus monitor if anything differs.
Include the image revision, MiSTer software version, video connection, input
device and any saved core settings. An unexpected red background indicates
the parity/error latch: record which file was loaded and the control-store row
before using service Reset and retrying from Local.

If no panel appears, record whether the MiSTer OSD still opens and whether
other cores display normally with the same video settings. If a program fails,
retry once with Local, service Reset and the same unmodified file, and retain
both observations. The package has no serial-console output or network RDM
transport to use as an alternative readout.

## What has been verified before packaging

The packaging check replays these exact RDM files through the actual MiSTer
`emu` byte downloader, CPU and display observer, including its backpressure,
all-byte readback and locked/unlocked reset checks. External HPS and PLL
inputs are stubbed for this simulation; the CPU and panel logic are the RTL
used by the fitted image.

The supplied RBF is copied unchanged from the successful linked CI run. The
fit passes internal setup/hold/recovery/removal timing with zero unconstrained
clocks and zero combinational loops. CI also passed original ROM IN.INIT,
all 124 comparisons in diagnostic 06B, and forty other FPGA diagnostics.
SPA 024 remains an explicitly recorded baseline failure. Full comparisons and
source/ROM hashes are in `evidence/`; those JSON files are CI records, not
additional files to load through the OSD.

The manual files cover the six CPU smoke programs above. Full ROM/06B and the
other adaptive diagnostics currently run in the simulation harness; this image
has no on-board interpreter for those complete tests. External board I/O timing
coverage and physical hardware validation remain open. The first hardware
results will come from your checks, rather than from the CI pass indication.

`manifest.json` identifies the RBF and each CPU pattern. `CHECKSUMS.sha256`
covers every packaged payload, including that manifest. On Linux use
`sha256sum -c CHECKSUMS.sha256` inside the extracted package folder; on macOS
use `shasum -a 256 -c CHECKSUMS.sha256`. A separate ZIP checksum is supplied
alongside the archive.
