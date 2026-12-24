"""Package an existing, verified CI image; never synthesize or patch its RBF."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import sys
import zipfile

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'scripts'))
from check_mister_timing import validate

REGISTER_COMMANDS=['D/G 0 12345678','E/G 0','D/G 1 89ABCDEF','E/G 1','E/G 0']
MEMORY_COMMANDS=['D/P 1000 12345678','D/P/L 5000 89ABCDEF','E/P/L 1000',
    'D/P/B 1001 AA','D/P/W 1002 BEEF','D/P/L 5000 89ABCDEF',
    'E/P/L 1000','E/P/L 5000','E/P/L 200000','E/P/L 1000']
UBI_COMMANDS=['D/P/L F30800 82601234','E/P/L F30800','D/P/L F30FFC 800000AA',
              'E/P/L F30FFC','E/P/L F30800']
UBI_DMA_COMMANDS=['D/P/L F30800 80000002','D/P/L 400 11223344','D/P/L FFF460 A55A0002',
    'D/P/W FFF464 5','D/P/W FFF464 0','D/P/L 4400 0','E/P/L 400',
    'D/P/L FFF460 00000002','D/P/W FFF464 1','D/P/W FFF464 0','E/P/L FFF460']
MS750_COMMANDS=['E/P/L F20008','E/P/L F20400','E/P/L F20500','E/P/L F20600',
                'E/P/L F20700','E/P/L F20400']
PROGRAM_COMMANDS=['D/P/L 1000 56788FD0','D/P/L 1004 00501234',
    'D/P/L 1008 000050D6','S 1000','E/G 0','C','E/G 0']

PATTERNS=(0xaaaaaaaa,0x55555555,0x33333333,0x0f0f0f0f,0x00ff00ff,0x0000ffff)
SELECTORS={**{f'wh-byte-{i}':0xf830+i for i in range(4)},
           'clock-status':0xf806,'trace-low':0xf822,'trace-high':0xf823,'execute-pointer':0xf827}


def read_json(path):return json.loads(path.read_text())
def json_bytes(value):return (json.dumps(value,indent=2,sort_keys=True)+'\n').encode()
def digest(data):return hashlib.sha256(data).hexdigest()


def validate_inputs(fit,diagnostics,run,allow_feature_build=False):
    inputs=read_json(fit/'inputs.json')
    if inputs!=read_json(diagnostics/'inputs.json'):raise ValueError('Fit/simulation manifests differ')
    revision=inputs['source_revision']
    if not re.fullmatch(r'[0-9a-f]{40}',revision):raise ValueError('Invalid source revision')
    if (run.get('status'),run.get('conclusion'),run.get('head_sha'))!=('completed','success',revision):
        raise ValueError('Source CI run must have succeeded at the fitted revision')
    if run.get('repository',{}).get('full_name')!='m0vse/mister-vax':raise ValueError('Wrong source repository')
    if run.get('head_branch')!='main' and not allow_feature_build:
        raise ValueError('A feature build requires explicit --allow-feature-build')
    if run.get('path')!='.github/workflows/mister-fit.yml':raise ValueError('Wrong source workflow')
    if run.get('html_url')!=f'https://github.com/m0vse/mister-vax/actions/runs/{run["id"]}':
        raise ValueError('Invalid source CI URL')
    result=read_json(fit/'result.json')
    validate(result,(fit/'vax750.sta.rpt').read_text())
    rom=read_json(diagnostics/'memory-regression/execution.json')
    if rom.get('status')!='passed' or len(rom.get('comparisons',[]))!=124:
        raise ValueError('Missing original ROM/06B evidence')
    if any(c.get('passed') is not True for c in rom['comparisons']):raise ValueError('Failed 06B comparison')
    if rom.get('project_source_revision')!=revision or rom.get('project_source_sha256')!=inputs['generated_source_sha256']:
        raise ValueError('ROM/06B evidence belongs to different RTL')
    suite=read_json(diagnostics/'state-diagnostics/execution.json')
    if (suite.get('status'),suite.get('candidate_passes'),suite.get('existing_failures'))!=('no-regressions',40,[0x24]):
        raise ValueError('Unexpected FPGA diagnostic baseline')
    if len(suite.get('tests',[]))!=41 or any(r.get('regression') for r in suite['tests']):
        raise ValueError('Incomplete/regressed FPGA diagnostic suite')
    if suite.get('source_revision')!=revision:raise ValueError('Diagnostic suite revision differs')
    if sum(r['candidate']['status']=='passed' for r in suite['tests'])!=40:
        raise ValueError('Diagnostic pass count differs from individual results')
    if 'console_boot.sv' in inputs['generated_source_sha256']:
        console=read_json(fit/'rom-console.json')
        commands=REGISTER_COMMANDS+(MEMORY_COMMANDS if 'ram_slave.sv' in inputs['generated_source_sha256'] else [])
        if 'ubi/ubi_registers.sv' in inputs['generated_source_sha256']:commands+=UBI_COMMANDS
        if 'ubi/ubi_dma.sv' in inputs['generated_source_sha256']:commands+=UBI_DMA_COMMANDS
        if 'ms750_control.sv' in inputs['generated_source_sha256']:commands+=MS750_COMMANDS
        if 'ubi/psl.v' in inputs['generated_source_sha256']:commands+=PROGRAM_COMMANDS
        if (console.get('status')!='passed' or console.get('source_revision')!=revision
                or console.get('rom')!=inputs.get('rom')
                or console.get('commands')!=commands):
            raise ValueError('Missing/mismatched original ROM console evidence')
    if 'rdm_system.sv' in inputs['generated_source_sha256']:
        rdm=read_json(fit/'rdm-console.json')
        if (rdm.get('status')!='passed' or rdm.get('source_revision')!=revision
                or rdm.get('generated_source_sha256')!=inputs['generated_source_sha256']
                or not all(rdm.get(key) is True for key in ('cold_reset','mic_prompt','cartridge_download_verified','cartridge_label_verified','cartridge_eject_verified','truncated_cartridge_rejected'))
                or rdm.get('loaded_sha256')!='a443a5a18133057646aa46e87f2ebfdcc56021be4d029e5ee9ae944e7b8952da'):
            raise ValueError('Missing/mismatched native RDM/TU58 boot evidence')
    for directory,key in [('native-dpm','native_dpm_spans'),('native-mic-board','native_mic_spans')]:
        for span in inputs.get(key,[]):
            start,end=int(span['start'],16),int(span['end'],16)
            native=read_json(fit/directory/f'{start:03x}-{end:03x}'/'execution.json')
            if (native.get('status')!='passed' or native.get('passed') is not True
                    or native.get('source_revision')!=revision
                    or native.get('generated_source_sha256')!=inputs['generated_source_sha256']
                    or native.get('firmware_verified') is not True
                    or native.get('printed_tests')!=[f'{test:03X}' for test in range(start,end+1)]):
                board='DPM' if directory=='native-dpm' else 'MIC'
                raise ValueError(f'Missing/mismatched native {board} span evidence')
            if directory=='native-mic-board' and native.get('cartridge')!='BE-S030M-DE.TAP':
                raise ValueError('Native MIC span evidence has the wrong cartridge')
            if directory=='native-dpm' and start==1:
                probe=native.get('pcs_installed_probe',{})
                if probe.get('passed') is not True or [event.upper() for event in probe.get('transactions',[])]!=[
                        'PCS WRITE F08000 000AAAAA','PCS READ F08000 000AAAAA',
                        'PCS WRITE F0C000 00000001','PCS BITMAP 8192 END F07FFC'] or probe.get('monitor_va')!='00F07FFC':
                    raise ValueError('Missing original PCS readback and bitmap sweep evidence')
    if not (fit/'vax750.rbf').stat().st_size:raise ValueError('Empty RBF')
    return inputs,result,rom,suite


def payloads(fit,diagnostics,run,allow_feature_build=False):
    inputs,result,rom,suite=validate_inputs(fit,diagnostics,run,allow_feature_build)
    console='console_video.sv' in inputs['generated_source_sha256']
    firmware_console='console_boot.sv' in inputs['generated_source_sha256']
    main_ram='ram_slave.sv' in inputs['generated_source_sha256']
    program_execution='ubi/psl.v' in inputs['generated_source_sha256']
    rdm_console='rdm_system.sv' in inputs['generated_source_sha256']
    short=inputs['source_revision'][:7]
    date=run['created_at'][:10].replace('-','')
    if not re.fullmatch(r'\d{8}',date):raise ValueError('Invalid CI build date')
    rbf=f'_Computer/VAX750_{date}_{short}.rbf'
    files={rbf:(fit/'vax750.rbf').read_bytes(),
           'guide/front-panel.png':(fit/'front-panel.png').read_bytes(),
           'evidence/inputs.json':json_bytes(inputs),'evidence/timing.json':json_bytes(result),
           'evidence/timequest.rpt':(fit/'vax750.sta.rpt').read_bytes(),
           'evidence/source-ci.json':json_bytes(run),
           'evidence/rom-and-06b.json':json_bytes(rom),
           'evidence/fpga-diagnostics.json':json_bytes(suite)}
    if console:files['guide/console-screen.png']=(fit/'console-screen.png').read_bytes()
    else:files['guide/bus-monitor.svg']=(ROOT/'docs/images/bus-monitor-guide.svg').read_bytes()
    if firmware_console:
        files['guide/rom-console-screen.png']=(fit/'rom-console-screen.png').read_bytes()
        files['evidence/rom-console.json']=json_bytes(read_json(fit/'rom-console.json'))
        files['evidence/rom-console-test.log']=(fit/'rom-console-test.log').read_bytes()
    if rdm_console:
        from fetch_cartridges import run as verify_cartridges
        catalog=verify_cartridges()
        if catalog!=inputs['cartridge_catalog']:raise ValueError('Cartridge catalog differs from fitted labels')
        files['guide/rdm-screen.png']=(fit/'rdm-screen.png').read_bytes()
        if 'diagnostics/font132.hex' in inputs['configuration_sha256'] or 'diagnostics/font-hd.hex' in inputs['configuration_sha256']:
            files['guide/rdm-screen-132.png']=(fit/'rdm-screen-132.png').read_bytes()
            if 'diagnostics/font-hd.hex' in inputs['configuration_sha256']:
                files['licenses/x11-fixed-NOTICE.md']=(ROOT/'third_party/x11-fixed/NOTICE.md').read_bytes()
            else:files['licenses/tom-thumb-NOTICE.md']=(ROOT/'third_party/tom-thumb/NOTICE.md').read_bytes()
        files['evidence/rdm-console.json']=(fit/'rdm-console.json').read_bytes()
        files['evidence/rdm-console-test.log']=(fit/'rdm-console-test.log').read_bytes()
        files['evidence/cartridges.json']=json_bytes(catalog)
        for entry in catalog['cartridges']:
            if not entry['raw_tu58']:continue
            files['games/VAX750/Cartridges/'+entry['category']+'/'+entry['file']]=(ROOT/'downloads/cartridges'/entry['file']).read_bytes()
    native_commands=[]
    mic_commands=[]
    for directory,key,commands in [('native-dpm','native_dpm_spans',native_commands),
                                    ('native-mic-board','native_mic_spans',mic_commands)]:
        for span in inputs.get(key,[]):
            start,end=int(span['start'],16),int(span['end'],16)
            name=f'{start:03x}-{end:03x}'
            source=fit/directory/name
            files[f'evidence/{directory}-{name}.json']=(source/'execution.json').read_bytes()
            files[f'evidence/{directory}-{name}.txt']=(source/'terminal.txt').read_bytes()
            commands.append(f'`DI TE:{start:X} {end:X}`')
    programs=[]
    for pattern in PATTERNS:
        name=f'literal-{pattern:08x}.RDM';data=(fit/name).read_bytes()
        if len(data)!=183 or data[-3:]!=bytes.fromhex('30f800'):
            raise ValueError('Unexpected diagnostic register program: '+name)
        files['games/VAX750/Diagnostics/CPU/'+name]=data
        programs.append({'file':name,'holding_hex':f'{pattern:08X}',
                         'bytes_low_to_high':[f'{b:02X}' for b in pattern.to_bytes(4,'little')]})
    for name,address in SELECTORS.items():
        files[f'games/VAX750/Diagnostics/Inspect/{name}.RDM']=address.to_bytes(2,'little')+b'\0'
    suffix='' if console else '-legacy'
    guide_path=ROOT/('docs/mister-cmi-ram-guide.md' if main_ram else 'docs/mister-rom-console-guide.md' if firmware_console else f'docs/mister-test-guide{suffix}.md')
    guide=guide_path.read_text()
    guide=guide.replace('@REVISION@',inputs['source_revision']).replace('@CI_URL@',run['html_url']).replace('@RBF@',rbf).replace('@SHORT@',short)
    if program_execution:
        guide=guide.replace('Virtual memory, START, CONTINUE and\nBOOT remain further bring-up work;',
            'START and CONTINUE support the included MOV/INC/HALT test. Virtual memory,\nfull instruction support and BOOT remain further bring-up work;')
        guide=guide.replace('## Reset and diagnostics',
            (ROOT/'docs/mister-program-test.md').read_text()+'\n## Reset and diagnostics',1)
    if rdm_console:
        files['Scripts/vax750-ssh.sh']=(ROOT/'scripts/vax750-ssh.sh').read_bytes()
        files['VAX-CONSOLE-AND-SMOKE-TESTS.md']=guide.encode()
        guide=(ROOT/'docs/mister-rdm-guide.md').read_text().replace('@REVISION@',inputs['source_revision']).replace('@CI_URL@',run['html_url']).replace('@RBF@',rbf)
    native_guide=('Verified additional native diagnostic spans: '+', '.join(native_commands)+'. '
                  'The monitor should print each test number and return to MIC>.' if native_commands else '')
    if mic_commands:
        native_guide+=' On the MIC cartridge BE-S030M-DE, the verified spans are '+', '.join(mic_commands)+'.'
    guide=guide.replace('@NATIVE_DPM@',native_guide)
    files['README-FIRST.md']=guide.encode()
    files['TEST-RESULTS.md']=(ROOT/('docs/mister-cmi-ram-results.md' if main_ram else 'docs/mister-rom-console-results.md' if firmware_console else f'docs/mister-test-results{suffix}.md')).read_bytes().replace(b'@REVISION@',inputs['source_revision'].encode())
    manifest={'format':1,'source_revision':inputs['source_revision'],'source_run':run['id'],
              'source_ci':run['html_url'],'source_branch':run['head_branch'],
              'rbf':rbf,'hardware_tested':False,'built_in_cpu_tests':console,'original_rom_console':firmware_console,'cmi_main_ram':main_ram,
              'start_continue_ram_program':program_execution,'original_rdm_console':rdm_console,
              'rdm_tu58_monitor_boot':rdm_console,'native_dpm_spans':inputs.get('native_dpm_spans',[]),
              'native_mic_spans':inputs.get('native_mic_spans',[]),'preserved_cartridges':len(inputs.get('cartridge_catalog',{}).get('cartridges',[])),
              'ram_sizes_bytes':([131072,262144,524288,1048576,2097152,4194304,8388608,14680064] if main_ram else []),
              'default_ram_bytes':2097152 if main_ram else None,
              'scope':('Original RDM cold boot and TU58 ECKAA-to-MIC> monitor, plus VAX maintenance console and selectable RAM; no VAX cold/OS boot' if rdm_console else 'Original ROM console and selectable CMI RAM through MiSTer DDR3, local keyboard and terminal; no cold boot or OS boot' if main_ram else 'Original ROM console through maintenance entry, local keyboard and terminal; CPU smoke tests; no cold boot or CMI RAM' if firmware_console else 'One-action original CPU smoke tests with 54 comparisons and combined panel/console' if console else
                       'Manual CPU long-literal smoke tests and front-panel checks; no OS boot or full on-board self-test'),
              'packager_sha256':digest(Path(__file__).read_bytes()),'programs':programs,
              'files':{name:{'bytes':len(data),'sha256':digest(data)} for name,data in sorted(files.items())}}
    files['manifest.json']=json_bytes(manifest)
    files['CHECKSUMS.sha256']=''.join(f'{digest(data)}  {name}\n' for name,data in sorted(files.items())).encode()
    return f'mister-vax-test-{short}',files


def package(fit,diagnostics,run_info,output,allow_feature_build=False):
    name,files=payloads(Path(fit),Path(diagnostics),read_json(Path(run_info)),allow_feature_build)
    output=Path(output);output.mkdir(parents=True,exist_ok=True)
    archive=output/(name+'.zip')
    with zipfile.ZipFile(archive,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=9) as zipped:
        for path,data in sorted(files.items()):
            info=zipfile.ZipInfo(name+'/'+path,date_time=(2000,1,1,0,0,0))
            info.compress_type=zipfile.ZIP_DEFLATED;info.external_attr=0o100644<<16
            zipped.writestr(info,data)
    (output/(archive.name+'.sha256')).write_text(digest(archive.read_bytes())+'  '+archive.name+'\n')
    # Also expose the guide beside the ZIP for review without extraction.
    (output/(name+'-README.md')).write_bytes(files['README-FIRST.md'])
    return archive


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fit-report',type=Path,required=True)
    parser.add_argument('--diagnostic-report',type=Path,required=True)
    parser.add_argument('--run-info',type=Path,required=True)
    parser.add_argument('--output',type=Path,default=ROOT/'build/releases')
    parser.add_argument('--allow-feature-build',action='store_true',help='Explicitly package a verified experimental branch build')
    args=parser.parse_args();print(package(args.fit_report,args.diagnostic_report,args.run_info,args.output,args.allow_feature_build))
