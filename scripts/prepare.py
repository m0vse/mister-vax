"""Prepare a reproducible build copy; never edit pinned upstream submodules."""
import argparse
import json
import re
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def normalize_literals(text):
    # Underscores are visual separators, never placeholder bits. Leading ones
    # after the radix are illegal in Verilog. Remove separators and excess zero
    # padding without changing any digit, bit width, x/z, or numeric value.
    def normalize(match):
        digits = match[2].replace('_', '')
        # Never trim zero padding before X/Z: a leading unknown would sign-fill
        # the sized literal with unknowns instead of extending it with zeros.
        if not any(c in digits.lower() for c in 'xz?'):
            digits = digits.lstrip('0') or '0'
        return match[1] + digits
    return re.sub(r"(\d+'[bBhH])([0-9a-fA-F_xXzZ?]+)", normalize, text)


def hoist_declarations(text):
    # These board/chip files have no functions/tasks/generate-local declarations.
    # Net declaration assignments remain continuous assignments at their old site.
    module_start = re.search(r'\bmodule\s+\w+\s*\(', text).start()
    pos = text.index(');', module_start) + 2
    header, body = text[:pos], text[pos:]
    declarations = []

    def hoist(match):
        declaration = match[0].strip()
        if declaration.startswith('wire ') and '=' in declaration:
            left, right = declaration[:-1].split('=', 1)
            declarations.append(left.rstrip() + ';')
            name = re.search(r'(\w+)\s*$', left)[1]
            return '\n    assign ' + name + ' =' + right + ';'
        declarations.append(declaration)
        return '\n'

    body = re.sub(r'^\s*(?:wire|reg)\s+[^;]+;', hoist, body, flags=re.M)
    return header + '\n    ' + '\n    '.join(declarations) + '\n' + body


def repair_sac_clock_control(text):
    # DC617 reference pp.291-293, SAC Table 4: the HALT transition uses the
    # preceding BASE CLOCK sample. Upstream declares this register but never
    # updates it, repeatedly re-triggering the STOP->STEP transition.
    marker = "    reg [1:0] delay_clk_ctrl_reg_h = 2'b0;"
    if text.count(marker) != 1:
        raise ValueError('SAC delayed-control repair anchor changed')
    return text.replace(marker, marker + "\n    `FF_N( base_clk_h, clk_ctl_h, delay_clk_ctrl_reg_h )")


def repair_dpm_parity(text):
    # DPM20 Q4 (2N2369) inverts CS HNEXT PAR H before E12 input D3.
    original = 'par_h[1], cs_hnext_par_h, ubi_busf_par_h'
    if text.count(original) != 1:
        raise ValueError('DPM high-next parity repair anchor changed')
    return text.replace(original, 'par_h[1], ~cs_hnext_par_h, ubi_busf_par_h')


def repair_alp_bcd_bypass(text):
    # DEC D-BD-L0002-0-27, ALPCTL function chart: DQ=3 in BCD rows
    # 1/5, odd columns select WX<-BMUX directly, regardless of P/G.
    # EK-GA750-RM-001 p.63 describes this BMUX bypass. Suppress the
    # competing BCD-adjust select for these data-move opcodes.
    original = "assign wmux_bcda_en_h = \n\t\t(~bcd_op_l) &"
    if text.count(original) != 1:
        raise ValueError('ALP BCD bypass repair anchor changed')
    return text.replace(original, original + "\n\t\t(~dmove_h) &")


def repair_destination_inhibit_port(text):
    # DPM17 E69 DINH receives MIC07 GEN DEST INH L (connector B18), pin 29.
    # Both hierarchy boundaries must receive this external MIC signal.
    pattern = r'output(\s+)gen_dest_inh_l,'
    text, count = re.subn(pattern, r'input\1gen_dest_inh_l,', text)
    if count != 1:
        raise ValueError('DPM destination-inhibit port repair anchor changed')
    return text


def recovered_definitions():
    # Numeric encodings come from DEC's recovered machine definition, not guesses.
    definition = (ROOT / 'comet-microcode/DEFIN.MIC').read_text()
    fields = {'MSRC': ['TEMP.R', 'TEMP.R+1', 'MDR', 'WDR', 'PSHSUB', 'PSHADD',
                      'WBUS_RNUM', 'XB.PC_PC+I', 'MA', 'PCBACK', 'PC', 'VA',
                      'READRBS', 'RNUM_WBUS', 'WB_RBSP', 'TB'],
              'RSRC': ['LONLIT', 'ZERO', 'ZERO.CLRRBSP']}
    result = '\n// Recovered from pinned CMT098 DEFIN.MIC; see docs/rtl-build.md.\n'
    for field, names in fields.items():
        section = definition.split(field + '/=<', 1)[1].split('.TOC', 1)[0]
        for name in names:
            value = re.search(r'^\s*' + re.escape(name) + r'=([0-9A-F]+)\b', section, re.M)
            if not value:
                raise ValueError('Missing definition: ' + field + '/' + name)
            macro = name.replace('.','_').replace('+1','_P1').replace('+I','_I')
            result += f"`define UC_{field}_{macro} {5 if field == 'MSRC' else 6}'h{value[1]}\n"
    return result


def prepare(model):
    config = json.loads((ROOT / 'profiles' / (model + '.json')).read_text())
    target = ROOT / 'build' / model / 'rtl'
    if target.exists():
        shutil.rmtree(target)
    shutil.copytree(ROOT / config['source'], target, ignore=shutil.ignore_patterns('.git'))
    for path in (target / 'src').rglob('*.v'):
        text = normalize_literals(path.read_text())
        if path.name == 'dpath.v' and path.parent.name == 'dpm':
            text = repair_dpm_parity(text)
        if path.name in ('dpath.v', 'msid.v') and path.parent.name == 'dpm':
            text = repair_destination_inhibit_port(text)
        if path.name == 'alpaludec.v':
            text = repair_alp_bcd_bypass(text)
        if path.name == 'sac.v':
            text = repair_sac_clock_control(text)
        if '/mic/' in path.as_posix() or path.name in ['ccs.v', 'sac.v']:
            text = hoist_declarations(text)
        path.write_text(text)
    defs = target / 'inc/ucodedef.vh'
    defs.write_text(defs.read_text() + recovered_definitions())
    # CAK's alias must follow the declaration supplied by the recovered header.
    cak = target / 'src/mic/cak/cak.v'
    text = cak.read_text()
    text = text.replace('    assign inval_check_l = ~inval_check_h;', '')
    text = text.replace('`include "cycseq.vh"', '`include "cycseq.vh"\n    assign inval_check_l = ~inval_check_h;')
    cak.write_text(text)
    shutil.copytree(ROOT / config['overlay'], target, dirs_exist_ok=True)
    return target, config


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--model', choices=[p.stem for p in (ROOT/'profiles').glob('*.json')], default='ka750')
    args = parser.parse_args()
    target, config = prepare(args.model)
    print(target)
    for issue in config['experimental']:
        print('EXPERIMENTAL: ' + issue)
