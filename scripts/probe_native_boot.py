"""Attempt BOOT from a preserved TU58 using the original VAX ROM console."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

from build_mister import ROOT, PROJECT


def run(tape_name, reuse=False, checkpoint=False, trace=False, budget=50000000):
    catalog=json.loads((ROOT/'firmware/cartridges.json').read_text())['cartridges']
    entries=[entry for entry in catalog if entry['file']==tape_name and entry['raw_tu58']]
    if len(entries)!=1:
        raise ValueError('Select a preserved raw TU58 image from the cartridge catalog')
    tape=(ROOT/'downloads/cartridges'/tape_name).read_bytes()
    digest=hashlib.sha256(tape).hexdigest()
    if len(tape)!=entries[0]['bytes'] or digest!=entries[0]['sha256']:
        raise ValueError('Boot tape hash mismatch')
    report=ROOT/'reports/mister'/('native-boot-checkpoint' if checkpoint else 'native-boot');report.mkdir(parents=True,exist_ok=True)
    tape_hex=report/'boot-tape.hex';tape_hex.write_text(''.join(f'{byte:02x}\n' for byte in tape))
    inputs_path=ROOT/'reports/mister/inputs.json'
    inputs=json.loads(inputs_path.read_text())
    if 'boot_roms' not in inputs:
        raise ValueError('Prepare the project with the MS750 bootstrap ROMs first')
    bench=ROOT/'tests/ka750/mister_rom_console_tb.sv'
    fingerprint=hashlib.sha256(inputs_path.read_bytes()+bench.read_bytes())
    for dependency in ('front_panel_emu_tb.sv','mister_ddram_model.sv','support/mister_pll_model.sv'):
        fingerprint.update((bench.parent/dependency).read_bytes())
    fingerprint=fingerprint.hexdigest()[:16]
    build=Path(tempfile.gettempdir())/('mister-native-boot-'+fingerprint)
    exe=build/'Vmister_rom_console_tb'
    if not reuse or not exe.exists():
        build.mkdir(exist_ok=True)
        command=['verilator','--binary','--timing','-Wno-fatal','--top-module','mister_rom_console_tb',
                 '--Mdir',str(build),'-j','4','-DKA750_ROM','-I'+str(PROJECT/'vax/inc'),
                 '-I'+str(PROJECT),'-I'+str(bench.parent),str(bench)]
        command.extend(str(PROJECT/source) for source in inputs['source_files'])
        with (report/'compile.log').open('w') as log:
            subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,check=True,timeout=600)
    log_path=report/'execution.log'
    command=[str(exe),'+VAX_BOOT_TAPE='+str(tape_hex),f'+VAX_BOOT_BUDGET={budget}']
    if checkpoint:
        command.append('+VAX_BOOT_CHECKPOINT')
    if trace:
        command.append('+VAX_BOOT_TRACE')
    with log_path.open('w') as log:
        result=subprocess.run(command,cwd=PROJECT,
                              stdout=log,stderr=subprocess.STDOUT,timeout=2400)
    log=log_path.read_text(errors='replace')
    summary=re.search(r'NATIVE BOOT PROBE (\d+) M clocks, CS=([0-9a-f]+) TU58 reads=(\d+) transcript=(.*?)(?=\n- |\Z)',log,re.S)
    evidence={'source_revision':inputs['source_revision'],'tape':tape_name,'tape_sha256':digest,
              'returncode':result.returncode,'probe_completed':bool(summary),
              'xb_tb_parity_completed':'BOOT CHECKPOINT:' in log,
              'ms750_bootstrap_entered':'BOOT PROM ENTRY:' in log}
    if summary:
        evidence.update(microcycles=int(summary[1]),control_store=summary[2],
                        tape_reads=int(summary[3]),transcript=summary[4].strip())
    (report/'execution.json').write_text(json.dumps(evidence,indent=2)+'\n')
    print(json.dumps(evidence,indent=2))
    result.check_returncode()


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--tape',default='CON05.TAP')
    parser.add_argument('--reuse',action='store_true')
    parser.add_argument('--checkpoint',action='store_true')
    parser.add_argument('--trace',action='store_true')
    parser.add_argument('--budget',type=int,default=50000000)
    args=parser.parse_args();run(args.tape,args.reuse,args.checkpoint,args.trace,args.budget)
