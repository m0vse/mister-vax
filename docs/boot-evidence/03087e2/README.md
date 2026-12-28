# Cold boot after instruction diagnostics · 28 December 2026

DE10-Nano, RTL 03087e2, RBF SHA-256
`5ca7a86b23f2c9239610ae8b3dce88322f2759a267428868e9913a23d2fed7b1`.
Quartus minimum reported slack +0.248 ns, zero unconstrained clocks.
Launcher options were Max, 8 MiB, Local and FP750 installed.
Each run reloaded the same FPGA image. Captures escape control bytes
and normalise line endings and trailing spaces.

| Run in order | Result |
|---|---|
| [Tape 1](tape1.txt) | DPM through E8, FPA enabled, end of pass |
| [Tape 2](tape2.txt) | MIC through 92, both arrays finished, WCS absent, end of pass |
| [Tape 5](tape5.txt) | Two ECKAL passes |
| [Tape 6](tape6.txt) | Supervisor and directory |
| [Tape 7](tape7.txt) | EVKAA completion messages 1 and 19 |
| [Tape 7 EVKAB](EVKAB.txt) | Six expected T-bit trap reports, CPU stopped at 0011CBFF |
| [Tape 8 EVKAC](EVKAC.txt) | CPU stopped at 0011CC01 |
| [Tape 8 EVKAD](EVKAD.txt) | CPU stopped at 00002628 |
| [Tape 8 EVKAE](EVKAE.txt) | CPU stopped at 000064F0 |
| [VMS](vms.txt) | Boot C, CON03, RD54 DUA0, DEC C media DUA1. V5.5-2 reached Username after startup and Return. |

Diagnostic runs used Halt A with disks detached. Supervisor runs started
with tape 6 before changing cartridges. No manual RAM clear or MiSTer
reboot intervened before Boot C. AUDIT$SERVER reported RMS-F-CHK and
VMS started a new audit server. The queue master file and DECdtm journal
were missing. UCX activated Telnet. Login readiness does not establish
file integrity or a pass for the supervisor exercisers.
