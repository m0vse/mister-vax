# VAXstation 3100 Model 30 hard disk

Prepare the CVAX control store, KA42-A V1.3 console and RZ/RZ ROM as
described in [the CVAX guide](cvax.md). Keep all ROMs, disk images and
generated FPGA files in the ignored build directory.

**Changing media in F12**. Once firmware is loaded, each drive's image
selector is disabled while its writes are enabled. Dismount data volumes
before replacing them. Shut down VMS before replacing its system disk.
Disable writes for the drive, select the new image and restore the
desired write setting. Choose **Reset** explicitly to reboot.
The updated core invalidates that target's sector cache without
resetting the CPU. Never replace a disk while it is in use. Load
firmware at startup. After loading, the firmware entry is disabled
until you reload the core.

**Older builds, including GPX 23 and SPX 104**, reset the entire guest
when mounting any SCSI image. Shut down the guest first on those builds.

## Reproduce the NetBSD/vax 9.5 installation

This installation used the shell on the [9.5 VAX ISO](https://cdn.netbsd.org/pub/NetBSD/NetBSD-9.5/iso/)
under SIMH MicroVAX 3900. The KA42-A RTL boots the resulting disk directly.
The earlier 4 MiB installer disk contains no distribution sets.
Check the ISO against the release SHA512 file. The image used here had this digest.

```text
1d6927519f1d890e736e24dedda06f4d063b5f364f55c3092cf0873acd1fe9005df0b64820e04f6984e3b38e43336b1779949791d14ee4378d926d9f70c17604
```

Use an empty directory containing only NetBSD-9.5-vax.iso. The following
SIMH commands create a new RA82. At the firmware prompt enter `B DUA1`.

```text
set cpu 64m
set rq0 ra82
attach rq0 ra.dsk
set rq1 cdrom
attach -r rq1 NetBSD-9.5-vax.iso
set rq2 disable
set rq3 disable
boot cpu
```

Select English and run /bin/sh from the utility menu. These commands
**erase ra0**. First confirm that ra0 is the new 1,216,665-sector disk
and the ISO is ra1. Stop if any command fails. Keep the VAX whole-disk
partition c and install the sdboot bootstrap for the final SCSI device.

```sh
disklabel ra0
disklabel ra0 | sed '/^ a:/d' >/tmp/label
echo ' a: 1085440 0 4.2BSD 1024 8192 16' >>/tmp/label
echo ' b: 131072 1085440 swap' >>/tmp/label
disklabel -R -r ra0 /tmp/label
newfs -O 1 -b 8192 -f 1024 -m 2 /dev/rra0a
mount /dev/ra0a /mnt
cd /mnt
for s in kern-GENERIC base etc modules rescue
do
    tar xzpf /vax/binary/sets/$s.tgz || exit 1
done
cp usr/mdec/boot ./boot
installboot -v /dev/rra0c usr/mdec/sdboot
echo '/dev/sd0a / ffs rw 1 1' >etc/fstab
echo '/dev/sd0b none swap sw 0 0' >>etc/fstab
echo rc_configured=YES >>etc/rc.conf
echo hostname=ka42a >>etc/rc.conf
echo sshd=NO >>etc/rc.conf
echo postfix=NO >>etc/rc.conf
cd dev
sh MAKEDEV all
cd /
sync
umount /mnt
```

Stop SIMH with Ctrl-E, detach rq0 and exit. Copy exactly the RA82 payload
to a new file, leaving any SIMH footer behind. This disposable console
installation has no root password. Keep it isolated and keep a clean copy.

```sh
python3 - <<'PY'
from pathlib import Path
n = 1216665 * 512
src = Path('ra.dsk')
assert src.stat().st_size in (n, n + 512)
with src.open('rb') as disk, open('NetBSD.img', 'xb') as output:
    for offset in range(0, n, 1048576):
        output.write(disk.read(min(n - offset, 1048576)))
PY
```

## Simulate a cold boot

Copy NetBSD.img to build/ka42a/run.img at the repository root. This
command allows guest writes to the copy. A step limit can interrupt a
filesystem update. Discard the copy after a forced stop.

```sh
make ka42a-powerup CVAX_SERIAL=1 CVAX_HDD=build/ka42a/run.img \
    CVAX_SERIAL_PATH=build/cvax/hard-disk.txt CVAX_LOG=build/cvax/hard-disk.log \
    CVAX_STEPS=2000000000
```

To check single-user startup from reset, use a separate copy of the
image. This test sends `B/2 DKA0`, accepts the default shell and checks
for the shell prompt. It saves the transcript to build/cvax/single.txt.

```sh
make vaxstation-3100-m30-single-test CVAX_HDD=build/ka42a/run.img
```

The cold RTL test reached the root shell after 871,363,196 steps and
152,363,619 VAX instructions with the installer detached. The default
watch time caused a clock warning.

For normal multi-user startup, use another disposable copy. This test
sends `B DKA0` and checks the boot sector read, sd0a root, FFS, user-mode
execution and the serial login prompt. The transcript goes to
`build/cvax/login.txt`. The initial database builds can take a long time
with little console output. The test stops at the prompt with a mounted
filesystem, so discard that copy afterward.

```sh
make vaxstation-3100-m30-login-test CVAX_HDD=build/ka42a/run.img
```

A cold boot from the installed 9.5 GENERIC disk reached the console
`login:` prompt after 7,146,122,511 steps and 933,533,157 instructions.
For this run the stock NetBSD `/etc/rc.d/sysdb start` script had already
prepared services.cdb on a mounted copy under SIMH, followed by a clean
shutdown. NetBSD ran its normal /etc/rc on the CVAX. No installer was
attached. A second cold boot from the original installation without
preparing services.cdb also reached login, after 10,143,063,298 steps
and 1,296,181,728 instructions. The test sets no password and sends
no login name.

The CFPA now executes the CVTLD at 0x11a18 in /bin/ps. The CPU also
discards a failed speculative instruction fetch when an interrupt wins
dispatch, so the denial cannot affect the interrupt stack write.

To verify guest writes on a throwaway copy, run

```sh
make vaxstation-3100-m30-persistence-test CVAX_HDD=build/ka42a/run.img
```

This target needs enough free space in /tmp for a copy of the disk.
The first boot mounts the root writable, creates /ka42.test, runs sync,
remounts read-only and checks the file contents. A second simulator
process boots the same copy from reset and reads the file again. See
build/cvax/write_test.txt and build/cvax/readback_test.txt for the two
serial transcripts. The test removes the copy when it exits. The first
successful run recorded 314 sector writes, then read KA42-persist again
in the second process.

With CVAX_HDD alone on the exploratory target, the bench sends `B DKA0`. Adding
`CVAX_DISK=build/ka42a/ka42.fs` mounts the read-only installer as DKA100
and boots it instead. With CVAX_DISK alone it remains DKA0. The writable
backend takes an exclusive advisory lock on a regular file and syncs each
complete sector. The RTL supports WRITE(6), WRITE(10), write protection
and SYNCHRONIZE CACHE. The MiSTer bridge transfers DKA0 and DKB0
one sector at a time. DKA100 groups up to eight consecutive sectors
(4 KiB) within one READ or WRITE command. A short final group transfers
only the remaining sectors. Each group waits for the falling edge of
MiSTer’s acknowledgement. On writes this means Main has collected the
bytes. It does not guarantee a physical media flush.

### OpenVMS selection delays

An empty target leaves BSY clear when selected. During an OpenVMS 7.3
boot on SPX109, samples at PC 81C308BD–BE showed stack traffic with
both media stalls clear and an unchanged LBA. SDA confirmed the inner
SOBGTR delay at PKNDRIVER+01CBE (file offset 1EBE). The surrounding loop
checks REQ and BSY in the NCR5380 bus status register and uses a
calibrated count with a 1,000,000 multiplier. The loop continues
while BSY is asserted and REQ is clear. Its elapsed time depends
on the calibration and instruction timing. A full pass on two buses
with only DKA0 and DKA100 populated has twelve vacant target IDs.
A second trace sampled 200C0190 on the unpopulated B bus. VMS
reported 90 PKA0 errors and 126 PKB0 errors on SPX109 and 102 and 126
respectively on SPX110. Both disks showed zero errors.

SPX111 temporarily sampled the target signals and current bus status
on register reads. During the loop, A and B both returned 0x40 with
target BSY and REQ low. The only remaining source of BSY in the RTL
is the initiator command register bit 3. Trace writes to that register
through failed selection and interrupt handling before changing timing.
The [NCR manual](https://ftpmirror.your.org/pub/misc/bitsavers/components/ncr/scsi/NCR_5380_SCSI_Interface_Chip_Design_Manual_May85.pdf#page=14)
describes ASSERT BSY and the MONITOR BUSY interrupt side effects.
Measure selection time separately from [disk throughput](../bench/disk-io.md).

## Halt and warm boot

From a root shell, use `halt` and wait for the filesystem to unmount.
The CPU dispatches opcode 00 to the DEC HALT microcode. Kernel mode
saves the next PC, PSL, mapping status and stack, then enters the
KA42-A ROM at 20040000 with translation off. Other modes take a
reserved instruction fault at the original PC.

On the stock NetBSD/vax 9.5 GENERIC installation, **both halt and
reboot return to the console**. The [NetBSD KA410 routines](https://github.com/NetBSD/src/blob/netbsd-9/sys/arch/vax/vax/ka410.c#L138-L149)
both write 0x0c to 200B0038 before HALT. This selects console mailbox
action 3 because the watch chip connects to data bits 9 through 2.
The ROM prints `?06 HLT INST` and the saved PC. Type `B DKA0` at
`>>>` to boot again without reloading the core. In the tested kernel,
the saved PCs are 80011DC7 for halt and 80011DD9 for reboot.

These tests use separate writable copies of the supplied disk. They
boot single-user, accept the default shell and issue `halt -q` or
`reboot -q`. Each requires a new firmware prompt after HALT.

```sh
make vaxstation-3100-m30-halt-test CVAX_HDD=build/ka42a/run.img
make vaxstation-3100-m30-reboot-test CVAX_HDD=build/ka42a/run.img
```

### Optional automatic reboot

A guest kernel can request action 2 by writing 0x08 instead of 0x0c
in `ka410_reboot` in `sys/arch/vax/vax/ka410.c`. Leave `ka410_halt`
unchanged. This is a guest modification. The FPGA uses the original
firmware to interpret either request, with no kernel-specific checks.

Set the default device at the console before booting that kernel.
Without a mounted NVRAM image repeat this after each cold load.

```text
>>> SET BOOT DKA0
>>> B DKA0
```

With this guest, `reboot` selects `83 BOOT SYS` and boots DKA0
without operator input. To test it, supply an installed image containing
the modified kernel. The test sets the default device, starts single-user
and issues `reboot -q`. After HALT it requires a new SCSI sector-zero
read, a second `root on sd0a` and a second FFS mount.

```sh
make vaxstation-3100-m30-autoboot-test CVAX_HDD=build/ka42a/reboot.img
```

## Build and try the MiSTer core

Use a clone of [MiSTer Template](https://github.com/MiSTer-devel/Template_MiSTer)
containing the revision pinned by the preparation script. From the repository
root with the control store and ROMs already prepared, run

```sh
make ka42a-mister-test MISTER_TEMPLATE=/path/to/Template_MiSTer
stage=$(sh mister/ka42/prepare.sh /path/to/Template_MiSTer)
(cd "$stage" && quartus_sh --flow compile VAXstation)
```

The wrapper test streams the firmware through the loader, stalls DDR and
checks for the serial banner. To run the slower disk test with simulated
host sector transfers, also pass CVAX_HDD=build/ka42a/run.img to the
wrapper test. Use a fresh copy for each test. Quartus uses the staged project. The separate
384 KiB build/ka42a/VAXstation.rom contains the console followed by RZ/RZ.

1. Copy output_files/VAXstation.rbf from the stage to the MiSTer computer
   cores directory. Put VAXstation.rom and a working copy of NetBSD.img in
   games/VAXstation.
2. Start the core. Mount the disk with **Mount DKA0**. Set **DKA0 writes**
   to **Enabled** before booting. The default protects the disk.
3. Select **Load KA42-A firmware** and choose VAXstation.rom. The display
   border turns green when loaded. Red indicates a CPU or bus stop.
4. Wait for the console tests, then type `B/2 DKA0` at `>>>`.
   Press Return when NetBSD asks for a shell. Use `B DKA0` to try
   multi-user startup instead. The core uses
   DZ line 3 with a keyboard and a simple text monitor. For escape sequences
   use an external serial terminal at 115200 8N1. The HPS receive queue
   holds 128 bytes. Pace longer pastes. On earlier builds through 780cc0f,
   allow about 100 ms between characters for automated firmware commands. The serial monitor uses 1024 × 768. The
   [original display](https://www.manualslib.com/manual/1427108/Dec-Vaxstation-3100.html?page=176)
   and the firmware framebuffer captures use 1024 × 864.
   Wait for an orderly guest shutdown before changing
   disks, resetting or powering off.

### Installed memory

Select **Memory** in F12 and reset after an orderly guest shutdown. The default
is 16 MiB. The menu selects total installed RAM. Guest OS requirements may
rule out some of the smaller sizes.

| First expansion above the onboard 4 MiB | Alone | With MS42-AB | With MS42-BA |
|---|---:|---:|---:|
| None | 4 | 8 | 16 |
| MS42-KA | 12 | 16 | 24 |
| MS42-CA | 20 | 24 | 32 |

All totals are in MiB. The [DEC Systems and Options Catalog, July 1992, p. 5.31](https://archive.org/details/bitsavers_deccatalogtionsCatalog199207_624945016)
specifies which MS42 boards stack. Neither combination provides 28 MiB.
Configurations with equal capacity have the same firmware setting.

The upper 16 MiB starts at host address 32000000 hex. This keeps the
existing video, ROM and network mailbox addresses intact. The LANCE
supplies 24 address bits. Bit 24 of PAR_CTL at 20080014 hex
selects the 16 MiB bank for DMA and cache snoops. Firmware V1.3 switches
banks at 20044D2C before issuing INIT. With this bit set, a LANCE pointer
of FE9E00 hex selects physical 01FE9E00 hex. Run
`make ka42a-mister-test KA42_MEMORY_TEST=1` to exercise each size in
simulation, including a LANCE initialization and execution in the highest
bank. Set `CVAX_RAM_MB=32` for a 32 MiB firmware simulation.

### F12 console selection

**F12 → Console** offers **Serial Console** (default), **Monochrome**,
**GPX Colour** and **SPX Colour**. Changes take effect on the next reset.
Shut down the guest before resetting. GPX and SPX show “Unavailable -
using serial” and select serial at reset in the standard RBF.
For the [experimental GPX build](cvax.md#experimental-gpx-build), use
the separate [diskless GPX launcher](../mister/ka42/VAXstation-GPX.mgl).
It selects the colour console at configuration time. Switching RBFs
restarts the entire system.
The [experimental SPX launcher](../mister/ka42/VAXstation-SPX.mgl)
selects a separate 1280 × 1024 build without disks. See the
[SPX development notes](cvax.md#spx-accelerator) for limitations.

The [VMS GPX launcher](../mister/ka42/VAXstation-VMS-GPX.mgl) loads
`VAXstationGPX.rom` and mounts the existing VMS system disk writable on
DKA100. Check the disk and NVRAM filenames before use. It leaves Ethernet
disconnected and DKA0 read-only. At the firmware prompt, use `B DKA100`
if the saved settings do not boot the disk automatically.

#### Monochrome

The [diskless launcher](../mister/ka42/VAXstation-Monochrome.mgl)
selects the local console and loads only the combined firmware. With
blank NVRAM, cancel the `[ESA0:] ?>>>` boot-device question with
**Ctrl-C** if it appears. At the language menu choose **3** and **Return**
for English. The MiSTer keyboard
sends LK201 codes on DZ line 0. A three-button mouse uses DZ line 1.
Use the attached keyboard for firmware commands. The optional boot
helper is disabled in Monochrome. The physical UART stays connected to
DZ line 3 at 115200 8N1. The guest can use this as an independent
terminal if it enables the line. The ROM prompt remains on the display.
To make the UART the system console again, select Serial Console and
reset after an orderly shutdown.

The display reads the board's 256 KiB video RAM a row ahead through
the shared DDR port. Each row is 128 bytes, least significant pixel
first. The origin selects an eight-row boundary in a 2,048-row ring.
Two line buffers alternate between the 20 MHz memory controller and
60 MHz pixel clock. Reduced blanking gives 1024 × 864 active pixels at
about 60 Hz with 1,120 × 893 total clocks. This uses MiSTer timings.
The frame interrupt follows vertical blank. A missed row is blanked
and F12 reports **Video underrun** until reset. Cabinet LEDs remain on
the serial monitor.

The [VSXXX mouse](../devices/vsxxx/vsxxx.v) implements self-test (T),
incremental (R), prompt (D) and poll (P). Reports carry three buttons
and signed motion split into steps of at most 63 counts per axis.
See the [SIMH VSXXX reference](https://github.com/simh/simh/blob/master/VAX/vax_vs.c)
and [LK201 reference](https://github.com/simh/simh/blob/master/VAX/vax_lk.c).
The current adapter models packet contents and DZ backpressure. Serial
bit timing and keyboard repeat rates need testing.

The 20 MHz build uses 28,658 of 41,910 ALMs (68%) and 328 of 553 RAM
blocks. Minimum reported slack was +0.219 ns. MiSTer captured 1024 × 864
pixels, and the V1.3 table on the board showed all four DZ lines passing,
keyboard 00000001 and mouse 000012A0. RBF SHA-256 was
`56ca67ce4e36fbe374abfd99d45fe45de2fdfdec1ff3d7779e3491d920a87b9d`.

On the diskless MiSTer launcher, temporary Linux keyboard events entered
Ctrl-C, 3 and Return. TEST 50 reported both MONO and DZ as 0000.0001.
TEST 61 filled the full screen with E characters. TEST 60 returned
`?23 ILL CMD`. Section 3.7 of the [maintenance guide](https://bitsavers.trailing-edge.com/pdf/dec/vax/3100/EK-285AA-MG-001_Vaxstation_3100_Maintenance_Guide_198902.pdf)
requires a communications-port loopback for the circle and crosshatch.
The model currently has only the DZ internal loopback. The effect of
adding the external loopback remains unverified.

With private firmware available, run the complete board regression
to capture the raster output as `boot.pbm`, `menu.pbm` and `console.pbm` in the
printed staging directory.

```sh
make ka42a-mister-test MISTER_TEMPLATE=/path/to/Template_MiSTer KA42_SCREEN_TEST=1
```

#### VMS on the workstation

The [VMS Monochrome launcher](../mister/ka42/VAXstation-VMS-Monochrome.mgl)
selects the local display at startup and leaves the UART available for
an independent terminal. Install the combined build as
`_Computer/VAXstationMono.rbf`. Match the image and watch filenames in
the launcher to your existing VMS setup. Keep DKA100 writable. With
the default device set to DKA100, VMS 5.5-2 booted to multi-user mode
on MiSTer. Otherwise use `B DKA100` at the firmware command prompt.

Connect to the UART at 115200 8N1 after startup and press Return to
start a separate VMS login. On VMS 5.5-2, `SHOW TERMINAL` identified
this session as `_TTA3:` on DZ line 3. The workstation console is `OPA0:`.
The UART does not mirror the local display.

On a system installed for serial use, check `F$GETSYI("WINDOW_SYSTEM")`.
Our installation returned 0. With the DECwindows files installed and
the licence loaded, we used SYSTEM on TTA3 to enable the workstation.

1. Set `WINDOW_SYSTEM=1` in `SYS$SYSTEM:MODPARAMS.DAT`, preserving the
   other settings. In SYSGEN use `USE ACTIVE`, `SET WINDOW_SYSTEM 1`,
   `WRITE ACTIVE` and `EXIT` to enable device discovery immediately.
2. Run `@SYS$MANAGER:DECW$DEVICE`. Check that `SHOW DEVICE GCA0`
   reports the monochrome adapter online. Run
   `@SYS$MANAGER:DECW$CHECK_PARAMS` to identify missing resources.
3. Run `@SYS$UPDATE:AUTOGEN GETDATA GENPARAMS NOFEEDBACK`. Review
   `SYS$SYSTEM:AGEN$PARAMS.REPORT` and `SYS$SYSTEM:SETPARAMS.DAT`.
   AUTOGEN supplied all 11 missing minimums on the 16 MiB system.
   Apply with `@SYS$UPDATE:AUTOGEN SETPARAMS SETPARAMS NOFEEDBACK`.
4. Remove any active `DEFINE DECW$IGNORE_WORKSTATION TRUE` from
   `SYS$MANAGER:SYSTARTUP_V5.COM` and retain other site changes.
   Shut down cleanly and boot DKA100 again. These settings belong
   to the VMS system disk and persist across launcher changes.

On MiSTer, DECwindows displayed the Digital **Start Session** dialog
at 1024 × 864 after the cold boot. A temporary Linux input device
sent relative motion to the right and up through MiSTer. The cursor
moved from (513, 433) to (567, 397). TTA3 returned its own VMS login
prompt during startup. No graphics session credentials are needed for
this pointer test. A subsequent check with the DECwindows desktop open
confirmed a second, simultaneous SYSTEM login on TTA3 with `SHOW USERS`.

### Rear diagnostic LEDs

The serial monitor shows the eight cabinet LEDs in the upper right
border by default. Use **F12 → Diagnostic LEDs → Off** to hide them.
Read them from left to right as four state bits and four substate bits.
A bright lamp means 1 in the [VAXstation LED table](https://www.vaxarchive.org/hardware/vs3100/3100leds.html).
The latch at `20080010` is active low. Reset lights all eight lamps,
then the first firmware write of `0F` displays `1111 0000`.
At 20046B44 the V1.3 boot path clears the upper nibble of its saved
code and writes the complement to the latch. The low nibble can retain
a previous diagnostic number. Once the boot loader takes control, use
the console to diagnose guest startup.

### Power-up tests

The V1.3 firmware checks SCSI-A (7), SCSI-B (6) and Ethernet (1)
during power-up. With DKA0 mounted, the board simulation prints
`7...6...` and `1...`. The empty second bus can still report
`? 6 80A1 0000.4001`. In the VAXstation 3100 Maintenance Guide
(EK-285AA-MG-001, tables E-15 and E-16), 40 means DMA and interrupts
were untested and 01 means no controller error. Ethernet loopback
exercises the emulated device locally, even with networking disconnected.
It does not check the connection to a host TAP.

### MONO and TEST F

The original KA42-A V1.3 console reported `MONO 0000.0020`. Table E-2 of
the maintenance guide identifies the second end-of-frame check. The ROM
clears the counter at 2008001E, polls interrupt request bit 3 and times
out at 20 counts. A 20 µs window missed the next 16.667 ms frame.
The model uses milliseconds for this counter, inferred from this timeout
and the firmware's 51-count initialisation delay. The 100 Hz interval
interrupt and watch chip keep their own timing.

The test then checks interrupt delivery and writes patterns to the
DC503 cursor at 200F0000. The [DEC technical manual for the earlier
VAXstation 2000](https://bitsavers.trailing-edge.com/pdf/dec/vax/2000/EK-VTTAA-TM.001_VAXstation_2000_and_MicroVAX_2000_Technical_Manual_Jul1987.pdf#page=175)
describes the comparator in sections 3.6.12 and 3.6.13. A command write
clears its latch. Visible output from either cursor plane or either
region pulls configuration bit 4 low until the next command write.
The model samples this at frame boundaries. The display uses both
16 × 16 sprite planes. Crosshairs and exact DEC blanking timings remain open.

Run the register checks with `make cvax-seq-test`. With the private ROM
prepared as in the [build guide](cvax.md), the board test checks the
firmware output, interrupt acknowledgement and cursor data writes.

```sh
make ka42a-mister-test MISTER_TEMPLATE=/path/to/Template_MiSTer KA42_MONO_TEST=1
```

In the board simulation the ROM wrote 4,128 cursor words, acknowledged
the frame interrupt and reported `MONO 0000.0001` in TEST 50. The local
console regression verified the language menu and LK201 input. The serial
regression reached the NetBSD installer and detected both SCSI buses.

On MiSTer, V1.3 printed `F...E...D...C...B...A...9...8...7...6...`.
Only [DZ line 3](#dz-serial-diagnostic) reported a skip on the serial
console. With saved NVRAM and **Boot at first prompt** off, the ROM
automatically booted VAX/VMS 5.5-2 on DKA100. A temporary launcher with
no disks or NVRAM also passed TEST F at power-up. After cancelling the
boot-device question with Ctrl-C, five standalone `T F` runs each returned
`F...` and `T 50` showed `MONO 0000.0001` after each run. Restoring the
original launcher booted DKA100 to the VMS login prompt again.

The 20 MHz build used
27,416 of 41,910 ALMs (65%) with +0.211 ns minimum reported slack.
RBF SHA-256 was `c6c40c58a0d521c15409e6826d8ff9c9f53122c4ef758c84844559bf4962c129`.

### SCSI-B and TEST 6

The RZ/RZ option has two NCR5380 controllers. DKA0 and DKA100 are
targets 0 and 1 on A. Use **Mount DKB0** for target 0 on B. The controllers
have independent interrupt sources and DMA counters. They share the KA42
disk buffer and arbitrate after each completed byte. The MiSTer wrapper
keeps separate sector buffers so a transfer on B cannot replace an
incomplete sector on A.

Choose a raw image with 512-byte sectors. For a diagnostic disk,
`dd if=/dev/zero of=DKB0.img bs=1048576 count=16` creates a blank
16 MiB image in the current directory. Use a new filename. Leave
**DKB0 writes** disabled for the self-test. Dismount the current volume in the guest before changing disks.

To attach it at startup, add the following to the MGL before the firmware
file entry and put DKB0.img in the indicated directory.

```xml
<option name="DKB0 writes" value="Disabled"/>
<file delay="2" type="s" index="3" path="/media/fat/games/VAXstation/DKB0.img"/>
```

At the console use `T 6`, then `T 50`. With just target 0 on B, expect
`SCSI-B   0101.0001`. With no disk on B the controller remains present
and the ROM can report `0000.4001`. To exercise B alone in the board
simulation, run the following command. The regression checks DMA,
interrupt assertion, TEST 8 and the original ROM's TEST 50 results for
MONO and SCSI-B.

```sh
make ka42a-mister-test MISTER_TEMPLATE=/path/to/Template_MiSTer KA42_SCSI_B_TEST=1
```

On MiSTer the 20 MHz build used 27,400 of 41,910 ALMs (65%) and had
+0.260 ns minimum reported timing slack. With DKA0, DKA100 and a blank
write-protected 16 MiB DKB0, TEST 6 passed at power-up and on six manual
runs. TEST 50 reported `SCSI-A 0303.0001` and `SCSI-B 0101.0001`.
The V1.3 `SHOW DEVICE` listing stopped after the A initiator.
`B DKB0` accessed the image and returned `?43 FILESTRUCT, DKB0`.
The blank disk has no bootable filesystem. Write protection, writes
and readback on B were exercised in RTL simulation. The hardware test
left DKB0 write-protected and verified its checksum against 16 MiB of
zeros. With all three images attached, `B DKA100` reached the VAX/VMS
5.5-2 multi-user login prompt.

### DZ serial diagnostic

With the serial console selected, the usual V1.3 result is `C...` at
power-up followed by `? C 0080 0000.4001`. Run `T 50` at the console to
see the four line results. DEC's [maintenance guide](https://bitsavers.trailing-edge.com/pdf/dec/vax/3100/EK-285AA-MG-001_Vaxstation_3100_Maintenance_Guide_198902.pdf)
describes the console switch in section 1.1.1 and the DZ results in
tables E-5 and E-6. Bit 14 means untested and bit 0 indicates success.

The V1.3 code at 20041FFD checks bit 5 of the configuration register at
20020000. If the printer port is the console, the ROM returns 4001 for
line 3 at 20042018. The warning is expected even with picocom closed.
A keyboard or mouse self-test has a separate entry after the four lines.

| Console | DZ summary | Keyboard line 0 | Mouse line 1 | Communications line 2 | Printer line 3 |
| --- | --- | --- | --- | --- | --- |
| Serial | 00004001 | 00000001 | 00000001 | 00000001 | 00004001 |
| Local | 00000001 | 00000001 | 00000001 | 00000001 | 00000001 |

The diskless local-console build passed TEST C on MiSTer at power-up.
The read-only check returned 00000001 for the summary and each line.
Quartus reported +0.196 ns minimum timing slack. No DZ register logic or
ROM bytes changed. The switch setting allows the firmware to test line 3.
After restoring the serial build on MiSTer, a manual `T C` printed `C...`.
Both the DDR check and `T 50` showed the serial row above.

Use this regression to run both power-up configurations with the original
ROM. It reads the firmware status table and checks that the controller
loops back 277 bytes on each tested line and none on a skipped line.

```sh
make ka42a-mister-test MISTER_TEMPLATE=/path/to/Template_MiSTer KA42_DZ_TEST=1
```

Use the [diskless Monochrome launcher](#monochrome) with no disk or
battery file. Wait for power-up to finish, since host DDR can retain old results
across reloads. With V1.3 and 16 MiB, the DZ summary is at guest address
00FFE3C0 and the six entries start at 00FFDF06. Run
[`sh check-dz.sh local`](../mister/ka42/check-dz.sh) on MiSTer to read
them. In local mode the script checks the four controller lines and
the LK201 (00000001) and VSXXX (000012A0) results described in tables
E-7 and E-8. The Field Service exerciser with external
loopback plugs is a separate test.

## Persistent settings and unattended boot

The [sample MGL](../mister/ka42/VAXstation.mgl) uses a writable NetBSD.img,
a separate DKA0.nvr and VAXstation.rom. Back up the disk first. Put those
three files under games/VAXstation and the RBF under _Computer. Copy the
MGL to Scripts. The launcher selects the NetBSD clock and enables boot
at the first console prompt.

Create the 512-byte battery file once. The tool refuses to replace a file.
Its default settings match the V1.3 serial console after `SET BOOT DKA0`
and `SET HALT 2`. Use `--empty` to start with zeroed settings instead.

```sh
python3 tools/ka42_nvram.py build/ka42a/DKA0.nvr
python3 tools/ka42_nvram.py --check build/ka42a/DKA0.nvr
```

For manual setup, mount DKA0 in slot 0 and **Mount watch NVRAM** in
slot 1 before loading the ROM. Mounting or changing a battery file after
startup disables saving until the next cold load. Choose **Watch year**
before loading firmware. Each guest can have its own disk, NVRAM file
and MGL. The board does not inspect the disk to guess the guest.

| Watch year | Initial clock convention |
| --- | --- |
| Calendar | Two-digit local calendar year |
| DEC 1982 | Day of the year counted from 1 January 1982, for testing VMS and Ultrix |
| Since 1970 | Years since 1970, for NetBSD/vax 9.5 |
| Guest | Skip host seeding when selected at startup |

MiSTer supplies local time. The watch runs independently after seeding
and the guest can set its registers. Only battery RAM persists on disk.
A changed guest date is not a permanent offset from the host clock.
The DEC mode follows the [DEC clock convention](https://ftpmirror.your.org/pub/misc/bitsavers/www.computer.museum.uq.edu.au/pdf/EK-KA820-TM-003%20KA820-KA825%20Processor%20Technical%20Manual.pdf#page=118)
and [SIMH watch model](https://github.com/simh/simh/blob/master/VAX/vax_watch.c).
The VAX/VMS 5.5-2 installer has been tested in simulation and on MiSTer. Ultrix remains untested.

The V1.3 ROM can stop at `>>>` after power-up diagnostic failures even
with `SET HALT 2`. **Boot at first prompt** optionally sends `B` followed
by Return once. The ROM chooses the saved device. This leaves diagnostic
messages visible and does not retry a failed boot. Keyboard or UART input
cancels the command. At the boot-device question (`?>>>`), the helper
leaves the choice to the operator. Enter a device such as `DKA100`
without the `B` command. Turn it off to work in the console. A guest HALT
does not rearm it. Check the selected device with `SHOW BOOT`.

Settings save automatically after one second without a battery RAM
write. Wait for disk activity to finish before switching cores or cutting
power. The first eight file bytes are `KA42NVR1`, followed by six reserved
bytes and slots 14 through 255. The second half is the bitwise complement
of the first. The core ignores invalid images and never saves to a
read-only image. Keep a backup in case of interrupted writes.

For a cold board test use a disposable installed disk. The test supplies
a fixed MiSTer clock sample, restores the battery file, simulates sector
transfers and checks for an FFS root mount without operator input.

```sh
make ka42a-mister-test MISTER_TEMPLATE=/path/to/Template_MiSTer \
    KA42_NVR=build/ka42a/DKA0.nvr CVAX_HDD=build/ka42a/run.img
```

## Read-only installer probes

For a larger raw image with 512-byte sectors, use a verified private
copy and the serial console. The following example selects DKA0 and
captures the guest output in a separate file.

```sh
make ka42a-powerup CVAX_SERIAL=1 CVAX_RO_DISK=build/ka42a/installer.iso \
    CVAX_STEPS=410000000 CVAX_LOG=build/cvax/installer-probe.log \
    CVAX_SERIAL_PATH=build/cvax/installer-console.txt
```

This mode opens the image read-only and presents a write-protected
SCSI disk. It does not emulate an optical drive. Use it alone, without
`CVAX_DISK` or `CVAX_HDD`. Check the console and the last PC, opcode,
`unsupported` and `bus_wait` fields in the log. The exploratory target
can finish successfully when the guest stops at an unimplemented
instruction. A successful make invocation alone cannot establish a boot.

The VAX/VMS 5.5-2 test now reaches Stand-alone BACKUP. See
[the SCSI notes](cvax.md#scsi-selection-and-vaxvms) for the automated
read-only test. Keep installation images and guest disks outside Git.

## Two disks for VAX/VMS 5.5-2

The [VMS launcher](../mister/ka42/VAXstation-VMS.mgl) uses its own
NVRAM file and leaves networking disconnected. Copy the launcher to
`Scripts`, the matching RBF to `_Computer/VAXstationVMS.rbf`, and use the
same private `games/VAXstation/VAXstation.rom` as for NetBSD. Under
`games/VAXstation/VMS552` prepare these three files.

| Slot | File | Role |
|---|---|---|
| 0 | Install.img | DKA0, the raw installation image with writes disabled |
| 1 | KA42.nvr | Separate 512-byte watch image made by `tools/ka42_nvram.py` |
| 2 | System.img | DKA100, a new writable disk with 512-byte sectors |

The second disk uses the same sector buffer as the first. The cache
tag includes both the target and the block number. The controller
holds the target for the whole host transfer. Each disk has its own
write switch, and host read-only protection takes precedence. Mount
disks before booting. Use **Reset** explicitly if you need firmware to rescan the bus.

At the console boot the source with `B DKA0`. Check that both disks
appear in Stand-alone BACKUP. **The following restore overwrites DKA100.**
Use it only for a new destination. The volume used in this test has
`VMS2055.B` in its root directory.

```text
BACKUP/IMAGE DKA0:[000000]VMS2055.B/SAVE_SET DKA100:
```

On MiSTer, Stand-alone BACKUP reported `%BACKUP-I-PROCDONE` for a
622,932,480-byte destination. Wait for this message and the prompt
to continue before resetting. Use the core reset or reload the same
launcher, wait for `>>>` and enter `B DKA100`. Keep the source mounted
for the remaining save sets.

On the physical MiSTer, the V5.5-2 installation procedure identified
the machine as VAXserver 3100 with system device `_DKA100:` and
1,166,133 free blocks. We accepted the default label `VAXVMSV2055`
and supplied `DKA0:` for both kits. The image included the DECwindows
save sets. BACKUP restored the library, optional utilities and complete
DECwindows files and ran the verification passes. We selected standalone
operation and declined DECwindows as the default windowing system.
After account setup, AUTOGEN completed SETPARAMS and passed the
reboot consistency check. During REBOOT the last console message
announced volume dismounts. The KA42 mailbox reported a CPU stop
at virtual PC `00000409`. The same stop occurred on ordinary shutdown.
The VMS shutdown image OPCCRASH executed BUGW. The corrected decoder
dispatches the [reserved-instruction fault](cvax.md#comparing-cvax-with-ka750)
so the VMS handler can complete the reboot.

A cold boot with `B DKA100` on a verified copy of that disk reported
a successful VAX/VMS V5.5-2 installation. STARTUP enabled interactive
logins and completed. Return on the serial console produced `Username:`.
The test system had no active VMS license.

For an automatic restart after shutdown, enter `SET BOOT DKA100` at
the KA42 console and confirm the target with `SHOW BOOT`. The default
battery image selects DKA0, which may still hold the installer. Keep
the battery image separate from the NetBSD configuration.

A full multi-user shutdown and automatic reboot passed on MiSTer with
core `368fb7d`. VMS showed one interactive SYSTEM user and zero device
errors on the mounted DKA100 system disk. From that session we ran

```text
@SYS$SYSTEM:SHUTDOWN 0 REBOOT YES YES LATER YES NONE
```

The console reported volume dismounts and audit server shutdown. The
firmware printed `83 BOOT SYS` and `-DKA100` without operator input or
a core reload. Normal VMS V5.5-2 startup restored the interactive limit
to 64 and Return produced `Username:`. The earlier maintenance boot's
SHUTDOWN.TMP error did not recur. The inactive queue manager and missing
license records still produced messages. The test ended at the login
prompt without entering credentials.

### VUPS benchmark

On a normally started VMS 5.5-2 system before the BUGW fix, three runs
of [VUPS.COM](https://emu-vm.com/download/vups-com-benchmark/) on MiSTer
each reported 3.0 VUPs with a minimum and maximum of 3.0. Run `@VUPS`
from the directory containing the procedure. The file is not bundled.
The benchmark uses process CPU time for a DCL loop and rounds samples
in 0.2-VUP increments with the VAX settings. DEC lists the VS3100-30
at 2.8 VUPs in the [Capacity Reference Guide](https://vtda.org/docs/computing/DEC/MKEX-1018-08-1195_DEC_Cap_Ref_1195.pdf#page=6).
Use this as a workload comparison. It does not establish cycle accuracy.

### Primary cache comparison on MiSTer

The 20 MHz board ran VAX/VMS 5.5-2 from the same DKA100 image with
the same NVRAM, SYSTEM account and serial console. The baseline was
`0f779ac`. The new build added the [1 KiB CVAX cache](cvax.md#model-30-caches).
The existing secondary cache and DDR buffer were present in both builds.

| Measurement | Baseline | Primary cache |
|---|---:|---:|
| Original @VUPS, three invocations | 3.0, 3.0, 3.0 | 3.6, 3.6, 3.6 |
| [VUPS+](../bench/VUPS_PLUS.COM), two invocations | 3.02, 3.02 | 3.56, 3.56 |
| VUPS+ CPU seconds per 4,500 iterations | 38.12, 38.10 | 32.39, 32.38 |

The two VUPS+ runs completed 9,000 iterations in 64.77 CPU seconds,
down from 76.22 seconds. This gives 17.7% more throughput on this DCL
workload. The traditional benchmark rounds more coarsely. VMS time
advanced 104.91 seconds over 105 seconds measured with the host clock
at one-second resolution. SHOW ERROR reported no device errors.

Before boot, a RAM diagnostic set CADR to D0 for data-only caching.
MSER bit 7 indicated a miss then a hit, a byte store updated 11223344
to 11225544, and rewriting CADR caused another miss with the new data
intact. CADR read back as DC. The MiSTer build used 26,606 of 41,910
ALMs (63%) and the minimum reported timing slack was +0.252 ns.
RBF SHA-256 was `ee9c0b7f41a06700649cc264cfa35df8f60bd41acc9ab5a6197d825d7c566bdb`.

The KA42-A V1.3 power-up and standalone TEST 8 reported IT 0000.0002
on this board run. The preceding physical baseline had passed TEST 8.
Both builds produced this warning in the board simulation. The firmware
counts interval interrupts during a fixed instruction loop and accepts
two through nine. In the cached board simulation, CADR was 0C (disabled)
during the check. The loop at 20043927 took 259,735 host clocks, about
13 ms at 20 MHz, and R2 was 1 at 20043937. At 100 Hz the count can be
one or two depending on phase. Exact loop and bus timing remain open.

### Interval timer and instruction fetch

The V1.3 diagnostic calls a delay routine 31 times. Each call pushes 742
and executes `SOBGEQ (SP)` back to 20046514. The old fetch window kept
serving that instruction after a taken branch. CADR disabled caching here,
so this shortcut avoided almost all the repeated external ROM reads.

DEC's [CVAX design specification](https://simh.trailing-edge.com/semi/docs/cvaxdesign.txt)
describes flushing the prefetch queue on a taken branch. The
[chip specification](https://simh.trailing-edge.com/semi/docs/cvaxspec.txt)
gives a minimum external read of four CLKA periods in section 4.2.2.

The MiSTer controller now discards both prefetched words when the CPU
commits a redirect, including a taken loop branch. A stall does not
discard them. This applies to RAM too and leaves the caches intact.
ROM instruction refills take at least four 20 MHz clocks per eight-byte
beat (200 ns, including DDR waits). This approximates the external read
timing at the board clock. It does not model every CVAX bus cycle.
Neither the 100 Hz interrupt rate nor the ROM changed.

In an isolated RTL run of the firmware loop, 12 starting phases gave
ten counts of two and two counts of three. The loop took about 444,100
clocks (22.2 ms), up from 259,735 (13.0 ms). The board regression checks
for `9...8...` in the original power-up output. Run it with the private
firmware inputs prepared as described in the [build guide](cvax.md).

```sh
make ka42a-mister-test MISTER_TEMPLATE=/path/to/Template_MiSTer KA42_INTERVAL_TEST=1
```

On MiSTer, KA42-A V1.3 passed TEST 8 at power-up and on all 13 manual
`T 8` runs. `T 50` reported `IT 0000.0001`. The remaining reports were
MONO (F), DZ (C) and SCSI-B (6). The 20 MHz build used 26,686 of 41,910
ALMs (64%) with +0.168 ns minimum reported timing slack. The VMS disk
and watch RAM were reused in place. The full board simulation also
passed TEST 8 and reached the VMS interactive login limit of 64.

After `B DKA100`, VAX/VMS 5.5-2 reached multi-user login on MiSTer.
The same SYSTEM account ran the same DCL workload on both cached builds.

| MiSTer measurement | Previous fetch window | Redirect flush and ROM wait |
| --- | --- | --- |
| Three `@VUPS` runs | 3.6, 3.6, 3.6 | 3.6, 3.6, 3.6 |
| Two `@VUPS_PLUS` runs | 3.56, 3.56 | 3.56, 3.56 |
| CPU seconds per 4,500 iterations | 32.39, 32.38 | 32.33, 32.34 |
| CPU seconds per 9,000 iterations | 64.77 | 64.67 |

The 0.15% difference in CPU time gives no evidence that the old fetch
window inflated this benchmark. VMS runs the loop from RAM, where a
refill can still hit the primary cache. The firmware delay loop runs
from uncached ROM. Neither score establishes cycle accuracy.
VMS time advanced 104.91 seconds over 105 host seconds measured at
one-second resolution. This short check cannot establish long-term
clock drift. `SHOW ERROR` reported no device errors.

### Simulated disks

For the simulated SCSI bus, pass `CVAX_RO_DISK` for the source and
`CVAX_DKA100` for a separate, writable raw disk. Set
`CVAX_BOOT_DKA100=1` to send `B DKA100` instead of `B DKA0`. These
options select the disks and boot command only. The simulation does
not supply installer responses. The existing NetBSD setup with a
writable DKA0 and small read-only DKA100 is unchanged.

## MiSTer timing

The machine uses DDR-backed RAM and a 64 KiB bridge cache.
A microstep can finish in one system clock when no memory transfer is
required and the requested instruction bytes are available. The CPU
runs uncapped. The 20 MHz system clock also drives a microsecond counter
that retains elapsed ticks across CPU stalls. The devices receive one
pending tick per accepted machine clock until they catch up.

The MiSTer build enables `CLOCK_CATCHUP` in the CPU. This emulation
option counts outstanding 100 Hz interrupts while the CPU is stalled
or running at elevated IPL. Each accepted clock vector consumes one
tick. Disabling clock interrupts clears the backlog. The counter saturates
at 4,095 ticks (40.95 seconds). The default standalone CPU uses a single
pending bit. Neither mode changes the watch chip or its year convention.

In the board simulation, reaching the KA42-A banner took 74,197,749
clocks including 3,065,067 for startup. The CPU completed 39,600,895
microsteps in the remaining 71,132,682 clocks, or 11.13 million per
second at 20 MHz. Instruction reads cost 19,076,903 wait clocks and
data transfers cost 12,454,884. This test uses simulated DDR latency
and no UART transmit delay. Microstep rate alone does not establish
instruction throughput or timing equivalence with a physical Model 30.

### Physical boot test

On MiSTer, build `655c299` reached NetBSD/vax 9.5 GENERIC multi-user
login about 11 minutes 35 seconds after `B DKA0`. The 10 MHz build
`780cc0f` took about 45 minutes. Both boots used separate copies of
the same installation with services.cdb prepared. Both accepted root
login over DZ line 3. The guest reported a clock warning and used
filesystem time. On the 10 MHz build, halt completed disk sync and
unmount, then the CPU stopped with the fault flag set at 80011DC6.

The 20 MHz build averaged 10.92 million microsteps per second over
five minutes around root mount and early userland. The 60 five-second
windows ranged from 9.67 to 12.30 million. The Linux sampler read the
16-bit progress counter about once per millisecond and excluded gaps
of 3 ms or longer to avoid ambiguous counter wraps. Early kernel code
also had slower intervals around 6.3 million. These are workload samples.

Quartus Prime Lite 17.0.2 used 20,507 ALMs, 2,676,185 memory bits and
43 DSP blocks. Worst constrained setup and hold slack were +0.646 ns
and +0.266 ns. TimeQuest reported no unconstrained clocks, but four
input ports and 50 output ports remained unconstrained.

The stock Main and standalone TAP helper passed three IPv4 pings in
each direction between le0 and a Linux network namespace with no
physical interfaces. The integrated Main adapter was built separately
and was not part of this hardware test.

## LAN Ethernet through Main

The [VAX Ethernet adapter](../mister/main/README.md) runs inside the
`MiSTer-vax` build of Main. The RBF supplies the LANCE controller and DDR
mailbox. Main owns the Linux interface. No separate service is required.
Do not run a TAP helper at the same time.

1. Leave **F12 → LANCE Ethernet** disconnected while preparing the guest.
   The test NetBSD disk has a passwordless root account. Keep that image
   isolated until credentials and guest services have been secured.
2. Choose **F12 → Network port → macvlan** for a wired LAN on `eth0`.
   Main creates `vaxnet0` using the station ROM address `02:00:00:00:42:01`.
   The switch port must allow a second MAC. Check the address is unique
   on this LAN. The other choices are `tap0` and direct `eth0` or `eth1`.
3. Set **LANCE Ethernet → Yes**. Configure the guest network stack and
   test from a separate LAN machine. NetBSD uses `le0`. A VMS installation
   needs its own configured network software. Disconnect in F12 to release
   the port.

On MiSTer, check `ip -4 addr show dev vaxnet0`. The host must leave this
interface unnumbered. If Linux runs a second DHCP client here, it can
claim the guest MAC and address. With dhcpcd, exclude only `vaxnet0`
using `denyinterfaces vaxnet0` in the host configuration. Keep the host
connection on `eth0`.

If the only choices are **Disconnected / TAP** and **Network port** is
missing, check which Main executable is running. The RBF alone provides
the hardware switch. A stock Main update can remove the integrated adapter.
Host tests cover port selection, frames, MAC filtering requests and cleanup
using simulated interfaces. On MiSTer, OpenVMS V7.3 with TCP/IP Services
V5.3 acquired an SE0 DHCP lease and answered traffic on the wired LAN
after changing `vaxnet0` from bridge to private mode. All three pings
to the gateway succeeded. Bridge mode reflected both Ethernet loopback
probes. VMS counted duplicate address test failures and returned
`SYSTEM-F-BADATTRIB` before starting DHCP. Private mode prevents local
macvlan reflection while retaining the physical uplink.

## Isolated Ethernet

The following standalone instructions apply to stock Main only.

NetBSD discovers le0 at 200E0000. The MiSTer core starts disconnected.
Build the Linux helper on a machine with an ARM hard-float cross compiler.

```sh
arm-linux-gnueabihf-gcc -DKA42_TAP -O2 -static -s mister/ka750-tap.c -o build/ka42-tap
```

The KA42 mailbox occupies 311FE000–311FFFFF, above the console and option
ROMs. The VAX-11/750 helper uses a different signature and address. Its
mailbox location falls inside the VAXstation's default 16 MiB of RAM. Always use
the matching helper. The `--cpu` option samples PC, progress, fault and
disk activity without creating a network interface.

For a local test, copy ka42-tap to /tmp on MiSTer and select **LANCE
Ethernet → TAP**. The guest image has a passwordless root account. Keep
the TAP isolated, with no bridge to the physical network. In a dedicated
Linux terminal run `chmod +x /tmp/ka42-tap` and `/tmp/ka42-tap`. In a second
terminal configure the temporary interface on an unused subnet.

```sh
ip addr add 192.0.2.1/30 dev vax3100
ip link set vax3100 up
```

On the NetBSD console run the following as root.

```sh
ifconfig le0 inet 192.0.2.2 netmask 255.255.255.252 up
ping -c 3 192.0.2.1
```

Stop the helper with Ctrl-C and disconnect LANCE in the OSD. The TAP is
nonpersistent. The current controller accepts one descriptor per packet
and checks the incoming Ethernet FCS.
