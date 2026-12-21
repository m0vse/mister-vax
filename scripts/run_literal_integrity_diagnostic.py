"""Original TU58 test 008: six literal patterns executed on actual DPM RTL."""
import argparse
import json
from pathlib import Path
import sys
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
sys.path.insert(0,str(ROOT/'scripts'))
from run_clock_diagnostic import compile_clock_bridge, original_test
from run_wbus_diagnostic import original_file
from tools.microcode.dcs import monitor_bit_map
from tools.microcode.execute import LongLiteralIntegrityDiagnostic, DiagnosticFailure, PATTERNS
from tools.microcode.rdm import RtlRdm


class HoldAfterFirstLiteral(RtlRdm):
    """Fault transport: inhibit the real latch clock after one successful load."""
    fetch_count = 0

    def fetch_dcs_zero(self):
        if self.fetch_count == 1:
            self.command(18,0)
        self.fetch_count += 1
        return super().fetch_dcs_zero()


def check_storage_fault(diagnostic, bit, value):
    """Require a known, exact one-bit error through the real latch and WBUS."""
    failure = diagnostic.pending_failure
    if failure is None or not diagnostic.pattern_cycles:
        raise RuntimeError('Storage fault failed without capture and tape comparison')
    expected = int.from_bytes(bytes.fromhex(failure['expected']), 'little')
    received = int.from_bytes(bytes.fromhex(failure['received']), 'little')
    row = diagnostic.pattern_cycles[-1]
    literal = ((expected ^ 0xffffffff) & ~(1 << bit)) | (value << bit)
    if (received != (expected ^ (1 << bit)) or row['holding'] != received or
            row['literal_register_l'] != literal or row['pattern'] != expected or
            row['trace_address'] != 0x1803 or row['stopped'] != 1):
        raise RuntimeError('Storage fault did not propagate as the exact expected bit error')
    return row


def run(folder, faults=True):
    folder.mkdir(parents=True,exist_ok=True)
    report = folder/'execution.json'
    report.write_text(json.dumps({'status':'incomplete'})+'\n')
    executable,rtl = compile_clock_bridge(folder)
    version,overlay = original_test(8)
    mapping,offset = monitor_bit_map(original_file('ECKAA.EXE'))
    with RtlRdm(executable,folder/'rtl.log',cwd=rtl) as hardware:
        result = LongLiteralIntegrityDiagnostic(overlay,hardware,mapping).run()
        trace = hardware.microinstruction_trace()
        if [row['address'] for row in trace] != list(range(0x1800,0x1804))*6:
            raise RuntimeError('Unexpected actual DPM sequence for six-pattern loop')
        if len(result['comparisons']) != 6 or len(result['dcs_loads']) != 6:
            raise RuntimeError('Test 008 did not complete all six iterations')
        if [row['pattern'] for row in result['pattern_cycles']] != list(PATTERNS):
            raise RuntimeError('Unexpected literal pattern sequence')
        for row in result['pattern_cycles']:
            if row['literal_register_l'] != (row['pattern'] ^ 0xffffffff):
                raise RuntimeError('Actual active-low literal latch contents disagree')
            if row['holding'] != row['pattern'] or row['trace_address'] != 0x1803 or row['stopped'] != 1:
                raise RuntimeError('Unexpected capture or stop after literal iteration')
        result.update(microinstruction_trace=trace,module_version=version,
                      dpm_instantiated='ka750_dpm',monitor_map_offset=offset,
                      full_cpu_initialization=False,transactions=hardware.transactions)
    cases = [{'kind':'wbus-stuck','bit':bit,'value':value}
             for value in (0,1) for bit in range(32)]
    cases += [{'kind':'hold-first-literal'},{'kind':'literal-read-disabled'}]
    storage_executable = None
    if faults:
        storage_folder = folder/'storage-fault-build'
        storage_folder.mkdir(exist_ok=True)
        storage_executable, _ = compile_clock_bridge(storage_folder, literal_faults=True)
        cases += [{'kind':'literal-storage-stuck','bit':bit,'value':value}
                  for value in (0,1) for bit in range(32)]
    result['fault_checks'] = []
    for case in cases if faults else []:
        transport = HoldAfterFirstLiteral if case['kind']=='hold-first-literal' else RtlRdm
        storage_fault = case['kind']=='literal-storage-stuck'
        fault_executable = storage_executable if storage_fault else executable
        with transport(fault_executable,folder/'fault-latest.log',cwd=rtl) as hardware:
            if case['kind']=='wbus-stuck':
                hardware.command(15,case['bit'],case['value'])
            elif storage_fault:
                hardware.command(17,case['bit'],case['value'])
            elif case['kind']=='literal-read-disabled':
                hardware.command(18,1)
            diagnostic = LongLiteralIntegrityDiagnostic(overlay,hardware,mapping)
            try:
                diagnostic.run()
            except DiagnosticFailure:
                if diagnostic.pending_failure is None:
                    raise RuntimeError('Fault failed without a tape comparison')
                snapshot = check_storage_fault(diagnostic,case['bit'],case['value']) if storage_fault else None
                result['fault_checks'].append({**case,'detected':diagnostic.pending_failure,
                                               'completed_bursts':len(diagnostic.pattern_cycles),
                                               **({'literal_capture':snapshot} if storage_fault else {})})
            else:
                raise RuntimeError('Undetected literal integrity fault: '+str(case))
    report.write_text(json.dumps(result,indent=2)+'\n')
    print(f"PASS: original {version} test 008 against ka750_dpm; "
          f"{result['instructions']} instructions, 24 microinstructions, "
          f"6 comparisons, {len(result['fault_checks'])} detected faults")
    return result


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--no-faults',action='store_true')
    args = parser.parse_args()
    run(ROOT/'reports/diagnostics/literal-integrity',faults=not args.no_faults)
