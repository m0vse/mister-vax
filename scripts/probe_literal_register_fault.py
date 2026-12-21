"""Reproduce and verify a literal-storage fault through the actual DPM.

Default bit2/low changes the first literal from 55555555 to 55555551.
The corrected ALP bypass must capture AAAAAAAE and the tape must reject it;
unknown values and errors outside that comparison remain failures.
"""
import argparse
import json
from pathlib import Path
import sys
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
sys.path.insert(0,str(ROOT/'scripts'))
from run_clock_diagnostic import compile_clock_bridge, original_test
from run_wbus_diagnostic import original_file
from run_literal_integrity_diagnostic import check_storage_fault
from tools.microcode.dcs import monitor_bit_map
from tools.microcode.execute import LongLiteralIntegrityDiagnostic, DiagnosticFailure
from tools.microcode.rdm import RtlRdm


def run(folder, bit=2, value=0):
    folder.mkdir(parents=True,exist_ok=True)
    report=folder/'execution.json'
    report.write_text(json.dumps({'status':'incomplete'})+'\n')
    executable,rtl=compile_clock_bridge(folder,literal_faults=True)
    mapping,_=monitor_bit_map(original_file('ECKAA.EXE'))
    with RtlRdm(executable,folder/'rtl.log',cwd=rtl) as hardware:
        hardware.command(17,bit,value)
        diagnostic=LongLiteralIntegrityDiagnostic(original_test(8)[1],hardware,mapping)
        try:
            try:
                diagnostic.run()
            except DiagnosticFailure:
                snapshot=check_storage_fault(diagnostic,bit,value)
            else:
                raise RuntimeError('Undetected literal-storage fault')
        except Exception as error:
            report.write_text(json.dumps({'status':'failed','error_type':type(error).__name__,
                'error':str(error),'bit':bit,'value':value,
                'trace':diagnostic.trace,'transactions':hardware.transactions},indent=2)+'\n')
            raise
        result={'status':'detected','bit':bit,'value':value,'literal_capture':snapshot,
                'detected':diagnostic.pending_failure,'trace':diagnostic.trace,
                'transactions':hardware.transactions}
        report.write_text(json.dumps(result,indent=2)+'\n')
    print(f"PASS: storage bit {bit} stuck {value}; known literal "
          f"{snapshot['literal_register_l']:08X}, WH {snapshot['holding']:08X}; tape rejected the bit error")
    return result


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--bit',type=int,choices=range(32),default=2)
    parser.add_argument('--value',type=int,choices=(0,1),default=0)
    args=parser.parse_args()
    run(ROOT/'reports/diagnostics/literal-register-probe',args.bit,args.value)
