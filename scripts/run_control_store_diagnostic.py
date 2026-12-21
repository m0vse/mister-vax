"""Run original TU58 Control Store Bus Integrity test 006 on actual DPM RTL."""
import argparse
import json
from pathlib import Path
import sys
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT/'scripts'))
from run_clock_diagnostic import compile_clock_bridge, original_test
from run_wbus_diagnostic import original_file
from tools.microcode.dcs import monitor_bit_map
from tools.microcode.execute import ControlStoreDiagnostic, DiagnosticFailure
from tools.microcode.rdm import RtlRdm


def run(folder, faults=True):
    folder.mkdir(parents=True, exist_ok=True)
    report = folder/'execution.json'
    report.write_text(json.dumps({'status': 'incomplete'})+'\n')
    executable, rtl = compile_clock_bridge(folder)
    mapping, offset = monitor_bit_map(original_file('ECKAA.EXE'))
    version, overlay = original_test(6)
    with RtlRdm(executable, folder/'rtl.log', cwd=rtl) as hardware:
        result = ControlStoreDiagnostic(overlay, hardware, mapping).run()
        result.update(module_version=version, dpm_instantiated='ka750_dpm',
                      monitor_map_offset=offset, full_cpu_initialization=False,
                      transactions=hardware.transactions)
    if len(result['comparisons']) != 15 or len(result['dcs_loads']) != 15:
        raise RuntimeError('Test 006 did not complete all five subtests/eleven final patterns')
    result['fault_checks'] = []
    cases = []
    if faults:
        cases = [{'kind': 'stuck', 'bits': [bit], 'value': value}
                 for value in (0, 1) for bit in range(80)]
        cases += [{'kind': kind, 'bits': list(bits), 'value': 0}
                  for kind in ('tied-low', 'stuck')
                  for bits in ((0, 1), (34, 35), (0, 34))]
    for number, case in enumerate(cases):
        with RtlRdm(executable, folder/'fault-latest.log', cwd=rtl) as hardware:
            if case['kind'] == 'stuck':
                for bit in case['bits']:
                    hardware.command(9, bit, case['value'])
            else:
                hardware.command(11, *case['bits'])
            diagnostic = ControlStoreDiagnostic(overlay, hardware, mapping)
            try:
                diagnostic.run()
            except DiagnosticFailure:
                if not diagnostic.pending_failure:
                    raise RuntimeError('Fault failed without an isolated tape comparison: '+str(case))
                result['fault_checks'].append({**case, 'detected': diagnostic.pending_failure,
                                               'instructions': len(diagnostic.trace)})
            else:
                raise RuntimeError('Undetected control-store bus fault: '+str(case))
        if (number+1) % 40 == 0:
            print(f'Test 006: {number+1}/{len(cases)} faults detected', flush=True)
    report.write_text(json.dumps(result, indent=2)+'\n')
    print(f"PASS: original {version} test 006 against ka750_dpm; "
          f"{result['instructions']} instructions, 15 comparisons, "
          f"{len(result['fault_checks'])} detected faults")
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--no-faults', action='store_true')
    args = parser.parse_args()
    run(ROOT/'reports/diagnostics/control-store', faults=not args.no_faults)
