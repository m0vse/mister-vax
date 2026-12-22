"""Run original 06B on connected DPM/MIC RTL, including real-path negative checks."""
import argparse
import csv
import json
from pathlib import Path
import sys
ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT), str(ROOT/'scripts')]
from run_clock_diagnostic import compile_clock_bridge
from run_wbus_diagnostic import original_file, original_test
from tools.microcode.dcs import monitor_bit_map
from tools.microcode.execute import DiagnosticFailure
from tools.microcode.prefetch import PrefetchDiagnostic
from tools.microcode.rdm import RtlRdm


def request_overlaps(path):
    # Compare the pre-edge completion with the address-enable after settling.
    # Observation only: these rows never control simulation execution.
    with path.open() as stream:
        rows = list(csv.DictReader(stream))
    overlaps = []
    for before, after in zip(rows[::2], rows[1::2]):
        if (before['settled'], after['settled']) != ('0','1'):
            raise RuntimeError('Malformed MIC protocol trace')
        if before['clock_l']=='1' and before['cmk_are']=='0' and after['cmk_are']=='1' and before['status_valid_l']=='0':
            overlaps.append({'before':before, 'after':after})
    if not rows or len(rows)%2:
        raise RuntimeError('Incomplete MIC protocol trace')
    return overlaps


def run(folder, faults=True):
    folder.mkdir(parents=True, exist_ok=True)
    report_path = folder/'execution.json'
    report_path.write_text('{"status":"incomplete"}\n')
    executable, rtl = compile_clock_bridge(folder)
    fault_build = folder/'no-request-guard'
    if faults:
        fault_build.mkdir(exist_ok=True)
        unguarded, rtl = compile_clock_bridge(fault_build, request_guard=False)
    version, overlay = original_test(0x6b)
    monitor = original_file('ECKAA.EXE')
    mapping, _ = monitor_bit_map(monitor)
    with RtlRdm(executable, folder/'rtl.log', cwd=rtl,
                simulator_args=['+mic_protocol_csv='+str(folder/'protocol.csv')]) as hardware:
        result = PrefetchDiagnostic(overlay, hardware, mapping, monitor).run()
        result.update(module_version=version, instantiated=['ka750_dpm', 'ka750_mic'],
                      transactions=hardware.transactions)
    if request_overlaps(folder/'protocol.csv'):
        raise RuntimeError('Baseline request overlapped an old completion')
    result['protocol_trace']='protocol.csv'
    counts = (result['instructions'], len(result['comparisons']),
              len(result['microinstruction_trace']), len(result['bursts']))
    if counts != (4034, 124, 5688, 1248):
        raise RuntimeError('Original 06B execution counts changed: '+str(counts))
    observation = result['mic_observations']['final']
    if not all(observation[key] > 0 for key in ('prefetch_requests', 'xb0_loads', 'xb1_loads', 'stall_edges')):
        raise RuntimeError('Missing actual prefetch/buffer/stall activity')
    if observation['cmi_cycles'] != 0:
        raise RuntimeError('06B unexpectedly accessed the unattached CMI')
    result['fault_checks'] = []
    if faults:
        cases = [(executable, 1, 'ADD incrementer bit2 stuck low'),
                 (executable, 2, 'WDR cache-write bit1 stuck low'),
                 (executable, 3, 'XB0 storage bit0 stuck high'),
                 (unguarded, 0, 'Conservative request-spacing adaptation removed')]
        for index, (binary, fault, name) in enumerate(cases):
            with RtlRdm(binary, folder/f'fault-{index}.log', cwd=rtl,
                        simulator_args=['+mic_protocol_csv='+str(folder/f'fault-{index}-protocol.csv')]) as hardware:
                if fault:
                    hardware.command(34, fault)
                diagnostic = PrefetchDiagnostic(overlay, hardware, mapping, monitor)
                try:
                    diagnostic.run()
                except DiagnosticFailure:
                    if diagnostic.pending_failure is None:
                        raise RuntimeError('Fault failed outside an original comparison: '+name)
                    if not fault:
                        # This is an unresolved-model counterexample, not proof
                        # that the added interlock existed in DEC silicon.
                        expected = {'pc':235, 'register':0xf830, 'expected':'55555555',
                                    'received':'aaaaaaaa', 'passed':False}
                        if diagnostic.pending_failure != expected or len(diagnostic.comparisons) != 4 or not all(
                                c['passed'] for c in diagnostic.comparisons[:3]):
                            raise RuntimeError('Request-spacing counterexample changed')
                    result['fault_checks'].append({'name': name, 'detected': diagnostic.pending_failure})
                else:
                    raise RuntimeError('Original comparisons missed fault: '+name)
    if faults:
        overlaps=request_overlaps(folder/'fault-3-protocol.csv')
        if not overlaps:
            raise RuntimeError('Unguarded comparison failure lacks the request-overlap witness')
        result['request_spacing']={'resolved':False, 'guard_required_in_this_model':True,
                                   'unguarded_overlap_witness':overlaps[0]}
    report_path.write_text(json.dumps(result, indent=2)+'\n')
    print(f"PASS: original {version} 06B; 31 PC patterns, 124 comparisons, "
          f"5688 microinstructions; {len(result['fault_checks'])} detected faults")
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--no-faults', action='store_true')
    args = parser.parse_args()
    run(ROOT/'reports/diagnostics/prefetch', faults=not args.no_faults)
