# MiSTer instruction diagnostics · 28 December 2026

[dd4d675](https://github.com/m0vse/mister-vax/commit/dd4d675) on the DE10-Nano, Max, 8 MiB, Local, Halt, selector A, FP750 installed. No disks attached. Each test started from a fresh FPGA load. The text captures include the serial output from reload to the observed result, with control bytes escaped, line endings normalized and trailing spaces trimmed.

| Run | Observed result |
| --- | --- |
| [Tape 7 direct](tape7-direct.txt) | EVKAA 7.2 printed pass 1 and 19 completion messages. Capture stopped while repeating. |
| [Tape 6 early swap](tape6-early-swap.txt) | Swapping to tape 7 after 30 seconds interrupted boot. The console returned at 00000039 before EVKAB could run. |
| [Tape 7 EVKAB](tape7-evkab.txt) | Basic instructions 3.0 reported 149 expected T-bit traps, starting with BRB, 14 PSL errors and two unexpected MOVQ overflow traps. Stopped at 0011CBFF, IR 02, microaddress 0232. |
| [Tape 8 EVKAC](tape8-evkac.txt) | Floating point 5.0 disabled the accelerator, missed the MOVF T-bit trap and stopped at 0011CC01, IR 50, microaddress 0F22. |
| [Tape 8 EVKAD](tape8-evkad.txt) | Compatibility mode 2.0 reported a breakpoint through SCB 2C at 0000260A, PSL 83C00000 and returned to DS>. |
| [Tape 8 EVKAE](tape8-evkae.txt) | Privileged architecture 2.0 stopped at 000064F0, IR 17, microaddress 0722. |
| [Tape 8 EVKAM](tape8-evkam.txt) | User memory 2.0 returned to DS> after a machine check with NXM, VA 00034358, user return PC 0000432B. |

The supervisor runs used tape 6 and a delayed second MGL mount on slot 0.
DIRECTORY verified the new cartridge before ATTACH, SELECT and RUN.
EVKAB, EVKAC, EVKAD and EVKAE report disabling accelerator type 1.
The failures do not establish an accelerator defect. No VMS session was
started during these tests.

Quartus 17.0.2 used 27,684 of 41,910 ALMs. Worst slack was +0.215 ns
with zero unconstrained clocks. RBF SHA-256
`4ba14b24157029c4a1086186b24f8ebbb32ab47b0555205e0026d61f999eb03d`.
Run `shasum -a 256 -c SHA256SUMS` in this directory to check the captures.

### Boot C after diagnostics

Same dd4d675 FPGA image, 8 MiB, Max, CON03, both MSCP disks
and the Massbus disk detached. The following runs isolate the bootstrap
before any VMS disk access.

* [Automatic boot](cold-max8.txt) stopped in the reconstructed
  readback mismatch loop at 1435.
* [Console](cold-inspect.txt) read back two patterns at FFFC.
* [Clearing low memory](cold-clear.txt) with MOVC5 and a final longword
  deposit allowed B to reach PCS loading.
* [Restoring the earlier FFFC data](cold-dirty2.txt) still allowed B
  to reach PCS loading.
* [Automatic boot repeated](cold-recovered.txt) reached PCS loading.

The retained array state matters. These captures do not identify a
particular bad check bit or prove a VMS login. They precede the RTL
power-up initialisation change.
