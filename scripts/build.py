"""Compile every selected board and publish full diagnostics, without running it."""
import argparse
import json
import subprocess
from pathlib import Path
from prepare import ROOT, prepare

parser = argparse.ArgumentParser()
parser.add_argument('--model', choices=[p.stem for p in (ROOT/'profiles').glob('*.json')], default='ka750')
args = parser.parse_args()
rtl, config = prepare(args.model)
for issue in config['experimental']:
    print('EXPERIMENTAL: ' + issue)
reports = ROOT / 'reports' / args.model
reports.mkdir(parents=True, exist_ok=True)
results = {}
for board, top in config['boards'].items():
    sources = sorted((rtl/'src'/board).rglob('*.v')) + sorted((rtl/'src/logic_ic').glob('*.v'))
    cmd = ['iverilog', '-g2012', '-Wall', '-I', 'inc', '-s', top, '-o', str(reports/(board+'.vvp'))]
    cmd += [str(p.relative_to(rtl)) for p in sources]
    run = subprocess.run(cmd, cwd=rtl, capture_output=True, text=True)
    (reports/(board+'.log')).write_text(run.stdout + run.stderr)
    results[board] = {'top': top, 'exit_code': run.returncode,
                      'warning_lines': run.stderr.count('warning:'), 'command': cmd}
    print(f'{args.model}/{board}: ' + ('PASS' if run.returncode == 0 else 'FAIL'))
    if run.returncode:
        print(run.stderr[:6000])
(reports/'build.json').write_text(json.dumps({'scope':'Elaboration only; no ROM load, self-test, synthesis or fit',
    'experimental':config['experimental'], 'boards':results}, indent=2)+'\n')
raise SystemExit(int(any(r['exit_code'] for r in results.values())))
