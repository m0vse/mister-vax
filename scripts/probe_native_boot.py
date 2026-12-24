"""Attempt BOOT from a preserved TU58 using the original VAX ROM console."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess

from build_mister import ROOT, PROJECT
from check_rom_console import build_verilator


def run(tape_name, reuse=False, checkpoint=False, trace=False, budget=40000000,
        require_rom_copy=False, require_tape_read=False, require_tape_data=False,
        fast_tape=False, require_directory_copy=False, require_boot58=False,
        manual_loader=False, early_rom=False, require_prompt=False, require_vmb=False,
        automatic=False, db0=False, vms_kit=None, conversational=False, vms_queue=False, cmt098=False):
    if cmt098:
        if early_rom or automatic:
            raise ValueError("CMT098 requires the later ROM and manual B/800")
        require_vmb = True
    if vms_queue and (not vms_kit or conversational):
        raise ValueError("Queue probe requires --vms-kit and automatic VMS startup")
    if conversational and not vms_kit:
        raise ValueError("Conversational boot requires --vms-kit")
    if vms_kit:
        if db0:
            raise ValueError("Select only one DB0 image")
        vms_kit = Path(vms_kit).resolve()
        with vms_kit.open('rb') as image:
            kit_hash = hashlib.sha256()
            for data in iter(lambda: image.read(1048576), b''):
                kit_hash.update(data)
        if kit_hash.hexdigest() != 'fe97b031b646df4436119c121d234f1fdf1b79abcca175adbd4d622a04a7814f':
            raise ValueError("Expected the unmodified VAXVMS047A installation volume")
        db0 = True
    require_vmb = require_vmb or db0
    if automatic and (manual_loader or require_vmb):
        raise ValueError("Panel BOOT cannot specify /800")
    catalog=json.loads((ROOT/'firmware/cartridges.json').read_text())['cartridges']
    entries=[entry for entry in catalog if entry['file']==tape_name and entry['raw_tu58']]
    if len(entries)!=1:
        raise ValueError('Select a preserved raw TU58 image from the cartridge catalog')
    if (require_boot58 or require_vmb) and tape_name!='CON05.TAP':
        raise ValueError('The BOOT58 and VMB image checkpoints require CON05.TAP')
    require_prompt = require_prompt or require_vmb
    require_boot58 = require_boot58 or require_vmb
    manual_loader = manual_loader or require_vmb
    if early_rom and require_directory_copy:
        raise ValueError('The two-directory-sector checkpoint requires the later ROM')
    tape=(ROOT/'downloads/cartridges'/tape_name).read_bytes()
    digest=hashlib.sha256(tape).hexdigest()
    if len(tape)!=entries[0]['bytes'] or digest!=entries[0]['sha256']:
        raise ValueError('Boot tape hash mismatch')
    name='native-boot-checkpoint' if checkpoint else 'native-boot'
    if automatic:
        name+='-automatic'
    if fast_tape:
        name+='-fast-tape'
    if manual_loader:
        name+='-manual-loader'
    if early_rom:
        name+='-early-rom'
    if require_prompt:
        name+='-prompt'
    if require_vmb:
        name+='-vmb'
    if db0:
        name+='-vms-kit' if vms_kit else '-db0'
    if conversational:
        name+='-conversational'
    if vms_queue:
        name+='-queue'
    if cmt098:
        name+='-cmt098'
    report=ROOT/'reports/mister'/name
    report.mkdir(parents=True,exist_ok=True)
    tape_hex=report/'boot-tape.hex';tape_hex.write_text(''.join(f'{byte:02x}\n' for byte in tape))
    inputs_path=ROOT/'reports/mister/inputs.json'
    inputs=json.loads(inputs_path.read_text())
    if 'boot_roms' not in inputs:
        raise ValueError('Prepare the project with the MS750 bootstrap ROMs first')
    exe=build_verilator(report,reuse=reuse,fast_tape=fast_tape)
    log_path=report/'execution.log'
    command=[str(exe),'+VAX_BOOT_TAPE='+str(tape_hex),f'+VAX_BOOT_BUDGET={budget}']
    if cmt098:
        from check_pcs_load import prepare_pcs
        from pcs_console import deposits
        prefix=report/'cmt098'
        prepare_pcs(prefix,tape)
        prefix.with_suffix('.commands').write_text(''.join(line+'\n' for line in deposits(0xf00000)))
        command.append('+VAX_BOOT_PCS='+str(prefix))
    if vms_kit:
        if conversational:
            command.append('+VAX_BOOT_CONVERSATIONAL')
        if vms_queue:
            command.append('+VAX_BOOT_QUEUE')
        command.append('+VAX_BOOT_KIT='+str(vms_kit))
    elif db0:
        from make_rp06_test import boot_sector
        disk=report/'db0.hex'
        disk.write_text(''.join(f'{b:02x}\n' for b in boot_sector().ljust(8192,bytes(1))))
        command.append('+VAX_BOOT_DB0='+str(disk))
    if automatic:
        command.append('+VAX_BOOT_AUTOMATIC')
    if checkpoint:
        command.append('+VAX_BOOT_CHECKPOINT')
    if require_rom_copy:
        command.append('+VAX_BOOT_REQUIRE_COPY')
    if require_tape_read:
        command.append('+VAX_BOOT_REQUIRE_TAPE_READ')
    if require_tape_data:
        command.append('+VAX_BOOT_REQUIRE_TAPE_DATA')
    if require_directory_copy:
        command.append('+VAX_BOOT_REQUIRE_DIRECTORY_COPY')
    if require_boot58:
        command.append('+VAX_BOOT_REQUIRE_BOOT58')
    if require_prompt:
        command.append('+VAX_BOOT_REQUIRE_BOOT58_PROMPT')
    if require_vmb:
        command.append('+VAX_BOOT_REQUIRE_VMB_COPY')
    if manual_loader:
        command.append('+VAX_BOOT_MANUAL_LOADER')
    if early_rom:
        command.append('+VAX_BOOT_EARLY_ROM')
    if trace:
        command.append('+VAX_BOOT_TRACE')
    # The 190M-clock VMB load reached 44 of 68 tape reads in 40 minutes
    # on a shared runner. Keep its cycle bound and every copy assertion.
    wall_limit = 24000 if vms_queue else 9400 if db0 else 4500 if manual_loader and require_vmb else 2400
    if cmt098:
        wall_limit+=6000
    with log_path.open('w') as log:
        result=subprocess.run(command,cwd=PROJECT,
                              stdout=log,stderr=subprocess.STDOUT,timeout=wall_limit)
    log=log_path.read_text(errors='replace')
    summary=re.search(r'NATIVE BOOT PROBE (\d+) M clocks, CS=([0-9a-f]+) TU58 reads=(\d+) transcript=(.*?)(?=\n- |\Z)',log,re.S)
    evidence={'source_revision':inputs['source_revision'],'tape':tape_name,'tape_sha256':digest,
              'accelerated_tape_pacing':fast_tape,
              'automatic_panel_boot': automatic,
              'early_boot_rom':early_rom,
              'returncode':result.returncode,'probe_completed':bool(summary),
              'xb_tb_parity_completed':'BOOT CHECKPOINT:' in log,
              'ms750_bootstrap_entered':'BOOT PROM ENTRY:' in log,
              'ms750_rom_copy_verified':'BOOT COPY VERIFIED:' in log,
              'tu58_read_accepted':'BOOT TU58 READ:' in log,
              'tu58_payload_verified':'BOOT TU58 PAYLOAD VERIFIED:' in log,
              'boot58_entry_verified':'BOOT58 ENTRY VERIFIED:' in log,
              'db0_execution_verified':'DB0 EXECUTION VERIFIED:' in log,
              'vmb_entry_verified':'VMB ENTRY VERIFIED:' in log,
              'vmb_copy_verified':'VMB COPY VERIFIED:' in log,
              'boot58_entry_registers':dict(re.findall(r'BOOT58 REGISTER (R\d+)=([0-9a-f]+)',log)),
              'directory_ram_checks':{address:int(errors) for address,errors in
                                      re.findall(r'BOOT DIRECTORY (F600|F800): mismatch=(\d+)',log)}}
    reads=[{'offset':int(offset,16),'bytes':int(count),'mrsp':mrsp=='1'}
           for offset,count,mrsp in re.findall(r'BOOT TU58 READ: offset=([0-9a-f]+) count=(\d+) MRSP=([01])',log)]
    if vms_kit:
        evidence.update(kit_sha256=kit_hash.hexdigest(),
                        conversational=conversational,
                        queue_verified='VMS QUEUE VERIFIED:' in log,
                        sysboot_prompt_verified='SYSBOOT PROMPT VERIFIED:' in log,
                        sysboot_verified='SYSBOOT ENTRY VERIFIED:' in log)
    if cmt098:
        evidence['cmt098_verified']=all(marker in log for marker in (
            '02005FFF','PCS revision fetch 1862db24033104700ff1','020062FF',
            'CMT098 REBOOT VERIFIED:', 'VMB COPY VERIFIED:'))
    if reads:
        evidence.update(first_read=reads[0],read_commands=reads)
    if summary:
        evidence.update(microcycles=int(summary[1]),control_store=summary[2],
                        tape_reads=int(summary[3]),transcript=summary[4].strip(),
                        boot58_prompt='BOOT58>' in log)
    (report/'execution.json').write_text(json.dumps(evidence,indent=2)+'\n')
    print(json.dumps(evidence,indent=2))
    result.check_returncode()
    if cmt098 and not evidence['cmt098_verified']:
        raise RuntimeError('Missing CMT098 reboot or VMB copy evidence')
    if vms_queue and not evidence['queue_verified']:
        raise RuntimeError('Missing VMS queue insertion')
    if conversational and not evidence['sysboot_prompt_verified']:
        raise RuntimeError('Missing SYSBOOT prompt')
    if db0 and not (summary and evidence['vmb_entry_verified'] and
                    evidence['sysboot_verified' if vms_kit else 'db0_execution_verified']):
        raise RuntimeError('Incomplete DB0 execution evidence')


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--tape',default='CON05.TAP')
    parser.add_argument('--reuse',action='store_true')
    parser.add_argument('--checkpoint',action='store_true')
    parser.add_argument('--trace',action='store_true')
    parser.add_argument('--fast-tape',action='store_true',help='Use accelerated TU58 pacing in simulation')
    parser.add_argument('--require-rom-copy',action='store_true')
    parser.add_argument('--require-tape-read',action='store_true')
    parser.add_argument('--require-tape-data',action='store_true')
    parser.add_argument('--require-directory-copy',action='store_true')
    parser.add_argument('--require-boot58',action='store_true')
    parser.add_argument('--require-prompt',action='store_true',help='Require the complete BOOT58> prompt')
    parser.add_argument('--require-vmb',action='store_true',help='Load and verify CON05 VMB.EXE from BOOT58>')
    parser.add_argument('--manual-loader',action='store_true',help='Boot with B/800 to skip DEFBOO.CMD')
    parser.add_argument('--early-rom',action='store_true',help='Use the early MS750 bootstrap ROM')
    parser.add_argument('--budget',type=int,default=40000000)
    parser.add_argument('--automatic',action='store_true',help='Select BOOT on the front panel without console input')
    parser.add_argument('--db0',action='store_true',help='Require execution of the RP06 test boot sector via CON05 VMB')
    parser.add_argument('--vms-queue',action='store_true',help='Check the first VMS scheduler queue insertion with 8 MB and R5=80')
    parser.add_argument('--conversational', action='store_true', help='Use 8 MB and R5=81 and require SYSBOOT>')
    parser.add_argument('--vms-kit', type=Path, help='Check SYSBOOT.EXE entry on a private VAXVMS047A image')
    parser.add_argument('--cmt098',action='store_true',help='Load PCS750.BIN through BOOT58, verify revision 98 and reboot to load VMB')
    args=parser.parse_args();run(args.tape,args.reuse,args.checkpoint,args.trace,args.budget,
                                args.require_rom_copy,args.require_tape_read,args.require_tape_data,
                                args.fast_tape,args.require_directory_copy,args.require_boot58,
                                args.manual_loader,args.early_rom,args.require_prompt,args.require_vmb,args.automatic,args.db0,args.vms_kit,args.conversational,args.vms_queue,args.cmt098)
