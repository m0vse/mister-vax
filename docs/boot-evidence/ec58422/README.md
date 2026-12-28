# MiSTer instruction tests, 28 December 2026

DE10-Nano running KA750 RTL ec58422, VAX750_20261228.rbf, 8 MiB, Max,
FP750 installed, Local, Halt, selector A. No disk was attached.
SHA-256 `6a8b212e66c06d9d9489d1d221d9d36551c67621111edadbcf8350da06253271`.
Quartus reported 29,665 ALMs, minimum setup +0.342 ns, hold +0.248 ns,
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
| 8 | [EVKAC](EVKAC.txt) | 98 tests, 49 exception errors |
| 8 | [EVKAD](EVKAD.txt) | 4 tests, zero errors |
| 8 | [EVKAE](EVKAE.txt) | 11 tests, zero errors |

EVKAC tests 7–10, 29–31 and 34 expected integer overflow traps.
26 received no exception and 23 received trace traps. The later
[conversion fix](../df160ed/EVKAC-7-10-simulation.txt) is absent from this
RBF. EVKAM requires the online supervisor and was excluded from these
standalone runs.
