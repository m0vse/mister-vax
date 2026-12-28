#!/bin/sh
# Run from project root with Quartus on PATH. No DEC firmware is used.
set -eu
case "${1:-engine}" in
    engine|system) export DESIGN="${1:-engine}" ;;
    *) echo "usage: sh bench/fit.sh [engine|system]" >&2; exit 2 ;;
esac
mkdir -p "build/$DESIGN-fit"
python3 -B tools/machine.py vax-11-750 >"build/$DESIGN-fit/ka750.sources"
python3 - <<'PY'
import os
import re
from pathlib import Path

design = os.environ['DESIGN']
root = Path('build/{}-fit'.format(design))
# Keep the clock on a physical pin and virtualize only top-level data.
sources = (root / 'ka750.sources').read_text().splitlines()
top_path = next(Path(p) for p in sources if Path(p).stem == 'ka750_' + design)
top = top_path.read_text().split(');', 1)[0]
with (root / 'ports.tcl').open('w') as f:
    for line in top.splitlines():
        port = re.match(r'\s*(?:input|output) (?:wire|reg) (?:\[[^\]]+\] )?(.+)', line)
        if port:
            for name in port.group(1).rstrip(',').split(', '):
                if name != 'clk':
                    print('set_instance_assignment -name VIRTUAL_PIN ON -to ' + name, file=f)
PY
python3 -B tools/dense_store.py "build/$DESIGN-fit/dense.hex"
cd "build/$DESIGN-fit"
cat >engine.qpf <<'QPF'
PROJECT_REVISION = "engine"
QPF
cat >engine.qsf <<'QSF'
set_global_assignment -name FAMILY "Cyclone V"
set_global_assignment -name DEVICE 5CSEBA6U23I7
set_global_assignment -name NUM_PARALLEL_PROCESSORS 8
set_global_assignment -name SDC_FILE engine.sdc
set_global_assignment -name VERILOG_MACRO "KA750_IMAGE=\"dense.hex\""
QSF
echo "set_global_assignment -name TOP_LEVEL_ENTITY ka750_$DESIGN" >>engine.qsf
cat ports.tcl >>engine.qsf
while IFS= read -r src; do
    echo "set_global_assignment -name SYSTEMVERILOG_FILE ../../$src" >>engine.qsf
done < ka750.sources
echo 'create_clock -name clk -period 20.000 [get_ports clk]' >engine.sdc
quartus_map engine
quartus_fit engine
quartus_sta engine
cat engine.fit.summary
