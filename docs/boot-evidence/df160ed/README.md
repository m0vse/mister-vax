# MiSTer instruction tests, 28–29 December 2026

DE10-Nano running KA750 RTL df160ed, VAX750_20261228.rbf, 8 MiB, Max,
FP750 installed, Local, Halt, selector A. No disk was attached.
SHA-256 `f3c97847215f2c7879fac2dfd67457779ed0a48b4aa58256ea9409d97ec74857`.
Quartus reported 29,154 ALMs, minimum setup +0.046 ns, hold +0.219 ns,
zero unconstrained clocks, four unconstrained inputs and 50 unconstrained outputs.

Each capture starts with a fresh core load. EVKAA boots BE-S200I-DE
directly. The others boot the supervisor on BE-S199T-DE and switch to
BE-S200I-DE (7) or BE-S201N-DE (8). Control bytes are escaped, line
endings normalised and trailing whitespace removed. Dates in the logs
come from the diagnostic supervisor.

| Tape | Serial capture | Board result |
| --- | --- | --- |
| 7 | [EVKAA](EVKAA.txt) | Pass messages 1 and 19 |
| 7 | [EVKAB](EVKAB.txt) | 161 tests, zero errors |
| 8 | [EVKAC](EVKAC.txt) | 98 tests, zero errors |
| 8 | [EVKAD](EVKAD.txt) | 4 tests, zero errors |
| 8 | [EVKAE](EVKAE.txt) | 11 tests, zero errors |

The [previous image](../ec58422/EVKAC.txt) recorded 49 missing integer
overflow traps. This build used the same filename, so use the SHA-256
above to distinguish the two. EVKAC now matches the [full RTL replay](EVKAC-simulation.txt).
EVKAM requires the online VMS supervisor and remains untested here.

## VAX/VMS 5.5-2

[Serial capture through login](vms.txt) on 29 December, using the same
RBF, Max speed, 8 MiB, FP750 installed, Local, Boot C, CON03.TAP and an
installed RD54 system disk on DUA0. Startup completed without a date
prompt. The audit server started and UCX activated FTP and TELNET.
After SYSTEM job termination, one Return brought up the welcome banner
and `Username:`. No login or network transfer was attempted.

[CI run](https://github.com/m0vse/mister-vax/actions/runs/52409758648)
covers the repository checks at 5d4e6c1. The board runs above are separate.
