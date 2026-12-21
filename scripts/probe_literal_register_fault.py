"""Separate failing probe for unknown downstream values under literal latch faults.

Not part of passing test-008 coverage. Default bit2/low perturbs the real latch
from 55555555 to 55555551 while the original first pattern expects AAAAAAAA;
current simulation returns unknown WH bits. Keep unknowns as failures.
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
from tools.microcode.dcs import monitor_bit_map
from tools.microcode.execute import LongLiteralIntegrityDiagnostic
from tools.microcode.rdm import RtlRdm

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--bit',type=int,choices=range(32),default=2)
    parser.add_argument('--value',type=int,choices=(0,1),default=0)
    args=parser.parse_args()
    folder=ROOT/'reports/diagnostics/literal-register-probe'
    folder.mkdir(parents=True,exist_ok=True)
    report=folder/'execution.json'
    report.write_text(json.dumps({'status':'incomplete'})+'\n')
    executable,rtl=compile_clock_bridge(folder,literal_faults=True)
    mapping,_=monitor_bit_map(original_file('ECKAA.EXE'))
    with RtlRdm(executable,folder/'rtl.log',cwd=rtl) as hardware:
        hardware.command(17,args.bit,args.value)
        diagnostic=LongLiteralIntegrityDiagnostic(original_test(8)[1],hardware,mapping)
        try:
            result=diagnostic.run()
        except Exception as error:
            report.write_text(json.dumps({'status':'failed','error_type':type(error).__name__,
                'error':str(error),'bit':args.bit,'value':args.value,
                'trace':diagnostic.trace,'transactions':hardware.transactions},indent=2)+'\n')
            raise
        report.write_text(json.dumps(result,indent=2)+'\n')
