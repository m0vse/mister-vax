# MiSTer boot evidence · 28 December 2026

These captures come from one DE10-Nano running the independent KA750
at [bf69d24](https://github.com/m0vse/mister-vax/commit/bf69d24).
Each test began with a fresh load of the same FPGA image. All runs
used Max speed, Local and FP750 enabled. The diagnostic runs used
Halt, selector A and no disks. Tape 1 reported control-store revision
5E with the composite listing/PROM store.

| Cartridge or system | RAM | Test and observed result | Transcript | Serial bytes |
| --- | --- | --- | --- | --- |
| 5 · BE-S198Q-DE | 8 MiB | B DDA0, two ECKAL V3.4 end-of-pass messages | [Text](tape5-8MiB.txt) | [Raw](tape5-8MiB.raw) |
| 5 · BE-S198Q-DE | 2 MiB | B DDA0, two ECKAL V3.4 end-of-pass messages | [Text](tape5-2MiB.txt) | [Raw](tape5-2MiB.raw) |
| 1 · BE-S029O-DE | 8 MiB | Ctrl-D, TE/C, DI, all 232 DPM markers through E8 | [Text](tape1-8MiB.txt) | [Raw](tape1-8MiB.raw) |
| 2 · BE-S030M-DE | 8 MiB | Ctrl-D, TE/C, DI, all 146 MIC markers through 92 and both arrays | [Text](tape2-8MiB.txt) | [Raw](tape2-8MiB.raw) |
| 6 · BE-S199T-DE | 8 MiB | B DDA0, Diagnostic Supervisor and DIRECTORY, five files | [Text](tape6-8MiB.txt) | [Raw](tape6-8MiB.raw) |
| 7 · BE-S200I-DE | 8 MiB | B DDA0, Return, two EVKAA V7.2 completion messages | [Text](tape7-8MiB.txt) | [Raw](tape7-8MiB.raw) |
| VAX/VMS 5.5-2 | 8 MiB | Boot C, CON03, system disk on DUA0, login prompt | [Text](vms-8MiB.txt) | [Raw](vms-8MiB.raw) |

VMS started DE0, FTP and Telnet. JOB_CONTROL reported a missing
`QMAN$MASTER.DAT` and DECdtm reported a missing journal. Capture
stopped at the login prompt before entering credentials.

The 115200 baud capture began before each core load and ended after
the reported result. Tapes 5 and 7 repeat automatically. Each raw file
preserves every received byte in its capture window, including loader
noise, bells, terminal queries and padding. The text views normalize
line endings, trim trailing spaces and render control bytes as hex.
Run `shasum -a 256 -c SHA256SUMS` in this directory to verify the raw
files. The [DI checker](../../../tools/check_di.py) verifies test order
and completion in the first two cartridges.

- Installed filename `VAX750_20261227.rbf` retained for menu compatibility.
- RBF SHA-256 `d650ca96dbb1b07418bef8e1c61739e77ef52108ff017f4ee6f996c2a909ed04`
- Control-store SHA-256 `894d391a0e2455e801e0820b372115c119fde5a5ed9f28275aaa370934819409`
- Quartus 17.0.2 used 29,482 of 41,910 ALMs and 1,573,985 block memory bits.
  Worst slack was +0.259 ns with zero unconstrained clocks.
- [RTL CI](https://github.com/m0vse/mister-vax/actions/runs/52255060172) and [ECKAL bench CI](https://github.com/m0vse/mister-vax/actions/runs/52257934809) passed. Original tape tests use local media.
