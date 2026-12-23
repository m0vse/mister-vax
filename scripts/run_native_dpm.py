"""Run a bounded original MIC command through the prepared MiSTer RTL.

A returned MIC prompt completes the observation, not necessarily the test.
Firmware errors and incomplete spans are reported as failures.
"""
import argparse
import json
from pathlib import Path
import re
import subprocess
import tempfile
import hashlib
from build_mister import ROOT, PROJECT
from tools.microcode.media import rt11_files, sha256


def compile_monitor(output):
    inputs = json.loads((ROOT/'reports/mister/inputs.json').read_text())
    sources = [str(PROJECT/p) for p in inputs['source_files']]
    command = ['verilator', '--binary', '--timing', '-Wno-fatal',
               '--top-module', 'mister_rdm_tb', '--Mdir', str(output), '-j', '2',
               '-DKA750_ROM', '-I'+str(PROJECT/'vax/inc'), '-I'+str(PROJECT),
               '-I'+str(ROOT/'tests/ka750'), str(ROOT/'tests/ka750/mister_rdm_tb.sv')]+sources
    output.mkdir(parents=True, exist_ok=True)
    with (output/'compile.log').open('w') as log:
        subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, cwd=ROOT,
                       timeout=600, check=True)
    return output/'Vmister_rdm_tb'


def run_span(executable, start, end, folder, trace=False, timeout=3600):
    folder.mkdir(parents=True, exist_ok=True)
    log_path = folder/'execution.log'
    for directory in ('rdm', 'rom', 'diagnostics', 'panel'):
        target = folder/directory
        if not target.exists():
            target.symlink_to(PROJECT/directory, target_is_directory=True)
    command = [str(executable), f'+MIC_START={start:X}', f'+MIC_END={end:X}',
               '+CYCLE_LIMIT=500000000', '+MIC_NO_VIDEO']
    if trace:
        command.append('+MIC_TRACE')
    with log_path.open('w') as log:
        try:
            result = subprocess.run(command, cwd=folder, stdout=log,
                                    stderr=subprocess.STDOUT, timeout=timeout)
            returncode = result.returncode
        except subprocess.TimeoutExpired:
            returncode = -1
    log = log_path.read_text(errors='replace')
    transcript = bytes(int(byte, 16) for byte in re.findall(r'^TERM ([0-9a-fA-F]{2})$', log, re.M))
    (folder/'terminal.txt').write_bytes(transcript)
    # MIC prints test numbers as comma-separated hexadecimal tokens. The
    # diagnostic banner precedes these, so exclude command echoes and versions.
    banner = re.search(rb'DPM\(L0002\)-V[0-9.]+\r\n', transcript)
    body = transcript[banner.end():] if banner else b''
    tokens = [int(t, 16) for t in re.findall(rb'(?<![0-9A-F])([0-9A-F]{2,3}),', body)]
    loaded_path = folder/'rdm-loaded.mem'
    loaded = bytes.fromhex(loaded_path.read_text()) if loaded_path.exists() else b''
    expected = next(data for data, meta in rt11_files((ROOT/'downloads/tu58/BE-S029O-DE.TAP').read_bytes())
                    if meta['name']=='ECKAA.EXE')
    firmware_verified = loaded == expected
    passed = (firmware_verified and returncode == 0 and 'MIC RANGE' in log and banner is not None
              and transcript.endswith(b'MIC>') and b'?' not in body
              and b'UNEXPECTED CLOCK' not in body and tokens == list(range(start, end+1)))
    report = {'start': f'{start:03X}', 'end': f'{end:03X}', 'passed': passed,
              'returncode': returncode, 'firmware_verified': firmware_verified, 'loaded_sha256': sha256(loaded), 'printed_tests': [f'{t:03X}' for t in tokens],
              'terminal': transcript.decode('ascii', errors='replace')}
    for directory in ('rdm','rom','diagnostics','panel'):
        (folder/directory).unlink()
    (folder/'execution.json').write_text(json.dumps(report, indent=2)+'\n')
    print(json.dumps(report, indent=2), flush=True)
    return passed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('start', type=lambda value: int(value, 16))
    parser.add_argument('end', nargs='?', type=lambda value: int(value, 16))
    parser.add_argument('--trace', action='store_true')
    parser.add_argument('--reuse', action='store_true')
    parser.add_argument('--timeout', type=int, default=3600)
    args = parser.parse_args()
    end = args.end or args.start
    if not 1 <= args.start <= end <= 0xe8:
        parser.error('Span must be within 001–0E8')
    folder = ROOT/'reports/mister/native-dpm'
    output = Path(tempfile.gettempdir())/('mister-native-dpm-'+hashlib.sha256(str(ROOT).encode()).hexdigest()[:12])
    exe = output/'Vmister_rdm_tb' if args.reuse else compile_monitor(output)
    if not run_span(exe, args.start, end, folder/f'{args.start:03x}-{end:03x}',
                    trace=args.trace, timeout=args.timeout):
        raise SystemExit(1)


if __name__ == '__main__':
    main()
