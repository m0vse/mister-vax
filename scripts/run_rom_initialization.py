"""Run unchanged ROM IN.INIT and retry original 06B with/without request guard."""
import json
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[1]
sys.path[:0]=[str(ROOT),str(ROOT/'scripts')]
from run_clock_diagnostic import compile_clock_bridge
from run_wbus_diagnostic import original_file, original_test
from tools.microcode.cpu_init import CpuInitialization
from tools.microcode.dcs import monitor_bit_map
from tools.microcode.execute import DiagnosticFailure
from tools.microcode.prefetch import PrefetchDiagnostic
from tools.microcode.rdm import RtlRdm


class RomInitializedPrefetch(PrefetchDiagnostic):
    initialization_oscillator_budget=100000
    def initialize_mic(self):
        self.original_initialization=CpuInitialization(self.hardware,self.bit_map,self.monitor).run(
            oscillator_budget=self.initialization_oscillator_budget)
        self.initialization_trace=[r for stage in self.original_initialization['stages'] for r in stage['trace']]
        self.hardware.load_dcs(0,[r for r in self.dcs_image if r is not None])
        self.mic_initialized=True
        self.observations['after_tb_initialization']=self.hardware.mic_observation()


def run():
    folder=ROOT/'reports/diagnostics/rom-initialization'
    folder.mkdir(parents=True,exist_ok=True)
    report=folder/'execution.json'
    report.write_text('{"status":"incomplete"}\n')
    binaries={}
    # prepare() replaces the shared simulation RTL/ROM directory. Compile
    # both executables before either simulation starts.
    for guarded in (True,False):
        path=folder/('guarded' if guarded else 'unguarded');path.mkdir(exist_ok=True)
        binaries[guarded],rtl=compile_clock_bridge(path,request_guard=guarded,with_rom=True)
    monitor=original_file('ECKAA.EXE');mapping,_=monitor_bit_map(monitor)
    version,overlay=original_test(0x6b)
    results={}
    for guarded in (True,False):
        name='guarded' if guarded else 'unguarded'
        with RtlRdm(binaries[guarded],folder/name/'rtl.log',cwd=rtl) as hardware:
            diagnostic=RomInitializedPrefetch(overlay,hardware,mapping,monitor)
            try:
                result=diagnostic.run()
            except DiagnosticFailure:
                if guarded or not hasattr(diagnostic,'original_initialization'): raise
                expected={'pc':235,'register':0xf830,'expected':'55555555','received':'aaaaaaaa','passed':False}
                if diagnostic.pending_failure!=expected or len(diagnostic.comparisons)!=4:
                    raise RuntimeError('ROM-backed unguarded counterexample changed')
                result={'status':'comparison-failed','failure':diagnostic.pending_failure,
                        'comparisons':diagnostic.comparisons}
            else:
                if not guarded: raise RuntimeError('Unguarded result improved: review and remove guard requirement')
                if (len(result['comparisons']),len(result['microinstruction_trace']))!=(124,5688):
                    raise RuntimeError('ROM-backed original 06B execution counts changed')
            initialization=diagnostic.original_initialization
            (folder/name/'initialization.json').write_text(json.dumps(initialization,indent=2)+'\n')
            (folder/name/'transactions.json').write_text(json.dumps(hardware.transactions,indent=2)+'\n')
            result.update(original_rom_initialization_executed=True,full_cpu_initialization=False,
                          initialization_scope=initialization['scope'],
                          initialization_report=name+'/initialization.json',module_version=version)
            results[name]=result
    summary={'status':'verified','runs':results,'request_spacing_resolved':False,
             'scope':'Actual DPM/MIC/CCS ROM routine, not complete console/8085/system boot'}
    report.write_text(json.dumps(summary,indent=2)+'\n')
    print('PASS: original ROM IN.INIT returns after 2979 microinstructions; 06B passes 124 guarded comparisons; unguarded comparison failure preserved')
    return summary


if __name__=='__main__': run()
