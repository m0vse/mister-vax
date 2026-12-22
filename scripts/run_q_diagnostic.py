"""Original TU58 diagnostic 00C: Q-register integrity and three read paths."""
import argparse
import json
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
sys.path.insert(0,str(ROOT/'scripts'))
from run_clock_diagnostic import compile_clock_bridge,original_test
from run_wbus_diagnostic import original_file
from tools.microcode.dcs import monitor_bit_map
from tools.microcode.execute import QRegisterDiagnostic,DiagnosticFailure,PATTERNS
from tools.microcode.rdm import RtlRdm
from tools.microcode.recover import parity

Q_OPCODES=(0x2c7,0x2d7,0x0d7)


def run(folder,faults=True):
    folder.mkdir(parents=True,exist_ok=True)
    report=folder/'execution.json'
    report.write_text(json.dumps({'status':'incomplete'})+'\n')
    executable,rtl=compile_clock_bridge(folder)
    version,overlay=original_test(12)
    mapping,offset=monitor_bit_map(original_file('ECKAA.EXE'))
    with RtlRdm(executable,folder/'rtl.log',cwd=rtl) as hardware:
        result=QRegisterDiagnostic(overlay,hardware,mapping).run()
        trace=hardware.microinstruction_trace()
        cycles=result['pattern_cycles']
        if (result['instructions']!=168 or len(result['comparisons'])!=18 or
                len(result['dcs_loads'])!=18 or len(cycles)!=18):
            raise RuntimeError('00C did not complete all six patterns and three read paths')
        if [r['address'] for r in trace]!=list(range(0x1800,0x1805))*18:
            raise RuntimeError('Unexpected actual five-word DPM sequence')
        if any(parity(int(r['word'],16))!=[0,1] for r in trace):
            raise RuntimeError('Invalid parity in executed Q-register microcode')
        for i,row in enumerate(cycles):
            pattern=PATTERNS[i//3]
            opcode=Q_OPCODES[i%3]
            read_word=int(trace[i*5+3]['word'],16)
            if (row['iteration']!=i//3 or row['opcode_iteration']!=i%3 or row['pattern']!=pattern or
                    row['literal_register_l']!=(pattern^0xffffffff) or row['q_register']!=pattern or
                    row['holding']!=pattern or row['trace_address']!=0x1804 or row['stopped']!=1 or
                    row['decode']['alpctl']!=opcode or row['decode']['alp_opcode']!=opcode or
                    row['decode']['capture_count']!=i+1 or row['decode']['wbus']!=pattern or
                    ((read_word>>48)&0x3ff)!=opcode):
                raise RuntimeError('Actual Q storage, opcode, capture or stop differs from test 00C')
        result.update(module_version=version,dpm_instantiated='ka750_dpm',
                      monitor_map_offset=offset,full_cpu_initialization=False,
                      microinstruction_trace=trace,transactions=hardware.transactions)
    cases=[{'kind':kind,'bit':bit,'value':value}
           for kind in ('q-storage-stuck','wbus-capture-stuck') for value in (0,1) for bit in range(32)]
    cases += [{'kind':'q-write-disabled'},{'kind':'q-wbus-output-disabled'},
              {'kind':'literal-read-disabled'},{'kind':'capture-disabled'}]
    result['fault_checks']=[]
    for case in cases if faults else []:
        with RtlRdm(executable,folder/'fault-latest.log',cwd=rtl) as hardware:
            kind=case['kind']
            if kind in ('q-storage-stuck','wbus-capture-stuck'):
                hardware.command(27 if kind=='q-storage-stuck' else 15,case['bit'],case['value'])
            elif kind=='q-write-disabled': hardware.command(26,0)
            elif kind=='q-wbus-output-disabled': hardware.command(26,1)
            elif kind=='literal-read-disabled': hardware.command(18,1)
            else: hardware.command(4,11)
            diagnostic=QRegisterDiagnostic(overlay,hardware,mapping)
            try:
                diagnostic.run()
            except DiagnosticFailure:
                failure=diagnostic.pending_failure
                if failure is None or not diagnostic.pattern_cycles:
                    raise RuntimeError('Fault failed without known Q capture and original comparison')
                row=diagnostic.pattern_cycles[-1]
                if kind=='q-storage-stuck':
                    expected=row['pattern']^(1<<case['bit'])
                    received=int.from_bytes(bytes.fromhex(failure['received']),'little')
                    if (row['q_register']!=expected or received!=expected or row['holding']!=expected or
                            row['decode']['wbus']!=expected or
                            row['literal_register_l']!=(row['pattern']^0xffffffff) or
                            len(diagnostic.comparisons) not in (1,4) or
                            not all(c['passed'] for c in diagnostic.comparisons[:-1])):
                        raise RuntimeError('Q storage fault did not propagate as the exact one-bit error')
                result['fault_checks'].append({**case,'detected':failure,'capture':row,
                                               'completed_comparisons':len(diagnostic.comparisons)})
            else:
                raise RuntimeError('Undetected Q-register fault: '+str(case))
    report.write_text(json.dumps(result,indent=2)+'\n')
    print(f"PASS: original {version} test 00C against ka750_dpm; 168 instructions, "
          f"90 microinstructions, 18 comparisons, {len(result['fault_checks'])} detected faults")
    return result


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--no-faults',action='store_true')
    args=parser.parse_args()
    run(ROOT/'reports/diagnostics/q-register',faults=not args.no_faults)
