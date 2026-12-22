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
    result=subprocess.run(['iverilog','-g2012','-I',str(PROJECT/'vax/inc'),'-s','fpga_state_tb',
        '-o',str(exe),str(ROOT/'tests/ka750/fpga_state_tb.sv'),str(reference),str(sampled)],capture_output=True,text=True,timeout=30)
    (report/'compile.log').write_text(result.stdout+result.stderr);result.check_returncode()
    result=subprocess.run(['vvp',str(exe)],capture_output=True,text=True,timeout=20)
    (report/'test.log').write_text(result.stdout+result.stderr);print(result.stdout);result.check_returncode()
    # Source check is complementary to TimeQuest's post-fit clock report.
    # No data-dependent signal may remain in an edge sensitivity list.
    count=0
    for name in inputs['source_files']:
        text=mask_comments((PROJECT/name).read_text())
        for edge,clock in re.findall(r'\b(posedge|negedge)\s+([\w.\[\]:]+)',text):
            if clock not in ('fpga_clk','host_clk','clk','clk_sys','pll_locked','asynchronous_reset'):
                raise RuntimeError('Unconverted edge clock in '+name+': '+clock)
            count+=1
    (report/'clock-uses.json').write_text(json.dumps({'edge_uses':count,'unconverted_data_clocks':0},indent=2)+'\n')
    print('PASS: generated core storage uses the fast FPGA clock; original data strobes are sampled enables')

if __name__=='__main__':run()
