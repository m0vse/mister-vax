"""Compare original DPM diagnostics with the native-clock FPGA memory baseline.

The original ROM/06B regression is separately mandatory. Existing failures in
previously untested FPGA diagnostic configurations remain explicitly failures;
this differential check rejects new failures rather than treating them as passes.
"""
import json
from pathlib import Path
import subprocess
import sys
from build_mister import ROOT,PROJECT
sys.path[:0]=[str(ROOT),str(ROOT/'scripts')]
from run_wbus_diagnostic import original_file,original_test
from tools.microcode.dcs import monitor_bit_map
from tools.microcode.rdm import RtlRdm
from tools.microcode.suite import CatalogDiagnostic
from tools.microcode.execute import (DiagnosticFailure,WbusDiagnostic,CpuClockDiagnostic,CpuStepDiagnostic,
    ControlStoreDiagnostic,LongLiteralDiagnostic,LongLiteralIntegrityDiagnostic,
    OpcodeDecodeDiagnostic,ScratchpadOperationalDiagnostic,Ipr0OperationalDiagnostic,
    QRegisterDiagnostic,DRegisterDiagnostic)

CLASSES={3:WbusDiagnostic,4:CpuClockDiagnostic,5:CpuStepDiagnostic,
    6:ControlStoreDiagnostic,7:LongLiteralDiagnostic,8:LongLiteralIntegrityDiagnostic,
    9:OpcodeDecodeDiagnostic,10:ScratchpadOperationalDiagnostic,11:Ipr0OperationalDiagnostic,
    12:QRegisterDiagnostic,13:DRegisterDiagnostic}

# The validated 4c4b9c4 sampled implementation passed forty tests, including
# four that failed in the native-clock FPGA reference. Preserve those gains.
# SPA 024 remains an explicitly recorded, matching baseline failure.
SAMPLED_BASELINE_FAILURES={0x24}


def compile_wbus(project,folder,sampled):
    exe=folder/'wbus.vvp';tb=folder/'wbus.sv'
    text=(ROOT/'tests/ka750/rdm_bridge_tb.v').read_text()
    if sampled:text=text.replace('rdm_wbus_registers dut(clk,','rdm_wbus_registers dut(clk,clk,')
    tb.write_text(text)
    result=subprocess.run(['iverilog','-g2012','-s','rdm_bridge_tb','-o',str(exe),
        str(tb),str(project/'rdm/wbus_registers.v')],capture_output=True,text=True,timeout=30)
    (folder/'wbus-compile.log').write_text(result.stdout+result.stderr);result.check_returncode()
    return exe


def execute(number,project,exe,wbus_exe,folder,mapping,expected):
    _,overlay=original_test(number)
    with RtlRdm(wbus_exe if number==3 else exe,folder/f'{number:03x}.log',cwd=project,response_timeout=120) as hardware:
        # Keep the genuine control ROM connected during DCS execution tests;
        # an absent zero-filled store has invalid parity before FETCH.
        if number>=7:hardware.command(37)
        cls=CLASSES.get(number,CatalogDiagnostic)
        diagnostic=None
        try:
            diagnostic=cls(overlay,hardware) if number<6 and number in CLASSES else cls(overlay,hardware,mapping)
            result=diagnostic.run()
            if number in expected and len(result['comparisons'])!=expected[number]['comparisons']:
                raise RuntimeError(f'{number:03X} comparison count changed')
            row={'status':'passed','comparisons':len(result['comparisons'])}
        except (RuntimeError,ValueError) as error:
            # Simulator crashes, EOFs and timeouts cannot match a baseline.
            message=str(error)
            if any(word in message for word in ('FATAL:','EOF','timeout','exited')):raise
            failure=diagnostic.pending_failure if diagnostic else None
            row={'status':'comparison-failed' if isinstance(error,DiagnosticFailure) else 'execution-failed',
                 'error':message,'failure':failure,'pc':diagnostic.pc if diagnostic else None,
                 'comparisons':len(diagnostic.comparisons) if diagnostic else 0}
            result=row
        (folder/f'{number:03x}.json').write_text(json.dumps(result,indent=2)+'\n')
        return row


def run(report=None):
    report=Path(report) if report is not None else ROOT/'reports/mister'
    inputs=json.loads((report/'inputs.json').read_text())
    if not inputs.get('clocked_state_mapping'):raise ValueError('Prepare sampled state first')
    folder=report/'state-diagnostics';folder.mkdir(parents=True,exist_ok=True)
    for name in ('candidate','reference'):(folder/name).mkdir(exist_ok=True)
    # Build a real native-clock reference with the exact same memory primitives
    # as this candidate. Do not use host-computed diagnostic responses.
    import build_mister as builder
    import check_fpga_memories as memories
    import hashlib
    import shutil
    reference_project=PROJECT.parent/(PROJECT.name+'-reference')
    builder.PROJECT=reference_project
    builder.prepare_project(clocked_memory=True,report=folder/'reference')
    ref_inputs_path=folder/'reference/inputs.json'
    ref_inputs=json.loads(ref_inputs_path.read_text())
    for name in ('ram_16x4.v','ram_934xx.v'):
        relative=Path('vax/src/logic_ic')/name
        shutil.copy2(PROJECT/relative,reference_project/relative)
        ref_inputs['generated_source_sha256'][str(relative)]=hashlib.sha256((reference_project/relative).read_bytes()).hexdigest()
    ref_inputs['clocked_memory_mapping']=inputs['clocked_memory_mapping']
    ref_inputs_path.write_text(json.dumps(ref_inputs,indent=2)+'\n')
    memories.PROJECT=reference_project
    reference_exe=memories.run(report=folder/'reference',compile_only=True)
    executables={
        'candidate':(PROJECT,report/'memory-regression/bridge.vvp',compile_wbus(PROJECT,folder/'candidate',True)),
        'reference':(reference_project,reference_exe,compile_wbus(reference_project,folder/'reference',False))}
    mapping,_=monitor_bit_map(original_file('ECKAA.EXE'))
    manifest=json.loads((ROOT/'firmware/dpm-suite.json').read_text())
    expected={r['number']:r for r in manifest['tests'] if r['number']!=0x6b}
    rows=[]
    summary={'status':'running','tests':rows,'source_revision':inputs['source_revision'],
             'scope':'Differential FPGA validation; existing failures are not diagnostic passes; ROM/06B separately mandatory'}
    def save():(folder/'execution.json').write_text(json.dumps(summary,indent=2)+'\n')
    save()
    for number in sorted(set(expected)|set(CLASSES)):
        outcomes={name:execute(number,*executables[name],folder/name,mapping,expected) for name in ('reference','candidate')}
        new,old=outcomes['candidate'],outcomes['reference']
        # Ignore observational counters in failure detail; the selected original
        # comparison (PC/register/expected/received) must otherwise be identical.
        def signature(row):
            if row['status']=='passed':return ('passed',row['comparisons'])
            if row['failure']:
                f=row['failure'];return (row['status'],f.get('pc'),f.get('register'),f.get('expected'),f.get('received'))
            return (row['status'],row['pc'],row['comparisons'],row['error'])
        regression=new['status']!='passed' and (
            number not in SAMPLED_BASELINE_FAILURES or signature(new)!=signature(old))
        rows.append({'number':number,**outcomes,'regression':regression});save()
        if regression:raise RuntimeError(f'New sampled-state FPGA regression in {number:03X}: {new}')
        print(f'FPGA {number:03X}: reference={old["status"]}, candidate={new["status"]}',flush=True)
    if len(rows)!=41:raise RuntimeError('Missing original DPM comparisons')
    summary.update(status='no-regressions',candidate_passes=sum(r['candidate']['status']=='passed' for r in rows),
                   reference_passes=sum(r['reference']['status']=='passed' for r in rows),
                   existing_failures=[r['number'] for r in rows if r['candidate']['status']!='passed'])
    save()

if __name__=='__main__':run()
