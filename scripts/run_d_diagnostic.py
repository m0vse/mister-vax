"""Original TU58 diagnostic 00D: D-register data through D, Q and WBUS."""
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
from tools.microcode.execute import DRegisterDiagnostic,DiagnosticFailure,PATTERNS
from tools.microcode.rdm import RtlRdm
from tools.microcode.recover import parity

D_PATTERNS=PATTERNS[:3]
D_OPCODES=(0x257,0x247,0x2c7)


def run(folder,faults=True):
    folder.mkdir(parents=True,exist_ok=True)
    report=folder/'execution.json'
    report.write_text(json.dumps({'status':'incomplete'})+'\n')
    executable,rtl=compile_clock_bridge(folder)
    version,overlay=original_test(13)
    mapping,offset=monitor_bit_map(original_file('ECKAA.EXE'))
    with RtlRdm(executable,folder/'rtl.log',cwd=rtl) as hardware:
        result=DRegisterDiagnostic(overlay,hardware,mapping).run()
        trace=hardware.microinstruction_trace()
        cycles=result['pattern_cycles']
        if (result['instructions']!=30 or len(result['comparisons'])!=3 or
                len(result['dcs_loads'])!=3 or len(cycles)!=3):
            raise RuntimeError('00D did not complete its three pattern iterations')
        if [r['address'] for r in trace]!=list(range(0x1800,0x1806))*3:
            raise RuntimeError('Unexpected actual six-word DPM sequence')
        if any(parity(int(r['word'],16))!=[0,1] for r in trace):
            raise RuntimeError('Invalid parity in executed D-register microcode')
        for i,row in enumerate(cycles):
            pattern=D_PATTERNS[i]
            opcodes=tuple((int(r['word'],16)>>48)&0x3ff for r in trace[i*6+2:i*6+5])
            if (row['iteration']!=i or row['pattern']!=pattern or row['d_register']!=pattern or
                    row['d_storage_l']!=(pattern^0xffffffff) or row['q_register']!=pattern or
                    row['literal_register_l']!=(pattern^0xffffffff) or row['holding']!=pattern or
                    row['trace_address']!=0x1805 or row['stopped']!=1 or opcodes!=D_OPCODES or
                    row['decode']['capture_count']!=i+1 or row['decode']['alpctl']!=0x2c7 or
                    row['decode']['alp_opcode']!=0x2c7 or row['decode']['wbus']!=pattern):
                raise RuntimeError('Actual D storage, D-to-Q transfer, WBUS or stop differs from 00D')
        result.update(module_version=version,dpm_instantiated='ka750_dpm',
                      monitor_map_offset=offset,full_cpu_initialization=False,
                      microinstruction_trace=trace,transactions=hardware.transactions)
    cases=[{'kind':kind,'bit':bit,'value':value}
           for kind in ('d-storage-stuck','wbus-capture-stuck') for value in (0,1) for bit in range(32)]
    cases += [{'kind':kind} for kind in ('d-write-disabled','d-to-q-input-disabled','q-write-disabled',
                                        'q-wbus-output-disabled','literal-read-disabled','capture-disabled')]
    result['fault_checks']=[]
    for case in cases if faults else []:
        with RtlRdm(executable,folder/'fault-latest.log',cwd=rtl) as hardware:
            kind=case['kind']
            if kind in ('d-storage-stuck','wbus-capture-stuck'):
                hardware.command(30 if kind=='d-storage-stuck' else 15,case['bit'],case['value'])
            elif kind=='d-write-disabled': hardware.command(29,0)
            elif kind=='d-to-q-input-disabled': hardware.command(29,1)
            elif kind=='q-write-disabled': hardware.command(26,0)
            elif kind=='q-wbus-output-disabled': hardware.command(26,1)
            elif kind=='literal-read-disabled': hardware.command(18,1)
            else: hardware.command(4,11)
            diagnostic=DRegisterDiagnostic(overlay,hardware,mapping)
            try:
                diagnostic.run()
            except DiagnosticFailure:
                failure=diagnostic.pending_failure
                if failure is None or not diagnostic.pattern_cycles:
                    raise RuntimeError('Fault failed without known D/Q capture and original comparison')
                row=diagnostic.pattern_cycles[-1]
                if kind=='d-storage-stuck':
                    expected=row['pattern']^(1<<case['bit'])
                    received=int.from_bytes(bytes.fromhex(failure['received']),'little')
                    if (row['d_register']!=expected or row['d_storage_l']!=(expected^0xffffffff) or
                            row['q_register']!=expected or row['holding']!=expected or received!=expected or
                            row['decode']['wbus']!=expected or
                            row['literal_register_l']!=(row['pattern']^0xffffffff) or
                            len(diagnostic.comparisons) not in (1,2) or
                            not all(c['passed'] for c in diagnostic.comparisons[:-1])):
                        raise RuntimeError('D storage fault did not propagate through D and Q as one bit')
                result['fault_checks'].append({**case,'detected':failure,'capture':row,
                                               'completed_comparisons':len(diagnostic.comparisons)})
            else:
                raise RuntimeError('Undetected D-register fault: '+str(case))
    report.write_text(json.dumps(result,indent=2)+'\n')
    print(f"PASS: original {version} test 00D against ka750_dpm; 30 instructions, "
          f"18 microinstructions, three comparisons, {len(result['fault_checks'])} detected faults")
    return result


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--no-faults',action='store_true')
    args=parser.parse_args()
    run(ROOT/'reports/diagnostics/d-register',faults=not args.no_faults)
