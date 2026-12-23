"""Run original ROM initialization and 06B on the clocked FPGA memory mapping."""
import json
import argparse
from pathlib import Path
import subprocess
import sys
ROOT=Path(__file__).resolve().parents[1]
sys.path[:0]=[str(ROOT),str(ROOT/'scripts')]
from build_mister import PROJECT
from run_rom_initialization import RomInitializedPrefetch
from run_wbus_diagnostic import original_file,original_test
from tools.microcode.dcs import monitor_bit_map
from tools.microcode.rdm import RtlRdm


def run(components_only=False,report=None,compile_only=False):
    report=Path(report) if report is not None else ROOT/'reports/mister'
    inputs=json.loads((report/'inputs.json').read_text())
    if not inputs['clocked_memory_mapping']: raise ValueError('Prepare with --clocked-memory first')
    folder=report/'memory-regression';folder.mkdir(parents=True,exist_ok=True)
    if not components_only and not compile_only:
        (folder/'execution.json').write_text(json.dumps({'status':'incomplete','source_revision':inputs['source_revision']})+'\n')
    component=folder/'components.vvp'
    result=subprocess.run(['iverilog','-g2012','-s','fpga_memory_tb','-o',str(component),
        str(ROOT/'tests/ka750/fpga_memory_tb.v'),str(PROJECT/'vax/src/logic_ic/ram_16x4.v'),
        str(PROJECT/'vax/src/logic_ic/ram_934xx.v')],capture_output=True,text=True,timeout=30)
    (folder/'components-compile.log').write_text(result.stdout+result.stderr);result.check_returncode()
    result=subprocess.run(['vvp',str(component)],capture_output=True,text=True,timeout=20)
    (folder/'components-test.log').write_text(result.stdout+result.stderr)
    print(result.stdout);result.check_returncode()
    if components_only:return
    tb=(ROOT/'tests/ka750/dpm_clock_bridge_tb.v').read_text()
    tb=tb.replace('always #5 reference_osc=~reference_osc;',
        'always #80 reference_osc=~reference_osc;\n    reg memory_clock=0;\n    always #5 memory_clock=~memory_clock;')
    tb=tb.replace('begin #2000;end endtask',
        "begin if(operation==1 && address!=16'hf802 && address!=16'hf81e) #160; else #6400;end endtask")
    # Status polling consumes actual oscillator time. This permits longer
    # programs to reach their own STOP without a large delay after every
    # byte of a DCS download. No expected address/data controls the clocks.
    tb=tb.replace('2: begin\n                    if(exec_read_valid)',
        "2: begin\n                    if(address==16'hf806) repeat(16) @(posedge reference_osc);\n                    if(exec_read_valid)")
    for call in ('ka750_dpm dpm(','ka750_mic mic(','ccs ccs_board('):
        if tb.count(call)!=1: raise ValueError('FPGA memory fixture anchor changed')
        tb=tb.replace(call,call+'.fpga_clk(memory_clock),')
    if inputs.get('clocked_state_mapping'):
        for module,instance in [('rdm_control_store','dcs'),('rdm_microcycle_control','execution'),('rdm_wbus_registers','wd_registers'),('rdm_clock_registers','rdm')]:
            anchor=module+' '+instance+'('
            if tb.count(anchor)!=1: raise ValueError('Missing sampled RDM fixture: '+anchor)
            tb=tb.replace(anchor,anchor+'.fpga_clk(memory_clock),')
        tb=tb.replace('rdm_control_store_pins pins(physical_word,mapped_word);',
            'rdm_control_store_pins pins(memory_clock,physical_word,mapped_word);')
    source=folder/'bridge.sv'
    if inputs.get('clocked_state_mapping'):
        tb=tb.replace('reg memory_clock=0;', 'reg memory_clock=0;\n    wire fpga_clk=memory_clock;')
        tb=tb.replace('mic_start_reset=1; #1; mic_start_reset=0; #1;', 'mic_start_reset=1; #20; mic_start_reset=0; #20;')
        tb=tb.replace('repeat(arg_address) @(posedge reference_osc);',
            'begin : wait_for_actual_stop\n integer ticks;\n for(ticks=0;ticks<arg_address;ticks=ticks+1) begin\n @(posedge reference_osc);\n if(clock_stopped===1\'b1) disable wait_for_actual_stop;\n end\n end')
    source.write_text(tb)
    if inputs.get('clocked_state_mapping'):
        from fpga_state import adapt as adapt_state
        adapt_state(PROJECT,[source])
    sources=[str(PROJECT/p) for p in inputs['source_files'] if p not in ('emu.sv','ka750_system.sv')]
    exe=folder/'bridge.vvp'
    result=subprocess.run(['iverilog','-g2012','-DKA750_ROM','-I',str(PROJECT/'vax/inc'),'-I',str(PROJECT),
        '-s','dpm_clock_bridge_tb','-o',str(exe),str(source)]+sources,capture_output=True,text=True,timeout=60)
    (folder/'compile.log').write_text(result.stdout+result.stderr);result.check_returncode()
    if compile_only:return exe
    monitor=original_file('ECKAA.EXE');mapping,_=monitor_bit_map(monitor)
    with RtlRdm(exe,folder/'rtl.log',cwd=PROJECT,response_timeout=120,simulator_args=['+mic_protocol_csv='+str(folder/'protocol.csv')]) as hardware:
        diagnostic=RomInitializedPrefetch(original_test(0x6b)[1],hardware,mapping,monitor)
        # 40000 oscillator ticks exceed the measured IN.INIT run length;
        # this is only a wait budget. The actual RETURN/STOP and full trace
        # remain mandatory, as are all original initialization loop counts.
        diagnostic.initialization_oscillator_budget=40000
        try:
            result=diagnostic.run()
        except Exception as error:
            (folder/'failure.json').write_text(json.dumps({'error':str(error),'comparisons':diagnostic.comparisons,
                'mic':hardware.mic_observation(),'transactions':hardware.transactions},indent=2)+'\n')
            raise
        if len(result['comparisons'])!=124: raise RuntimeError('FPGA memory mapping missed original comparisons')
        result['original_initialization']=diagnostic.original_initialization
        result['fpga_memory_mapping']=inputs['clocked_memory_mapping']
        result['project_source_revision']=inputs['source_revision']
        result['project_source_sha256']=inputs['generated_source_sha256']
        result['scope']='Sampled FPGA memories at fast:CPU oscillator ratio16; no hardware timing/electrical equivalence claim'
    (folder/'execution.json').write_text(json.dumps(result,indent=2)+'\n')
    print('PASS: clocked FPGA SRAM/ROM, unchanged ROM IN.INIT, original 06B 124 comparisons')


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--components-only',action='store_true')
    run(parser.parse_args().components_only)
