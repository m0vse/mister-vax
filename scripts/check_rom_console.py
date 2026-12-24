"""Run the real ROM console through emu, keyboard, UBI and the actual CPU."""
import argparse,hashlib,json,subprocess,tempfile
from pathlib import Path
from build_mister import ROOT,PROJECT
from package_mister import PROGRAM_COMMANDS, REGISTER_COMMANDS, MEMORY_COMMANDS, UBI_COMMANDS, UBI_DMA_COMMANDS, MS750_COMMANDS


def build_verilator(report, reuse=True, fast_tape=False, fp750=False):
    inputs_path=ROOT/'reports/mister/inputs.json'
    inputs=json.loads(inputs_path.read_text())
    bench=ROOT/'tests/ka750/mister_rom_console_tb.sv'
    fingerprint=hashlib.sha256(inputs_path.read_bytes()+bench.read_bytes())
    for dependency in ('front_panel_emu_tb.sv','mister_ddram_model.sv','support/mister_pll_model.sv'):
        fingerprint.update((bench.parent/dependency).read_bytes())
    tape_options=['-GTAPE_CHARACTER_CYCLES=2048','-GTAPE_TURNAROUND_CYCLES=32768'] if fast_tape else []
    if fp750:
        tape_options.append('-GFP750_CONTROL=1')
    fingerprint.update(' '.join(tape_options).encode())
    build=Path(tempfile.gettempdir())/('mister-rom-console-'+fingerprint.hexdigest()[:16])
    exe=build/'Vmister_rom_console_tb'
    if not reuse or not exe.exists():
        build.mkdir(exist_ok=True)
        command=['verilator','--binary','--timing','-Wno-fatal','--top-module','mister_rom_console_tb',
                 '--Mdir',str(build),'-j','4','-DKA750_ROM','-I'+str(PROJECT/'vax/inc'),
                 '-I'+str(PROJECT),'-I'+str(bench.parent),str(bench)]
        command.extend(tape_options)
        command.extend(str(PROJECT/source) for source in inputs['source_files'])
        with (report/'rom-console-compile.log').open('w') as log:
            subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,check=True,timeout=600)
    return exe


def run(verilator=False):
    report=ROOT/'reports/mister';inputs=json.loads((report/'inputs.json').read_text())
    if verilator:
        command=[str(build_verilator(report))]
    else:
        exe=report/'rom-console.vvp'
        result=subprocess.run(['iverilog','-g2012','-DKA750_ROM','-I',str(PROJECT/'vax/inc'),
            '-I',str(PROJECT),'-I',str(ROOT/'tests/ka750'),'-s','mister_rom_console_tb','-o',str(exe),
            str(ROOT/'tests/ka750/mister_rom_console_tb.sv')]+[str(PROJECT/p) for p in inputs['source_files']],
            capture_output=True,text=True,timeout=60)
        (report/'rom-console-compile.log').write_text(result.stdout+result.stderr);result.check_returncode()
        command=['vvp',str(exe)]
    with (report/'rom-console-test.log').open('w') as log:
        result=subprocess.run(command,cwd=PROJECT,stdout=log,stderr=subprocess.STDOUT,text=True,timeout=2400)
    print((report/'rom-console-test.log').read_text());result.check_returncode()
    from check_mister_console import ppm_png
    ppm_png(PROJECT/'rom-console-screen.ppm',report/'rom-console-screen.png')
    (report/'rom-console.json').write_text(json.dumps({'status':'passed',
        'source_revision':inputs['source_revision'],'rom':inputs['rom'],
        'simulator':'verilator' if verilator else 'iverilog',
        'scope':'Power-up at CCS zero, microverify and HALT 16; real PS/2 -> CPU -> UBI -> terminal path; START/CONTINUE MOVL/INCL/HALT subset in CMI RAM through MiSTer DDRAM; no full ISA or disk boot',
        'commands':REGISTER_COMMANDS+MEMORY_COMMANDS+UBI_COMMANDS+UBI_DMA_COMMANDS+MS750_COMMANDS+PROGRAM_COMMANDS,
        'program_execution':{'start_pc':'00001008','continue_pc':'0000100B','r0_after_start':'12345678','r0_after_continue':'12345679','halt_code':'06'},
        'hardware_tested':False},indent=2)+'\n')


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--verilator',action='store_true')
    parser.add_argument('--fp750', action='store_true', help='Run native FP750 arithmetic using Verilator')
    args=parser.parse_args()
    if args.fp750:
        report=ROOT/'reports/mister/fp750-console'
        report.mkdir(exist_ok=True)
        exe=build_verilator(report,fp750=True)
        result=subprocess.run([exe],cwd=PROJECT,capture_output=True,text=True,timeout=2400)
        output=result.stdout+result.stderr
        (report/'execution.log').write_text(output)
        print(output)
        result.check_returncode()
        if 'PASS FP750 console arithmetic and WBUS results' not in output:
            raise RuntimeError('Missing FP750 execution evidence')
    else:
        run(args.verilator)
