# Boot a DB0 test sector on the VAX-11/750

This test uses the original CON05 BOOT58 loader and VMB.EXE. The attached
RP06 image contains a small VAX console program. It has no operating system
or filesystem. Keep the boot source protected.

1. Set the key to Local, RAM to 2 MB, power-on action to Halt, device A
   and bootstrap ROMs to Later. Use Panel Reset if the VAX is running.
2. Mount `CON05.TAP` under **TU58 cartridge** and `DB0-test.dsk` under
   **MASSBUS 0** and set **Drive 0** to **Protect**. Backspace in either empty search field ejects
   the corresponding image. Wait for the cartridge label.
3. Wait for the two percent signs, `00000000  16` and the `>>>` prompt.
   Enter `B/800`. Wait for `BOOT58>`.
4. Type one command at a time. Wait for the prompt before the next line.
   The load reads 40 blocks and returns silently.

```
LOAD VMB.EXE/START:200
D/G 0 0
D/G 1 F28000
D/G 2 0
D/G 3 0
D/G 4 0
D/G 5 88
D/G E 200
START 200
```

These registers follow CON05's DB0BOO.CMD with R5 set to hexadecimal 88.
Bit 7 inhibits the long memory test. Bit 3 requests a boot by logical block
number. R4 selects LBN zero. R5 zero instead tries to locate a Files-11
boot file, which this image does not contain.

Expect the following output. The VAX program writes the message through
TXCS and TXDB, puts 00110750 into R0, then executes HALT.

```
VAX-11/750  DB0 BOOT OK

0000301F  06
>>>
```

Use `E/G 0` to check R0. An absent drive should result in
`%BOOT-F-Nonexistent drive`. A machine check is unexpected.

## SSH

From the MiSTer shell, with the disk in `/media/fat/games/VAX750/Disks`
and the tape under `games/VAX750/Cartridges`, run the following commands.
The first reloads the newest RBF and resets the VAX.

```sh
bash /media/fat/Scripts/vax750-ssh.sh start CON05.TAP DB0-test.dsk
bash /media/fat/Scripts/vax750-ssh.sh console
```

## Implementation and regression

The CPU accesses MBA0 at F28000 over CMI. The virtual adapter implements
a subset of the internal registers, page map, and the drive register protocol for two units.
It sets NED on a missing drive after the register handshake times out.
Register 4 is the attention summary and is exempt. The review references
are DEC MP01045 RH750 prints, EK-GA750-RM-001 MRC sections 3.2 and
3.9.5–3.9.7, and the [RP06 engineering specification](https://archive.computerhistory.org/resources/access/text/2024/09/102748567-05-0009-acc.pdf).
The RP06 geometry is 815 cylinders, 19 tracks and 22 sectors per track.
The HPS supplies sectors over S1. The adapter translates VA via 512-byte
map entries and shares the ECC memory port with the CPU and UNIBUS.

The [drive guide](massbus-drives.md) describes the second unit, persistent
disk packs and Permit/Protect switches. The short probe exposes only its
supplied sectors. Interrupt delivery, mechanical timing, full status and
maintenance functions are outstanding.

Generate a new probe image with `python3 scripts/make_rp06_test.py DB0-test.dsk`.
The end-to-end test uses the prepared sampled-state project and checks
the original BOOT58 and VMB bytes, VMB entry registers, a sector read,
all 512 bytes in guest RAM at 3000, instruction fetch at 3002, the message,
halt PC and R0.

```sh
python3 scripts/probe_native_boot.py --checkpoint --fast-tape --budget 190000000 \
  --require-rom-copy --require-tape-data --require-directory-copy --db0
```

## Remote disk selection

Run these commands on MiSTer Linux over SSH. The disk command selects the
newest VAX750 RBF, reloads the FPGA and mounts CON05.TAP in S0 and the named
raw image from games/VAX750/Disks in S1. Reloading discards the current RAM
contents. The disks command only lists images.

```sh
cd /media/fat/Scripts
bash vax750-ssh.sh disks
bash vax750-ssh.sh disk DB0-test.dsk
bash vax750-ssh.sh console
```

Use an interactive SSH connection with a tty for the console. Exit picocom
with Ctrl-A then Ctrl-X. To choose a different cartridge as well, use
`bash vax750-ssh.sh start CON05.TAP DB0-test.dsk`.

For a Files-11 system or installation disk, substitute its filename and
use `D/G 5 80` in BOOT58 to look up SYSBOOT.EXE. For example, the VAXVMS047A
installation volume contains standalone BACKUP and the V4.6 installation
and V4.7 upgrade kits. It requires a separate writable installation target.
The kit is not included in this project.

For a conversational boot of this kit use the sequence above with
`D/G 5 81`. On MiSTer build 497024a with 8 MB, `START 200` reached
`SYSBOOT>` and accepted both `SHOW PHYSICALPAGES` and `SHOW VAXCLUSTER`.
The kit reported 8192 pages (4 MB) and clustering disabled. These are
the kit settings. The hardware memory selector is independent.

With `D/G 5 80` the kit produced `%SYSBOOT-F-Unexpected Exception`
at 00005810 with 2 MB and 00005A10 with 4 MB. At 8 MB this build printed the VAX/VMS V4.6 banner and stopped
at `8000481B  04` before standalone BACKUP. DEC's [CHARTS.MIC](../comet-microcode/CHARTS.MIC)
identifies 04 as an invalid interrupt stack. The stack contained repeated
exception frames. The underlying fault remains under investigation.

With a local copy of that exact installation volume, the following
optional regression checks the cold boot path through SYSBOOT entry.
The volume stays outside the repository and public CI. The test checks
the volume hash before running. It compares 47,616 bytes of SYSBOOT.EXE
against guest memory at the first fetch from 3000. This checkpoint
does not establish that standalone BACKUP has reached its prompt.

```sh
python3 scripts/probe_native_boot.py --checkpoint --fast-tape --budget 190000000 \
  --require-rom-copy --require-tape-data --require-directory-copy \
  --vms-kit /path/to/VAXVMS047A.dsk
```

Add `--conversational` to select 8 MB and set R5 to 81. This checks
all 93 blocks at 3600 and requires a live `SYSBOOT>` prompt. The default
kit check uses 2 MB, R5=80 and an entry address of 3000.

The launcher opens media directly under `games/VAX750`. Keep TU58 files in
`Cartridges` and disk images in `Disks`. MiSTer Main needs read/write access
to mounted images even with the emulated drive set to Protect. If the open
fails, check the share permissions. Live TU58 swaps use a two-bank transfer
file in `games/VAX750/.live` so Main can keep S0 open across a swap.

### Set panel switches when launching

```sh
bash vax750-ssh.sh disk VAXVMS047A.dsk --device A --action halt --key local
bash vax750-ssh.sh start CON05.TAP --device B --action boot --key local
```

The launcher uses MiSTer Main's MGL options. It writes no CFG file.
SSH `start` and `disk` default to 2 MB. Select another capacity with
`--ram 128K`, `256K`, `512K`, `1`, `2`, `4`, `8` or `14`. Use `--ram saved`
to use the MiSTer configuration. Live cartridge changes preserve RAM.
Omit any panel switch to keep its normal setting. Device choices are A through D.
Actions are halt, boot, restart-boot and restart-halt. Key choices are local,
secure, remote, remote-secure and off. Secure locks console input and off
powers down the simulated computer. For manual BOOT58 use local and halt.

Use **Local** for the SSH serial session, including Ctrl-D. SSH connects
to the local console UART. Remote selects the [KC750 modem path](rdm-console.md),
which is separate and currently has no modem attached. On physical MiSTer
build 3e425f0, selecting C, restart-halt and local produced halt 11 and
the original DPM tests AE and AF reported device C and Restart-Halt. With
the remote key the same cold start produced halt 11 but Ctrl-D did not
give a local RDM prompt. The VAX750.CFG digest stayed unchanged.

To enable live cartridge changes in the same session, use
`bash vax750-ssh.sh disk DB0-test.dsk --live --device A --action halt --key local`.
See [changing cartridges](mister-rdm-guide.md#changing-cartridges-without-a-reset).
Disk changes still require a fresh launch through the script.

## VMS scheduler queue probe

With the sampled core prepared and a local unmodified VAXVMS047A disk,
run the following from the repository root. The disk stays outside git.

```sh
PYTHONPATH=scripts:. python3 scripts/probe_native_boot.py --checkpoint --fast-tape \
  --budget 1500000000 --require-rom-copy --require-tape-data --require-directory-copy \
  --vms-kit /path/to/VAXVMS047A.dsk --vms-queue
```

The bench selects 8 MiB and R5=80. It checks the TU58 load, VMB registers
and 93 SYSBOOT blocks before following the guest through the V4.6 banner.
The additional checks apply only to this exact disk and configuration.
A successful insertion is an intermediate milestone on the way to boot.

At PC 8000A487, SIMH VAX750 (45ccc784) reads R4=800024A8 and
R1=80002070. The queue head at 8000206C points to itself in both
directions. The PFN links at physical 39AC70 contain 15921591. At
8000A48A both queue links point to 800024A8, and both links in the
inserted entry point back to 8000206C.

On MiSTer build 07bce9c, physical 3A4A70 (the queue tail) contained
15921591 and 39AC70 was zero. The saved exception PC was 8000A487.
Repeated exceptions in the bugcheck handler eventually exhausted the
interrupt stack at 80004288. Changing the microcode from revision 95 to
98 or using conversational startup did not cure this failure.

On MiSTer build `e0477a0` with 8 MiB, revision 98 loaded via BOOT58
and R5=81, CONTINUE passed that insertion. Ctrl-P stopped the machine
at 800035D4. Physical 3A4A6C and 3A4A70 both contained 800024A8,
virtual 800024A8 and 800024AC both contained 8000206C, physical 39AC70
contained 15921591 and the PTE at 3FE440 was B4001CD6.

## Console transmitter interrupt

With SCBB=003FB000, the TX vector at 003FB0FC contained 80001381.
The interrupt routine at 80001380 saves registers, then calls 800035D4.
A second Ctrl-P after CONTINUE found the CPU in the same interrupt
path at 80177C59 with IPL 14, TXCS C0 and saved PC 8000A6CD.

The reduced ROM console regression sets SCB+FC to 2201 and enables
TX interrupts on an idle transmitter. The handler increments R4 and
returns with REI, branching to a separate HALT on a second interrupt.
On `e0477a0` hardware it stopped at 2209 with R4=2. Normal completion
requires PC=200C and R4=1.

DC611 in EK-GA750-RM-001, printed pages 136 and 139, distinguishes
transmitter READY from T INT. The rising edge of IE and READY sets
T INT while running. A CSR write with bit 5 set acknowledges it.
The receiver request is separately acknowledged by a data read.
The FPGA samples those events at the D-clock boundary and accounts
for a buffer transfer that finishes before the next sample.

The test program starts at 1FFC with MTPR #4,ASTLVL. START initializes
processor state, so a console deposit into ASTLVL before START did not
prevent an unrelated AST on REI to IPL zero. With ASTs disabled in
the program, the ROM console simulation halted at 200C with R4=1.

## VMS P0 mapping investigation

On `18c2e5d` the physical TX test halted at 200C with R4=1. With 8 MiB,
CON05 CMT098 and R5=81 the VMS kit continued beyond console interrupts.
It printed INVEXCEPTN in SWAPPER. The saved fault PC at 80000E94 was
80005766 (MOVC3 R0,(R7),(R1)), saved PSL 08020004. After shutdown
Ctrl-P and E/I 3E still reported 020062FF.

Both SIMH and MiSTer had P0BR=8014EE0C, P0LR=800, SBR=3FBC00 and
SLR=1100. The system PTE at 3FE5DC was B4001E28. On MiSTer E/V 0
failed and all seven P0 entries at physical 3C500C through 3C5024
were zero after shutdown. SIMH before the copy had B0001BB5 through
B0001BAF. A single step in SIMH over 8000569B (BISL3 with deferred
indexed destination) changed 8014EE0C from zero to B0001BB5.

Two reduced tests on the cold MiSTer image used a 2 MiB layout.
The same BISL3 at 8000569B with R9=0 wrote B0001BB5 at 8014EE0C.
A separate MOVC3 at 80005766 copied E00 bytes from 80021800 to VA
zero with the seven destination pages mapped in descending order
from BB5 to BAF. The first and last longwords matched at 176A00
and 175FFC. Both endpoint PTEs had their modified bit set.
These observations leave open when the mappings diverge during boot.

Separately, the `e0477a0` unpatched R5=80 queue simulation failed
the pre-INSQUE check with 1590158F and 15921591 in the queue head
and tail. Keep this distinct from the patched R5=81 hardware run.

## DC628 simultaneous TB miss conditions

See DEC EK-GA750-RM-001, DC628, printed page 383 (PDF page 387 in the
[local reference collection](bitsavers-750-reference.md)). TB MISS H
requires BUS UTRAP ENA H and either no tag hit or a write with M clear
and TB parity enabled. On a tag miss the data selected by the mux can
have M clear. DEC's plus represents OR. One-bit addition instead lost
the request when both terms were asserted. The priority encoder already
used OR, so its code could indicate a write miss without a matching
request. The protocol regression checks all 64 input combinations and
fails on the original operator.

A patched 8 MiB R5=81 run on `18c2e5d` with a console stop during the
banner also hit the earlier queue failure. The SID still read 020062FF.
In the ROM console regression, three different VAs use TB index 90.
After TBIA, TSTL reads 80012070 and 80002070. The original MOVW at
80006A44 then addresses 80142070 via 8013F550 plus twice 1590.
The first two VAs map to physical 1A4A70 in this 2 MiB test. The third
maps to 19AC70. The program stops at the first mismatch or after 16
iterations. Check R5 as well as HALT because both paths end at 80006A60.

| Observation | Old MiSTer result | Required |
| --- | --- | --- |
| R5 | 10 | 0 |
| Queue word | 80001591 | 8000206C |
| PFN links | 15920000 | 15921591 |
| Destination PTE | B0000CD6 | B4000CD6 |

A separate loop at 8000569B builds seven P0 PTEs with BISL3 and executes
MOVC3 at 80005766. It checks all 896 destination longwords and all seven
modified bits. Neither reduced program requires VMS distribution media.

## Preserving the console initialization state

EK-KA750-TD-002 (PDF page 108), CMT098 INIT.MIC printed pages 147–148
and CONSOL.MIC page 173 describe the console START sequence. WCTRL
writes PSL=041F0000 and ASTLVL=4 before CS 086B issues processor
initialize. MP01024 UBI15 shows PROC INIT L at E98 pin 10.
The general description of PROC INIT in EK-GA750-RM-001 p.149 says
internal registers are cleared. Clearing all INT state at this point
contradicts the CPU description and erases the preceding register
writes. The model retains the WCTRL-programmed fields and clears the
interrupt request latches and bus grant history. Reset still clears
the whole device.

On hardware build 18c2e5d, MOVPSL immediately after START read zero.
The sampled RTL at CS 086B had IS=1, IPL=1F and ASTLVL=4, then
lost all three at 07DF as PROC INIT asserted. Retaining the registers
gave MOVPSL=041F0000. The TX test now reads the original PSL and
ASTLVL, then uses REI to switch from the interrupt stack to kernel
mode at IPL zero before requesting a transmitter interrupt.
