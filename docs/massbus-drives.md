# MASSBUS disk packs

MBA0 occupies F28000 on CMI. Unit 0 uses MiSTer S1 and unit 1 uses S2.
S0 remains the TU58. These instructions require an image with **Drive 0**
and **Drive 1** switches in F12.

## Keep the installation kit separate

The launcher reads protected sources from `games/VAX750/Disks`. Create
stores new local packs in `/media/fat/VAX750/Disks`. A full pack for
`--target` or `--db0 permit` may also live in the shared Disks directory.
The name must be unique across both directories. A pack survives reboots and
is never written into the cartridge or SMB cache. Make a backup with the
core unloaded before giving a guest write access. Creating a pack refuses
to overwrite an existing file.

```sh
cd /media/fat/Scripts
bash vax750-ssh.sh targets
# Only if the target doesn't exist
bash vax750-ssh.sh create RP06 VMS-RP06.dsk
bash vax750-ssh.sh disk VAXVMS047A.dsk --ram 8 --target VMS-RP06.dsk --db1 permit
bash vax750-ssh.sh console
```

This mounts the distribution volume and a blank disk. VMS installation
has not completed. See the [BOOT58 commands and SYSBOOT checkpoints](rh750-boot.md).
To put a local pack on unit 0 with writes enabled use
`bash vax750-ssh.sh disk VMS-RP06.dsk --db0 permit`.
Use F12 to change a switch without reloading the VAX.

Both switches default to Protect. The host's read-only flag and partial
image lock take precedence. A protected write raises ER1 bit 11 until
Drive Clear or initialization. This follows the [DEC RP06 functional
specification](https://archive.computerhistory.org/resources/access/text/2024/09/102748567-05-0009-acc.pdf),
section IV, 11.3. Only whole-sector WRITE DATA commands are supported.
MiSTer sector acknowledgements do not report durable filesystem writes.

## Raw data images

Images consist of 512-byte sectors without headers or physical spares.
The geometry table follows the [MASSBUS drive table](https://github.com/simh/simh/blob/master/PDP11/pdp11_rp.c).
DEC identifies the RM80 as a fixed Winchester drive on the 11/750 in
[Guide to VAX/VMS Software Installation, section 3.6](https://www.bitsavers.org/pdf/dec/vax/vms/4.0/AA-Y514A-TE_Guide_to_VAX_VMS_4.0_Software_Installation_198409.pdf#page=59).

| Model | Cylinders | Tracks | Sectors | Blocks | Type (octal) |
|---|---:|---:|---:|---:|---:|
| RM03 | 823 | 5 | 32 | 131680 | 020024 |
| RP04 | 411 | 19 | 22 | 171798 | 020020 |
| RM80 | 559 | 14 | 31 | 242606 | 020026 |
| RP06 | 815 | 19 | 22 | 340670 | 020022 |
| RM05 | 823 | 19 | 32 | 500384 | 020027 |
| RP07 | 630 | 32 | 50 | 1008000 | 020042 |

Selection uses file length. RP05 packs share RP04 geometry and appear
as RP04. Other short boot files up to RP06 size use RP06 addressing.
The RH750 bench checks identification, map faults, sector transfers,
RM80 cylinder rollover and write locks. This does not establish compatibility
with every OS driver. Skip-sector recovery, bad-sector forwarding, header
operations, attention and completion interrupts remain open.

## Other interfaces

The L0004 UNIBUS model includes map registers, buffered data path status,
M9313 exerciser registers and DMA into main memory. It has no general
peripheral backplane yet. UDA50/MSCP for RA disks, RL11/RL02 and a
TS11 or MASSBUS tape controller need separate controller and media models.
A TU58 cartridge uses the console serial path. It cannot stand in for a
reel-to-reel distribution tape. The physical panel, console and TU58
checks are recorded in [hardware validation](hardware-validation.md).

## Shared media

On the tested RetroNAS Samba share, a new disk created by MiSTer had
mode 0764 and a new directory had 0775 on the server. NAS-created
images with 0644 failed the MiSTer read/write open. A default ACL of
`u::rwx,g::rwx,o::rx` on the VAX media directories made normal NAS
file creation inherit 0664. File copies that explicitly preserve 0644
can still require `chmod g+w` on the server. Verify access as the
MiSTer client. Keep one writer per image and unload before copying it.
