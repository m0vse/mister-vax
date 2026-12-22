"""Discover execution/blockers for every DPM diagnostic not yet in dedicated CI."""
import argparse
from collections import Counter
import json
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
sys.path.insert(0,str(ROOT/'scripts'))
from run_clock_diagnostic import compile_clock_bridge
from run_wbus_diagnostic import original_file
from tools.microcode.diagnostics import read_module
from tools.microcode.dcs import monitor_bit_map
from tools.microcode.execute import DiagnosticFailure
from tools.microcode.rdm import RtlRdm
from tools.microcode.suite import CatalogDiagnostic
from tools.microcode.prefetch import PrefetchDiagnostic

def diagnostic_for(overlay,hardware,mapping):
    if overlay.number==0x6b:
        return PrefetchDiagnostic(overlay,hardware,mapping,original_file('ECKAA.EXE'))
    return CatalogDiagnostic(overlay,hardware,mapping)


def verify_fault(executable,rtl,path,overlay,mapping,baseline):
    comparison=baseline['comparisons'][0]
    if overlay.number==0x6b:
        fault={'kind':'actual-xb0-storage-bit0-stuck-high'}
    elif overlay.number==2:
        fault={'kind':'cs-address-bit0-stuck-low'}
    else:
        mask=int.from_bytes(bytes.fromhex(comparison.get('mask','ff'*len(bytes.fromhex(comparison['expected'])))),'little')
        if not mask or comparison['register']!=0xf830:
            raise RuntimeError('No verified first WBUS comparison for negative check')
        bit=(mask&-mask).bit_length()-1
        expected=int.from_bytes(bytes.fromhex(comparison['expected']),'little')
        fault={'kind':'wbus-capture-stuck','bit':bit,'value':1-((expected>>bit)&1)}
    with RtlRdm(executable,path/'fault.log',cwd=rtl) as hardware:
        if overlay.number==0x6b:hardware.command(34,3)
        elif overlay.number==2:hardware.command(4,8)
        else:hardware.command(15,fault['bit'],fault['value'])
        diagnostic=diagnostic_for(overlay,hardware,mapping)
        try:diagnostic.run()
        except DiagnosticFailure:
            if diagnostic.pending_failure is None:
                raise RuntimeError('Negative check failed outside original comparison')
            return {**fault,'detected':diagnostic.pending_failure}
        raise RuntimeError('Original comparison did not detect the injected fault')


def run(folder,selected=None,verify=False):
    folder.mkdir(parents=True,exist_ok=True)
    version,overlays=read_module(original_file('ECKAB.EXE'))
    mapping,_=monitor_bit_map(original_file('ECKAA.EXE'))
    executable,rtl=compile_clock_bridge(folder)
    manifest=json.loads((ROOT/'firmware/dpm-suite.json').read_text())
    required={r['number']:r for r in manifest['tests']}
    if version!=manifest['module_version'] or len(overlays)!=manifest['catalog_count']:
        raise RuntimeError('Diagnostic catalog changed')
    rows=[]
    report={'version':version,'catalog_count':len(overlays),'dedicated_ci':list(range(3,14)),
            'scope':'Actual DPM and MIC for 06B with documented functional initialization/timing boundaries; discovery, not certification',
            'tests':rows}
    def save():
        report['counts']=dict(Counter(r['status'] for r in rows))
        report['all_remaining_passed']=len(rows)==221 and all(r['status']=='passed' for r in rows)
        (folder/'execution.json').write_text(json.dumps(report,indent=2)+'\n')
    for overlay in overlays:
        if selected is None and 3<=overlay.number<=13:continue
        if selected is not None and overlay.number not in selected:continue
        row={'number':overlay.number,'hex':f'{overlay.number:03X}','title':overlay.title,'status':'pending'}
        rows.append(row);save()
        path=folder/row['hex'];path.mkdir(exist_ok=True)
        if overlay.cache or overlay.rtemp:
            row.update(status='blocked-preload',reason=('Cache/CMI preload hardware is unavailable' if overlay.cache else 'RTEMP preload requires complete monitor initialization sequencing'),
                       preload={'rtemp_bytes':len(overlay.rtemp),'cache_bytes':len(overlay.cache),'dcs_words':len(overlay.dcs)//11})
        else:
            diagnostic=None
            with RtlRdm(executable,path/'rtl.log',cwd=rtl) as hardware:
                try:
                    diagnostic=diagnostic_for(overlay,hardware,mapping)
                    result=diagnostic.run()
                except (ValueError,RuntimeError,TimeoutError) as error:
                    status=('comparison-failed' if isinstance(error,DiagnosticFailure) and diagnostic and diagnostic.pending_failure
                            else 'unsupported-monitor-form' if isinstance(error,ValueError)
                            else 'unknown-selected-data' if 'Unknown' in str(error)
                            else 'execution-error')
                    row.update(status=status,error_type=type(error).__name__,reason=str(error))
                    detail={'error':str(error),'transactions':hardware.transactions}
                    if diagnostic:
                        detail.update(trace=diagnostic.trace,comparisons=diagnostic.comparisons,
                                      loads=diagnostic.loads,hardware_trace=diagnostic.hardware_trace)
                    (path/'execution.json').write_text(json.dumps(detail,indent=2)+'\n')
                else:
                    result['transactions']=hardware.transactions
                    (path/'execution.json').write_text(json.dumps(result,indent=2)+'\n')
                    row.update(status='candidate-pass',instructions=result['instructions'],
                               comparisons=len(result['comparisons']),microinstructions=len(result['microinstruction_trace']))
        if verify and overlay.number in required and row['status']=='candidate-pass':
            expected=required[overlay.number]
            try:
                if any(row[k]!=expected[k] for k in ('title','instructions','comparisons','microinstructions')):
                    raise RuntimeError('Reviewed diagnostic execution counts changed')
                row['fault_check']=verify_fault(executable,rtl,path,overlay,mapping,result)
                row['status']='passed'
            except (ValueError,RuntimeError,TimeoutError) as error:
                row.update(status='regression',reason=str(error))
        save();print(row['hex'],row['status'],row.get('reason',''),flush=True)
    save();print(report['counts'],flush=True)
    regressions=[r for r in rows if r['number'] in required and r['status']!='passed']
    if verify and regressions:
        raise RuntimeError('Reviewed diagnostics regressed: '+','.join(r['hex'] for r in regressions))
    return report


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--tests',nargs='+',type=lambda s:int(s,16))
    parser.add_argument('--verify',action='store_true',help='Require manifest passes and original-comparison negative checks')
    args=parser.parse_args()
    run(ROOT/'reports/diagnostics/remaining',set(args.tests) if args.tests else None,verify=args.verify)
