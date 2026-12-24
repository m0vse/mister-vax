#!/bin/sh
# Run from project root with Quartus on PATH. No DEC firmware is used.
set -eu
mkdir -p build/engine-fit
python3 - <<'PY'
import hashlib
import re
from pathlib import Path

root = Path('build/engine-fit')
with (root / 'dense.hex').open('w') as f:
    for address in range(6144):
        # Exercise the complete memory shape with distinct data at every
        # address. These words are not intended for execution.
        print(hashlib.sha256(('KA750-%d' % address).encode()).hexdigest()[:20], file=f)
# Keep the clock on a physical pin and virtualize only top-level data.
top = Path('rtl/ka750/ka750_engine.v').read_text().split(');', 1)[0]
with (root / 'ports.tcl').open('w') as f:
    for line in top.splitlines():
        port = re.match(r'\s*(?:input|output) (?:wire|reg) (?:\[[^\]]+\] )?(.+)', line)
        if port:
            for name in port.group(1).rstrip(',').split(', '):
                if name != 'clk':
                    print('set_instance_assignment -name VIRTUAL_PIN ON -to ' + name, file=f)
PY
python3 tools/split_store.py build/engine-fit/dense.hex
cd build/engine-fit
cat >engine.qpf <<'QPF'
PROJECT_REVISION = "engine"
QPF
cat >engine.qsf <<'QSF'
set_global_assignment -name FAMILY "Cyclone V"
set_global_assignment -name DEVICE 5CSEBA6U23I7
set_global_assignment -name TOP_LEVEL_ENTITY ka750_engine
set_global_assignment -name NUM_PARALLEL_PROCESSORS 8
set_global_assignment -name SDC_FILE engine.sdc
set_global_assignment -name VERILOG_MACRO "KA750_IMAGE=\"dense.hex\""
QSF
cat ports.tcl >>engine.qsf
for src in ../../rtl/ka750/*.v; do
    echo "set_global_assignment -name SYSTEMVERILOG_FILE $src" >>engine.qsf
done
echo 'create_clock -name clk -period 20.000 [get_ports clk]' >engine.sdc
quartus_map engine
quartus_fit engine
quartus_sta engine
cat engine.fit.summary
