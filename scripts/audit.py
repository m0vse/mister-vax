"""Inventory upstream inputs; this does not validate hardware correctness."""
import json
import re
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parents[1]
rtl = root / 'comet-rtl'
files = sorted((rtl / 'src').rglob('*.v'))
refs = []
for source in files:
    for name in re.findall(r'"(rom/[^"\n]+)"', source.read_text()):
        refs.append({'source': str(source.relative_to(root)), 'path': name,
                     'present': (rtl / name).is_file()})
report = {
    'scope': 'Static inventory only; no self-test, synthesis or fit claimed',
    'revisions': {p: subprocess.check_output(['git', '-C', str(root / p), 'rev-parse', 'HEAD'], text=True).strip()
                  for p in ['comet-rtl', 'comet-microcode']},
    'verilog_files': len(files),
    'rom_references': refs,
    'missing_roms': sorted({x['path'] for x in refs if not x['present']}),
    'microcode_sources': sorted(p.name for p in (root / 'comet-microcode').glob('*.MIC')),
    'tools': {name: __import__('shutil').which(name) for name in ['iverilog', 'verilator', 'yosys', 'quartus_sh']},
}
output = root / 'reports'
output.mkdir(exist_ok=True)
(output / 'audit.json').write_text(json.dumps(report, indent=2) + '\n')
print(json.dumps(report, indent=2))
