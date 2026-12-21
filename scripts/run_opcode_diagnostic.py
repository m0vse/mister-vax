"""Original TU58 test 009: ALK/ALP RBUS-to-WBUS opcode decode on actual DPM."""
import argparse
import json
from pathlib import Path
import sys
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
sys.path.insert(0,str(ROOT/'scripts'))
from run_clock_diagnostic import compile_clock_bridge, original_test
from run_wbus_diagnostic import original_file
from tools.microcode.dcs import monitor_bit_map, unscramble, scramble, set_micro_parity
from tools.microcode.execute import OpcodeDecodeDiagnostic, DiagnosticFailure
from tools.microcode.rdm import RtlRdm
from tools.microcode.recover import parity

# ECKAB test 009, source lines 1508–1513; also pinned DEFIN.MIC ALPCTL.
RBUS_OPCODES = (0x047,0x147,0x247,0x057,0x157,0x257)


class SubstituteOpcode(OpcodeDecodeDiagnostic):
    """Input fault: substitute NOP ALPCTL in one iteration, preserving parity.

    Expected data and the interpreter's comparisons remain the original tape's.
    This tests opcode-input sensitivity, not a fault inside a gate-array decoder.
    """
    faulty_iteration = 0

    def _execute(self, name, args):
        super()._execute(name,args)
        if name == 'LOAD_FIELD' and self.index(0) == self.faulty_iteration:
            destination = self.position(self.word(args,4),10)
            word = unscramble(int.from_bytes(self.memory[destination:destination+10],'little'),self.bit_map)
            word = (word & ~(0x3ff << 48)) | (0x364 << 48)
            self.memory[destination:destination+10] = scramble(
                set_micro_parity(word),self.bit_map).to_bytes(10,'little')


def run(folder, faults=True):
    folder.mkdir(parents=True,exist_ok=True)
    report = folder/'execution.json'
    report.write_text(json.dumps({'status':'incomplete'})+'\n')
    executable,rtl = compile_clock_bridge(folder)
    version,overlay = original_test(9)
    mapping,offset = monitor_bit_map(original_file('ECKAA.EXE'))
    with RtlRdm(executable,folder/'rtl.log',cwd=rtl) as hardware:
        result = OpcodeDecodeDiagnostic(overlay,hardware,mapping).run()
        trace = hardware.microinstruction_trace()
        if (result['instructions'] != 54 or len(result['comparisons']) != 6 or
                len(result['dcs_loads']) != 6 or len(result['opcode_cycles']) != 6):
            raise RuntimeError('Test 009 did not complete all six opcode iterations')
        if [row['address'] for row in trace] != list(range(0x1800,0x1804))*6:
            raise RuntimeError('Unexpected actual DPM microinstruction sequence')
        opcodes = [(int(row['word'],16) >> 48) & 0x3ff for row in trace if row['address']==0x1802]
        if opcodes != list(RBUS_OPCODES):
            raise RuntimeError('Actual executed ALPCTL fields differ from the six original opcodes')
        if any(parity(int(row['word'],16)) != [0,1] for row in trace):
            raise RuntimeError('Invalid parity in executed diagnostic microcode')
        for opcode,row in zip(RBUS_OPCODES,result['opcode_cycles']):
            decode = row['decode']
            if (decode['alpctl'] != opcode or decode['alp_opcode'] != opcode or
                    decode['rbus_l'] != 0x55555555 or decode['wbus'] != 0xaaaaaaaa or
                    decode['capture_count'] != row['iteration']+1):
                raise RuntimeError('Actual ALK/ALP decode or data path differs from test 009')
            if (row['literal_register_l'] != 0x55555555 or row['holding'] != 0xaaaaaaaa or
                    row['trace_address'] != 0x1803 or row['stopped'] != 1):
                raise RuntimeError('Unexpected literal, WBUS capture or stop state')
        result.update(microinstruction_trace=trace,executed_opcodes=opcodes,
                      module_version=version,dpm_instantiated='ka750_dpm',
                      monitor_map_offset=offset,full_cpu_initialization=False,
                      transactions=hardware.transactions)
    cases = [{'kind':'wbus-stuck','bit':bit,'value':1-((0xaaaaaaaa >> bit)&1)}
             for bit in range(32)]
    cases += [{'kind':'opcode-substitution','iteration':i,'opcode':opcode}
              for i,opcode in enumerate(RBUS_OPCODES)]
    cases += [{'kind':'capture-disabled'},{'kind':'literal-read-disabled'}]
    result['fault_checks'] = []
    for case in cases if faults else []:
        with RtlRdm(executable,folder/'fault-latest.log',cwd=rtl) as hardware:
            if case['kind']=='wbus-stuck':
                hardware.command(15,case['bit'],case['value'])
            elif case['kind']=='capture-disabled':
                hardware.command(4,11)
            elif case['kind']=='literal-read-disabled':
                hardware.command(18,1)
            cls = SubstituteOpcode if case['kind']=='opcode-substitution' else OpcodeDecodeDiagnostic
            diagnostic = cls(overlay,hardware,mapping)
            if isinstance(diagnostic,SubstituteOpcode):
                diagnostic.faulty_iteration = case['iteration']
            try:
                diagnostic.run()
            except DiagnosticFailure:
                if diagnostic.pending_failure is None or not diagnostic.opcode_cycles:
                    raise RuntimeError('Fault failed without known capture and tape comparison')
                if case['kind']=='opcode-substitution':
                    if (len(diagnostic.comparisons) != case['iteration']+1 or
                            not all(c['passed'] for c in diagnostic.comparisons[:-1]) or
                            diagnostic.pending_failure['received'] != 'ffffffff'):
                        raise RuntimeError('Opcode substitution did not fail at the selected iteration')
                    actual_trace = hardware.microinstruction_trace()
                    actual_word = int(actual_trace[-2]['word'],16)
                    if actual_trace[-2]['address'] != 0x1802 or ((actual_word >> 48)&0x3ff) != 0x364:
                        raise RuntimeError('Substituted opcode did not execute on DPM')
                result['fault_checks'].append({**case,'detected':diagnostic.pending_failure,
                                               'capture':diagnostic.opcode_cycles[-1]})
            else:
                raise RuntimeError('Undetected opcode diagnostic fault: '+str(case))
    report.write_text(json.dumps(result,indent=2)+'\n')
    print(f"PASS: original {version} test 009 against ka750_dpm; "
          f"54 instructions, 24 microinstructions, six opcode comparisons, "
          f"{len(result['fault_checks'])} detected faults")
    return result


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--no-faults',action='store_true')
    args = parser.parse_args()
    run(ROOT/'reports/diagnostics/opcode-decode',faults=not args.no_faults)
