# Machine profiles

`profiles/<model>.json` selects a source tree, overlay and board hierarchy. `scripts/build.py --model ka750` is the first supported profile. New machines should get independent RTL, microcode/ROM manifests, test expectations and platform wiring. Shared logic should be factored only after its equivalence between machines is established.

| Target | Status |
| --- | --- |
| KA750 / VAX-11/750 | Experimental board elaboration and component tests |
| KA820 / VAX 8200 | Planned investigation; no RTL or build profile yet |
| Other VAX machines | No support claimed |

The current KA750 implementation will remain the active development target. An
[independent KA750 replacement roadmap](ka750-independent-rtl.md) describes how
to migrate the CPU RTL while retaining the project's diagnostic and MiSTer
infrastructure.

## Additional implementation supplied by the user

https://github.com/glennswest/vax is a VHDL VAX-11/780-labelled project aimed at Xilinx hardware, DDR4/DDR5 and PCIe. It was inspected separately; it is not the DEC COMET datapath and cannot supply a drop-in 11/750 gate-array or microcode implementation. Its README lists operand fetching, CALLS/CALLG/RET, exception handling and boot ROM as unfinished priorities. Its RTL also contains TODOs for exception/interrupt handling and indexed addressing. Its claim of OpenVMS capability has not been verified here.

It could be considered as a distinct future implementation profile, but it is not integrated, built or counted as hardware support by this repository. We should distinguish a new implementation of the VAX ISA from recreation of a specific DEC microarchitecture.
