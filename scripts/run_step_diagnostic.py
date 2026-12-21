"""Original TU58 test 005 on KA750 DPM, with measured tick/step pulse counts."""
import argparse
import json
from pathlib import Path
import sys
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT/'scripts'))
from run_clock_diagnostic import compile_clock_bridge, original_test
from tools.microcode.execute import CpuStepDiagnostic, DiagnosticFailure, PulseCountFailure
from tools.microcode.rdm import RtlRdm


def run(folder, faults=True):
    folder.mkdir(parents=True, exist_ok=True)
    report = folder/'execution.json'
    report.write_text(json.dumps({'status': 'incomplete'})+'\n')
    executable, rtl = compile_clock_bridge(folder)
    version, overlay = original_test(5)
    with RtlRdm(executable, folder/'rtl.log', cwd=rtl) as hardware:
        result = CpuStepDiagnostic(overlay, hardware).run()
        result.update(module_version=version, dpm_instantiated='ka750_dpm',
                      full_cpu_initialization=False, transactions=hardware.transactions)
    if len(result['comparisons']) != 3:
        raise RuntimeError('Step diagnostic did not complete all three tape comparisons')
    result['fault_checks'] = []
    if faults:
        for code, name in [(6, 'Single-tick command lost'), (7, 'Single-step command lost'),
                           (8, 'CS address bit0 stuck low'), (9, 'CSTRP M CLOCK disconnected'),
                           (10, 'Single tick becomes RUN')]:
            with RtlRdm(executable, folder/f'fault-{code}.log', cwd=rtl) as hardware:
                hardware.command(4, code)
                diagnostic = CpuStepDiagnostic(overlay, hardware)
                try:
                    diagnostic.run()
                except PulseCountFailure as error:
                    result['fault_checks'].append({'name': name, 'detector': 'pulse-count',
                                                   'detected': error.observation})
                except DiagnosticFailure:
                    if diagnostic.pending_failure is None:
                        raise RuntimeError('Fault failed without a diagnostic comparison')
                    result['fault_checks'].append({'name': name, 'detector': 'tape-comparison',
                                                   'detected': diagnostic.pending_failure})
                else:
                    raise RuntimeError('Undetected step fault: '+name)
    report.write_text(json.dumps(result, indent=2)+'\n')
    print(f"PASS: original {version} test 005 against ka750_dpm; "
          f"{result['instructions']} instructions, 3 tape comparisons, "
          f"two single ticks + one single step, {len(result['fault_checks'])} detected faults")
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--no-faults', action='store_true')
    args = parser.parse_args()
    run(ROOT/'reports/diagnostics/step', faults=not args.no_faults)
