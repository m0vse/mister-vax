"""Cold-boot original RDM firmware and load ECKAA via a TU58 character peripheral."""
import argparse
import json
from pathlib import Path
import re
import sys
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from scripts.inspect_rdm_rom import run as inspect_rom
from scripts.run_rdm_console import simulate
from tools.microcode.media import sha256, rt11_files
from tools.microcode.rdm_cpu import prepare
from scripts.prepare import prepare as prepare_dpm


def run(fetch=False):
    folder = ROOT / 'reports/diagnostics/rdm-tu58'
    folder.mkdir(parents=True, exist_ok=True)
    report = folder / 'execution.json'
    report.write_text('{"status":"incomplete"}\n')
    spec, sources = prepare(fetch)
    inspect_rom(fetch)
    media = next(row for row in json.loads((ROOT/'firmware/media.json').read_text())
                 if row['id'] == 'BE-S029O-DE')
    image = (ROOT/'downloads/tu58/BE-S029O-DE.TAP').read_bytes()
    if len(image) != 262144 or sha256(image) != media['sha256']:
        raise ValueError('TU58 cartridge hash/length mismatch')
    tape = folder/'cartridge.mem'
    tape.write_text(''.join(f'{byte:02x}\n' for byte in image))
    peripheral = str(ROOT/'tests/ka750/support/tu58_drive.v')
    args = ['+TAPE='+str(tape)]
    simulate(folder, 'tu58_drive_tb', [peripheral], args)
    negative = folder/'bad-host-checksum'
    negative.mkdir(exist_ok=True)
    rejected = simulate(negative, 'tu58_drive_tb', [peripheral], args+['+BAD_CHECKSUM'],
                        expect_pass=False)
    if 'Bad host TU58 checksum' not in rejected:
        raise ValueError('Negative protocol test failed for the wrong reason')
    print('PASS: TU58 protocol and rejected host checksum regressions', flush=True)
    sources += [peripheral, str(ROOT/'models/ka750/rdm/uart8251.v'),
                str(ROOT/'models/ka750/rdm/uart_bank.v'),
                str(ROOT/'fpga/mister/panel_controls.sv')]
    rtl, _ = prepare_dpm('ka750')
    sources += [str(ROOT/'tests/ka750/support/rdm_dpm_board.v')]
    sources += [str(p) for p in sorted((rtl/'src/dpm').rglob('*.v'))]
    sources += [str(p) for p in sorted((rtl/'src/logic_ic').glob('*.v'))]
    sources += [str(ROOT/'models/ka750/rdm'/name) for name in
                ('clock_registers.v','wbus_registers.v','control_store.v',
                 'control_store_pins.v','microcycle_control.v')]
    board_log = simulate(folder, 'rdm_dpm_board_tb', sources,
                         compile_args=['-I',str(rtl/'inc')], cwd=rtl)
    if 'ERROR:' in board_log:
        raise ValueError('DPM board initialization reported a simulator error')
    loaded = folder/'loaded.mem'
    if loaded.exists():
        loaded.unlink()
    log = simulate(folder, 'rdm_tu58_tb', sources,
                   args+['+ROM='+str(ROOT/'downloads/rdm/RDM.mem'), '+LOADED='+str(loaded)],
                   timeout=1800, compile_args=['-I',str(rtl/'inc')], live_log=True, cwd=rtl)
    if 'ERROR:' in log:
        raise ValueError('Native boot reported a simulator error')
    transcript = bytes(int(x, 16) for x in re.findall(r'^TERM ([0-9a-fA-F]{2})', log, re.M))
    (folder/'terminal.bin').write_bytes(transcript)
    (folder/'terminal.txt').write_text(transcript.decode('ascii'))
    if b'ERR ' in transcript or b'MIC>' not in transcript or b'RDM> TE/C' not in transcript:
        raise ValueError('Original console transcript lacks clean TE/C -> MIC> transition')
    memory = bytes(int(x, 16) for x in re.sub(r'//[^\n]*', '', loaded.read_text()).split())
    expected, meta = next((data, meta) for data, meta in rt11_files(image)
                          if meta['name'] == 'ECKAA.EXE')
    if memory != expected:
        raise ValueError('Firmware-loaded ECKAA differs from cartridge file')
    stats = re.search(r'PASS ORIGINAL TU58 BOOT cycles=(\d+) reads=(\d+)', log)
    if not stats:
        raise ValueError('Missing native boot milestone')
    result = dict(status='pass', cold_reset=True, original_rom_modified=False,
                  cycles=int(stats[1]), read_commands=int(stats[2]),
                  terminal_transcript=transcript.hex(),
                  cpu=spec, cartridge=media, monitor=meta, loaded_sha256=sha256(memory),
                  command='TE/C', rdm_prompt=True, mic_prompt=True,
                  scope='Original 8085 firmware executed on RTL with character UARTs, read-only behavioral TU58 and ROM/RAM, actual DPM and functional maintenance registers; absent MIC/UBI/CMI/trap sources tied idle. Not MiSTer integration or physical serial/tape timing.')
    report.write_text(json.dumps(result, indent=2)+'\n')
    print('PASS: cold RDM loads byte-identical ECKAA from cartridge and reaches MIC>', flush=True)
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fetch', action='store_true')
    run(parser.parse_args().fetch)
