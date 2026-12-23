"""Verify corrected 8085 interrupts/UARTs and cold-boot the original RDM ROM."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from scripts.inspect_rdm_rom import run as inspect_rom
from tools.microcode.rdm_cpu import prepare


def simulate(folder, top, sources, args=(), timeout=30, expect_pass=True, bench=None, compile_args=(), live_log=False, cwd=None):
    executable = folder / (top + '.vvp')
    result = subprocess.run(['iverilog', '-g2012', *compile_args, '-s', top, '-o', str(executable),
                             str(bench or ROOT / 'tests/ka750' / (top + '.v')), *sources],
                            capture_output=True, text=True, timeout=60)
    (folder / (top + '-compile.log')).write_text(result.stdout + result.stderr)
    result.check_returncode()
    command = ['vvp', str(executable), *args]
    log_path = folder / (top + '.log')
    if live_log:
        with log_path.open('w+') as output:
            result = subprocess.run(command, stdout=output, stderr=subprocess.STDOUT,
                                    text=True, timeout=timeout, cwd=cwd)
            output.seek(0)
            result.stdout = output.read()
            result.stderr = ''
    else:
        result = subprocess.run(command, capture_output=True, text=True, timeout=timeout, cwd=cwd)
        log_path.write_text(result.stdout + result.stderr)
    if expect_pass:
        result.check_returncode()
        if 'PASS ' not in result.stdout or 'FATAL:' in result.stdout:
            raise ValueError('Missing successful RTL result: ' + top)
    elif result.returncode == 0 or 'FATAL:' not in result.stdout:
        raise ValueError('Correction-removal regression did not fail: ' + top)
    return result.stdout


def run(fetch=False, units_only=False):
    folder = ROOT / 'reports/diagnostics/rdm-console'
    folder.mkdir(parents=True, exist_ok=True)
    report = folder / ('units.json' if units_only else 'execution.json')
    report.write_text(json.dumps({'status': 'incomplete'}) + '\n')
    spec, sources = prepare(fetch)
    upstream = ROOT / 'downloads/rdm-cpu' / spec['commit'] / 'j8085'
    upstream_log = simulate(folder, 'i8085_compare_tb',
                            sources + [str(upstream / 'j8085_mem_sim.v')],
                            bench=upstream / 'i8085_compare_tb.v')
    if '60 PASS, 0 FAIL' not in upstream_log:
        raise ValueError('Upstream 8085 unit suite did not pass all 60 tests')
    print('PASS: upstream 8085 suite, 60 tests', flush=True)
    uart_sources = [str(ROOT / 'models/ka750/rdm' / name)
                    for name in ('uart8251.v', 'uart_bank.v')]
    uart_sources.append(str(ROOT / 'fpga/mister/panel_controls.sv'))
    for top, files in (('rdm_interrupt_tb', sources), ('rdm_stack_tb', sources), ('rdm_word_access_tb', sources),
                       ('rdm_memory_flags_tb', sources), ('rdm_logic_flags_tb', sources),
                       ('rdm_uart_tb', uart_sources), ('rdm_uart_bank_tb', uart_sources)):
        simulate(folder, top, files)
        print('PASS: ' + top, flush=True)
    # Prove that each focused regression distinguishes the reviewed correction.
    mutants = (
        ('interrupt-entry', 'i8085_cpu.v', 'wire irq_take = (fsm_state',
         "wire irq_take = 1'b0 && (fsm_state", 'rdm_interrupt_tb'),
        ('SIM-operand', 'i8085_core_parity_opt.v', '(is_sim & a[3])',
         '(is_sim & byte2[3])', 'rdm_interrupt_tb'),
        ('XTHL-stack', 'i8085_core_parity_opt.v', 'is_xthl ? state_sp : sp_m2',
         'sp_m2', 'rdm_stack_tb'),
        ('word-read', 'i8085_cpu.v', "if (fetched_op == 8'h2a || fetched_op == 8'hed)\n                            fsm_state <= S_EXECUTE;",
         "if (1'b0)\n                            fsm_state <= S_EXECUTE;", 'rdm_word_access_tb'),
        ('logical-carry', 'i8085_core_parity_opt.v', "wire alu_cout = (alu_op == 3'b100 || alu_op == 3'b101 || alu_op == 3'b110) ? 1'b0 : (alu_is_sub ? ~alu_sum[8] : alu_sum[8]);",
         'wire alu_cout = alu_is_sub ? ~alu_sum[8] : alu_sum[8];', 'rdm_logic_flags_tb'),
        ('memory-flags', 'i8085_core_parity_opt.v', '(is_inr) ? inr_result :',
         '(is_inr & ~nnn_is_m) ? inr_result :', 'rdm_memory_flags_tb'),
    )
    for name, filename, old, new, top in mutants:
        trial = folder / name
        trial.mkdir(exist_ok=True)
        files = []
        for path in sources:
            source = Path(path).read_text()
            if Path(path).name == filename:
                if source.count(old) != 1:
                    raise ValueError('Mutation context changed: ' + name)
                source = source.replace(old, new, 1)
            output = trial / Path(path).name
            output.write_text(source)
            files.append(str(output))
        simulate(trial, top, files, expect_pass=False)
        print('PASS: regression detects ' + name + ' removal', flush=True)
    result = {'status': 'units-passed', 'cpu': spec, 'upstream_tests_passed': 60,
              'correction_removal_checks':
              [row[0] for row in mutants], 'rdm_prompt': False}
    if not units_only:
        inspect_rom(fetch)
        log = simulate(folder, 'rdm_prompt_tb', sources + uart_sources,
                       ['+ROM=' + str(ROOT / 'downloads/rdm/RDM.mem')], timeout=900)
        transcript = bytes(int(value, 16) for value in
                           re.findall(r'^TERM ([0-9a-fA-F]{2})', log, re.MULTILINE))
        (folder / 'terminal.bin').write_bytes(transcript)
        (folder / 'terminal.txt').write_text(transcript.replace(b'\0', b'').decode('ascii'))
        if transcript.count(b'RDM> ') != 2 or b'2/1/81 V=26' not in transcript:
            raise ValueError('Original UART output did not contain two prompts and the SH/V response')
        result.update(status='pass', rdm_prompt=True, cold_reset=True,
                      original_rom_modified=False, uart_channels=4, console_command='SH/V',
                      console_version_response='2/1/81 V=26',
                      periodic_trap_source=False,
                      terminal_transcript=transcript.hex(), tu58_boot=False,
                      scope='Corrected 8085 RTL and four 8251 register/character interfaces, behavioral ROM/RAM and specified static board inputs. No bit-level serial timing, DPM execution or MiSTer integration.')
        print('PASS: original ROM cold boot reaches RDM> through UART output', flush=True)
    report.write_text(json.dumps(result, indent=2) + '\n')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fetch', action='store_true')
    parser.add_argument('--units-only', action='store_true')
    args = parser.parse_args()
    run(args.fetch, args.units_only)
