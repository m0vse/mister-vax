# Independent KA750 RTL roadmap

The long-term goal is an independently authored, synthesizable implementation
of the original VAX-11/750 COMET hardware for MiSTer. Development can continue
with the existing pinned Comet-RTL model while the replacement is prepared.
The independent core should retain the KA750 microinstruction format and
execute the original processor firmware and diagnostics.

## Sources and provenance

Use the [original DEC source index](sources.md) as the engineering reference.
The gate-array reference manual, CPU technical description and revision-matched
field maintenance prints describe the required logic. Record the drawing,
manual section or independently measured behaviour supporting each new module.
Implement the replacement from those specifications with newly authored HDL.
The [local reference library](ka750-reference-library.md) preserves these
documents, diagnostic listings and component datasheets for future development.

The recovered original DEC control-store dump is a distinct artifact from
Comet-RTL. Its existing [ROM manifest](../firmware/ka750-rom.json) identifies
the source, revision evidence and hashes. Retain it as a firmware input and
validation fixture, alongside the original diagnostic media, for which we
have access. Preserve raw dumps and record any transformation separately.
Redistribution permissions for DEC firmware and diagnostic media require
their own assessment before bundling; the new HDL should support separately
supplied firmware images.

Reuse project-authored infrastructure after reviewing its dependencies and
provenance, including overlays, tools, tests and the MiSTer integration. For
an independent HDL release, review the source and synthesis inputs for any
remaining Comet-RTL-derived material. Record discrepancies between the current
model and DEC references as engineering findings.

## Development order

| Stage | Work | Acceptance criterion |
| --- | --- | --- |
| 1. Preparation | Inventory board interfaces, microinstruction fields, hardware revisions and existing diagnostics. Specify a separate build profile, provisionally `ka750-independent`. | Every major CPU component has a source reference, interface specification and verification plan. |
| 2. Control store | Implement the original 80-bit microinstruction store, sequencing interface, parity and writable patch storage. | Verified ROM reads, patch behaviour and control-store integrity diagnostics. |
| 3. Datapath | Implement scratchpad, ALU, shifter, condition codes, buses, instruction decoding and microsequencing from DEC documentation. | Relevant component tests and the original DPM diagnostics pass, including single-step and literal operations. |
| 4. Memory interconnect | Implement translation, protection, cache, memory requests and traps. | Original MIC diagnostics and tests for read/write, translation and fault behaviour. |
| 5. System integration | Integrate UBI, CMI RAM, interrupt and timer logic, console and required memory/storage peripherals. | Original ROM initialization, console register and RAM commands, native programs and an operating system boot. |
| 6. FPGA validation | Integrate the independent profile with MiSTer and validate timing on the DE10-Nano. | Quartus fit, timing checks and physical hardware diagnostics. |

Modules may be developed and verified individually against documented hardware
interfaces before integrating the complete independent core. Publicly documented
interfaces and original hardware tests provide the common contract between the
two implementations.

## Migration and release

- Continue fixing and testing the current KA750 profile, and record newly
  established DEC hardware behaviour with source citations and reproducible tests.
- Capture the current profile's supported diagnostic cases and known failures
  as a baseline when independent development begins. Preserve the original
  expected diagnostic comparisons.
- Validate the independent profile against the baseline and DEC references,
  expanding coverage to full self-test and native instruction execution.
- Review independently written RTL, ROM inputs, peripheral IP and packaging
  dependencies before publishing the replacement under a chosen licence.
- Promote the independent profile to the default when it meets or exceeds the
  current profile's verified functionality and passes integration and FPGA
  checks. Retire the upstream dependency from the replacement build.

The current priority remains completing the working KA750 system. The
independent core is a planned follow-on project, with development and release
timing determined by diagnostic coverage and available engineering resources.
