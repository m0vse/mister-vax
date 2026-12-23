"""Cold boot the original RDM through the exact prepared MiSTer RTL and PS/2 path."""
import json
from pathlib import Path
import re
import subprocess
import tempfile
import shutil
from concurrent.futures import ThreadPoolExecutor
from build_mister import ROOT,PROJECT
from tools.microcode.media import rt11_files,sha256

PATTERNS=(0xaaaaaaaa,0x55555555,0x33333333,0x0f0f0f0f,0x00ff00ff,0x0000ffff)


def wbus_readbacks(log):
    return [(int(a,16),int(d,16)) for a,d in re.findall(r'^DIAG READ (f83[0-3]) ([0-9a-fA-F]{2})$',log,re.M)]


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
    simulate(unit,'tristate_startup_tb',[],bench=ROOT/'tests/ka750/tristate_startup_tb.sv',
             compile_args=['-I',str(PROJECT/'vax/inc')])
    simulate(unit,'rdm_recovery_tb',sources,bench=ROOT/'tests/ka750/rdm_recovery_tb.sv',
             compile_args=['-DKA750_ROM','-I',str(PROJECT/'vax/inc'),'-I',str(PROJECT)],cwd=PROJECT)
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
    # Both cold boots use identical firmware and the same compiled RTL.
    # The fault run writes only its own log; the normal run captures RAM
    # and screenshots. Independent simulations use separate CPU cores.
    def execute(log_name, arguments, workdir):
        workdir.mkdir()
        for directory in ('rdm', 'rom', 'diagnostics', 'panel'):
            (workdir/directory).symlink_to(PROJECT/directory, target_is_directory=True)
        with (folder/log_name).open('w') as log:
            subprocess.run([str(output/'Vmister_rdm_tb')]+arguments,
                           cwd=workdir,stdout=log,stderr=subprocess.STDOUT,
                           timeout=1800,check=True)
    normal_dir=output/'normal'
    with ThreadPoolExecutor(max_workers=2) as pool:
        normal=pool.submit(execute,'rdm-console-test.log',['+REPLACEMENT='+str(replacement)],normal_dir)
        fault=pool.submit(execute,'rdm-wbus-fault-test.log',['+NO_MANUAL_WH=1'],output/'fault')
        normal.result()
        fault.result()
    log=(folder/'rdm-console-test.log').read_text()
    if 'PASS original RDM cold boot' not in log:raise ValueError('Missing RDM cold boot result')
    transcript=bytes(int(x,16) for x in re.findall(r'^TERM ([0-9a-fA-F]{2})',log,re.M))
    (folder/'rdm-terminal.txt').write_bytes(transcript)
    if (b'MIC>DI TE:3 3' not in transcript or b'DPM(L0002)-V09.01' not in transcript
        or not transcript.endswith(b'\r\n03,\r\nMIC>') or transcript.count(b'MIC>')!=2
        or b'?' in transcript or b'UNEXPECTED CLOCK' in transcript):
        raise ValueError('Original monitor did not complete WBUS test 003 cleanly: '+repr(transcript))
    expected_reads=[(0xf830+i,(word>>(8*i))&255) for word in PATTERNS for i in range(4)]
    if wbus_readbacks(log)!=expected_reads:raise ValueError('Missing/incorrect native six-pattern WH readback')
    maintenance=[int(x,16) for x in re.findall(r'^DIAG WRITE f81d ([0-9a-fA-F]{2}) ',log,re.M)]
    if sum(maintenance[i:i+4]==[0x15,0x1d,0x15,0x05] for i in range(len(maintenance)))!=6:
        raise ValueError('Original WBUS maintenance-strobe sequence did not execute six times')
    loaded=bytes(int(x,16) for x in (normal_dir/'rdm-loaded.mem').read_text().split())
    expected,meta=next((d,m)for d,m in rt11_files((ROOT/'downloads/tu58/BE-S029O-DE.TAP').read_bytes())if m['name']=='ECKAA.EXE')
    if loaded!=expected:raise ValueError('Loaded monitor differs from original cartridge')
    from check_mister_console import ppm_png
    for name in ('rdm-screen','rdm-screen-132'):
        source=normal_dir/(name+'.ppm')
        try:
            ppm_png(source,folder/(name+'.png'))
        except Exception:
            shutil.copy2(source,folder/(name+'.ppm'))
            raise
    # Reboot the same unmodified firmware with the repaired manual capture
    # disabled. Require the monitor's original compare failure at TPC 005C,
    # rather than counting a timeout or an unrelated CPU/clock error as success.
    fault_log=(folder/'rdm-wbus-fault-test.log').read_text()
    fault_text=bytes(int(x,16) for x in re.findall(r'^TERM ([0-9a-fA-F]{2})',fault_log,re.M))
    (folder/'rdm-wbus-fault-terminal.txt').write_bytes(fault_text)
    if (not re.search(rb'\?ERROR:\s*005C\s+TEST:\s*03\s+SUBTEST:\s*01',fault_text)
        or b'END OF PASS ' in fault_text or b'UNEXPECTED CLOCK' in fault_text
        or wbus_readbacks(fault_log)!=[(0xf830+i,0) for i in range(4)]):
        raise ValueError('Manual WH fault was not detected by the original WBUS comparison: '+repr(fault_text))
    report.write_text(json.dumps({'status':'passed','source_revision':inputs['source_revision'],
        'simulator':subprocess.run(['verilator','--version'],capture_output=True,text=True,check=True).stdout.strip(),
        'cold_reset':True,'rdm_prompt':True,'mic_prompt':True,'monitor':meta,'loaded_sha256':sha256(loaded),
        'wbus_test':{'command':'DI TE:3 3','test':3,'status':'passed','returned_to_mic':True,
                     'comparisons':[{'expected':word,'received':word,'passed':True} for word in PATTERNS],
                     'manual_capture_fault_detected':True,'fault_error':'005C','fault_received':0},
        'cartridge_download_verified':True,'cartridge_label_verified':True,'cartridge_eject_verified':True,
        'terminal_columns':[80,132],
        'video':{'width':1024,'height':768,'aspect':[4,3],'pixel_clock_mhz':65,
                 'core_clock_mhz':25,'rows':24,'panel_native_size':[1024,208]},
        'truncated_cartridge_rejected':True,'generated_source_sha256':inputs['generated_source_sha256'],
        'scope':'Actual sampled MiSTer emu, original 8085 firmware, synchronous ROM/RAM and synthesizable TU58, PS/2 and terminal. HPS/PLL and DDR backing are stimulus models; not a physical hardware test.'},indent=2)+'\n')
    shutil.rmtree(output)
    print('PASS: original RDM -> TE/C -> ECKAA -> DI TE:3 3, six WH comparisons and original monitor fault detection on synthesis RTL')


if __name__=='__main__':run()
