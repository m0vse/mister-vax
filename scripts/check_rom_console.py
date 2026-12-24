"""Run the real ROM console through emu, keyboard, UBI and the actual CPU."""
import json,struct,subprocess,zlib
from build_mister import ROOT,PROJECT
from package_mister import PROGRAM_COMMANDS, REGISTER_COMMANDS, MEMORY_COMMANDS, UBI_COMMANDS, UBI_DMA_COMMANDS, MS750_COMMANDS


def run():
    report=ROOT/'reports/mister';inputs=json.loads((report/'inputs.json').read_text())
    exe=report/'rom-console.vvp'
    result=subprocess.run(['iverilog','-g2012','-DKA750_ROM','-I',str(PROJECT/'vax/inc'),
        '-I',str(PROJECT),'-I',str(ROOT/'tests/ka750'),'-s','mister_rom_console_tb','-o',str(exe),
        str(ROOT/'tests/ka750/mister_rom_console_tb.sv')]+[str(PROJECT/p) for p in inputs['source_files']],
        capture_output=True,text=True,timeout=60)
    (report/'rom-console-compile.log').write_text(result.stdout+result.stderr);result.check_returncode()
    with (report/'rom-console-test.log').open('w') as log:
        result=subprocess.run(['vvp',str(exe)],cwd=PROJECT,stdout=log,stderr=subprocess.STDOUT,text=True,timeout=2400)
    print((report/'rom-console-test.log').read_text());result.check_returncode()
    from check_mister_console import ppm_png
    ppm_png(PROJECT/'rom-console-screen.ppm',report/'rom-console-screen.png')
    (report/'rom-console.json').write_text(json.dumps({'status':'passed',
        'source_revision':inputs['source_revision'],'rom':inputs['rom'],
        'scope':'Original console microcode via maintenance entry; real PS/2 -> CPU -> UBI -> terminal path; START/CONTINUE MOVL/INCL/HALT subset in CMI RAM through MiSTer DDRAM; no full ISA, cold boot or ECC',
        'commands':REGISTER_COMMANDS+MEMORY_COMMANDS+UBI_COMMANDS+UBI_DMA_COMMANDS+MS750_COMMANDS+PROGRAM_COMMANDS,
        'program_execution':{'start_pc':'00001008','continue_pc':'0000100B','r0_after_start':'12345678','r0_after_continue':'12345679','halt_code':'06'},
        'hardware_tested':False},indent=2)+'\n')


if __name__=='__main__':run()
