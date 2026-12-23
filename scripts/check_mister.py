"""Check the actual synthesis integration boundary with original DPM 008 code."""
import json
from pathlib import Path
import subprocess
import sys
ROOT=Path(__file__).resolve().parents[1]
sys.path[:0]=[str(ROOT),str(ROOT/'scripts')]
from build_mister import PROJECT
from tools.microcode.dcs import scramble, set_micro_parity



def run():
    report=ROOT/'reports/mister'
    inputs=json.loads((report/'inputs.json').read_text())
    sources=[str(PROJECT/p) for p in inputs['source_files'] if p!='emu.sv']
    from mister_programs import generate_vectors
    vectors=generate_vectors(report)
    (PROJECT/'wrapper-vectors.hex').write_text('\n'.join(f'{v:010x}' for v in vectors)+'\n')
    exe=report/'wrapper.vvp'
    command=['iverilog','-g2012','-DKA750_ROM','-I',str(PROJECT/'vax/inc'),'-I',str(PROJECT),
             '-s','mister_system_tb','-o',str(exe),
             str(ROOT/'tests/ka750/mister_system_tb.sv')]+sources
    result=subprocess.run(command,capture_output=True,text=True,timeout=60)
    (report/'wrapper-compile.log').write_text(result.stdout+result.stderr)
    result.check_returncode()
    result=subprocess.run(['vvp',str(exe),f'+vectors={len(vectors)}'],cwd=PROJECT,capture_output=True,text=True,timeout=300 if inputs.get('clocked_state_mapping') else 60)
    (report/'wrapper-test.log').write_text(result.stdout+result.stderr)
    print(result.stdout)
    result.check_returncode()
    observer=report/'status-observer.vvp'
    result=subprocess.run(['iverilog','-g2012','-s','status_capture_tb','-o',str(observer),
        str(ROOT/'tests/ka750/status_capture_tb.sv'),str(PROJECT/'status_capture.sv')],
        capture_output=True,text=True,timeout=30)
    (report/'status-observer-compile.log').write_text(result.stdout+result.stderr);result.check_returncode()
    result=subprocess.run(['vvp',str(observer)],capture_output=True,text=True,timeout=20)
    (report/'status-observer-test.log').write_text(result.stdout+result.stderr)
    print(result.stdout);result.check_returncode()


if __name__=='__main__':
    run()
    from check_fpga_state import run as check_state
    check_state()
    from check_front_panel import run as check_panel
    check_panel()
