# VAX Ethernet for Main_MiSTer

This experimental adapter runs inside [Main_MiSTer](https://github.com/MiSTer-devel/Main_MiSTer).
It shares Main's Ethernet implementation with other cores. It works with the VAX750
DEUNA and VAXstation LANCE mailbox formats. An RBF without a matching live
mailbox cannot activate networking. The installed official Main is unchanged by
the build.

## Builds and updates

[GitHub Actions](https://github.com/m0vse/mister-vax/actions/workflows/vax-main.yml)
builds upstream master daily at 05:26 UTC, on changes to the adapter and on
manual dispatch. Each successful run produces MiSTer-vax, the source patch,
both commit IDs and SHA256SUMS. Verify with `sha256sum -c SHA256SUMS`.
Keep a local copy of a known working build. Run artifacts expire after 30 days.
A failed run publishes nothing. Check changed hooks before updating apply.py.
Retire this workflow when upstream supports the VAX cores.

To reproduce on Linux, follow the [MiSTer compiler guide](https://mister-devel.github.io/MkDocs_MiSTer/developer/mistercompile/)
for Arm GNU 10.2 and run `sh mister/main/build.sh build/vax-main`.
Set UPSTREAM_REF to the upstream commit from versions.txt to reproduce a
particular base. The script operates in a temporary clone. It does not write
to the SD card. Run the standalone host tests with
`c++ -std=c++17 mister/main/test.cpp -o /tmp/vax-test && /tmp/vax-test`.

## Using a test build

Keep the official executable and a recovery copy available. MiSTer-vax is
an alternative Main executable for testing. It is separate from the RBF.
A standard Main update replaces a locally installed custom Main. Do not run
two Main processes or a separate Ethernet helper alongside the adapter.

* For a [VAXstation wired LAN](../../docs/ka42-disk.md#lan-ethernet-through-main)
  choose Network port → macvlan, then LANCE Ethernet → Yes. Main creates
  the guest interface on eth0 in macvlan private mode. This still connects
  to the wired LAN. It prevents local reflection of the OpenVMS duplicate
  address probes. Exclude `vaxnet0` from Linux DHCP on the host.
* On VAX750 select DEUNA network. An existing DEUNA-enabled release can use
  the additional menu without a new FPGA build.
* Leave networking off until the guest is ready. Use tap0 on an isolated
  machine for the passwordless test disk. The macvlan, eth0 and eth1 options
  can expose the guest to the LAN. Set a password and secure guest services
  before using them.

Core changes stop the adapter and release the old mapping. Main waits for
a changing sequence number and a matching signature before opening an
interface. A separate helper heartbeat suppresses takeover. Hardware tests
are still needed for the different Linux network modes and real traffic.
