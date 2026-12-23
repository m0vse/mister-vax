"""Run original RDM startup memory checks on a pinned existing 8085 RTL core."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from scripts.inspect_rdm_rom import run as inspect_rom


def run(fetch=False):
    folder = ROOT / 'reports/diagnostics/rdm-startup'
    folder.mkdir(parents=True, exist_ok=True)
    report = folder / 'execution.json'
    report.write_text(json.dumps({'status': 'incomplete'}) + '\n')
    inspect_rom(fetch)
    spec = json.loads((ROOT / 'firmware/rdm-cpu.json').read_text())
    cache = ROOT / 'downloads/rdm-cpu' / spec['commit']
    sources = []
    for name, expected in spec['files'].items():
        path = cache / name
        if not path.exists():
            if not fetch:
                raise ValueError('Missing 8085 core; rerun with --fetch')
            url = f"https://raw.githubusercontent.com/apullin/xls_8085/{spec['commit']}/{name}"
            with urlopen(Request(url, headers={'User-Agent': 'mister-vax CPU evaluation'}), timeout=45) as response:
                data = response.read(100001)
            if hashlib.sha256(data).hexdigest() != expected:
                raise ValueError('8085 download hash mismatch: ' + name)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        if hashlib.sha256(path.read_bytes()).hexdigest() != expected:
            raise ValueError('8085 cached source hash mismatch: ' + name)
        if name.endswith('.v'):
            sources.append(str(path))
    executable = folder / 'rdm_startup.vvp'
    command = ['iverilog', '-g2012', '-s', 'rdm_startup_tb', '-o', str(executable),
               str(ROOT / 'tests/ka750/rdm_startup_tb.v'), *sources]
    result = subprocess.run(command, capture_output=True, text=True, timeout=60)
    (folder / 'compile.log').write_text(result.stdout + result.stderr)
    result.check_returncode()
    cases = []
    for fault, name in enumerate(('baseline', 'rom-checksum-fault', 'ram-read-fault')):
        command = ['vvp', str(executable), '+ROM=' + str(ROOT / 'downloads/rdm/RDM.mem'),
                   f'+FAULT={fault}']
        result = subprocess.run(command, capture_output=True, text=True, timeout=480)
        (folder / (name + '.log')).write_text(result.stdout + result.stderr)
        result.check_returncode()
        rows = [line[len('RDM_STARTUP '):] for line in result.stdout.splitlines()
                if line.startswith('RDM_STARTUP ')]
        if len(rows) != 1:
            raise ValueError('Missing unique RDM startup result')
        row = json.loads(rows[0])
        if row['fault'] != fault or row['status_byte'] != ('00', 'fe', 'ff')[fault]:
            raise ValueError('Incorrect RDM startup fault result')
        cases.append({'name': name, **row})
        print(f"PASS: original RDM {name}, status {row['status_byte']}, {row['cycles']} RTL cycles", flush=True)
    result = {'status': 'pass', 'cpu': spec, 'cases': cases,
              'stop_pc': '00a2', 'rom_modified_in_baseline': False,
              'scope': 'Original ROM initial RAM, additive ROM checksum and patterned RAM tests on 8085 RTL with behavioral memory. Stops before peripheral initialization.',
              'uart_execution': False, 'interrupt_verification': False,
              'rdm_prompt': False, 'tu58_boot': False, 'dpm_execution': False}
    report.write_text(json.dumps(result, indent=2) + '\n')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fetch', action='store_true')
    run(parser.parse_args().fetch)
