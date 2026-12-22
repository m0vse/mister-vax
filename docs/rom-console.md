# Original 11/750 console bring-up

The normal 11/750 console parser is CPU microcode, not a separate 8085 ROM.
The 8085 belongs to the optional remote diagnostic module. The pinned physical
CCS image already contains the normal console. There is no host command parser
or synthetic `>>>` prompt in this implementation.

F12 **Start VAX ROM console** resets the CPU integration boundary, uses the
original ECKAA CMI-disable helper, calls unchanged ROM `IN.INIT` at `0879`,
sets PC to two with a maintenance microinstruction, and enters unchanged
`CN.TYPE.PC` at `0884`. That routine displays PC minus two, followed by the
halt code and the real prompt:

```
00000000  03
>>>
```

This is a maintenance entry, bypassing power-up microverify and memory sizing.
It does not claim that the full original cold-start sequence works. The boot
helper and ROM are separately hashed in the build provenance. The physical ROM
allocation around `081F` differs from the revision-98 listing: the helper's
PC=2 instruction uses the listing's documented datapath controls, rather than
assuming that ROM address still holds the same instruction. No ROM bytes change.

## Interactive checks

Keep the key switch at Local. After choosing the console action, type on the
MiSTer keyboard. The front panel stays at the top, with a 40-column scrolling
terminal below it. Input is buffered; console output comes from the CPU's
CON transmit register. Return, Backspace, Ctrl and Shift are supported.

```
>>>D/G 0 12345678
>>>E/G 0
      G      00000000      12345678
>>>D/G 1 89ABCDEF
>>>E/G 1
      G      00000001      89ABCDEF
```

Use **Core Reset (service)** to leave the console, or choose **Run CPU smoke
tests** to return to the diagnostic display. Starting the console again resets
its terminal and reruns initialization. Register power-up contents are not
promised: deposit a value before testing its readback.

[CMI main RAM](cmi-main-ram.md) now supports physical-memory deposit/examine,
partial writes and nonexistent-memory error recovery, with selectable installed
capacity. Boot devices, full UBI interrupt handling, PCS and remote diagnostics
are still absent. [START and CONTINUE](ram-program-execution.md) now execute a
tested MOVL/INCL/HALT program from RAM. Virtual memory, the remaining ISA and
BOOT remain further bring-up work; service Reset recovers a stalled command. The MiSTer
keyboard is connected locally; external UART routing is not implemented.

## Recovered hardware connections

- [CMT098 listing](https://pbx.sh/files/comet/0187_CMT098_MCX.pdf), printed
  table 2 and DEFIN.MIC lines3331–3338: console WCTRL functions are 12/16/1A/1E,
  TU58 uses 13/17/1B/1F. The byte data lane is WBUS23:16. CRAR is loaded from
  WBUS23:22 and read on WBUS25:24. The definition's WBUS31:30 comment disagrees
  with table 2 and the board wiring; the implementation follows the latter.
- [MP01024 prints](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf),
  UBI12 CON E118/E119 and UBI15 buffers: the console control/register wiring.
  CRAR0 reads receiver data and writes transmitter data; CRAR1/2 select
  transmitter/receiver status. CRAR3 bit20 sets HALT and bit22 clears it;
  bit23 writes HALT PENDING. HALT changes on the M-clock boundary.
- [Gate-array manual](https://pbx.sh/files/comet/EK-GA750-RM-001/), CON pp.133–139:
  register aliasing, D-clock gating and halt state. The parallel byte transport
  replaces serial shifters; it does not claim original UART baud/framing timing.
- The same print set, control-panel sheet D-CS-5413795-0-1, E1 pins8/12/13/11:
  J1-5 LOCK is the second XOR's output, not the intermediate first XOR. Thus
  LOCK is low in Local/Remote and high in the Secure positions. The older
  model incorrectly exposed the intermediate output; the firmware rejected
  every local input with BEL. The corrected LOCK also drives the original
  FPS3 mux and CON Ctrl/P inhibit. SW4 passes that low level to PB INIT L.
  CI now tests both real Local command round trips and Secure BEL rejection.
- The same print set, DPM13 E92 (DC620 TOK), drives TIMER SERVICE to DPM16/SAC.
  Upstream declared this net without a driver, producing an unknown branch
  immediately after the first prompt. The system now supplies functional TOK
  state through an explicit DPM integration input. Legacy isolated fixtures
  supply inactive service rather than depending on an undriven net.
- TOK pp.343–346: INIR/IICR and TCSR, software single clock, transfer, overflow,
  service/interrupt flags and write-one-to-clear behavior. The functional TOK
  samples the supplied microsecond clock at CPU B-clock boundaries. It is not
  an electrical or gate-delay model of DC620.

The real console HALT state now supplies the panel's known program-mode lamp
state while the console is active. Other panel limitations remain as documented
in [front-panel.md](front-panel.md).

## Regressions

```
python3 scripts/run_console_firmware.py
python3 scripts/build_mister.py --prepare-only --clocked-memory --clocked-state
python3 scripts/check_rom_console.py
python3 -m unittest discover -s tests -p test_console_registers.py -v
```

The native run verifies every executed ROM word against the pinned image and
checks deposit/examine responses for two actual CPU registers. The FPGA run
uses the real emu wrapper, the same bootstrap ROM, PS/2 key events, sampled
DPM/MIC/CCS, CON/TOK and terminal, then captures the combined VGA output.
Timeouts, unknown output bytes, wrong values and parity errors fail the test.
CON and TOK component regressions additionally check transport backpressure,
byte lanes, receive acknowledgement, halt set/clear, overflow service and
interrupt generation, reload and write-one-to-clear controls.
