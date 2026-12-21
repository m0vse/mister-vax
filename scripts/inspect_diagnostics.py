"""Validate original DPM overlays and emit a CI catalog; no hardware pass claim."""
import json
from pathlib import Path
import sys
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools.microcode.diagnostics import read_module
from tools.microcode.media import sha256

source = ROOT/'reports/firmware/BE-S029O-DE/ECKAB.EXE'
data = source.read_bytes()
version, overlays = read_module(data)
rows = []
for overlay in overlays:
    rows.append({'number': overlay.number, 'title': overlay.title,
                 'file_offset': overlay.offset, 'records': overlay.records,
                 'instruction_offset': overlay.stream_offset,
                 'rtemp_longwords': len(overlay.rtemp)//4,
                 'cache_longwords': len(overlay.cache)//4,
                 'dcs_words': len(overlay.dcs)//11,
                 'entry': overlay.instruction()})
# Decode just the verified straight-line prefix of the initial execution target.
# Following arbitrary bytes linearly is invalid: SKIP branches over inline data.
wb = overlays[2]
require_title = 'Wbus Data Integrity'
if wb.title != require_title:
    raise ValueError('Unexpected selected diagnostic')
pc = wb.stream_offset
prefix = []
for expected in ['NEW_TEST', 'INIT_THE_WORLD', 'BEGIN_LOOP', 'PATTERN_GEN',
                 'ERROR_LOOP', 'LOAD_REG', 'LOAD_REG', 'LOAD_REG', 'LOAD_REG',
                 'LOAD_REG', 'COMPARE_REG', 'IF_ERROR', 'END_LOOP', 'SKIP']:
    instruction = wb.instruction(pc)
    if instruction['name'] != expected:
        raise ValueError('Unexpected WBUS diagnostic instruction sequence')
    prefix.append(instruction)
    pc = instruction['next_pc']
report = {'module': 'ECKAB', 'version': version, 'sha256': sha256(data),
          'overlay_count': len(rows), 'overlays': rows,
          'execution': {'status': 'not-run', 'hardware_pass': False,
                        'target_test': wb.number, 'target_title': wb.title,
                        'decoded_prefix': prefix,
                        'execution_command': 'python scripts/run_wbus_diagnostic.py'}}
out = ROOT/'reports/firmware/dpm-diagnostics.json'
out.write_text(json.dumps(report, indent=2)+'\n')
print(f'Validated {len(rows)} {version} DPM overlays; decoded WBUS entry sequence.')
print('Catalog only; execute RTL diagnostics with scripts/run_*_diagnostic.py.')
