"""Run the real ROM console through emu, keyboard, UBI and the actual CPU."""
import json,struct,subprocess,zlib
from build_mister import ROOT,PROJECT
from package_mister import PROGRAM_COMMANDS


def run():
    report=ROOT/'reports/mister';inputs=json.loads((report/'inputs.json').read_text())
    exe=report/'rom-console.vvp'
    result=subprocess.run(['iverilog','-g2012','-DKA750_ROM','-I',str(PROJECT/'vax/inc'),
        '-I',str(PROJECT),'-I',str(ROOT/'tests/ka750'),'-s','mister_rom_console_tb','-o',str(exe),
        str(ROOT/'tests/ka750/mister_rom_console_tb.sv')]+[str(PROJECT/p) for p in inputs['source_files']],
        capture_output=True,text=True,timeout=60)
    (report/'rom-console-compile.log').write_text(result.stdout+result.stderr);result.check_returncode()
    with (report/'rom-console-test.log').open('w') as log:
        result=subprocess.run(['vvp',str(exe)],cwd=PROJECT,stdout=log,stderr=subprocess.STDOUT,text=True,timeout=1800)
    print((report/'rom-console-test.log').read_text());result.check_returncode()
    values=(PROJECT/'rom-console-screen.ppm').read_text().split()
    if values[:4]!=['P3','640','480','255']:raise ValueError('Invalid console video capture')
    raw=bytes(map(int,values[4:]));assert len(raw)==640*480*3
    def chunk(kind,data):return struct.pack('>I',len(data))+kind+data+struct.pack('>I',zlib.crc32(kind+data)&0xffffffff)
    filtered=b''.join(b'\0'+raw[y*1920:(y+1)*1920] for y in range(480))
    png=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',640,480,8,2,0,0,0))
    (report/'rom-console-screen.png').write_bytes(png+chunk(b'IDAT',zlib.compress(filtered))+chunk(b'IEND',b''))
    (report/'rom-console.json').write_text(json.dumps({'status':'passed',
        'source_revision':inputs['source_revision'],'rom':inputs['rom'],
        'scope':'Original console microcode via maintenance entry; real PS/2 -> CPU -> UBI -> terminal path; START/CONTINUE MOVL/INCL/HALT subset in CMI RAM through MiSTer DDRAM; no full ISA, cold boot or ECC',
        'commands':['D/G 0 12345678','E/G 0','D/G 1 89ABCDEF','E/G 1','E/G 0','D/P 1000 12345678','D/P/L 5000 89ABCDEF','E/P/L 1000','D/P/B 1001 AA','D/P/W 1002 BEEF','D/P/L 5000 89ABCDEF','E/P/L 1000','E/P/L 5000','E/P/L 200000','E/P/L 1000']+PROGRAM_COMMANDS,
        'program_execution':{'start_pc':'00001008','continue_pc':'0000100B','r0_after_start':'12345678','r0_after_continue':'12345679','halt_code':'06'},
        'hardware_tested':False},indent=2)+'\n')


if __name__=='__main__':run()
