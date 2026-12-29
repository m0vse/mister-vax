# VAX-11/750 on MiSTer — Installation and quick start

You can reach the VAX console with just the core. For a first disk boot,
download **CON03.TAP** and supply a bootable disk. If you have no system
disk yet, follow the [fresh VMS installation](#install-vaxvms-55-2) below.

| What you want to do | Media to mount | First command at `>>>` |
| --- | --- | --- |
| Check the CPU console | None | `E/G 0` |
| Try the DEC tape loader | CON03 only | `B/800 DDA0` |
| [Boot installed VMS](#boot-an-installed-system) | CON03 and an installed DUA0 disk | `B DUA0` |
| [Install VMS](#install-vaxvms-55-2) | CON03, a new DUA0 disk and the DUA1 installer ISO | `B DUA1` |
| [Run diagnostics](#run-diagnostics) | A diagnostic cartridge in place of CON03 | Depends on the tape |

## Install the core

On a DE10-Nano with MiSTer installed, choose one method.

- **Downloader or Update All** — Save [downloader_vax.ini](https://github.com/m0vse/mister-vax/releases/latest/download/downloader_vax.ini) beside `downloader.ini` at the SD card root. Run the updater and keep the INI for future updates.
- **Manual** — Extract [VAX750-v0.1.1.zip](https://github.com/m0vse/mister-vax/releases/download/v0.1.1/VAX750-v0.1.1.zip) at the SD card root, preserving folders. The RBF goes in `_Computer` and the Linux helpers in `Scripts`.

The released RBF includes the bootstrap, microcode and maintenance firmware.
You don't need separate ROM downloads. The updater leaves cartridges,
operating systems and writable disks to you. Use media you have permission
to run and keep a backup of any existing system disk.

Select **Computer → VAX750**. Press **F12**, set **Key** to **Local**,
**Power-on action** to **Halt** and **Boot device** to **C**. For VMS,
under **Machine settings** choose **8 MB** RAM, **Max** CPU speed and
**Installed** for FP750. Select **CPU reset** to apply the settings.
At `>>>`, enter `E/G 0` and press Return. You should see register R0.

## Download the media

| Image | Where to get it | Where it goes under `games/VAX750/` |
| --- | --- | --- |
| Console cartridge | [CON03.TAP](https://iamvirtual.ca/VAX11/console/CON03.TAP) from the [VAX-11 software archive](https://iamvirtual.ca/VAX11/VAX-11-software.html) | `Cartridges/console/CON03.TAP` |
| Console and diagnostic cartridges | [Project mirror of 20 TU58 images](https://github.com/m0vse/mister-vax/releases/download/tu58-media-20261223/tu58-cartridges-20261223.zip) | Extract the ZIP. Put `CON*.TAP` in `Cartridges/console/` and `BE-*.TAP` in `Cartridges/diagnostics/`. |
| VAX/VMS 5.5-2 installation CD | [WinWorld VAX ISO download](https://winworldpc.com/download/7728ae01-ccb7-11e7-a73f-fa163e9022f0) or [version list](https://winworldpc.com/product/vms/55x). Choose **5.5-2 (Nov 1991) [VAX]**, not 5.5-2H4. | Extract the `.7z` archive with 7-Zip. Rename the extracted ISO to `Disks/OpenVMS552.iso` for the examples. Keep the ISO intact. |
| Writable system disk | Use your own installed raw MSCP disk or [create a blank RD54](#install-vaxvms-55-2) | `Disks/SYSTEM.dsk` |

The mirror includes the same CON03, so you only need one download for
that cartridge. Each raw TU58 image is 262,144 bytes. Keep the filenames
and capitalisation shown if using the SSH scripts. Copy the actual images.
The launcher can report a sector size error for a symbolic link.

```text
/media/fat/games/VAX750/
├── Cartridges/
│   ├── console/CON03.TAP
│   └── diagnostics/BE-S029O-DE.TAP
└── Disks/
    ├── SYSTEM.dsk
    └── OpenVMS552.iso
```

For a tape-only check, use **F12 → Mount TU58** to select CON03, then
enter `B/800 DDA0` at `>>>`. Reaching `BOOT58>` confirms the loader
works. Select **CPU reset** with the action at **Halt** to return to
`>>>` before the next step.

## Boot an installed system

1. Use **F12 → Mount TU58** for `CON03.TAP` and **Mount DUA0** for your installed system disk. Leave the console cartridge mounted.
2. At `>>>` enter `B DUA0`. The DEC loader may print `Patch Control Store is Present` and `Done loading Patch bits and PCS` before the VMS banner.
3. After startup, press Return for `Username:` if needed. Compare with the [MiSTer serial capture](boot-evidence/df160ed/vms.txt).

For automatic boot, keep **Boot device C**, set **Power-on action** to
**Boot** and leave both images mounted. The switch takes effect on the
next reset. Shut down an active guest normally before resetting or
changing its system disk.

## Install VAX/VMS 5.5-2

Create a **new** raw RD54 disk with 311,200 sectors of 512 bytes.
Run this on a computer with Python 3 in the directory where you want
the file. It refuses to overwrite an existing file.

```sh
python3 -c "with open('SYSTEM.dsk', 'xb') as disk: disk.truncate(311200 * 512)"
```

Copy the resulting 159,334,400-byte file to `games/VAX750/Disks/`.
Start in **Halt** and use F12 to mount the following.

| F12 option | File | Role |
| --- | --- | --- |
| Mount TU58 | `CON03.TAP` | Console bootstrap |
| Mount DUA0 | `SYSTEM.dsk` | Blank writable target |
| DUA1 CD override (read only) | `OpenVMS552.iso` | Installation source |

The ordinary **Mount DUA1** browser lists disk images. Use **DUA1 CD
override (read only)** to see ISO files.

1. At `>>>` enter `B DUA1`. Supply the date and time if asked.
2. Confirm both DUA0 and DUA1 appear, then answer `YES` to enter standalone BACKUP.
3. **The next command replaces the contents of DUA0.** Check that DUA0 is your new disposable disk before entering this at the standalone `$` prompt.

```text
BACKUP/IMAGE/VERIFY DUA1:VMS2055.B/SAVE_SET DUA0:
```

4. Wait for `%BACKUP-I-PROCDONE`. At the prompt offering another BACKUP operation, leave all three images mounted and select **CPU reset** in **Halt** mode.
5. At `>>>` enter `B DUA0` to continue installation. When asked for the drive holding the distribution kit, enter `DUA1:`. Confirm the installation media and follow the remaining prompts. Keep the ISO mounted through the file restores.
6. After installation, boot from DUA0 with CON03 mounted. You can eject the CD when the installer has finished using it.

## Run diagnostics

Shut down the guest first. Start in **Local** and **Halt** with no disks
attached. Select a cartridge from the [TU58 archive](https://github.com/m0vse/mister-vax/releases/tag/tu58-media-20261223)
using **Mount TU58**. Each tape replaces the one in the drive.

| Tape | Filename | How to start |
| --- | --- | --- |
| 1 · DPM | `BE-S029O-DE.TAP` | At `>>>` press Ctrl-D. At `RDM>` enter `TE/C`, then `DI` at `MIC>`. |
| 2 · MIC | `BE-S030M-DE.TAP` | Same sequence as tape 1. Use 2 MB for the reference run. |
| 5 · Cache and translation buffer | `BE-S198Q-DE.TAP` | `B DDA0` |
| 6 · Diagnostic supervisor | `BE-S199T-DE.TAP` | `B DDA0` to reach `DS>` |
| 7 · CPU instructions | `BE-S200I-DE.TAP` | `B DDA0` for EVKAA, or swap from tape 6 at `DS>` for EVKAB |
| 8 · More CPU instructions | `BE-S201N-DE.TAP` | Boot tape 6 and swap to tape 8 at `DS>` without resetting |

See the [tape 7 and 8 transcripts](boot-evidence/df160ed/) for the exact
supervisor commands. The archive also contains update and optional hardware
kits. Some cartridges need a running system or a supervisor.

## Remote launch

From a MiSTer Linux SSH session, the following starts an **installed**
system. The launcher reloads the FPGA, so shut down any running guest first.

```sh
cd /media/fat/Scripts
sh ka750-ssh.sh start --device C --action boot --key local --speed max --ram 8 --fp750 installed Cartridges/console/CON03.TAP Disks/SYSTEM.dsk - -
sh ka750-ssh.sh console
```

For the installer, use these commands instead and enter `B DUA1`.

```sh
cd /media/fat/Scripts
sh ka750-ssh.sh start --device C --action halt --key local --speed max --ram 8 --fp750 installed Cartridges/console/CON03.TAP Disks/SYSTEM.dsk Disks/OpenVMS552.iso -
sh ka750-ssh.sh console
```

Replace `start` with `show` to preview the settings without reloading the
core. See the [launcher guide](../mister/README.md#remote-launch) for details.

## Other systems

- [ULTRIX 4.5 VAX image at VAXbarn](https://vaxbarn.com/pub/bits/digital/vax/Ultrix_VAX_4.5.img.bz2) · [Archive listing](https://vaxbarn.com/index.php/pub). This is a different dump from the one in our [bootstrap investigation](boot-evidence/ultrix/). The stock standalone kernel we tested lacked KA750 support. The VMS installation steps above do not apply.
- [NetBSD 11.0 VAX ISO](https://cdn.netbsd.org/pub/NetBSD/NetBSD-11.0/iso/NetBSD-11.0-vax.iso) · [Checksums](https://cdn.netbsd.org/pub/NetBSD/NetBSD-11.0/iso/SHA512). Booting on this core is still [under investigation](../TODO.md).

## Check your downloads

Compare SHA-256 digests with the files used here. The ZIP also contains
`sources.json` with the individual cartridge hashes and source URLs.

```text
bf65be20fe6841a86ed9360c4c61ee4ec0016a45d2201c0736dbff56a96a1149  CON03.TAP
f4d91f18e21577d638f74b7e046169e9ccdea988eacd9529bb5519383a15e762  tu58-cartridges-20261223.zip
a207feb243ffb008769704e6bce12abd5019334ee009a4d4b23a222918d128ea  OpenVMS552.iso
```
