# 11/750 main RAM

The MiSTer core supplies a functional MS750 memory slave on the actual MIC CMI
bus. The unchanged console ROM can deposit/examine physical memory. RAM uses
MiSTer's built-in DDR3 port; an external SDRAM module is not required.

F12 → RAM selects 128 KB, 256 KB, 512 KB, 1 MB, **2 MB (default)**, 4 MB, 8 MB
or 14 MB. Changing capacity resets the guest and clears the newly configured
RAM. Panel/service resets preserve its contents. Start the ROM console again
after changing capacity. A console-start action issued during RAM initialization
is retained until initialization finishes.

The smaller sizes correspond to original L0011 configurations using 128/256 KB
arrays (maximum 2 MB). L0016 configurations reach 8 MB; the L0022 upgrade reaches
14 MB using two 4 MB arrays and six 1 MB arrays. These are installed capacities,
not a claim that each controller's complete gate array has been reconstructed.

## Tape 2 and installed capacity

For the original BE-S030M-DE tape use 2, 4 or 8 MB. At 8 MB, ECKAC
V07.03 test 7C should report L0016 and eight 1 MB slots. At 4 MB
the first four slots contain 1 MB each and the remaining four are empty.
MP01404 sheet MU14 (PDF p.19) routes one pair of presence signals per
slot to CSR2. ECKAC3 V08 lines 6444–6455 decode each pair as 00 empty,
01 for 128 KB, 10 for 1 MB and 11 for 256 KB. The L0022 decoder on
lines 6817–6820 reuses 01 for 4 MB. V07.03 lacks that decoder.

At 14 MB, stop before test 7A on this tape. It deliberately issues a
physical write to what it assumes is missing memory. RTEMP5 in the
preserved ECKAC.EXE at offset 0x10597 holds 0x00800000, which is valid
RAM at this capacity. That write can overwrite a longword. It completes
normally and the expected write-error interrupt never occurs, giving
0037 with 00000015 / 00000115. DEC's V08 listing (fiche 3 N12 lines
6148–6152 and 6220) uses 0x00F10000 instead. Changing only that address
in a temporary simulation copy allowed 7A to pass at 14 MB. The
preserved media and the hardware address decoder are unchanged.

The CI runs use the original cartridge through the UART and check both
the selected byte count and the firmware's complete slot inventory.

```sh
python3 scripts/run_native_dpm.py 7a 7c --mic-board --ram-mb 4 --serial-console
python3 scripts/run_native_dpm.py 7a 7c --mic-board --ram-mb 8 --serial-console --reuse
```

## Console check

Start **F12 → Start VAX ROM console**, then type:

```text
D/P/L 1000 12345678
D/P/L 5000 89ABCDEF
E/P/L 1000
D/P/B 1001 AA
D/P/W 1002 BEEF
D/P/L 5000 89ABCDEF
E/P/L 1000
E/P/L 5000
```

The first examine should return `12345678`; the final two should return
`BEEFAA78` and `89ABCDEF`. With the default 2 MB selected,
`E/P/L 200000` reports `?20` and returns to the prompt; a subsequent valid
examine must still return the deposited value. The two addresses use the same cache index and different
tags, forcing the examines to read RAM. `/L` is explicit because the original
console retains the last selected data width.

## Hardware references and implementation

- [EK-MS750-TD-001, September 1980](https://bitsavers.trailing-edge.com/pdf/dec/vax/750/EK-MS750-TD-001_VAX-11_750_Memory_System_Technical_Description_198009.pdf),
  sections 2.1, 2.4 and 2.5: multiplexed address/data, byte masks, function,
  DBBZ ownership and status. Address bits 23:2 select a longword; data byte lanes
  are enabled individually. Status pins are active-low: successful completion
  drives `00`; released `11` denotes nonexistent memory. Unmapped addresses do
  not wrap onto installed RAM.
- [MP01404 memory-controller drawings, June 1982](https://bitsavers.trailing-edge.com/pdf/dec/vax/750/MP01404_750_Engineering_Drawings_Memory_Controller_198206.pdf),
  MU07 address latching/decoding and MU10 bus-clocked signals: address/mask
  latches, DBBZ and status drivers. These drawings were visually checked.
- [DC623 CMK specification](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-CMK-DC623.pdf),
  printed pp.120–121: functions are captured during ADD REG ENA and write byte
  masks depend on D-SIZE and MA. Preparation now retains the command until its
  CMI address phase and uses the previously unused D-SIZE mask. The mask decoder
  also responds to all its inputs, rather than only bus-function changes.
- [DC607 MDR specification](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-MDR-DC607.pdf),
  printed p.216: SNAPSHOT CMI L high makes the CMI input latch transparent; low
  retains its value. The upstream latch polarity was reversed. This corrects
  that polarity; it does not claim a complete transistor-level timing model.
- The retained upstream MIC E4B completion model has an asynchronous preset and
  B-clock clear, with no enabled data-clock operation. Its old macro missed a
  still-asserted preset when the dominant clear was released. Preparation fixes
  that level condition. **The later MIC18 revision F print omits this earlier
  E4 circuit**, so this is a correction to the retained functional model, not a
  claim of gate-for-gate equivalence to that later board revision. See the
  [KA750 field-maintenance prints](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf).
- MIC18 E22 pin10 is **DPM M CLK ENABLE H**, whereas E22 pin5 uses
  MIC M CLK ENA L. The upstream pin10 inversion prevented E25 from capturing a
  microtrap while memory stalled M clock. The original MIC18 drawing was
  visually checked before correcting it.
- [DC628 UTR specification](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-UTR-DC628.pdf),
  printed p.381: ENA UVCTR HI H is UTRAP **OR** PTE CHECK/PROBE, not AND.
  The wrong enable replaced the upper bits of the NXM vector with released ones.
- [DC621 MSQ specification](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-MSQ-DC621.pdf),
  printed p.254 Table2: vector bases are hex `20`, `10`, `30` for microtraps,
  service and interrupts. The upstream binary literals encoded `10`, `08`, `1C`.
  Correcting both UTR and MSQ routes the NXM trap to the original ROM at `0028`.
- Maintenance entry now visits the original ROM halt sequence (`0001`, `0C9A`)
  before `CN.TYPE.PC`, rather than bypassing its console HALT-state write.
- [MS750 controller/array configurations](https://gunkies.org/wiki/MS750_Memory_System)
  describes the later L0016/L0022 capacities.
- [MiSTer DDR usage](https://github.com/MiSTer-devel/Wiki_MiSTer/wiki/DDR-Usage):
  the core uses guest addresses within the DDR window beginning at physical
  `0x30000000`, single-beat commands, 64-bit word addresses, byte enables and
  BUSY/DOUT_READY handshakes. Read requests are issued once. Cancelled reads
  drain before another request is accepted. The DDR controller supplies physical
  DRAM refresh; the functional CMI slave holds DBBZ across variable latency.

This is the CMI bus boundary, not a reconstruction of CMC DRAM timing, ECC,
refresh-ROM sequencing, memory-controller registers or array-presence reporting.
Cold initialization writes zeros to the selected RAM; a full VAX cold boot and
operating-system boot remain separate bring-up work.

## Verification

`python -m unittest discover -s tests -p test_cmi_ram.py -v` checks bus phases,
all eight size boundaries, unmapped reads/writes without aliasing, byte lanes,
DDR backpressure, cold clearing, cancelled reads and capacity changes.

`python scripts/run_mic_protocol_regression.py` checks the MDR polarity, retained
CMK commands/masks completion latch and documented microtrap routing, and requires isolated removal of each
correction to fail its corresponding regression.

`python scripts/run_console_memory.py` executes the unchanged physical ROM
through native DPM/MIC/CCS RTL. Each mapped command must complete exactly one CMI RAM
transaction; an out-of-range command must complete none and recover to the prompt, and all executed ROM words are checked against the pinned dump.

The MiSTer fit workflow also runs `scripts/check_rom_console.py` through the
actual sampled FPGA integration, PS/2 keyboard, production CMI/DDR adapter and a
variable-latency Avalon slave model. It retains the CPU-register, Secure/Local
key and video-capture checks, and adds the RAM commands above.

## Verified build

Source `b70c9a973cc2255da8029db40b296cb7dae79cad` passed
[native CI](https://github.com/m0vse/mister-vax/actions/runs/51174801459) and
[FPGA fit/diagnostic CI](https://github.com/m0vse/mister-vax/actions/runs/51174801336).
The fitted design uses 20,841/41,910 ALMs (50%), 25,571 registers and
966,896/5,662,720 block-memory bits (17%). RAM capacity does not consume
additional FPGA block memory.

Worst analyzed setup slack is +0.657 ns, hold +0.197 ns, recovery +3.719 ns
and removal +0.549 ns. There are zero unconstrained clocks and no combinational
loops. The existing 14 input and 84 output paths remain unconstrained; physical
I/O timing is not closed. The 124 ROM/06B comparisons passed and the FPGA suite
retained 40 passes with the existing diagnostic 024 failure.

The resulting RBF is an experimental hardware-test image, with its console,
RAM, size-change and panel behavior verified in simulation. This revision has
not yet been tested on a physical MiSTer.
