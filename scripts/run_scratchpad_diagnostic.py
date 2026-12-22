"""Original TU58 diagnostic 00A: RTMP0 operational test on the actual DPM."""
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
from tools.microcode.execute import ScratchpadOperationalDiagnostic,DiagnosticFailure
from tools.microcode.rdm import RtlRdm


def run(folder,faults=True):
    folder.mkdir(parents=True,exist_ok=True)
    report=folder/'execution.json'
    report.write_text(json.dumps({'status':'incomplete'})+'\n')
    executable,rtl=compile_clock_bridge(folder)
    version,overlay=original_test(10)
    mapping,offset=monitor_bit_map(original_file('ECKAA.EXE'))
    with RtlRdm(executable,folder/'rtl.log',cwd=rtl) as hardware:
        result=ScratchpadOperationalDiagnostic(overlay,hardware,mapping).run()
        trace=hardware.microinstruction_trace()
        state=hardware.scratchpad_state()
        decode=hardware.opcode_state()
        stop=result['micro_execution'][-1]
        stopped=hardware.read_masked(0xf806,0x80)
        if result['instructions']!=12 or len(result['comparisons'])!=1 or len(result['dcs_loads'])!=1:
            raise RuntimeError('00A did not finish its original sequence')
        if [r['address'] for r in trace]!=list(range(0x1800,0x1804)):
            raise RuntimeError('Unexpected actual DPM microinstruction sequence')
        if state!={'write_count':1,'rtmp0':0x33333333,'wd':0x33333333,'holding':0x33333333,
                   'write_address':0,'write_enables':0,'write_data':0x33333333}:
            raise RuntimeError('Actual RTMP0 write/storage/capture differs from original test')
        if (decode['capture_count']!=1 or decode['alpctl']!=0x3e4 or decode['alp_opcode']!=0x3e4 or
                decode['rbus_l']!=0xcccccccc or decode['wbus']!=0x33333333 or
                stop['trace_address']!=0x1803 or stopped!=0x80):
            raise RuntimeError('Unexpected RTMP0 read path or stop')
        result.update(module_version=version,dpm_instantiated='ka750_dpm',
                      monitor_map_offset=offset,full_cpu_initialization=False,
                      microinstruction_trace=trace,scratchpad=state,decode=decode,
                      stop=stop,transactions=hardware.transactions)
    cases=[{'kind':kind,'bit':bit,'value':1-((0x33333333>>bit)&1)}
           for kind in ('wd-drive-stuck','wbus-capture-stuck') for bit in range(32)]
    cases += [{'kind':'wd-drive-disabled'},{'kind':'destination-inhibited'},
              {'kind':'scratchpad-write-disabled'},{'kind':'scratchpad-read-disabled'},
              {'kind':'capture-disabled'}]
    result['fault_checks']=[]
    for case in cases if faults else []:
        with RtlRdm(executable,folder/'fault-latest.log',cwd=rtl) as hardware:
            kind=case['kind']
            if kind in ('wd-drive-stuck','wbus-capture-stuck'):
                hardware.command(21 if kind=='wd-drive-stuck' else 15,case['bit'],case['value'])
            elif kind=='scratchpad-write-disabled':
                hardware.command(22,0)
            elif kind=='scratchpad-read-disabled':
                hardware.command(22,1)
            else:
                hardware.command(4,{'wd-drive-disabled':12,'destination-inhibited':13,
                                    'capture-disabled':11}[kind])
            diagnostic=ScratchpadOperationalDiagnostic(overlay,hardware,mapping)
            try:
                diagnostic.run()
            except DiagnosticFailure:
                failure=diagnostic.pending_failure
                if failure is None:
                    raise RuntimeError('Fault failed without an original tape comparison')
                capture=hardware.opcode_state() # unknown selected data remains a failure
                extra={}
                if kind=='wd-drive-stuck':
                    storage=hardware.scratchpad_state()
                    expected=0x33333333^(1<<case['bit'])
                    received=int.from_bytes(bytes.fromhex(failure['received']),'little')
                    if storage['rtmp0']!=expected or received!=expected or capture['wbus']!=expected:
                        raise RuntimeError('WD fault did not propagate through real RTMP0 storage')
                    extra['scratchpad']=storage
                result['fault_checks'].append({**case,'detected':failure,'decode':capture,**extra})
            else:
                raise RuntimeError('Undetected scratchpad fault: '+str(case))
    report.write_text(json.dumps(result,indent=2)+'\n')
    print(f"PASS: original {version} test 00A against ka750_dpm; 12 instructions, "
          f"four microinstructions, one comparison, {len(result['fault_checks'])} detected faults")
    return result


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--no-faults',action='store_true')
    args=parser.parse_args()
    run(ROOT/'reports/diagnostics/scratchpad-operational',faults=not args.no_faults)
