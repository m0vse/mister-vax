"""Execute every required original DPM pass on the generated FPGA RTL."""
import json
from pathlib import Path
import sys
import subprocess
from build_mister import ROOT,PROJECT
sys.path[:0]=[str(ROOT),str(ROOT/'scripts')]
from run_wbus_diagnostic import original_file,original_test
from tools.microcode.dcs import monitor_bit_map
from tools.microcode.rdm import RtlRdm
from tools.microcode.suite import CatalogDiagnostic
from tools.microcode.execute import (WbusDiagnostic,CpuClockDiagnostic,CpuStepDiagnostic,
    ControlStoreDiagnostic,LongLiteralDiagnostic,LongLiteralIntegrityDiagnostic,
    OpcodeDecodeDiagnostic,ScratchpadOperationalDiagnostic,Ipr0OperationalDiagnostic,
    QRegisterDiagnostic,DRegisterDiagnostic)

CLASSES={3:WbusDiagnostic,4:CpuClockDiagnostic,5:CpuStepDiagnostic,
    6:ControlStoreDiagnostic,7:LongLiteralDiagnostic,8:LongLiteralIntegrityDiagnostic,
    9:OpcodeDecodeDiagnostic,10:ScratchpadOperationalDiagnostic,11:Ipr0OperationalDiagnostic,
    12:QRegisterDiagnostic,13:DRegisterDiagnostic}


def run():
    inputs=json.loads((ROOT/'reports/mister/inputs.json').read_text())
    if not inputs.get('clocked_state_mapping'):raise ValueError('Prepare sampled state first')
    folder=ROOT/'reports/mister/state-diagnostics';folder.mkdir(parents=True,exist_ok=True)
    exe=ROOT/'reports/mister/memory-regression/bridge.vvp'
    wbus_exe=folder/'wbus.vvp'
    wbus_tb=folder/'wbus.sv'
    wbus_tb.write_text((ROOT/'tests/ka750/rdm_bridge_tb.v').read_text().replace('rdm_wbus_registers dut(clk,', 'rdm_wbus_registers dut(clk,clk,'))
    result=subprocess.run(['iverilog','-g2012','-s','rdm_bridge_tb','-o',str(wbus_exe),
        str(wbus_tb),str(PROJECT/'rdm/wbus_registers.v')],capture_output=True,text=True,timeout=30)
    (folder/'wbus-compile.log').write_text(result.stdout+result.stderr);result.check_returncode()
    mapping,_=monitor_bit_map(original_file('ECKAA.EXE'))
    manifest=json.loads((ROOT/'firmware/dpm-suite.json').read_text())
    expected={r['number']:r for r in manifest['tests'] if r['number']!=0x6b}
    rows=[]
    for number in sorted(set(expected)|set(CLASSES)):
        _,overlay=original_test(number)
        with RtlRdm(wbus_exe if number==3 else exe,folder/f'{number:03x}.log',cwd=PROJECT,response_timeout=120) as hardware:
            # Physical hardware always has its control ROM connected. A
            # disconnected all-zero store has invalid parity and can halt
            # the sampled sequencer before FETCH of a diagnostic word.
            if number>=7:hardware.command(37)
            cls=CLASSES.get(number,CatalogDiagnostic)
            diagnostic=cls(overlay,hardware) if number<6 and number in CLASSES else cls(overlay,hardware,mapping)
            result=diagnostic.run()
            result['control_rom_connected']=number>=7
        if number in expected and len(result['comparisons'])!=expected[number]['comparisons']:
            raise RuntimeError(f'{number:03X} comparison count changed')
        (folder/f'{number:03x}.json').write_text(json.dumps(result,indent=2)+'\n')
        rows.append({'number':number,'comparisons':len(result['comparisons']),'status':'passed'})
        (folder/'execution.json').write_text(json.dumps({'status':'running','tests':rows},indent=2)+'\n')
        print(f'PASS: sampled FPGA DPM {number:03X}: {len(result["comparisons"])} original comparisons',flush=True)
    if len(rows)!=41:raise RuntimeError('Missing required FPGA diagnostics')
    (folder/'execution.json').write_text(json.dumps({'status':'passed','source_revision':inputs['source_revision'],
        'tests':rows,'separate_rom_backed_06b':'../memory-regression/execution.json',
        'scope':'41 original DPM diagnostics plus separately mandatory original ROM and 06B; no OS boot claim'},indent=2)+'\n')

if __name__=='__main__':run()
