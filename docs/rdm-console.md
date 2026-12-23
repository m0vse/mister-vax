# Original RDM console on 8085 RTL

The RDM console regression runs the pinned 8192-byte museum ROM on the existing
8085 FSM core with downstream corrections. It starts at reset address 0000,
with A5-filled behavioral RAM at 8000–B7FF, and executes the original memory
tests. It does not inject CPU state, replace ROM instructions, interpret the
firmware on the host, or manufacture terminal output.

## Corrections and original documentation

`tools/microcode/rdm_cpu.py` verifies the cached upstream hashes before generating
the corrected sources in `build/rdm-cpu/`. The upstream cache is unchanged.
Reports include hashes of the generated sources and the correction list.

The [Intel 8080/8085 programming manual, 9800301C](https://bitsavers.trailing-edge.com/components/intel/8085/9800301C_8080_8085_Assembly_Language_Programming_Manual_Nov78.pdf)
supplies the instruction semantics:

| Correction | Source evidence |
| --- | --- |
| Interrupt acceptance at instruction boundaries, including HALT; stack return address and disable interrupts on acceptance | RST/HLT descriptions and interrupt discussion; restart vectors and priority are retained. |
| EI delay, DI and TRAP | Printed p.3-23: EI takes effect after the following instruction; TRAP is nonmaskable. |
| RIM/SIM and 7.5 latch | Printed pp.3-48–49 and 3-59–60: SIM consumes A, mask enables, pending edge and reset. |
| Conditional stack effects | CALL/RET descriptions: untaken conditional forms do not push/pop. |
| XTHL address and SP | Printed p.3-69: exchange at SP/SP+1 and preserve SP. |
| INR/DCR M flags | INR/DCR descriptions: flags reflect the modified operand and carry is preserved. |
| Two-byte load accesses | LHLD description: read the addressed byte and its successor, without an extra read of a neighbouring I/O register. The same FSM sequencing correction covers LHLX. |
| Logical carry and auxiliary flags | ANA, XRA and ORA descriptions: clear carry; ANA sets AC while XRA/ORA clear it. |

Interrupt requests use the existing decoded INTR vector interface plus the
5.5/6.5 levels and added 7.5 input. TRAP uses `int_req && int_is_trap`, with
edge/level qualification. This is a functional instruction-boundary interface,
not a pin/timing reproduction of the 8085 interrupt-acknowledge bus cycles.
The [Intel 8085A specification text](https://www.davidwills.us/cmis310/8085/Intelspec.html)
also specifies TRAP edge/level qualification, interrupt priority and the saved
enable state returned by the first RIM after TRAP. The corrected core provides
a separate TRAP-acknowledge output for external interrupt-source integration.

## Four UARTs

`models/ka750/rdm/uart8251.v` implements an asynchronous 8251 register/character
interface. `uart_bank.v` selects four independent address pairs:

| Channel | Data | Control/status | ROM driver evidence |
| --- | --- | --- | --- |
| CPU | F808 | F809 | Common driver table at 0010; CPU input routine at 0E2D. |
| Local terminal | F80A | F80B | Table at 0018; console character output at 0F1A–0F6D. |
| TU58 | F80C | F80D | Tape-service dispatch at 1F3F–1F8A calls 114E, which initializes F80D; receive handler at 16C5. |
| Remote link | F80E | F80F | Table at 0008; modem connection/status polling at 1E87 and console-routing flag at 838F. |

These are addresses in the pinned ROM, not labels accepted uncritically from
the museum disassembly. The original initialization at 1AA2–1AC0 writes three
zeros, 40 and 6E to each control address. The [Intel 8251A data sheet](https://deramp.com/downloads/intel/8251A.pdf)
PDF pp.12–14 documents reset, mode, command and status behavior. The model has
separate transmit holding and shift buffers, receive-ready clearing on data
reads, sticky parity/framing/overrun flags, error reset, logical CTS/DSR/DTR/RTS,
and distinct TxRDY status and interrupt-pin conditions.

The external connections carry framed character bytes with ready/valid
handshakes and receive-error inputs. Baud clocks, start/stop/parity generation
and sampling, synchronous-mode data transfer, and electrical RS-232 signals
are not implemented here. The ROM's 6E asynchronous mode is the integration
target. MiSTer can connect character backends to this interface; a physical
serial connection would additionally require a serial engine.

## Regression boundary

Run `python3 scripts/run_rdm_console.py --fetch`, or `--units-only` for the
focused tests. Seven benches cover interrupts, stack operations, all 512
INR/DCR memory values, all 589824 logical operand/addressing combinations,
UART registers/buffering/errors, and four-channel selection. Removing each of six corrections
must make its regression fail.
The existing `run_rdm_startup.py` ROM/RAM fault checks remain in CI.
The pinned upstream 60-test CPU suite also runs with the corrected sources;
its summary is checked explicitly because the upstream bench's exit status
alone does not report failed assertions.

The full fixture supplies local, nonsecure front-panel inputs, an idle DPM
status input and connected CPU/local/tape handshake inputs; the remote link
is disconnected. UART interrupt routing follows the ROM's vector tables and
handler entry points. L0006 schematics remain unavailable, so this is not
independent verification of physical interrupt wiring. The few non-UART control
writes encountered during startup are accepted and recorded by the fixture;
their DPM/DCS/CMI effects are outside this regression.

The fixture uses the existing `vax750_panel_controls` RTL: Local produces LRD
10, boot A produces 11, and Halt produces 11. Register F820 combines these
contacts with inactive CPU RUN/parity inputs. The ROM debounces the key-contact
bits at 184F–189C; treating this register as zero selects a different key
position and routes execution into modem processing. The contact encodings
and lock signal were checked against the
[original panel schematic and microcode definitions](front-panel.md#hardware-references).
The assignment of contacts to the RDM register is corroborated by the ROM's
key-selection behavior; complete L0006 board schematics are still absent.

F821 combines the panel's lock/reset inputs, inactive low-true status inputs,
and retained LED-control readback. F806 supplies TRAP_OFF=1 and idle CMI status.
F827 supplies clock-control readback from the retained DCS control. The two
DPM address inputs at F822–F825 are explicitly static zero in this fixture;
console status output therefore does not establish actual VAX CPU state.
The ECKAA listing's PDF pp.41–42 defines these register fields. No periodic
TRAP source or recovered L0006 oscillator frequency is assumed by this test.

Ctrl/D enters RDM command state as documented in the
[KC750 Diagnostic Mini Reference Guide](https://manx-docs.org/collections/hcps/kc750rm2.pdf),
printed p.6, Figure 3. After the first prompt, the fixture sends `SH/V` and
requires the original `2/1/81 V=26` response and a second prompt. Recognition
uses bytes actually transmitted by the local
UART. Raw bytes, readable terminal output, compile/simulation logs and source
hashes are saved under `reports/diagnostics/rdm-console/`.

The execution report records the FSM clock count and UART interrupts through
two prompts and the version command. The original
ROM and RAM fault probes retain FE and FF respectively. These counts describe
this functional fixture and are not physical 8085 T-state measurements.

This regression does not implement TU58 packets or load a diagnostic cartridge,
connect the RDM to the DPM, or add the RDM CPU to the MiSTer image. Those remain
subsequent integration milestones.

The separate [native TU58 boot regression](rdm-tu58.md) adds a cartridge
peripheral and exercises the original firmware loader beyond this console-only
fixture.
