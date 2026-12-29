# Experimental MiSTer target

The independent KA750 CPU starts with the HALT action, 2 MiB
of RAM and a 20 MHz system clock. The 1024×768 display mirrors the
CPU UART. Its 60 MHz pixel clock is exactly three times the system
clock. A 1248 × 802 total raster gives 59.95 Hz with custom blanking.
For direct VGA output, monitor support for this timing may vary. Use a local MiSTer keyboard or the HPS UART at 115200 baud, 8N1.
The keyboard sends US ASCII with both Shift and Control keys, Caps Lock,
Tab, Escape, Return, numeric keypad and DEC rubout (Backspace/Delete).
DEC software supplies echo. Menu keystrokes are suppressed. Arrow keys
and function keys do not send escape sequences on the paper console.
The front panel stays above 25 lines of paper. F12 → Machine settings → Console columns
selects 80 (default) or 132. Both show full lines at the same 21-pixel
glyph height, with 12- or 7-pixel character spacing. Both use the same
5×7 ASCII artwork. Switching pitch preserves the paper, hiding columns
81–132 in 80-column mode. This changes the local display only. Set the
host terminal width separately when needed. Both pitches retain the tractor
feed holes, dashed margins and top and bottom tear lines.

**F12 → Machine settings → CPU speed** changes speed while VMS runs. Choose 1x, 2x,
3x, 4x or Max (default). Only the CPU and FP750 change speed.
The interval timer, time-of-day clock, UART, memory and other devices
continue at their normal rates.

**Time of year.** Check the MiSTer Linux clock with `date` before loading
the core. A cold load samples MiSTer local time once. The guest can set
its own time and CPU Reset preserves it. Reloading the RBF picks up host
time again. Missing or invalid RTC data leaves the clock unset.

At the VMS prompt, check `SHOW TIME`. The VAX time-of-year register has
no year field. VMS also uses information from the system disk to determine
the year. An old disk may need a manual date correction. Standalone
BACKUP and installers can still ask for a date. See the
[OpenVMS timekeeping notes](https://www.digiater.nl/openvms/freeware/v70/vmsfaq/vmsfaq_004.html).

The 1x target is the 11/750 rating of 0.65 VUPs in
[DEC VAXcluster Systems, table C–1](https://manx-docs.org/collections/antonio/dec/MDS-2000-01/cd1/CLUSTER/VAXCTCG6.PDF#page=99).
The measured VMS 5.5-2 DCL scores were 0.8, 1.6, 2.2, 2.8, 3.2
and 3.4 at 40, 80, 128, 176, 232 and 256 enables per 256 clocks.
Interpolation gives 33, 65, 108 and 160 enables for targets of
0.65, 1.30, 1.95 and 2.60. Max enables every cycle. These are
estimates. Memory waits and the instruction mix affect the result.

**F12 → Machine settings → FP750 on reset** selects Installed (default) or Absent in
accelerator builds. Shut down VMS before resetting. The setting takes
effect on CPU reset or core startup. Absent selects the base processor
floating-point paths and makes MFPR ACCS return zero. The accelerator
remains in the FPGA fabric. Compare `@VUPS` at each speed and use a
floating-point workload to isolate the effect of the FP750.

F12 also selects boot device A–D, CPU reset and both panel switches.
**RAM on reset** selects 1, 2 (default), 4, 6, 8, 10, 12 or 14 MiB.
Shut down the guest before resetting. A menu change alone leaves the running
memory map intact. Reset applies the selected size without clearing DDR.
Use Halt for the first startup after a resize to avoid a warm restart with
a stale memory map.

* **Action** selects Halt, Boot, Restart then Halt or Restart then Boot.
  The restart settings search for a restart parameter block before falling
  back to the selected action. See EK-KA750-TD-002 p.108 and INIT.MIC.
* **Key** selects Local, Secure, Off, Remote or Remote Secure. Off holds
  the CPU in reset and preserves media. Both secure positions inhibit
  INIT (EK-KA750-TD-002 p.67). Remote uses the existing UART and Remote
  Secure also locks the panel. The four modem legends remain dark.

RUN shows
instruction dispatch. ERROR shows missing control store, parity or
unsupported execution. The red TU58 lamp follows transport activity.
The cartridge face shows the DEC part number or console name for known
images and `USER TAPE` otherwise. MiSTer supplies no filename, so the panel
checks the CRC32 of directory sector 6 on insertion and sector 273 only
to distinguish CON01 from CON04. These reads do not move the guest tape.

### Local RDM console

On RDM builds, select Local and Halt. At `>>>`, type Ctrl-D using
the keyboard or SSH. At `RDM>`, `SH/V` shows the original ROM revision
and `RET` returns to the same console session. No cartridge is needed.
The secure positions inhibit entry. Normal VMS input passes through
unchanged. DEC documents this transition in
[ULTRIX console(4)](https://ftpmirror.your.org/pub/misc/bitsavers/pdf/dec/vax/ultrix-32/4.0_Jun90/AA-LY17B-TE_ULTRIX_4.0_Reference_Pages_Section_4_Special_Files_Jun90.pdf#page=20).

The optional board build uses `KA750_RDM_DIR` pointing to the corrected
apullin/xls_8085 sources and the V26 museum ROM
listed in `mister/rdm_inputs.py`. The local copies are verified by SHA-256.
For the private board regression run `make rdm-test RDM_BOARD=build/...`
with the directory produced by `mister/prepare.sh`. The test uses a real
serial frame and PS/2 key events, and checks R0 across both transitions.
The in-tree 8251 holds TxEMPTY low until the final character completes.
The manual maintenance path implements WD, WBUS and WH. To exercise the
real monitor with a local tape 1 image, add
`ECKAA_TAPE=/absolute/path/to/BE-S029O-DE.TAP` to the make command.
The test enters the RDM from Halt, runs `TE/C` and `DI TE:1 2D`, and
checks the PCS test pattern, all 8,192 patch flag writes and WH byte order.
Add `DPM_SURVEY=1` to continue through additional groups in one monitor
session. A failed comparison ends that group. Subsequent groups still
run, and any failed or incomplete group fails the survey. Skips are
reported separately. A survey cannot establish an uninterrupted pass.

The first range keeps the scratchpad and backup stack live across
1F and 20. The test enables the board's FP arithmetic and DEUNA logic.
The six-entry backup stack wrap for pointer values 6 and 7 is inferred.
The DC610 condition code mux covers part of the published tables and
uses ECKAB vectors for additional pin behaviour. These inferences still
need independent confirmation. For the ALK serial paths see DC615 p.46
and EK-KA750-TD-002 pp.254–256 and 273 for carry, shift and divide setup.

DC615 ALUSO stores the serial shift output. DC610 ALUS<0> is a
separate condition-code latch (KA750 TD pp.263–264 and 277). The
shift tests use ECKAB 02C–032 alongside the ALPCTL chart and DPM10.
Some shift combinations are inferred from ECKAB, particularly the
interaction of ALUSHF and the multiply/divide orders. The full-width
FPLIT vectors come from ECKAB 7709–7714. The SRK latch inputs and
PHB branches sample the resolved WBUS, including RDM-driven data.

The DCS exercises the MSQ stack while the base ROM fetch is held.
ECKAB 065 checks the preceding control-store address on return.
IRD1TEST allows the same service arbitration as IRD1. DPM14/17,
DC617 tables 5–6 and ECKAB 3775–3777 and 3903–3905 specify the
service vectors and the active-low service and halt visibility pins.
The TOK transfer bit remains visible through the clock gap between
the status write and read (GA750 scan 349, ECKAB 4141–4145).

MP01024 DPM10 and the ALPCTL function chart on sheet D-BD-L0002-0-27
show the R bus bypass for all six ECKAB 009 operations. D and Q can load
independently. Tests 00C and 00D also require Q to see the selected R
source, including the long literal, and to expose its old value on WBUS
during exchange. See ECKAB scans 88–89 and 95–98.

For test 014, the active-low CF_STROBE captures the live instruction and
data size lines before the diagnostic word changes. The RDM then shifts
out that snapshot over VBUS. See MP01024 DPM21 E50/E58, ECKAB scans
117–119 and EK-KA750-TD-002 scans 155 and 221.

Public CI exercises the DCS wiring, parity, control store selection, clock,
address registers, WBUS and UART independently of private media.

The RDM loads one control byte and ten data bytes per diagnostic row.
The 64-word store has its own address counter. Each M clock latches an
80-bit word for the KA750 datapath. A pending memory transfer holds the
second B phase until the transaction retires. The RDM can stop on an
address match or a control byte and capture the resolved WBUS into WH.
The base microsequencer remains parked during diagnostic execution.
VBUS currently covers DISABLE HI NEXT and MSEQ INIT. Other probes,
additional maintenance functions and the remote modem remain incomplete.

See the KA750 Technical Description sections 2.1.2.3 and 2.3, ECKAA
register definitions pp. 13–15 and ECKAB scans 59–82. ECKAA V08.05's
bit routing table at tape offset `1C84` maps each logical CS bit to its
serial bit position. The printed U rows on scans 62–63 provide an
independent check of the resulting instructions.

## Display previews

Run `make panel-preview` from the project root with Python 3 and Icarus
Verilog. Open `build/preview/panel.html` locally to try every boot device,
action and key position independently, change pitch or show an empty,
loaded or active TU58. This viewer combines strips from simulated frames.
It does not send commands to the MiSTer. The files `build/preview/console80.ppm` and
`build/preview/console132.ppm` contain complete 1024×768 RGB frames
from the display RTL. PNG copies are generated alongside them. The bench supplies sample text and lamp states.
The 80-column example shows A, Halt and Local. The 132-column example
shows D, Restart then Boot and Remote Secure. Changing pitch on the
MiSTer leaves the switches alone.

## Build and test

Use Quartus 17.0.2 for Cyclone V. From the project root, clone the
MiSTer template once. The preparation script extracts revision
`d6324f239f43d3b357ddcd82326e10533e32af6e` and retains its licence.

```sh
git clone https://github.com/MiSTer-devel/Template_MiSTer.git build/template
make mister-test
python3 -B tests/boot_gap.py > build/boot-gap.rows
cat "$CONTROL_ROWS" build/boot-gap.rows > build/board.rows
dir=$(sh mister/prepare.sh build/template build/board.rows "$DD_ROM")
(cd "$dir" && ../board-test/run-board +dd)
(cd "$dir" && quartus_sh --flow compile VAX750)
```

The first test uses synthetic control words and a generated pattern for
the boot ROM. It drives the board wrapper with a model of HPS image
mounts, stalled DDR and a serial input. It checks the initial prompt,
cartridge ejection, a physical deposit, START and R5 after HALT.
Separate runs issue B, B/800, a reset with the Boot action and a software
reboot via TXDB function 0F02. All check 256 ordered ROM reads,
the full destination in DDR, 496 UNIBUS mappings, SP, R5 and execution
of a synthetic MOVL followed by HALT. Three more runs check a restart
block at zero with entry PC 400 and SP 200, then both fallback paths
after machine checks above 2 MiB. The pixel test transmits full lines at
both pitches and checks glyph height, feed holes, perforations and scroll.

The last three commands require private firmware inputs. Set
`CONTROL_ROWS` to the recovered CMT098 listing rows accepted by
`tools/cmt098.py` and `DD_ROM` to the 1024-byte DD bootstrap checked by
the script. Include the B and hexadecimal switch paths on CMT098
pages 135–136, 156–157, 165, 172, 180–181 and 186. Keep the page-zero
boot reconstruction separate from the transcription. Missing control words receive invalid parity. For VMS tests
include the reconstructed CRC restart rows from
`python3 -B tests/control_image.py --crc-restart`. The optional
`+dd` check executes the bootstrap through the first TU58 directory
request. Add `+tape=/absolute/path/to/CON03.TAP` alongside `+dd` to
serve all 159 sector requests at the board clock ratios and compare the
VMB memory image against the cartridge. Use `+auto` for power-on boot
or `+flags` for the B/800 path, which stops at BOOT58> before disk I/O.
The output file is `output_files/VAX750.rbf` inside the generated
directory. Treat it as containing firmware.

## Console check

The board uses the [MiSTer core DDR3 window](https://github.com/MiSTer-devel/SGIIndy_MiSTer/blob/master/docs/reference/mister-integration.md)
at 30000000 hex. CPU reset retains RAM and media. Each boot runs
the low-memory test, sets up the UNIBUS map and copies the 1 KiB
bootstrap from F20400–F207FF to FA00–FDFF. The ROM address range
comes from the EK-KA750-TD-002 physical memory map. The readback,
map loop and ROM copy in `tests/boot_gap.py` are reconstructed microcode
for the gap after scan page 140. The reconstructed loops use slots in
1400–1435 to leave the original RPB search free. Include the RPB paths
on pp.135–136 and 141–143 and the NXM return at 0EFD on p.925. Omit
0BBD from the input rows because the reconstructed map loop needs a
wrapper at 0BBD to preserve TEMP2 and adapt the return offset.
A failed readback stops at 1435.
The original failure handler remains unknown.

At the console, use carriage return after each command.

```
D/P 200 5507D0
S 200
E/G 5
```

Expect PC 00000204 with halt code 06 and R5 equal to 00000007.
For the DD test, mount a 256 KiB CON03 cartridge via F12. Use a
disposable disk copy for DUA0 because guest writes can reach the image.
Select CPU reset, wait for the prompt and enter `B` with boot device A.
Use `B/800` to pass hexadecimal 800 in R5 and stop at `BOOT58>`.
For automatic startup, mount the media first, set Power-on action to
Boot and select CPU reset. Changing the switch alone leaves the CPU
running. Halt remains the default so the console can wait for media. The console prints `%%`
during verification. The DD bootstrap prints `@` and requests the
directory at block 6. The disk units appear as DUA0 and DUA1.
To override the panel, enter `B DDA0` or `B/800 DDA0`. The four characters
after the space select the two-letter bootstrap ROM, adapter A–D and
a hexadecimal unit. The console searches the ROM headers at 256-byte
intervals, sets R1 and R2 to the adapter addresses, R3 to the unit and
R5 to the flags. See CMT098 PDF pp. 160, 162–163 and 172–174.
An unknown ROM prints `?33` and an invalid adapter prints `?34`.
The error printer is on p. 203. Include these paths in the private
control image when testing named boots.

The board regression uses four synthetic programs to check selection,
registers and execution from RAM. Its `+named=0` through `+named=3`
cases start with both errors and then boot DD, DB, DU and CS respectively
with a conflicting panel selection. For the original DD bootstrap, use `+dd +named=0 +tape="$CON03"` to
run through to `BOOT58>`.

### Optional initial L0008-YA contents

The default build starts with patches disabled.

For a cold boot, the board ROM generator reconstructs the MCESR branch
at 0F59. The mixed CCS/PCS listing (CMT098 IANDE.MIC scan 926, line
37694) prints a direct NEXT to 2B48. MP01390 PCS01 shows that disabling
patch redirection still allows a direct NEXT to select that bank. With
empty patch RAM, both the EVKAA high-address probe and the ECSAA probe
above installed RAM loop on parity errors. Scan 929, lines 37829–37838,
gives DEC's equivalent cache test at 2B6D and both original CCS exits.
The board generator uses that test after verifying the surrounding
words. This is a functional reconstruction pending an independent
base PROM readback. Raw transcription and survey output remain unchanged.
The normal PCS redirect from 0F7D still applies after loading CON03.

To preload the writable
patch store in a private build, set `KA750_PCS_TAPE` to the verified
CON03.TAP path when running `mister/prepare.sh`. Include the five
`pcs*.hex` files in the Quartus project directory. These contain DEC
firmware and stay local. The packer checks the whole cartridge before
reading the 22 blocks of PCS750.BIN starting at block 152.

This FPGA option starts with the 8192 flags and 1024 rows already loaded
and enables them on reset. It leaves the base control store and the
bootstrap ROM unchanged. As on the programming interface, reset retains
the RAM contents. Reload the RBF after an interrupted patch download.
With CON03 mounted the DEC loader can still replace the contents.
With an empty drive the DU ROM prints `@?` and continues to disk.
The private board bench accepts `+notape +direct +auto` to check the
first DUA0 request. The standard cartridge route is below.

### Direct disk bootstrap

With the 1 KiB ROM set checked by `prepare.sh`, mount CON03 and a writable
copy of the system disk before booting. Use one of these routes.

| Disk slot | Command at `>>>` | Panel device for automatic boot |
| --- | --- | --- |
| DBA0 (RH750, RP06) | `B DBA0` | B |
| DUA0 (MSCP, RD54) | `B DUA0` | C |

For the panel route select the device, set Power-on action to Boot and
select CPU reset. Leave the cartridge mounted. Both disk ROMs use the
common TU58 loader for PCSLOD and the patch image. After 69 TU58 reads
the ROM reads disk block zero. A disk with its own bootstrap is required.
A blank target or a disk containing only a kit is insufficient.
The command route overrides the device switch for that boot.

For a local simulation with private media, use the prepared board
directory and the corresponding test binary. The first command exercises
automatic boot from C. The second enters `B DBA0` and checks the installed
system through the login prompt. The bench opens each disk read-only
and keeps writes in memory.

```sh
(cd "$dir" && ../board-test/run-fp +dd +direct +auto +tape="$CON03" +disk="$RD54")
(cd "$dir" && ../board-test/run-fp +dd +direct +dbboot +login +tape="$CON03" +disk="$RP06")
```

CI exercises both routes to all disk ROM entry points with synthetic
headers and programs. The complete VMS tests require private media.

An execution-buffer read beyond the fourth ROM can fail while the
console prints an error. The buffer retains the failed read status until
a PC load discards it or a consumer selects that word. DC628 gives
MSRC XB and BUT XB separate bus-error requests (EK-KA750-TD-002
pp. 116–118, 227).

## Remote launch

Install `ka750-ssh.sh` and [install-rbf.sh](install-rbf.sh) under
`/media/fat/Scripts`. Use `/media/fat/_Computer/VAX750_YYYYMMDD.rbf`
with an eight-digit build date. Keep time and commit IDs in local build
records. Both Zaparoo and SSH use `_Computer/VAX750`.

To stage a verified build from the host, substitute its build date and
SHA-256 digest in the following command.

```sh
ssh "$MISTER" "sh /media/fat/Scripts/install-rbf.sh $BUILD_DATE $SHA256" < VAX750.rbf
```

The installer checks the transfer before replacing the same day's file.
It leaves the running FPGA unchanged. Reload the core to use the new image.
Remove older timestamp-and-hash variants from the core directory as they
can sort after the date-only filename.

After connecting with SSH, preview the slot assignments using `show`.
Use `start` to reload the FPGA. Both accept a cartridge path and three
optional disk paths (DUA0, DUA1, DBA0) relative to `games/VAX750`. A dash leaves a slot
empty. With no arguments, the launcher selects the console cartridge
and leaves all disks empty. The generated MGL uses absolute paths because
Main can resolve relative names outside the VAX750 media directory.

```sh
cd /media/fat/Scripts
sh ka750-ssh.sh show Cartridges/console/CON03.TAP Disks/working-copy.dsk
sh ka750-ssh.sh start Cartridges/console/CON03.TAP Disks/working-copy.dsk
sh ka750-ssh.sh console
```

### Distribution CDs

F12 → DUA1 CD override (read only) mounts a raw .iso on DUA1.
The core exposes the contents as consecutive 512-byte MSCP blocks and
forces hardware write protection, even on writable shares. The underlying
DUA1 disk becomes visible again when the CD is ejected. Dismount the
volume in VMS before switching media. This requires a VMS-readable image
such as a Files-11 ODS-2 volume. There is no ISO 9660 conversion or
emulated SCSI CD drive. Use a separate, disposable DUA0 target.

```sh
sh ka750-ssh.sh show --device C --action halt --key local --ram 8 Cartridges/console/CON03.TAP Disks/target.dsk Disks/OpenVMS552.iso
```

Check that the CD uses index 4. Use `start` to reload the core, then
`B DUA1` for bootable standalone media. The optional board simulation
accepts `+dd +direct +large +iso +tape=CON03.TAP +disk=OpenVMS552.iso`
for a read-only boot probe. Keep disc images outside version control.

For the V5.5-2 kit, use the board simulator with the full control store
and local media. The following are two independent runs. Both open
host images read-only and keep DUA0 writes in an in-memory overlay.
The first run cannot populate the host image for the second run.

```sh
./Vmister_tb +dd +direct +ram8 +cdkit +bootcd +tape=CON03.TAP +disk=blank-rd54.dsk +kit=OpenVMS552.iso
./Vmister_tb +dd +direct +ram8 +cdkit +tape=CON03.TAP +disk=restored-rd54.dsk +kit=OpenVMS552.iso
```

The first boots DUA1, runs standalone BACKUP with verification and
checks for completion and disk transfers. The second needs an RD54
already restored from VMS2055.B. It boots DUA0, answers both date
prompts, accepts the system volume label and checks for CD reads
after selecting DUA1 and confirming the mount. Add `+vms552files` to
the second command to select VMS library and optional files, decline
DECwindows, confirm the choices and wait for both restores and the
cluster question.

Add `+vms552params` to the second command for a standalone installation
through AUTOGEN SETPARAMS. This selects the base system by default.
Combine it with `+vms552files` to include the library and optional files.
The test declines cluster membership and license registration. It uses
random temporary account values in the disposable overlay, suppresses
serial logging during account setup and checks for disk writes and the
SETPARAMS completion message. It does not save a bootable disk. These
optional runs require local media and are separate from public CI.

### Panel settings

Panel options go before the filenames. For example, preview a DUA0
automatic boot with a local key and 132 columns. Replace `show` with
`start` to launch it.

```sh
sh ka750-ssh.sh show --device C --action boot --key local --columns 132 \
  Cartridges/console/CON03.TAP Disks/working-copy.dsk
```

| Option | Values |
| --- | --- |
| `--device` | `A` (DD), `B` (DB), `C` (DU), `D` (fourth ROM slot) |
| `--action` | `halt`, `boot`, `restart-halt`, `restart-boot` |
| `--key` | `local`, `secure`, `off`, `remote`, `remote-secure` |
| `--columns` | `80`, `132` |
| `--speed` | `1`, `2`, `3`, `4`, `max` |
| `--fp750` | `installed`, `absent` |
| `--ram` | `1`, `2`, `4`, `6`, `8`, `10`, `12`, `14` MiB |

Omitted options leave Main's saved settings in effect. Main applies MGL
options before mounting the media, so the first boot may see empty drives.
For an explicit boot or restart action the launcher requests one CPU reset
one second after the last mount. Choose `--key local` or `--key remote`
for this to work. Secure inhibits INIT and Off holds reset. For a manual
boot choose `--key local --action halt` and enter `B DUA0` once the images
have loaded. These options need a Main build with MGL option and reset
support. The launcher does not edit the saved configuration file.

Install `ka750-paste.py` alongside the launcher.
The default `sh /media/fat/Scripts/ka750-ssh.sh console` uses
Python 3 and the same 115200 baud UART. It waits 10 ms between bytes
and 100 ms after Return, honors incoming XON/XOFF, and converts LF
or CRLF to a single Return. The explicit `console --paste` form also works.
For unpaced picocom input use `console --raw`.

At the VMS prompt type `CREATE VUPS.COM` and press Return. Paste just
the file contents, including the leading dollar signs on DCL lines.
Wait for the last line to echo, then press Ctrl-Z on a new line.
Use `TYPE VUPS.COM` to check the newest version before running it.
Ctrl-C or Ctrl-Y drops pending paste input and sends that control
character. Ctrl-A then Ctrl-X leaves the paced console.

Press Ctrl-A followed by Ctrl-X to exit picocom. If the console prompt
has already gone by and the CPU is halted, enter `E/G 0` and press Return
to examine R0 and see a fresh `>>>`. The board build checks the empty
Return path in CONSOL.MIC pp. 159–160 (CMT098 scan 157–158). Include
0928, 092C, 0930, 08D6, 08D7, 0974 and 0975 in the private listing.
The `+empty` regression sends a blank line on the UART and another via
the keyboard, then checks R0 through the same console. This tests the
halted console. VMS handles line editing itself once booted.

Use F12 for hot swaps. The launcher
generates a new MGL for each start. Existing RDM diagnostic launchers
and images remain separate.

## Private disk regression

With the recovered control store and DD ROM, the following command
runs the wrapper at the hardware clock ratios. Use a 159,334,400-byte
raw VAXVMS047A RD54 image. The model opens it read-only, rejects
writes and fails if the guest touches DUA1.

```sh
(cd "$dir" && ../board-test/run-board +dd +tape="$CON03" +disk="$VAXVMS047A")
```

Use absolute media paths. The local run reached the VAX/VMS V4.6
banner and the beginning of the date prompt after 661 DUA0 reads.
This verifies the bootstrap on the installation media. Interactive
installation and a login from the installed disk are separate tests.

For a private two-drive check, use the restored REQUIRED image on DUA0
and the distribution kit on DUA1. Both must be raw RD54 images.

```sh
(cd "$dir" && ../board-test/run-board +dd +direct +tape="$CON03" +disk="$REQUIRED" +kit="$VAXVMS047A")
```

The test issues `B DUA0`, answers both time prompts, selects DUA1 and
declines the cluster options. It requires at least 128 kit sector reads
after selection and 64 system disk writes after the cluster questions.
The simulation keeps DUA0 changes in memory and write-protects DUA1.
The local run reached the date prompt after 603 DUA0 reads. VMS reported
`VAXVMS047A   mounted on _DUA1:` and `Restoring library saveset.` The test
stopped at 128 kit reads and 135 system disk writes, before account setup
and completion of the restore.

Add `+restore` to continue through the library and optional savesets.
This longer check requires both restore messages in order, rejects a retry
and waits for the account setup announcement and system disk readback.
It neither supplies credentials nor saves the resulting filesystem.
The private MiSTer wrapper run reached that announcement with 64,909
kit reads, 57,360 DUA0 writes and 29,341 overlay readbacks. The physical
installation and first login remain separate checks.

CI uses `make dual-disk-test` with synthetic
images to check the last sector on both drives, write protection and
readback through the same HPS model without DEC media.

## Installing on a separate system disk

Use writable copies of the two RD54 images. DUA0 must already contain
the restored VMS046 REQUIRED saveset. DUA1 holds the distribution kit
labelled VAXVMS047A. The operating system version on the bootable base
can differ from the kit volume label. The MiSTer can write to both files.
Keep the original images outside these slots.

```sh
cd /media/fat/Scripts
sh ka750-ssh.sh start Cartridges/console/CON03.TAP Disks/VMS046-install.dsk Disks/VMS047A-kit.dsk
sh ka750-ssh.sh console
```

Select Local, device A and Halt. At `>>>` enter `B`. Use carriage return
to submit each answer. The tested standalone setup used the following
responses.

| Prompt | Response |
| --- | --- |
| First date and time | `25-DEC-1989 12:00` |
| Installer date and time | `25-DEC-1989 12:01` |
| Drive holding distribution kit | `DUA1:` |
| More information on cluster disks | `N` |
| Generate a cluster common disk | `N` |

Choose your own account passwords and confirm each one privately.
Allow AUTOGEN to finish and the system to dismount its volumes.
For a separate boot after a clean shutdown, keep CON03 and the modified
DUA0 image mounted and enter `B` at the console. Answer the time prompt.
Once the SYSTEM startup job terminates, press Return for `Username:`.
A manually initiated boot and an automatic AUTOGEN reboot are separate
checks.

For a private simulation on an already installed standalone system,
use the same board build with the installed image as DUA0.

```sh
(cd "$dir" && ../board-test/run-board +dd +login +tape="$CON03" +disk="$INSTALLED_RD54")
```

The model keeps the file open read-only and records changed sectors
in memory for the duration of the run. It waits for the VMS banner
and supplies the time if asked. With a valid clock VMS can finish
startup without asking. In either case the test waits for the startup
job to terminate, sends Return and checks for the login prompt and
disk writes. For the V5.5-2 installation described above, add
`+direct +ram8 +vms552date` to select DUA0 with 8 MiB and supply
27-DEC-2026 if prompted. Other login tests use 25-DEC-1989. Add `+keyboard` to enter the register command
and final Return via MiSTer key events. Add `+reboot` to initiate boot
from a kernel TXDB write after START. Neither test enters credentials. Only the
simulation uses this temporary overlay. MiSTer guest writes persist.

### Verification on the independent core

A private simulation of the installer ran from V4.6 and the V4.7A kit
through AUTOGEN, the kernel TXDB 0F02 reboot, the DD ROM copy and
startup to `Username:` in one run (4,022,099,544 cycles). This bench
supplied the initial DD bootstrap in memory, accelerated serial traffic
and idle time, and automated installer responses. The reboot used the
ROM. After AUTOGEN, be ready to enter the date and time again.

A separate MiSTer wrapper simulation booted an installed disk with
the board clock ratios and DDR stalls. Both serial Return and a local
keyboard Return reached `Username:`. The keyboard run recorded 19
sector writes and 12 readbacks from the temporary overlay. Neither run
verified an authenticated session or the physical board.

### FP750 development

Run `make fp-test` for the standalone L0001 circuits from DEC MP01269,
sheets FPA01–21 (PDF pages 12–32).
The two DC612 carry circuits on FPA06/07 use binary mode as wired
on L0001. See EK-GA750-RM-001 pp. 110–114 for the CLA equations,
pin polarities and mux selection. The tests cover all 131072 binary
propagate, generate and carry-in combinations, increment propagation,
and branching on DONE NEXT and CLEAN FOV from fraction slice inputs.

The eight DC638 arithmetic slices take overlapping eleven-bit ABUS
windows and BBUS bytes. They drive the two carry networks, FPBUS,
fraction sign and overflow. MP01269 documents the connections. The
internal fine right shift, complement and negative-result correction
are inferred for aligned add/subtract. Tests compare these paths to
wide arithmetic, including discarded tails and carries across all eight
bytes.

FPA08 shows the CSBUS nibbles feeding E97 and E88. The RTL captures
these on a decoded multiply start, then supplies three MIER bytes for
F or seven for D. Keep the unpacked fraction on NSBUS stable, with
the low 32 fraction bits zero for F. Set both operands' hidden bits
for normal values. FPA16 signs and the MBUS and WBUS exponents must
be ready on the start edge. Synthetic control words select an unshifted
unsigned add and use LDPPR and PPOEN to clock and consume products.
The RTL returns the high 56 bits of each sum to the adder. The bench
checks the full 112-bit product, clock holds, PPR reloads, INIT and
back-to-back operations. It also checks packed VAX words after rounding
and the separate overflow, underflow and reserved operand outputs.
Sample these only when `multiply_valid` is high. The result stays
valid until INIT or the next accepted start.

The multiplier sequencing and packed result are functional models.
The DC639 MR/MM/Q truth table and original control words are unknown.
Start and precision are explicit inputs on the standalone controller.

The experimental CPU configuration enables `WITH_FP_ADD` for add,
subtract and compare, `WITH_FP_DIV` for divide and `WITH_FP_MULF` for multiply.
`WITH_FP_MULD` follows `WITH_FP_MULF` unless overridden. Together these
select the FPA IRD paths for the 16 F/D arithmetic opcodes 40–47 and
60–67 and the CMPF and CMPD opcodes 51 and 71. WITH_FP_CVT adds the 16 conversion opcodes
48–4E, 56, 68–6E and 76, bringing the total to 34. See CMT098 scan
pp. 400–404, 426–430, 1127–1131 and EK-KA750-TD-002 pp. 2-16–17.
For double precision, OS.FIDRED supplies the first longword. A register
second operand uses a combined MBUS/WBUS transfer followed by WBUS
alone. A memory second operand uses successive MBUS transfers.

The CPU interface shares one set of eight fraction slices, the carry
chain and a rounder. Add/subtract aligns the smaller operand with eight
extra bits and tracks discarded bits for a borrow. Right alignment
follows the four DC637 lanes on FPA03 (MP01269, scan 14). E98,
E83, E89 and E105 each receive every fourth CSBUS bit. The high
four shift bits select a multiple of four, then S1 and S0 select the
fine position. All exponent gaps take one enabled alignment clock.
The internal logic and combined sticky result are inferred. The
standalone test checks each input bit at all 256 gaps.

For normalization after cancellation and integer conversion, FPA14 E61
and E62 receive CSBUS63:56. The CPU model infers a count of up to
eight leading zeros per enabled clock. The FPA03 lanes advance by
whole nibbles and the overlapping fine shift on FPA06/07 selects
the final position. Bits 64–66 retain the high end of the intermediate
result. The tests cover every high byte with each possible lower bit
and compare cancellation at each F and D fraction position. The PROM
truth tables and exact cycle counts have not been recovered.

Divide uses restoring
subtraction with 25 or 57 quotient bits including the rounding bit.
These are functional controls. Original PROM sequencing and timing
remain unknown. FPAWAIT holds writeback until the answer is valid.
The CPU reads one or two longwords on WBUS and updates NZVC.
CVTFD and CVTDF read condition codes separately after the data words.
Signed byte, word and longword inputs use the common normalizer.
The reverse path shifts the fraction to the integer boundary and retains
a guard bit for CVTRFL and CVTRDL. Integer overflow sets V while N and Z
reflect the stored width. Tests check the transfer orders, both sides
of a rounding tie and suppression of writes for reserved operands.
Comparison uses the unrounded difference to set N and Z. A difference
outside the representable range cannot trigger a range trap on compare.
If the second operand needs CPU microcode, the register path preserves
the low half from TEMP0 in TEMP1 for OS.DRED (pp. 1119–1121, 1127–1129).
The CPU fallback also clears the FPA register marker FLAG0 before
FLOAT.MIC uses it to select addition or subtraction. Both comparison
opcodes and the eight three-operand F/D arithmetic instructions run through
169 source-mode pairs each. The two-operand arithmetic instructions
also cover all 13 source modes against 11 writable destination modes.
For each of the 16 conversion opcodes the bench checks the same 143
pairs, including auto increment by operand size, pointer increment by
four, indexed scaling, byte enables and the number of accelerator reads.
The FI path waits for the destination at LOD.INC. The delayed XB test
invalidates the next instruction byte at 04E4 before a CVTDx dispatch. A separate bench compares 4,096 F/D multiply and divide
results against integer products and quotients with remainder. Faults
suppress stores and redirect to the CPU routines for reserved operands,
division by zero, overflow and enabled underflow. The full FPA trap
circuitry and translation fault restart remain unverified.

CI uses synthetic CPU control words. The CPU arithmetic cases also
passed locally with the interface words from CMT098 scan pp. 400–404
and the original operand routines. Tests include both halves of D
writeback and consecutive D/F/D instructions sharing a memory
destination. A separate bench checks 4,536 add/subtract cases against
exact 313-bit integer sums, covering all nonzero exponent gaps and
clock stalls. The integer conversion bench checks 10,240 F/D inputs
across all exponents and 6,912 signed byte, word and longword inputs.
It stalls the accelerator clock and checks both halves of D results.
The default MiSTer build leaves the accelerator disabled.

### Experimental arithmetic build

Use the same private inputs as the normal board build, including the
FLOAT.MIC interface and OS.FIDRED / OS.FIDMOD words. The preparation
script checks the relevant bus orders and waits before enabling the
arithmetic paths. The board reports the option installed through
MFPR ACCS. This indicates the selected configuration. Full FP750
diagnostics and PROM-level compatibility remain outstanding.

```sh
make mister-test
dir=$(KA750_FP_ARITH=1 sh mister/prepare.sh build/template build/board.rows "$DD_ROM")
(cd "$dir" && ../board-test/run-fp +accs && ../board-test/run-fp +fp)
(cd "$dir" && quartus_sh --flow compile VAX750)
```

For a quick check at the halted console, deposit MFPR #ACCS,R8 and
HALT. This overwrites physical 200–203 and R8. DEC's routine branches
at 0E28 to 0FFE when installed and 0FFF when absent (MPRCHM.MIC
pp. 878, 883). Expect a halt at 204 and R8 equal to 1 in the
accelerator build, or 0 in the base build.

```text
D/P 200 5828DB
S 200
E/G 8
```

To repeat the arithmetic test at the halted console, enter the commands
below. They overwrite R2–R11 and physical addresses 200–21B (hex).
Use a fresh session before booting an operating system.

```text
D/G 2 4080
D/G 3 40000
D/G 4 4100
D/G 5 0
D/P 200 56545261
D/P 204 44565462
D/P 208 54465654
D/P 20C 58567656
D/P 210 6B585856
D/P 214 5A6E5A58
D/P 218 5A
S 200
E/G 6
E/G 7
E/G A
```

The program executes ADDD3, SUBD2, MULF2, DIVF2, CVTDF, CVTFD, CVTRDL,
CVTLD and HALT. Expect `0000021A  06`, R6 = `00004080`, R7 = `00040000`
and R10 = `00004080`. The RTL test checks all 14 accelerator transfers. Matching
console output alone cannot distinguish hardware acceleration from
the CPU microcode routines.

The tests use synthetic PROM contents. They check the seven 8×8
multipliers and 64-bit partial product register, BBUS selection, short
literals, dirty-zero correction, normalization and exponent routing,
signs, reserved operands, dispatch, branching and clock timing.
E69 D10 and E142 D03 appear open and are modelled as TTL high.

`ka750_fp_control` accepts the ten 512×8 control ROMs as an 80-bit
word in physical pin order. Byte zero is E15 and bit zero is D0.
The caller supplies the B edge, M enable and synchronized phase.
General left shifts outside normalization, rounding controls and
fraction register controls remain incomplete. The PROM-level bench still accepts external ABUS and sticky
pins while the arithmetic path implements right alignment. The DC641 exponent ALU, DC642 quick aligner and
DC643 condition-code logic remain at their pin boundaries. FPA18 E13 disables the ten PROM
outputs while the clocked addresses continue to update. The simulation
assumes high TTL inputs when undriven, without an external fixture. No original FP750 PROM data
has been verified.

For raw programmer reads, use
`python3 tools/fp750_proms.py --board build/l0001-chips build/l0001`.
Omit `--board` for the original fourteen control and sign sockets only.
Keep private files under `build/`. Name each file by socket (for example
`E15.bin`), with one byte per address in ascending order and D0 at
bit zero. Use physical levels, including active-low signals. The loader
checks lengths and writes ten hex files in board mode. It cannot verify provenance
or detect a swapped chip of the same size.

| Function | Sockets in order | DEC parts (MP01269 PDF pp.10–11) | Bytes per socket |
| --- | --- | --- | --- |
| Store bytes 0–9 | E15 E16 E17 E19 E20 E22 E23 E21 E18 E24 | 23-043D2-00 through 23-052D2-00 | 512 |
| Opcode | E56 | 23-053D2-00 | 512 |
| IRD | E32 | 23-074B1-00 | 256 |
| Branch | E37 | 23-328A1-00 | 32 |
| Sign | E41 | 23-626A2-00 | 256 |
| WCTRL | E6 | 23-621A2-00 | 256 |
| Exponent packing | E8 | 23-968A9-00 | 512 |
| Shift and normalization | E61 E62 | 23-056F2-00 and 23-057F2-00 | 2048 |
| Sticky bit | E143 | 23-971A9-00 | 512 |

The packed-image test uses synthetic socket files to fetch INIT at
03F, dispatch through E32, load a sign via E41, branch using E37 and
check every byte of the destination control word. It also checks the
WCTRL, exponent, normalization and sticky-bit PROMs at selected addresses.


## RH750 and DBA0

F12 → Mount DBA0 connects a single MASSBUS drive. Use a writable
scratch copy or mount read-only. Never attach one file to two drives.
The adapter appears at F28000 after the first supported mount and
stays installed through eject. Its drive registers start at F28400
and its 256 map entries at F28800. Transfers use the CMI memory path.
The BR5 interrupt uses SCB offset 150 hex. See EK-KA750-TD-002
pp. 202 and 205–206, MP01045 sheet on page 8 and EK-D5283-SG-002
pp. 80–84. Seeks are immediate. Sector headers, ECC, maintenance
timing and additional MASSBUS units are outside this implementation.

Raw image size selects geometry. RP04 and RP05 have the same size
and report as RP04.

| Model | Bytes |
| --- | ---: |
| RM03 | 67420160 |
| RP04 | 87960576 |
| RM80 | 124214272 |
| RP06 | 174423040 |
| RM05 | 256196608 |
| RP07 | 516096000 |

For the command-file route to a bootable RP06 copy, mount CON03 and DBA0, then enter `B/800`
at `>>>` and `@DB0BOO.CMD` at `BOOT58>`. The private simulation
accepts `+dd +flags +dbboot +tape=CON03.TAP +disk=RP06.dsk`.
It checks the command file, VMB image, entry registers and VMS date
prompt. CI uses an artificial RM80 sector with MOVL #9,R5 and HALT.

To repeat that sector test, create a new 124214272-byte zero image
with first four bytes D0 09 55 00 and launch from the Scripts directory.

```sh
sh ka750-ssh.sh start Cartridges/console/CON03.TAP - - Disks/DBA0-RM80-test.dsk
sh ka750-ssh.sh console
```

At the halted console, initialize the adapter, preset the drive,
map page zero to physical 400 hex and read 512 bytes.

```
D/P F28004 1
D/P F28400 11
D/P F28800 80000002
D/P F2800C 0
D/P F28010 FE00
D/P F28400 39
E/P F28008
S 400
E/G 5
```

Expect adapter status 00002000, halt at 00000404 and R5 equal to 00000009.


### Serial fault report

If the panel ERROR signal stays asserted and the guest transmitter
stays idle for 2^20 clocks (about 52 ms at 20 MHz), the MiSTer sends
one diagnostic line over the host UART. For example,

```
KA750 U PC=89ABCDEF IR=F0 uPC=0299
```

The letter identifies a missing control word (`M`), a parity error
(`P`) or an unsupported operation (`U`), in priority order. The
hexadecimal fields capture the PC, instruction register and control
store address at the start of the fault. The PC may already point
past the opcode. The diagnostic does not modify the guest console
registers, interrupt state or paper display. A reset, recovery or
guest transmission cancels the report and rearms detection. An idle
guest, a short fault pulse or a software loop alone produces no report.

At a next-instruction dispatch the IR can still hold the previous opcode.
For example, on the V4.6 installation disk the report
`KA750 U PC=8000AE54 IR=DD uPC=0722` identified the dispatch of
`MOVPSL 4(SP)` following `PUSHL (SP)`. The destination goes through
OS.WRT1 at 0146 (CMT098 OSR.MIC p.1103). The regression executes the
stack sequence through the following INSV, checking the saved IPL,
live IPL and condition codes. It also checks negative SP displacement.

WordPerfect 5.0 on VMS 5.5-2 reported
`KA750 U PC=000C4887 IR=18 uPC=0722`. The untaken BGEQ left 18 in IR.
The next instruction, `MOVAL #0,R3`, takes the address of the inline
longword. CMT098 OSR.MIC entries 0122/04CD skip the data and continue
with the destination. The regression places the opcode at the last
byte of a longword and checks R3, PC, NZVC and the absence of operand
memory cycles for byte, word and longword widths.

### Experimental DEUNA Ethernet

Set `KA750_DEUNA=1` when running `mister/prepare.sh` to add the DEUNA at
UNIBUS 774510, BR5 vector 120 (octal). The default station address is
02:56:00:07:50:01. Assign distinct addresses before connecting multiple
cores. The DEUNA shares mapped DMA with the disk controller. The original
serial console remains available. EK-DEUNA-UG-001 sections 4.3 through
4.9 describe the port and rings.

The core uses the last 8 KiB of its 16 MiB DDR window, above the 14 MiB
guest RAM limit. At physical 30FFE000 hex, 64-bit slots 0 and 1 contain
the transmitter and receiver frame lengths in bytes, including FCS.
Zero means free. The FPGA writes the first payload at slot 8 and Linux
writes the second at slot 512. Each producer posts its length after its
payload, then waits for the consumer to clear the length. Slots 2, 3
and 4 hold the Linux heartbeat, FPGA signature and FPGA activity count.
Linux supplies and checks the FCS because TAP packets omit it.

On the LAN path, Linux generic receive offload (GRO) can combine multiple
TCP segments before the macvlan packet socket sees them. The helper requests
`PACKET_VNET_HDR` metadata, splits TCP/IPv4 aggregates at the reported MSS
and rebuilds the IP and TCP checksums before adding each Ethernet FCS.
It requests a 1 MiB socket receive buffer for bursts while the single
mailbox slot is occupied. Linux may cap or double this request. The parent
NIC settings and the guest MTU stay unchanged. The isolated TAP uses
ordinary Ethernet frames. See [receive tests](../docs/deuna-receive.md).

Build the Linux helper from the project root with an ARM hard-float
cross compiler. The self-test runs without access to the board.

```sh
arm-linux-gnueabihf-gcc -O2 -static -s mister/ka750-tap.c -o build/ka750-tap
```

After copying the binary to the MiSTer, run `./ka750-tap --selftest`
there. Load the Ethernet-enabled core before running `./ka750-tap` as
root. It checks for an active mailbox and creates a temporary TAP named
`vax750`. In a second SSH session, use `ip link set vax750 up` for a
host-only link. The helper leaves physical interfaces, routes and IP
addresses alone. Stop it with Ctrl-C before switching cores. The TAP
disappears when the helper exits.

Internal loopback works independently of the Linux helper. External
traffic requires the helper and a running guest driver. This interface
does not implement Ethernet collision timing, MOP remote boot or a VMS
TCP/IP stack. The helper self-test and RTL simulations do not establish
guest connectivity. Use an isolated link for initial testing.

The `+nettest` board regression uses the serial console to deposit a
five-step MOVW/HALT program, a UNIBUS map entry, two descriptor rings
and an Ethernet broadcast. START asserts INIT, so subsequent writes
to the controller use CONTINUE to retain the ring parameters. The
test checks the FPGA's frame in DDR, then models a host sending a
different 65-byte unicast frame. It checks descriptor ownership,
the complete DMA payload and the console's `E/P 1180` readback.
This test covers the FPGA side of the mailbox. It does not open a TAP.

On Linux with TUN/TAP support, run `make mister-test` followed by
`make tap-test`. The second test uses a new network namespace via
`sudo -n unshare --net`. It refuses a namespace containing interfaces
other than loopback. The helper uses a temporary memory file in this
build. The simulator sends the VAX's 64-byte ARP request to the helper
and takes the reply from the Linux kernel. The guest checks the reply
in RAM. Only the two mailbox payloads cross the simulator boundary.
This exercises the TAP path independently of VMS and the physical board.

### Isolated UCX test on MiSTer

See [UCX.txt](UCX.txt) for the V3.3 configuration menu, VMS global pages and
[16 KiB TCP receive quota for FTP](../docs/deuna-receive.md#ftp-uploads-on-vaxvms).

Copy `ka750-net.sh` beside `ka750-tap` in `/media/fat/Scripts`. With the
Ethernet core running, keep one SSH session open with the following command.

```sh
sh /media/fat/Scripts/ka750-net.sh run
```

This creates a temporary Linux network namespace named `ka750-ucx`
with a TAP at 192.0.2.1/24. The namespace has no physical interface,
default route or bridge to the LAN. Stop the helper with Ctrl-C before
switching cores. The script removes its namespace when it exits.

Check `SHOW DEVICE/FULL XEA0:` at the VMS prompt. If the DEUNA is
online and UCX is installed, configure its interface as 192.0.2.2 with
mask 255.255.255.0 and no gateway. Use `UCX PING 192.0.2.1` to test
the host. In another SSH session check counters and test the return path.

```sh
sh /media/fat/Scripts/ka750-net.sh status
sh /media/fat/Scripts/ka750-net.sh ping
```

The Linux TAP counters count frames sent by the VAX as RX. A live
mailbox and an address on the TAP alone do not prove guest connectivity.

### CPU status over SSH

With the DEUNA build and the current ARM helper installed, run
`sh /media/fat/Scripts/ka750-ssh.sh status`. This reads five samples
100 ms apart without opening the UART or starting an Ethernet link.
Each line gives the VAX PC, instruction byte, microaddress, dispatch
and microinstruction commit counters, reset state and fault indication.
The counters wrap at 65536. A stationary PC can be a normal wait.
Compare both counters and the microaddress over several samples.
The fault bit samples the same conditions as the ERROR lamp.

Slot 4 retains the low 32-bit mailbox sequence. Its upper half holds
the dispatch count above the commit count. Slot 5 holds the 75 hex
marker, reset, fault, 14-bit microaddress, instruction byte and PC,
from most to least significant bit. Samples update independently of UCX.
A read across an update can pair adjacent samples of slots 4 and 5.

### Automatic LAN connection with stock MiSTer Main

Copy `ka750-autonet.py`, `ka750-net.sh` and the ARM `ka750-tap` executable
to `/media/fat/Scripts/`. Back up `/media/fat/linux/user-startup.sh` and
append the [startup block](ka750-startup.sh) once. To enable it immediately
without restarting other startup services, run `sh ka750-startup.sh start`
from a copy of the block. Main and the RBF need no modifications.

The watcher reads Main's `/tmp/RBFNAME` every 250 ms. It starts LAN mode
for VAX750, retries if the mailbox is still starting, and stops its child
when you switch cores. It leaves a manually started LAN or TAP alone.
Check `sh /media/fat/Scripts/ka750-net.sh status` and the logs in
`/tmp/ka750-autonet.log` and `/tmp/ka750-lan.log`. To use the isolated
peer, first run `python3 -I /media/fat/Scripts/ka750-autonet.py stop`.
Remove the marked VAX750 LAN block to disable automatic startup permanently.

### Manual LAN connection

The isolated peer is the default. For a separate Ethernet LAN with an
available address for VMS, stop the isolated helper with Ctrl-C, then run
`sh /media/fat/Scripts/ka750-net.sh lan` on MiSTer. Leave the session open.
This creates a temporary macvlan named vaxlan0 in the same dedicated
namespace, using the DEUNA station address 02:56:00:07:50:01.
The helper uses macvlan private mode to reach the physical LAN. Bridge
mode reflects the VMS self-addressed Ethernet probe (type 0x9000) back
to XEA0 and UCX rejects DE0 with SYSTEM-F-IVADDR during startup.
It requires Linux macvlan support and an Ethernet port that accepts
multiple MAC addresses. The helper leaves eth0, its routes and the
MiSTer IP unchanged. Use only one core with this station address.
Changing the guest MAC, including via DECnet, requires a matching
macvlan address.

Configure VMS with its own unused address and the LAN subnet mask.
Do not reuse the MiSTer or NAS address. Test against a separate machine
on that network. The parent interface cannot directly reach its macvlan
child. The isolated 192.0.2.1 peer is absent in LAN mode.
Ctrl-C removes the temporary interface. To return to the isolated setup,
restore the guest settings in [UCX.txt](UCX.txt) and use the run option.

### DEUNA interrupt and receive diagnostics

EK-UI750-TD-001 figure 3-26 shows BR dropping when a device accepts
its grant. EK-DEUNA-UG-001 section 4.3.1 keeps the cause bits visible
until the driver writes ones to clear them. The DEUNA records which
causes have already received a grant. A new ring event, clearing and
reasserting a cause, or enabling interrupts with a pending cause can
raise a new request. The UNIBUS arbiter routes grants only to the
selected controller.

The V3.3 UCX startup stall showed repeated XEDRIVER execution near
80367Bxx followed by REI at 80367Cxx. The board test `+xevector`
uses console deposits and START to enable reset DNI, lower IPL and
issue GETPCBB. Its interrupt routine deliberately returns without
clearing PCSR0. Two grants at vector 250 hex must produce two entries,
two foreground increments and a HALT. A third grant before the
foreground clears the status reproduces the old failure.

Receive polling follows EK-DEUNA-UG-001 section 4.9.4. START looks
for an owned receive descriptor. PDMD repeats the check only if
needed. After a message the controller tries to acquire the next
buffer. An empty speculative poll cannot report a discarded frame.
Ring DMA and PCB reads share the same physical bus.

The SSH status command displays the controller registers when slot 6
contains an I/O sample. From bit 63 down it holds DE hex, IPL (5 bits),
memory request, write, prefetch, last PCB function (8 bits), ring busy,
suspended, queued poll, pending command, IRQ, port sequencer (3 bits),
PCSR1 and PCSR0. The function is displayed in octal. State 0 is idle.

### DEUNA initialization under VMS V5.5-2

XEDRIVER programs the ring format, physical address and mode before
reading and writing the System ID parameter block and issuing START.
A port status read (016 octal) followed by a reset can be part of
error recovery. Seeing that read alone does not identify the failing
function.

EK-DEUNA-UG-001 sections 4.4.12 and 4.4.13 specify 022/023 for the
System ID parameters and 024/025 for the load server address. The
controller accepts even lengths from 28 to 100 words, stages writes
in a second bank and switches banks only after the last successful
DMA word. It resets to the table 4-27 defaults and load server
AB-00-00-01-00-00. These registers do not implement MOP boot.

The board test `+nettest` uses serial console deposits and VAX MOVW
instructions to set up the controller, read the 32-word list used by
VMS, replace it and check readback before sending and receiving frames.
The ring test also checks a 64 KiB address crossing, invalid lengths,
an interrupted write, and reset. Guest UCX startup and a successful
ping still require a separate hardware test.

### Current CPU diagnostics over SSH

Shut VMS down and disconnect any serial client before reloading the FPGA.
Run `sh /media/fat/Scripts/ka750-diag.sh 6` for the diagnostic supervisor
or use `5` for ECKAL (cache and translation buffer) or `7` for EVKAA.
All three load the current VAX750 with no disks. Press
Return if needed, then enter `B DDA0` at `>>>`. Tape 6 should reach `DS>`.
On tape 7 press Return when prompted and check the pass counter.

#### Other TU58 media

Cartridge numbers come from DEC's [VAX diagnostic index](https://ftpmirror.your.org/pub/misc/bitsavers/pdf/dec/vax/diag/EP-EVNDX-25.0_Oct86.txt),
sections 5.6–5.11. In particular, CON03 and CON04 are console image
filenames, separate from these numbers.

- **3** is a VMS patch control store kit. The available BE-T538D-DE
  image is a Files-11 volume labelled PCS750KIT. It predates the
  revision E kit in the index. It is not a standalone diagnostic.
- **4** is the KU750-YG writable control store kit for G/H floating
  point. The core reports WCS absent. FP750 does not supply WCS.

For further tests boot the supervisor from tape 6. At `DS>` swap
cartridges with F12 without restarting the CPU, then try `DIRECTORY`.
[MiSTer transcripts for tapes 7 and 8](../docs/boot-evidence/dd4d675)
show the supervisor commands and failures. The other entries are candidates
from the cartridge directories.

| Cartridge | Programs |
| --- | --- |
| 7 · BE-S200I-DE | EVKAB architectural instructions |
| 8 · BE-S201N-DE | EVKAC floating point, EVKAD compatibility mode, EVKAE privileged instructions, EVKAM user-mode memory |
| 5 · BE-S198Q-DE | ECKAM MS750 memory and ECKAX CPU cluster exerciser |
| 17 · BE-S402S-DE or 33 · BE-T142G-DE | ECCAA RH750 Massbus and ECCBA UNIBUS adapter diagnostics |
| 51 · BE-T536C-DE | EVSBA hardware autosizing |

Tapes 1 and 2 also load on the current VAX750 only. Press Ctrl-D from
`>>>` and type `TE/C` at `RDM>` to load ECKAA. Reaching `MIC>` verifies
the monitor load only. On tape 1, use `DI TE:1 2D` for the PCS, address,
WBUS, clock, parity, literal, scratchpad and ALU checks. The expected output ends in
`28,29,2A,2B,2C,2D,` followed by `MIC>`. The PCS test changes patch
memory. Reload the core before booting VMS. Use plain `DI` to identify
the next failure and record the tape number and subtest.
Use an archived core only for an explicitly requested comparison, outside
the normal launcher. Record its results separately.

### Checking a captured DI run

Save the serial transcript including the initial `MIC>DI` and final
`MIC>` prompts. From the repository root run one of the following.

```sh
python3 tools/check_di.py 1 tape1.log
python3 tools/check_di.py 2 tape2.log
```

The checker requires one plain DI, the corresponding module banner,
every marker in order and END OF PASS 01. A skipped FP750 test fails
the check. Tape 2's WCS NOT INSTALLED notice describes the configuration.
Record that notice with the result. The checker verifies console output
only. Record the cartridge and RBF hashes separately, as experimental
media can display the same banner as the original.

### Cold memory initialisation

On FPGA configuration the wrapper writes encoded zero to both DDR pages
for all 14 MiB of selectable RAM before releasing the CPU. This covers
options that arrive late from Main. The DEUNA mailbox is outside the
sweep. Front-panel INIT and CPU reset preserve memory. See DEC
EK-KA750-TD-002 §2.1.1, pp. 2-1 to 2-3, CMCC E111/E123/E128.
The FPGA uses DDR acceptance to advance the counter and does not
reproduce the original 838 ms delay.
