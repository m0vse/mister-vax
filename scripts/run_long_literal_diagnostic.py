"""Original TU58 test 007 executing its four micro-words on actual DPM RTL."""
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
from tools.microcode.execute import LongLiteralDiagnostic, DiagnosticFailure
from tools.microcode.rdm import RtlRdm


def run(folder, faults=True):
    folder.mkdir(parents=True, exist_ok=True)
    report = folder/'execution.json'
    report.write_text(json.dumps({'status': 'incomplete'})+'\n')
    executable, rtl = compile_clock_bridge(folder)
    version, overlay = original_test(7)
    mapping, offset = monitor_bit_map(original_file('ECKAA.EXE'))
    with RtlRdm(executable, folder/'rtl.log', cwd=rtl) as hardware:
        result = LongLiteralDiagnostic(overlay, hardware, mapping).run()
        micro_trace = hardware.microinstruction_trace()
        if [row['address'] for row in micro_trace] != [0x1800,0x1801,0x1802,0x1803]:
            raise RuntimeError('Unexpected actual DPM microinstruction sequence')
        result.update(microinstruction_trace=micro_trace, module_version=version, dpm_instantiated='ka750_dpm',
                      monitor_map_offset=offset, full_cpu_initialization=False,
                      transactions=hardware.transactions, final_observation=hardware.exchange(14))
    if len(result['comparisons']) != 2 or len(result['dcs_loads']) != 1:
        raise RuntimeError('Original long-literal diagnostic did not finish both comparisons')
    result['fault_checks'] = []
    cases = [{'kind': 'wbus-stuck', 'bit': bit, 'value': bit % 2} for bit in range(32)]
    cases += [{'kind': 'capture-disabled'}]
    for number, case in enumerate(cases if faults else []):
        with RtlRdm(executable, folder/'fault-latest.log', cwd=rtl) as hardware:
            if case['kind'] == 'wbus-stuck':
                hardware.command(15, case['bit'], case['value'])
            else:
                hardware.command(4, 11)
            diagnostic = LongLiteralDiagnostic(overlay, hardware, mapping)
            try:
                diagnostic.run()
            except DiagnosticFailure:
                if diagnostic.pending_failure is None:
                    raise RuntimeError('Fault failed without a tape comparison')
                result['fault_checks'].append({**case, 'detected': diagnostic.pending_failure})
            else:
                raise RuntimeError('Undetected long-literal fault: '+str(case))
    report.write_text(json.dumps(result, indent=2)+'\n')
    print(f"PASS: original {version} test 007 against ka750_dpm; "
          f"{result['instructions']} instructions, four executed micro-words, "
          f"2 comparisons, {len(result['fault_checks'])} detected faults")
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--no-faults', action='store_true')
    args = parser.parse_args()
    run(ROOT/'reports/diagnostics/long-literal', faults=not args.no_faults)
