# Original 11/750 console bring-up

The normal 11/750 console parser is CPU microcode, not a separate 8085 ROM.
The 8085 belongs to the optional remote diagnostic module. The pinned physical
CCS image already contains the normal console. There is no host command parser
or synthetic `>>>` prompt in this implementation.

The MiSTer waits for installed RAM initialization and releases the CPU
clock by clearing DCSCR at F802 after reset. No diagnostic-store program
or console characters are supplied. The CCS starts at zero. The path
matches `INIT.MIC` BO.POWER_UP and `UVERFY.MIC` MV.TEST. TEMP0 starts at
00080000 and decrements for 524288 M cycles while I/O reset is asserted.
DEC labels this the 70 ms wait. The slower MiSTer clock stretches it.
After ACLO clears, the ROM clears the cold-start flag, runs microverify,
initializes the CPU and samples the panel action. With HALT selected:

```
%%

00000000  16
>>>
```

The percent signs bracket microverify. Halt code 16 comes from the
power-on HALT branch. The earlier maintenance-entry harness still used
for isolated console tests prints 03. See the [DEC installation guide,
sections 1.2.2–1.2.4](https://bitsavers.org/pdf/dec/vax/750/AA-K410C-TE_VAX-11_750_Software_Installation_Guide_198212.pdf#page=14)
for the action switch, device selector and initialize button.

## Interactive checks

Keep the key switch at Local. Wait for the prompt and type on the
MiSTer keyboard. The front panel stays at the top, with a selectable 80/132-column scrolling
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

Use **Panel Reset** to start over. The Service menu holds manual
register downloads and CPU smoke tests. At `>>>`, Ctrl+D transfers input
to the original RDM. While a VAX program runs, Ctrl+D stays with the CPU.
MiSTer F12 mounts TU58 cartridges in S0. Open the picker and press Backspace
with an empty search field to eject. The SSH launcher uses that same slot.

[CMI main RAM](cmi-main-ram.md) supports physical-memory deposit/examine,
partial writes and nonexistent-memory error recovery. [START and
CONTINUE](ram-program-execution.md) execute a tested MOVL/INCL/HALT program.
The original TU58 loader on CON05 accepts `B/800`. Disk boot is still under
development.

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
