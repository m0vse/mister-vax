"""Run a bounded original MIC command through the prepared MiSTer RTL.

A returned MIC prompt completes the observation, not necessarily the test.
Firmware errors and incomplete spans are reported as failures.
"""
import argparse
import json
from pathlib import Path
import re
import subprocess
import tempfile
import hashlib
from concurrent.futures import ThreadPoolExecutor
from build_mister import ROOT, PROJECT
from tools.microcode.media import rt11_files, sha256


def compile_monitor(output, real_tape_timing=False, fp750_control=False, no_pcs=False):
    inputs = json.loads((ROOT/'reports/mister/inputs.json').read_text())
    sources = [str(PROJECT/p) for p in inputs['source_files']]
    command = ['verilator', '--binary', '--timing', '-Wno-fatal',
               '--top-module', 'mister_rdm_tb', '--Mdir', str(output), '-j', '2',
               '-DKA750_ROM', '-I'+str(PROJECT/'vax/inc'), '-I'+str(PROJECT),
               '-I'+str(ROOT/'tests/ka750'), str(ROOT/'tests/ka750/mister_rdm_tb.sv')]+sources
    if fp750_control:
        command.append('-GFP750_CONTROL=1')
    if no_pcs:
        command.append('-GPCS_INSTALLED=0')
    if real_tape_timing:
        command.append('-DMIC_REAL_TAPE_TIMING')
    output.mkdir(parents=True, exist_ok=True)
    with (output/'compile.log').open('w') as log:
        subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, cwd=ROOT,
                       timeout=600, check=True)
    return output/'Vmister_rdm_tb'


FPA_ABSENT = b'\r\nTEST SKIPPED; FPA NOT PRESENT\r\n'


def monitor_result(transcript, start, end, mic_board=False, rdm_board=False, full_pass=False, ram_mb=2, no_pcs=False):
    """Check the selected board, ordered markers and command-specific completion."""
    board = rb'DPM\(L0002\)'
    if mic_board:
        board = rb'MIC\(L0003\)'
    elif rdm_board:
        board = rb'RDM\(L0006\)'
    banner = re.search(board+rb'-V[0-9.]+\r\n', transcript)
    body = transcript[banner.end():] if banner else b''
    expected_reports = (not mic_board or end!=0x92 or b'92,\r\nWCS NOT INSTALLED\r\n' in body)
    if mic_board:
        # ECKAC V07.03 understands L0011 and L0016. Leave unknown
        # configurations (including its L0022 misidentification) visible.
        if ram_mb in (2,4,8):
            controller = 'L0011' if ram_mb==2 else 'L0016'
            sizes = ['256KB']*8 if ram_mb==2 else ['1MB']*ram_mb+['EMPTY']*(8-ram_mb)
            memory_report = f'7C,\r\nMEMORY CONTROLLER = {controller}\r\n'.encode() + b''.join(
                f'SLOT[{slot}] = {size}\r\n'.encode() for slot,size in enumerate(sizes))
            if ram_mb in (4,8) and start<=0x7c<=end and memory_report not in body:
                expected_reports = False
            body = body.replace(memory_report,b'7C,\r\n',1)
        # ECKAC reports the boundaries of the physical array tests.
        body = body.replace(b'81,\r\nTESTING ARRAY 0\r\n', b'81,\r\n', 1)
        body = body.replace(b'84,\r\nFINISHED ARRAY 0\r\n', b'84,\r\n', 1)
        body = body.replace(b'85,\r\nTESTING ARRAY 1\r\n', b'85,\r\n', 1)
        body = body.replace(b'88,\r\nFINISHED ARRAY 1\r\n', b'88,\r\n', 1)
        # 092 reports the WCS presence branch. The bench has no WCS.
        body = body.replace(b'92,\r\nWCS NOT INSTALLED\r\n',b'92,\r\n',1)
    elif not rdm_board:
        # ECKAB6 tests DE–E8 check the optional FP750 before exercising it.
        # The KA750 bench has FPA PRESENT L pulled high. Match each skip to
        # its own test marker and retain separate skip evidence below.
        for number in range(max(start, 0xDE), min(end, 0xE8) + 1):
            marker = f'{number:X},'.encode()
            body = body.replace(marker + FPA_ABSENT, marker + b'\r\n', 1)
        # ECKAB AD–AF report the front-panel configuration used by the
        # native bench before returning to the normal diagnostic markers.
        for number, message in (
            (b'AD', b'FPA NOT PRESENT'),
            (b'AE', b'BOOT DEVICE A'),
            (b'AF', b'POWER ON ACTION IS HALT'),
        ):
            body = body.replace(number+b',\r\n'+message+b'\r\n',number+b',\r\n',1)
        # ECKAB B4 and B5 are revision-reporting diagnostics. Accept only
        # their documented output at the corresponding test marker.
        body = re.sub(rb'(?<![0-9A-F])(0?B4,)\r\nMICRO CODE REVISION LEVEL IS [0-9A-F]{2}\r\n',
                      rb'\1\r\n', body)
        body = re.sub(rb'(?<![0-9A-F])(0?B5,)\r\nHARDWARE REVISION LEVEL IS [0-9A-F]{2}\r\n',
                      rb'\1\r\n', body)
    complete = True
    if full_pass:
        # ECKAA lines 2377–2381 print a byte count after the pass message.
        end_marker = re.search(rb'END OF PASS 01(?:\r\n)+MIC>\Z',body)
        complete = ((start,end)==(1,0x92 if mic_board else 0xe8) and not rdm_board
                    and transcript.count(b'MIC>')==2 and b'MIC>DI\r\n' in transcript
                    and end_marker is not None)
        if complete:
            body = body[:end_marker.start()] + b'MIC>'
    tokens = [int(t,16) for t in re.findall(rb'(?<![0-9A-F])([0-9A-F]{2,3}),', body)]
    quiet = (complete and expected_reports and re.fullmatch(rb'(?:[0-9A-F]{2,3},[ \r\n]*)+MIC>',body) is not None
             and tokens == list(range(start,end+1)))
    return tokens, quiet


def pcs_absent_probe(log):
    """Observe the real machine-check vector and the monitor's BER read."""
    vector = re.search(r'^MIC M EDGE CS=0028 .*UTRAP=0 LATCH=0 VECTOR=8$',log,re.M | re.I)
    values = re.findall(r'^DIAG READ f83([0-3]) ([0-9a-f]{2})$',log[vector.end():],re.M | re.I) if vector else []
    if len(values)<4 or [index for index,_ in values[:4]]!=list('0123'):
        return {'passed':False}
    ber = sum(int(value,16) << (8*int(index)) for index,value in values[:4])
    return {'passed':(ber & 0x0f000000)==0x0a000000,'vector':'0028',
            'bus_error_register':f'{ber:08X}'}


def pcs_installed_probe(log):
    """ECKAB1 121-157: physical probe followed by the complete bitmap sweep."""
    events = re.findall(r'^PCS (?:READ|WRITE|BITMAP) .+$', log, re.M)
    expected = ['PCS WRITE F08000 000AAAAA', 'PCS READ F08000 000AAAAA',
                'PCS WRITE F0C000 00000001', 'PCS BITMAP 8192 END F07FFC']
    # The normal clock stop branches to 100$ (ECKAB1 line 145).
    # There the monitor reads WHREG to verify the final physical VA.
    tail = log.partition('PCS BITMAP 8192 END')[2]
    readback = re.findall(r'^DIAG READ f83([0-3]) ([0-9a-f]{2})$', tail, re.I | re.M)[:4]
    valid = [i for i, _ in readback] == list('0123')
    address = ''.join(byte for _, byte in reversed(readback)).upper() if valid else None
    return {'passed': [event.upper() for event in events[:4]] == expected and address=='00F07FFC',
            'transactions': events[:4], 'monitor_va': address}


def wcs_absent_probe(log):
    """ECKAC 092 (V08 listing 093): verify the CMI write and E46 selection."""
    # The bench qualifies the write on the CMI address phase at 00F00000.
    # Scope evidence to the final 92 marker so earlier branches cannot pass.
    events = re.findall(r'^TERM ([0-9a-fA-F]{2})$|^(WCS (?:WRITE|BRANCH) .*)$',log,re.M)
    tail = b''
    selected = []
    for byte,event in events:
        if byte:
            tail = (tail+bytes.fromhex(byte))[-3:]
            if tail==b'92,':
                selected = []
        elif tail==b'92,':
            selected.append(event.lower())
    return {'passed':selected==['wcs write data=00100000','wcs branch present_l=1 cs=1801'],
            'events':selected}


def session_results(log, spans, mic_board=False, rdm_board=False, ram_mb=2, no_pcs=False):
    """Check each original monitor reply against its own requested range."""
    sections = re.split(r'^MIC ATTEMPT START (\d+)$', log, flags=re.M)[1:]
    if sections[::2] != [str(i+1) for i in range(len(spans))]:
        return []
    attempts = []
    for (start,end), section in zip(spans, sections[1::2]):
        output = bytes.fromhex(''.join(re.findall(r'^TERM ([0-9a-fA-F]{2})$',section,re.M)))
        printed, completed = monitor_result(output,start,end,mic_board,rdm_board,ram_mb=ram_mb)
        probe = (pcs_absent_probe if no_pcs else pcs_installed_probe)(section) if start==1 and not (mic_board or rdm_board) else None
        if mic_board and end==0x92:
            completed = completed and wcs_absent_probe(section)['passed']
        attempts.append({'start':f'{start:03X}', 'end':f'{end:03X}',
                         'passed':completed and (probe is None or probe['passed']),
                         'printed_tests':[f'{t:03X}' for t in printed], ('pcs_absent_probe' if no_pcs else 'pcs_installed_probe'):probe,
                         'terminal':output.decode('ascii',errors='replace')})
    return attempts


def run_span(executable, start, end, folder, trace=False, timeout=3600, mic_board=False,
             phase_offset=0, repeat_count=1, real_tape_timing=False, ddr_seed=None,
             initialize_cpu=False, cycle_limit=500000000, rdm_board=False, before=(), serial_console=False,
             full_pass=False, ram_mb=2, fp750_control=False, no_pcs=False):
    inputs = json.loads((ROOT/'reports/mister/inputs.json').read_text())
    folder.mkdir(parents=True, exist_ok=True)
    log_path = folder/'execution.log'
    (folder/'execution.json').write_text('{"status":"incomplete"}\n')
    # A later keyboard-only run must not inherit a previous UART transcript.
    (folder/'serial.txt').unlink(missing_ok=True)
    (folder/'rdm-loaded.mem').unlink(missing_ok=True)
    for directory in ('rdm', 'rom', 'diagnostics', 'panel'):
        target = folder/directory
        if not target.exists():
            target.symlink_to(PROJECT/directory, target_is_directory=True)
    command = [str(executable), f'+MIC_START={start:X}', f'+MIC_END={end:X}',
               f'+CYCLE_LIMIT={cycle_limit}', '+MIC_NO_VIDEO', f'+MIC_PHASE_OFFSET={phase_offset}',
               f'+MIC_REPEAT={repeat_count}']
    selection = {2:0,4:5,8:6,14:7}[ram_mb]
    command.append(f'+RAM_SELECTION={selection}')
    if full_pass:
        command.append('+MIC_FULL_PASS')
    if before:
        command.append('+MIC_BEFORE='+''.join(f'{test:02X}' for test in before))
    if ddr_seed is not None:
        command.append(f'+DDR_TIMING_SEED={ddr_seed}')
    if initialize_cpu:
        command.append('+MIC_INITIALIZE_CPU')
    if rdm_board:
        command.append('+MIC_RDM_TESTS')
    tape_name = 'BE-S030M-DE.TAP' if mic_board else 'BE-S029O-DE.TAP'
    tape = (ROOT/'downloads/tu58'/tape_name).read_bytes()
    tape_mem = None
    if mic_board:
        tape_mem = folder/'mic-board-tape.mem'
        tape_mem.write_text(''.join(f'{b:02x}\n' for b in tape))
        command.append('+MIC_BOARD_TAPE='+str(tape_mem))
    if serial_console:
        command.append('+SERIAL_CONSOLE')
    if trace or (start==1 and not rdm_board and not full_pass):
        command.append('+MIC_TRACE')
    with log_path.open('w') as log:
        try:
            result = subprocess.run(command, cwd=folder, stdout=log,
                                    stderr=subprocess.STDOUT, timeout=timeout)
            returncode = result.returncode
        except subprocess.TimeoutExpired:
            returncode = -1
    if tape_mem is not None:
        tape_mem.unlink()
    log = log_path.read_text(errors='replace')
    transcript = bytes(int(byte, 16) for byte in re.findall(r'^TERM ([0-9a-fA-F]{2})$', log, re.M))
    (folder/'terminal.txt').write_bytes(transcript)
    tokens, quiet = monitor_result(transcript, start, end, mic_board, rdm_board, full_pass, ram_mb)
    if serial_console:
        serial = bytes.fromhex(''.join(re.findall(r'^SERIAL TX ([0-9a-fA-F]{2})$', log, re.M)))
        (folder/'serial.txt').write_bytes(serial)
        if not serial or serial != transcript:
            raise ValueError('HPS UART output differs from paper console transcript')
    check_pcs = start==1 and not (mic_board or rdm_board)
    spans = [(t,t) for t in before] + [(start,end)]*repeat_count
    attempts = []
    if len(spans)>1:
        attempts = session_results(log,spans,mic_board,rdm_board,ram_mb,no_pcs)
        quiet = len(attempts)==len(spans) and all(attempt['passed'] for attempt in attempts)
    if fp750_control:
        quiet = quiet and b'FPA NOT PRESENT' not in transcript and b'TEST SKIPPED' not in transcript
    loaded_path = folder/'rdm-loaded.mem'
    loaded = bytes.fromhex(loaded_path.read_text()) if loaded_path.exists() else b''
    expected = next(data for data, meta in rt11_files(tape)
                    if meta['name']=='ECKAA.EXE')
    firmware_verified = loaded == expected
    pcs_probe = (pcs_absent_probe if no_pcs else pcs_installed_probe)(log) if check_pcs else None
    wcs_probe = wcs_absent_probe(log) if mic_board and end==0x92 else None
    if wcs_probe is not None:
        quiet = quiet and wcs_probe['passed']
    ram_verified = re.search(rf'^RAM CONFIG {ram_mb<<20:06x}$',log,re.M|re.I) is not None
    passed = (ram_verified and (pcs_probe is None or pcs_probe['passed']) and firmware_verified and returncode == 0 and 'MIC RANGE' in log
              and quiet and (not initialize_cpu or 'MIC CPU INITIALIZED' in log))
    report = {'status': 'passed' if passed else 'failed',
              'source_revision': inputs['source_revision'],
              'generated_source_sha256': inputs['generated_source_sha256'],
              'start': f'{start:03X}', 'end': f'{end:03X}', 'passed': passed,
              'ram_mb': ram_mb, 'ram_verified': ram_verified,
              'cartridge': tape_name,
              'cartridge_sha256': sha256(tape),
              'command_phase_offset_cycles': phase_offset,
              'fp750_control': fp750_control,
              'initialize_cpu': initialize_cpu,
              'cycle_limit': cycle_limit,
              'real_tape_timing': real_tape_timing,
              'ddr_timing_seed': ddr_seed,
              'returncode': returncode, 'firmware_verified': firmware_verified, 'loaded_sha256': sha256(loaded), 'printed_tests': [f'{t:03X}' for t in tokens],
              'terminal': transcript.decode('ascii', errors='replace')}
    if full_pass:
        report['command']='DI'
    if pcs_probe is not None:
        report['pcs_absent_probe' if no_pcs else 'pcs_installed_probe']=pcs_probe
    if wcs_probe is not None:
        report['wcs_absent_probe']=wcs_probe
    if not mic_board and not rdm_board:
        skipped = {f'{n:03X}': 'FPA NOT PRESENT' for n in tokens
                   if 0xDE <= n <= 0xE8 and f'{n:X},'.encode() + FPA_ABSENT in transcript}
        if skipped:
            report['skipped_tests'] = skipped
    if len(spans)>1:
        report['attempts']=attempts
    for directory in ('rdm','rom','diagnostics','panel'):
        (folder/directory).unlink()
    (folder/'execution.json').write_text(json.dumps(report, indent=2)+'\n')
    print(json.dumps(report, indent=2), flush=True)
    return passed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('start', nargs='?', type=lambda value: int(value, 16))
    parser.add_argument('end', nargs='?', type=lambda value: int(value, 16))
    parser.add_argument('--full-pass', action='store_true', help='Issue plain DI on the selected DPM or MIC tape and require end of pass')
    parser.add_argument('--required', action='store_true')
    parser.add_argument('--shard', type=int, help='Run one CI required-span group')
    parser.add_argument('--shards', type=int, default=3, help='Number of CI required-span groups')
    parser.add_argument('--trace', action='store_true')
    parser.add_argument('--reuse', action='store_true')
    parser.add_argument('--jobs', type=int, default=2, help='Independent native diagnostic spans to run in parallel')
    boards = parser.add_mutually_exclusive_group()
    boards.add_argument('--fp750-control', action='store_true', help='Enable experimental L0001 control and reject skipped tests')
    boards.add_argument('--mic-board', action='store_true', help='Use original MIC board cartridge BE-S030M-DE')
    boards.add_argument('--rdm-board', action='store_true', help='Run ECKAF with DI DM on the DPM cartridge')
    parser.add_argument('--no-pcs',action='store_true',help='Remove the L0008 CMI responder and verify the original NXM probe')
    parser.add_argument('--phase-offset', type=int, default=0, help='Delay command entry by this number of host clock cycles')
    parser.add_argument('--before', type=lambda value: int(value,16), action='append', default=[],
                        help='Run one hexadecimal test first in the same monitor session (repeatable)')
    parser.add_argument('--repeat', type=int, default=1, help='Repeat a bounded diagnostic command in one monitor session')
    parser.add_argument('--real-tape-timing', action='store_true', help='Use the physical MiSTer TU58 timing parameters')
    parser.add_argument('--serial-console', action='store_true', help='Drive monitor commands over the HPS UART and check serial output')
    parser.add_argument('--ddr-seed', type=int, help='Seed deterministic DDR wait-state and response-latency variation')
    parser.add_argument('--initialize-cpu', action='store_true',
                        help='Run original CPU ROM initialization before entering the RDM')
    parser.add_argument('--timeout', type=int, default=3600)
    parser.add_argument('--cycle-limit', type=int, default=500000000,
                        help='Maximum host-clock cycles before a diagnostic times out')
    parser.add_argument('--ram-mb',type=int, choices=(2,4,8,14),default=2)
    args = parser.parse_args()
    if args.full_pass:
        if args.required or args.before or args.start is not None or args.end is not None or args.rdm_board or args.repeat!=1:
            parser.error('--full-pass requires one plain DI on the DPM or MIC board')
        args.start,args.end=1,0x92 if args.mic_board else 0xe8
    if args.jobs<1: parser.error('--jobs must be positive')
    if not 0<args.cycle_limit<2**63: parser.error('--cycle-limit must fit a positive signed 64-bit count')
    if args.shards<1 or (args.shard is not None and not 0<=args.shard<args.shards):
        parser.error('--shard must be between zero and --shards minus one')
    if args.required:
        if args.rdm_board:
            parser.error('Specify an explicit span for ECKAF')
        if args.before or args.start is not None or args.end is not None or args.phase_offset or args.repeat!=1 or args.real_tape_timing or args.ddr_seed is not None:
            parser.error('Use --required or an explicit span')
        spans = [(int(row['start'],16),int(row['end'],16)) for row in
                 json.loads((ROOT/'reports/mister/inputs.json').read_text())['native_mic_spans' if args.mic_board else 'native_dpm_spans']]
        if args.shard is not None:
            spans = spans[args.shard::args.shards]
            if not spans:
                parser.error('Selected shard has no required spans')
    else:
        if args.shard is not None:
            parser.error('--shard requires --required')
        if args.start is None:
            parser.error('Specify a span or --required')
        spans = [(args.start,args.end or args.start)]
    last_test = 0xe8
    if args.mic_board:
        last_test = 0x92
    if args.rdm_board:
        last_test = 0x24
    if any(not 1 <= start <= end <= last_test for start,end in spans):
        parser.error(f'Span must be within 001–{last_test:03X}')
    if any(not 1 <= test <= last_test for test in args.before):
        parser.error('Preceding test outside board range')
    if args.phase_offset < 0:
        parser.error('Phase offset must be nonnegative')
    if args.repeat < 1:
        parser.error('Repeat count must be positive')
    folder = ROOT/'reports/mister'/('native-mic-board' if args.mic_board else 'native-dpm')
    if args.rdm_board:
        folder = ROOT/'reports/mister/native-rdm-board'
    if args.ram_mb!=2:
        folder = folder/f'ram-{args.ram_mb}mb'
    if args.full_pass:
        folder = folder/'full-pass'
    if args.before:
        folder = folder/('after-'+'-'.join(f'{t:02x}' for t in args.before))
    if args.phase_offset:
        folder = folder/f'phase-{args.phase_offset}'
    if args.repeat>1:
        folder = folder/f'repeat-{args.repeat}'
    if args.real_tape_timing:
        folder = folder/'hardware-timing'
    if args.ddr_seed is not None:
        folder = folder/f'ddr-seed-{args.ddr_seed}'
    if args.initialize_cpu:
        folder = folder/'initialized-cpu'
    if args.cycle_limit!=500000000:
        folder = folder/f'cycle-limit-{args.cycle_limit}'
    fingerprint = hashlib.sha256((ROOT/'reports/mister/inputs.json').read_bytes())
    for dependency in ('mister_rdm_tb.sv', 'mister_ddram_model.sv',
                       'tristate_startup_tb.sv', 'support/mister_pll_model.sv'):
        fingerprint.update((ROOT/'tests/ka750'/dependency).read_bytes())
    if args.fp750_control:
        folder = folder/'fp750-control'
        fingerprint.update(b'FP750_CONTROL')
    if args.no_pcs:
        folder=folder/'no-pcs'
        fingerprint.update(b'NO_PCS')
    if args.real_tape_timing:
        fingerprint.update(b'MIC_REAL_TAPE_TIMING')
    output = Path(tempfile.gettempdir())/('mister-native-dpm-'+fingerprint.hexdigest()[:16])
    exe = output/'Vmister_rdm_tb'
    if not args.reuse or not exe.exists():
        exe = compile_monitor(output,args.real_tape_timing,args.fp750_control,args.no_pcs)
    with ThreadPoolExecutor(max_workers=min(args.jobs,len(spans))) as pool:
        pending = [pool.submit(run_span,exe,start,end,folder/f'{start:03x}-{end:03x}',
                               args.trace,args.timeout,args.mic_board,args.phase_offset,args.repeat,args.real_tape_timing,
                               args.ddr_seed,args.initialize_cpu,args.cycle_limit,args.rdm_board,args.before,args.serial_console,args.full_pass,args.ram_mb,args.fp750_control,args.no_pcs) for start,end in spans]
        results = [future.result() for future in pending]
    if not all(results):
        raise SystemExit(1)


if __name__ == '__main__':
    main()
