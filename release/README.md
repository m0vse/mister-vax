# VAX-11/750 for MiSTer · v0.1.1

[Release files](https://github.com/m0vse/mister-vax/releases/tag/v0.1.1) · [Serial evidence and timing](../docs/boot-evidence/df160ed/) · [Known limitations](../TODO.md)

## Updating from v0.1.0

Keep your existing INI and run Downloader or Update All. Only
`Scripts/ka750-tap` changed. The RBF is byte-for-byte identical.
For a manual upgrade, replace just the [Ethernet helper](https://github.com/m0vse/mister-vax/releases/download/v0.1.1/ka750-tap)
while the helper is stopped. A running helper uses the new binary on
its next start. Shut down the guest before switching cores.

The update leaves guest settings alone. For VAX/VMS 5.5-2 and UCX V3.3,
see the [16 KiB TCP receive quota instructions](../docs/deuna-receive.md#ftp-uploads-on-vaxvms).

## Install

Save [downloader_vax.ini](https://github.com/m0vse/mister-vax/releases/latest/download/downloader_vax.ini)
beside `downloader.ini` at the SD card root. Run a current MiSTer Downloader
or Update All. Leave the INI in place for future updates. See the
[Downloader drop-in guide](https://github.com/MiSTer-devel/Downloader_MiSTer/blob/main/docs/drop-in-databases.md).

For manual installation, extract [VAX750-v0.1.1.zip](https://github.com/m0vse/mister-vax/releases/download/v0.1.1/VAX750-v0.1.1.zip)
at the SD card root. Preserve the folder structure. The package installs
`_Computer/VAX750_20261228.rbf` and six `Scripts/ka750-*` helpers.
Back up any local edits to those files. It creates media directories under
`games/VAX750/` and leaves settings, disks and Linux startup files alone.
The [optional LAN setup](../mister/README.md) requires additional configuration.

Select VAX750 in Computer. With Local and Halt selected, try `E/G 0` at
`>>>`. Supply your own TU58 cartridges and disk images. To reproduce
the tested boot with an installed system disk, use the following from
MiSTer Linux after shutting down any running guest. Change the filenames
to match your media under `games/VAX750/`.

```sh
sh /media/fat/Scripts/ka750-ssh.sh start --device C --action boot --key local --speed max --ram 8 --fp750 installed Cartridges/console/CON03.TAP Disks/SYSTEM.dsk - -
sh /media/fat/Scripts/ka750-ssh.sh console
```

To roll back, shut down the guest, disable the drop-in INI, move the new
RBF outside `_Computer` and restore the previous core and matching helpers.
Main selects the highest dated filename. Compare SHA256SUMS if replacing
an earlier test build with the same date.

## Build and attribution

The [KA750 build guide](../mister/README.md) describes local firmware inputs.
The source bundle contains this repository, MiSTer Template at
`d6324f239f43d3b357ddcd82326e10533e32af6e` and the corrected
[8085 RTL](https://github.com/apullin/xls_8085/tree/c8f100dbbd8be6ecffc90a6ea565bad28c8ff620).
The [project licence](../LICENSE) covers original project code under
GPL-2.0-or-later. See the included template licence and 8085 MIT notice.
DEC microcode, bootstrap and KC750 V26 firmware embedded in the FPGA image
remain subject to their respective terms. No separate firmware dumps,
operating systems or diagnostic media are included.

The tested KA750 design is df160ed, built with Quartus Prime Lite
17.0.2, seed 1. The release uses the exact board-tested binary.
The feed references versioned assets. Keep `vax.json.zip` and
`downloader_vax.ini` on every future stable release.
