# MiSTer VAX-11/750 hardware investigation

Recreate the original KA750/COMET hardware in FPGA logic, using the original microcode. Initial target: DE10-Nano / MiSTer.

This is an investigation and build harness, not a working VAX core. Upstream sources are pinned Git submodules and have not been modified.

```sh
git clone --recurse-submodules <this-repository>
python3 scripts/audit.py
# Linux, with Icarus Verilog installed:
bash scripts/elaborate.sh
```

CI runs a static ROM/source audit and attempts board-level elaboration. Logs are uploaded even on failure. A green audit means the inventory ran, not that ROMs are complete. Elaboration is not simulation or synthesis. No bitstream is produced yet.

See [initial findings](docs/feasibility.md). Upstream licensing and redistribution permissions must be established before publishing derived RTL or firmware artifacts; this repository references upstream commits rather than relicensing their contents.
