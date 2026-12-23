"""Cold boot the original RDM through the exact prepared MiSTer RTL and PS/2 path."""
import json
from pathlib import Path
import re
import subprocess
import tempfile
import shutil
from build_mister import ROOT,PROJECT
from tools.microcode.media import rt11_files,sha256


def run():
    folder=ROOT/'reports/mister';inputs=json.loads((folder/'inputs.json').read_text())
    report=folder/'rdm-console.json';report.write_text('{"status":"incomplete"}\n')
    from scripts.run_rdm_console import simulate
    unit=folder/'rdm';unit.mkdir(exist_ok=True)
    tape=PROJECT/'rdm/cartridge.mem'
    peer=[str(ROOT/'tests/ka750/support/tu58_fpga_peer.sv'),str(PROJECT/'tu58.sv')]
    simulate(unit,'tu58_drive_tb',peer,['+TAPE='+str(tape)])
    negative=unit/'bad-checksum';negative.mkdir(exist_ok=True)
    simulate(negative,'tu58_drive_tb',peer,['+TAPE='+str(tape),'+BAD_CHECKSUM'],expect_pass=False)
    sources=[str(PROJECT/p) for p in inputs['source_files']]
    simulate(unit,'mister_rdm_mode_tb',sources,bench=ROOT/'tests/ka750/mister_rdm_mode_tb.sv',
             compile_args=['-DKA750_ROM','-I',str(PROJECT/'vax/inc'),'-I',str(PROJECT),'-I',str(ROOT/'tests/ka750')],cwd=PROJECT)
    replacement=PROJECT/'rdm/replacement.mem'
    replacement.write_text(''.join(f'{b:02x}\n' for b in (ROOT/'downloads/tu58/BE-S030M-DE.TAP').read_bytes()))
    output=Path(tempfile.mkdtemp(prefix='mister-rdm-',dir='/private/tmp' if Path('/private/tmp').is_dir() else '/tmp'))
    command=['verilator','--binary','--timing','-Wno-fatal','--top-module','mister_rdm_tb',
             '--Mdir',str(output),'-j','2','-DKA750_ROM','-I'+str(PROJECT/'vax/inc'),
             '-I'+str(PROJECT),'-I'+str(ROOT/'tests/ka750'),
             str(ROOT/'tests/ka750/mister_rdm_tb.sv')]+[str(PROJECT/p) for p in inputs['source_files']]
    with (folder/'rdm-compile.log').open('w')as log:
        compiled=subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,text=True,timeout=600,cwd=ROOT)
    compiled.check_returncode()
    with (folder/'rdm-console-test.log').open('w')as log:
        result=subprocess.run([str(output/'Vmister_rdm_tb'),'+REPLACEMENT='+str(replacement)],
                              cwd=PROJECT,stdout=log,stderr=subprocess.STDOUT,timeout=1800)
    result.check_returncode()
    log=(folder/'rdm-console-test.log').read_text()
    if 'PASS original RDM cold boot' not in log:raise ValueError('Missing RDM cold boot result')
    transcript=bytes(int(x,16) for x in re.findall(r'^TERM ([0-9a-fA-F]{2})',log,re.M))
    (folder/'rdm-terminal.txt').write_bytes(transcript)
    loaded=bytes(int(x,16) for x in (PROJECT/'rdm-loaded.mem').read_text().split())
    expected,meta=next((d,m)for d,m in rt11_files((ROOT/'downloads/tu58/BE-S029O-DE.TAP').read_bytes())if m['name']=='ECKAA.EXE')
    if loaded!=expected:raise ValueError('Loaded monitor differs from original cartridge')
    from check_mister_console import ppm_png
    ppm_png(PROJECT/'rdm-screen.ppm',folder/'rdm-screen.png')
    report.write_text(json.dumps({'status':'passed','source_revision':inputs['source_revision'],
        'simulator':subprocess.run(['verilator','--version'],capture_output=True,text=True,check=True).stdout.strip(),
        'cold_reset':True,'rdm_prompt':True,'mic_prompt':True,'monitor':meta,'loaded_sha256':sha256(loaded),
        'cartridge_download_verified':True,'cartridge_label_verified':True,'cartridge_eject_verified':True,
        'truncated_cartridge_rejected':True,'generated_source_sha256':inputs['generated_source_sha256'],
        'scope':'Actual sampled MiSTer emu, original 8085 firmware, synchronous ROM/RAM and synthesizable TU58, PS/2 and terminal. HPS/PLL and DDR backing are stimulus models; not a physical hardware test.'},indent=2)+'\n')
    shutil.rmtree(output)
    print('PASS: original RDM cold boot -> TE/C -> byte-identical ECKAA -> MIC> on synthesis RTL')


if __name__=='__main__':run()
