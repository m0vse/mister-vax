"""Run preserved ECKAB test 003 against Icarus RDM WBUS RTL, with fault checks."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools.microcode.diagnostics import read_module
from tools.microcode.execute import DiagnosticFailure, WbusDiagnostic
from tools.microcode.media import rt11_files, sha256
from tools.microcode.rdm import RtlRdm


def compile_bridge(folder):
    executable = folder/'rdm_bridge.vvp'
    command = ['iverilog', '-g2012', '-s', 'rdm_bridge_tb', '-o', str(executable),
               str(ROOT/'tests/ka750/rdm_bridge_tb.v'),
               str(ROOT/'models/ka750/rdm/wbus_registers.v')]
    result = subprocess.run(command, capture_output=True, text=True, timeout=30)
    (folder/'compile.log').write_text(result.stdout+result.stderr)
    result.check_returncode()
    return executable


def original_file(name):
    entry = next(e for e in json.loads((ROOT/'firmware/media.json').read_text())
                 if e['id'] == 'BE-S029O-DE')
    tape = (ROOT/'downloads/tu58/BE-S029O-DE.TAP').read_bytes()
    if sha256(tape) != entry['sha256']:
        raise ValueError('Original DPM tape hash mismatch')
    return next(b for b, meta in rt11_files(tape) if meta['name'] == name)


def original_test(number=3):
    version, overlays = read_module(original_file('ECKAB.EXE'))
    return version, overlays[number-1]


def run(folder, faults=True):
    folder.mkdir(parents=True, exist_ok=True)
    report_path = folder/'execution.json'
    # Remove stale success before any compile, media, or simulation operation.
    report_path.write_text(json.dumps({'status': 'incomplete'})+'\n')
    executable = compile_bridge(folder)
    version, overlay = original_test()
    with RtlRdm(executable, folder/'rtl.log') as hardware:
        result = WbusDiagnostic(overlay, hardware).run()
        result.update(module_version=version, schematic_verification='partial: DPM bus boundary only',
                      dpm_execution=False, full_cpu_initialization=False,
                      transactions=hardware.transactions)
    if len(result['comparisons']) != 6:
        raise RuntimeError('Original WBUS test did not perform all six comparisons')
    result['fault_checks'] = []
    if faults:
        # Every wire must be observed both high and low. Run the actual tape
        # interpreter again for each injected stuck-at fault on the RTL bus.
        for polarity in ('low', 'high'):
            for bit in range(32):
                with RtlRdm(executable, folder/'fault-latest.log') as hardware:
                    hardware.command(4, 1 << bit if polarity == 'low' else 0,
                                     1 << bit if polarity == 'high' else 0)
                    diagnostic = WbusDiagnostic(overlay, hardware)
                    try:
                        diagnostic.run()
                    except DiagnosticFailure:
                        if not diagnostic.pending_failure:
                            raise RuntimeError('Fault failed for a reason other than comparison')
                        result['fault_checks'].append({'bit': bit, 'stuck': polarity,
                                                        'detected': diagnostic.pending_failure})
                    else:
                        raise RuntimeError(f'Undetected WBUS stuck-{polarity} bit {bit}')
    report_path.write_text(json.dumps(result, indent=2)+'\n')
    print(f"PASS: original {version} test 003, {result['instructions']} instructions, "
          f"6 RTL comparisons, {len(result['fault_checks'])} detected stuck-bit faults")
    print('Scope: RDM WBUS functional RTL; full RDM schematic timing and DPM execution unverified.')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--no-faults', action='store_true')
    args = parser.parse_args()
    run(ROOT/'reports/diagnostics/wbus', faults=not args.no_faults)
