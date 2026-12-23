"""Check sampled storage against original cell semantics and FPGA clock use."""
import json
from pathlib import Path
import re
import subprocess
from build_mister import ROOT,PROJECT
from fpga_state import adapt,mask_comments


def run():
    inputs=json.loads((ROOT/'reports/mister/inputs.json').read_text())
    if not inputs.get('clocked_state_mapping'):return
    report=ROOT/'reports/mister/state-regression';report.mkdir(parents=True,exist_ok=True)
    original=(ROOT/'tests/ka750/fpga_state_cells.v').read_text()
    reference=report/'reference.v';reference.write_text(original.replace('module state_cells','module state_reference'))
    sampled=report/'sampled.v';sampled.write_text(original.replace('module state_cells','module state_sampled'))
    mapping=adapt(PROJECT,[sampled]);(report/'mapping.json').write_text(json.dumps(mapping,indent=2)+'\n')
    exe=report/'cells.vvp'
    result=subprocess.run(['iverilog','-g2012','-I',str(PROJECT/'vax/inc'),'-I',str(PROJECT),'-s','fpga_state_tb',
        '-o',str(exe),str(ROOT/'tests/ka750/fpga_state_tb.sv'),str(reference),str(sampled)],capture_output=True,text=True,timeout=30)
    (report/'compile.log').write_text(result.stdout+result.stderr);result.check_returncode()
    result=subprocess.run(['vvp',str(exe)],capture_output=True,text=True,timeout=20)
    (report/'test.log').write_text(result.stdout+result.stderr);print(result.stdout);result.check_returncode()
    stack=report/'microstack.vvp'
    result=subprocess.run(['iverilog','-g2012','-s','fpga_microstack_tb','-o',str(stack),
        str(ROOT/'tests/ka750/fpga_microstack_tb.sv'),str(PROJECT/'vax/src/logic_ic/ram_85S68.v')],
        capture_output=True,text=True,timeout=30)
    (report/'microstack-compile.log').write_text(result.stdout+result.stderr);result.check_returncode()
    result=subprocess.run(['vvp',str(stack)],capture_output=True,text=True,timeout=20)
    (report/'microstack-test.log').write_text(result.stdout+result.stderr);print(result.stdout);result.check_returncode()
    # Inspect the preprocessed design so storage in shared headers cannot
    # escape the clock audit. Definitions alone are not clock endpoints.
    preprocessed=report/'preprocessed.sv'
    sources=[str(PROJECT/p) for p in inputs['source_files'] if p!='emu.sv']
    result=subprocess.run(['iverilog','-E','-g2012','-DKA750_ROM','-I',str(PROJECT/'vax/inc'),'-I',str(PROJECT),
        '-o',str(preprocessed)]+sources,capture_output=True,text=True,timeout=30)
    (report/'preprocess.log').write_text(result.stdout+result.stderr);result.check_returncode()
    count=0
    text=mask_comments(preprocessed.read_text())
    for edge,clock in re.findall(r'\b(posedge|negedge)\s+([\w.\[\]:]+)',text):
        if clock not in ('fpga_clk','host_clk','clk','pixel_clk','source_clk'):
            raise RuntimeError('Unconverted edge clock in preprocessed core: '+clock)
        count+=1
    # Regression for the shared-header omission found by TimeQuest. Override
    # the include in a separate directory; never alter the prepared project.
    negative=report/'negative-include';negative.mkdir(exist_ok=True)
    header=(PROJECT/'vax/inc/cycseq.vh').read_text()
    mutant=header.replace('posedge fpga_clk','posedge deliberately_unconverted_clock',1)
    if mutant==header:raise RuntimeError('Missing sampled shared-header storage')
    (negative/'cycseq.vh').write_text(mutant)
    bad_source=report/'negative-preprocessed.sv'
    result=subprocess.run(['iverilog','-E','-g2012','-DKA750_ROM','-I',str(negative),
        '-I',str(PROJECT/'vax/inc'),'-I',str(PROJECT),'-o',str(bad_source)]+sources,capture_output=True,text=True,timeout=30)
    result.check_returncode()
    if 'posedge deliberately_unconverted_clock' not in mask_comments(bad_source.read_text()):
        raise RuntimeError('Shared-header negative clock probe was not observed')
    (report/'clock-uses.json').write_text(json.dumps({'edge_uses':count,'unconverted_data_clocks':0,
        'shared_header_negative_probe_detected':True},indent=2)+'\n')
    print('PASS: generated core storage uses the fast FPGA clock; original data strobes are sampled enables')

if __name__=='__main__':run()
