"""Check the actual synthesis integration boundary with original DPM 008 code."""
import json
from pathlib import Path
import subprocess
import sys
ROOT=Path(__file__).resolve().parents[1]
sys.path[:0]=[str(ROOT),str(ROOT/'scripts')]
from build_mister import PROJECT
from tools.microcode.dcs import scramble, set_micro_parity

# ECKAA DCS_BIT_MAP, also independently wired in control_store_pins.v.
MAPPING=[68,26,30,70,29,69,0,1,2,3,4,5,6,7,25,35,20,59,11,9,23,22,17,21,
         73,16,58,14,13,18,57,15,56,54,45,75,49,76,33,41,34,72,74,78,48,38,
         47,43,63,53,64,55,40,62,61,39,24,60,10,12,31,28,27,8,42,44,52,67,
         79,37,36,65,71,51,66,50,77,32,46,19]


def run():
    report=ROOT/'reports/mister'
    inputs=json.loads((report/'inputs.json').read_text())
    sources=[str(PROJECT/p) for p in inputs['source_files'] if p!='emu.sv']
    vectors=[]
    def write(a,d): vectors.append((1<<32)|(a<<16)|d)
    def check(a,d,mask=255): vectors.append((2<<32)|(a<<16)|(mask<<8)|d)
    # Original ECKAB 008's four logical microinstructions, with its six
    # documented patterns inserted into the complemented long-literal field.
    for pattern in (0xaaaaaaaa,0x55555555,0x33333333,0x0f0f0f0f,0x00ff00ff,0x0000ffff):
        start=len(vectors)
        vectors.append(3<<32)
        write(0xf81d,0x05)
        write(0xf802,0x60);write(0xf81e,0x40);write(0xf81e,0)
        words=[(0xc8000364030004701801,0x77),
               ((0x78002aaaaaaa84701802 & ~(((1<<32)-1)<<31)) | ((pattern^0xffffffff)<<31),0x77),
               (0x0800004703d404701803,0x67),(0xc8000364030004701804,0x73)]
        write(0xf801,0)
        for word,cf in words:
            write(0xf800,cf)
            for byte in scramble(set_micro_parity(word),MAPPING).to_bytes(10,'little'):
                write(0xf800,byte)
        write(0xf801,0)
        for a,d in ((0xf802,0xea),(0xf802,0xe8),(0xf804,0),(0xf805,0x18),
                    (0xf802,0xa8),(0xf802,0xe8),(0xf802,0x60),(0xf804,0),(0xf805,0)):
            write(a,d)
        check(0xf827,1,63)
        write(0xf802,0)
        check(0xf806,0x80,0x80);check(0xf827,4,63)
        check(0xf822,3);check(0xf823,0x18,63)
        for i,b in enumerate(pattern.to_bytes(4,'little')): check(0xf830+i,b)
        # A hardware-loadable smoke program uses the same verified register
        # writes. Select WH byte0 at the end for the status screen readback.
        commands=[v for v in vectors[start:] if v>>32==1]
        payload=b''.join(((v>>16)&65535).to_bytes(2,'little')+bytes([v&255]) for v in commands)
        (report/f'literal-{pattern:08x}.RDM').write_bytes(payload+b'\x30\xf8\x00')
    vectors.append(255<<32)
    (PROJECT/'wrapper-vectors.hex').write_text('\n'.join(f'{v:010x}' for v in vectors)+'\n')
    exe=report/'wrapper.vvp'
    command=['iverilog','-g2012','-DKA750_ROM','-I',str(PROJECT/'vax/inc'),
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
