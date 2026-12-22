"""Execute original TU58 CPU Clock test 004 against the actual KA750 DPM RTL."""
import argparse
import json
import re
from pathlib import Path
import subprocess
import sys
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT/'scripts'))
from prepare import prepare
from run_wbus_diagnostic import original_test
from tools.microcode.execute import CpuClockDiagnostic, DiagnosticFailure
from tools.microcode.rdm import RtlRdm


def compile_clock_bridge(folder, literal_faults=False, request_guard=True, with_rom=False, with_console=False, with_memory=False):
    rtl, _ = prepare('ka750')
    executable = folder/'bridge.vvp'
    sources = sorted((rtl/'src/dpm').rglob('*.v')) + sorted((rtl/'src/mic').rglob('*.v')) + sorted((rtl/'src/logic_ic').glob('*.v'))
    if literal_faults:
        # Test-only register fault build; the baseline uses the prepared DPM
        # unchanged. Mask the value at its real latch write, keeping all clock,
        # enable, stored state and read-path logic under test.
        original = rtl/'src/dpm/dpath.v'
        text = original.read_text()
        pattern = r'_lonlit_l\s*=\s*(\{[^}]+\})\s*;'
        def inject(match):
            return ('_lonlit_l = (' + match[1] +
                    ' & ~dpm_clock_bridge_tb.literal_stuck_low) | '
                    'dpm_clock_bridge_tb.literal_stuck_high;')
        text, count = re.subn(pattern, inject, text)
        if count != 1:
            raise ValueError('Literal latch fault-injection anchor changed')
        instrumented = folder/'dpath-literal-fault.v'
        instrumented.write_text(text)
        sources = [instrumented if source==original else source for source in sources]
    defines = []
    if with_rom:
        from tools.microcode.rom import install
        install(rtl)
        source = rtl/'src/ccs/ccs.v'
        text = source.read_text()
        anchor = '$readmemh( "rom/ucode.hex", stor );'
        if text.count(anchor) != 1: raise ValueError('CCS ROM load anchor changed')
        # Six physical 1K banks; leave the unimplemented upper array unknown.
        source.write_text(text.replace(anchor, '$readmemh( "rom/ucode.hex", stor, 0, 6143 );'))
        sources += [source]
        defines = ['-DKA750_ROM']
    if with_console:
        if not with_rom: raise ValueError('Console requires original ROM')
        sources += [ROOT/'models/ka750/ubi'/name for name in ('console.v','timer.v','psl.v')]
        defines += ['-DKA750_CONSOLE']
    if with_memory:
        if not with_console: raise ValueError('Memory console probe requires console')
        defines += ['-DKA750_MEMORY']
        sources += [ROOT/'models/ka750/cmi/ram_slave.sv',ROOT/'tests/ka750/cmi_test_ram.sv']
    includes = ['-I', str(rtl/'inc')]
    if not request_guard:
        # Removal regression for our conservative functional adaptation.
        inc = folder/'inc'; inc.mkdir(exist_ok=True)
        text = (rtl/'inc/cycseq.vh').read_text()
        if text.count(' & status_valid_l;') != 3:
            raise ValueError('Request-spacing fault anchors changed')
        (inc/'cycseq.vh').write_text(text.replace(' & status_valid_l;', ';'))
        includes = ['-I', str(inc)] + includes
    command = ['iverilog', '-g2012'] + defines + includes + ['-s', 'dpm_clock_bridge_tb',
               '-o', str(executable), str(ROOT/'tests/ka750/dpm_clock_bridge_tb.v'),
               str(ROOT/'models/ka750/rdm/clock_registers.v'),
               str(ROOT/'models/ka750/rdm/wbus_registers.v'),
               str(ROOT/'models/ka750/rdm/control_store.v'),
               str(ROOT/'models/ka750/rdm/control_store_pins.v'),
               str(ROOT/'models/ka750/rdm/microcycle_control.v')]+list(map(str, sources))
    result = subprocess.run(command, capture_output=True, text=True, timeout=30)
    (folder/'compile.log').write_text(result.stdout+result.stderr)
    result.check_returncode()
    return executable, rtl


def run(folder, faults=True):
    folder.mkdir(parents=True, exist_ok=True)
    report_path = folder/'execution.json'
    report_path.write_text(json.dumps({'status': 'incomplete'})+'\n')
    executable, rtl = compile_clock_bridge(folder)
    version, overlay = original_test(4)
    with RtlRdm(executable, folder/'rtl.log', cwd=rtl) as hardware:
        result = CpuClockDiagnostic(overlay, hardware).run()
        result.update(module_version=version, dpm_instantiated='ka750_dpm',
                      full_cpu_initialization=False, transactions=hardware.transactions,
                      final_clock_observation=hardware.exchange(6))
    if len(result['comparisons']) != 3:
        raise RuntimeError('Clock diagnostic did not execute all three comparisons')
    result['fault_checks'] = []
    if faults:
        for code, name in [(1, 'CLK CTRL stuck at RUN'), (2, 'CPU oscillator disconnected'),
                           (3, 'DC LOW disconnected'), (4, 'DISABLE HI NEXT stuck low')]:
            with RtlRdm(executable, folder/f'fault-{code}.log', cwd=rtl) as hardware:
                hardware.command(4, code)
                diagnostic = CpuClockDiagnostic(overlay, hardware)
                try:
                    diagnostic.run()
                except DiagnosticFailure:
                    if diagnostic.pending_failure is None:
                        raise RuntimeError('Fault detected by something other than comparison')
                    result['fault_checks'].append({'name': name, 'detected': diagnostic.pending_failure})
                else:
                    raise RuntimeError('Undetected clock fault: '+name)
    report_path.write_text(json.dumps(result, indent=2)+'\n')
    print(f"PASS: original {version} test 004 against ka750_dpm; "
          f"{result['instructions']} instructions, 3 comparisons, "
          f"{len(result['fault_checks'])} detected faults")
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--no-faults', action='store_true')
    args = parser.parse_args()
    run(ROOT/'reports/diagnostics/clock', faults=not args.no_faults)
