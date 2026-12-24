"""Check documented MIC status/clock phases and reject each removed correction."""
import json
from pathlib import Path
import subprocess
import sys
ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT), str(ROOT/'scripts')]
from prepare import prepare, normalize_literals, hoist_declarations


def run(folder):
    folder.mkdir(parents=True, exist_ok=True)
    report_path = folder/'protocol.json'
    report_path.write_text('{"status":"incomplete"}\n')
    rtl, _ = prepare('ka750')
    rows = []
    cases = [('mic_status_protocol_tb', 'src/mic/cmk/cmk.v', 'original-status-gate'),
             ('add_ma_phase_tb', 'src/mic/add/add.v', 'MA-transparent-in-low-phase'),
             ('utr_address_phase_tb', 'src/mic/utr/utr.v', 'UTR-capture-on-rising-edge'),
             ('utr_vector_tb', 'src/mic/utr/utr.v', 'UTR-vector-multiple-drivers'),
             ('adk_cycle_reset_tb', None, 'missing-ADK-processor-initialize-reset'),
             ('mdr_cmi_snapshot_tb','src/mic/mdr/mdr.v','inverted-CMI-snapshot'),
             ('cmk_memory_command_tb','src/mic/cmk/cmk.v','unlatched-CMI-command'),
             ('mic_completion_latch_tb','src/mic/mic.v','lost-completion-preset'),
             ('mic_utrap_clock_tb','src/mic/mic.v','inverted-microtrap-clock-enable'),
             ('utr_tb_miss_tb','src/mic/utr/utr.v','cancel-simultaneous-TB-misses'),
             ('utr_enable_tb','src/mic/utr/utr.v','missing-microtrap-vector-enable'),
             ('msq_service_vector_tb','src/dpm/msq/msq.v','incorrect-service-vector-bases')]
    for top, relative, fault in cases:
        row = {'bench': top, 'removed_correction': fault}
        for corrected in (True, False):
            path = folder/(top+('-corrected' if corrected else '-removed'))
            path.mkdir(exist_ok=True)
            sources = sorted((rtl/'src/mic').rglob('*.v')) + sorted((rtl/'src/logic_ic').glob('*.v')) + [rtl/'src/dpm/msq/msq.v']
            includes = ['-I', str(rtl/'inc')]
            if not corrected:
                if relative:
                    source = rtl/relative
                    text = source.read_text()
                    if fault == 'original-status-gate':
                        text = hoist_declarations(normalize_literals((ROOT/'comet-rtl'/relative).read_text()))
                    elif fault == 'inverted-CMI-snapshot':
                        text=text.replace('`LATCH_P( snapshot_cmi_l, cmi_h, cmi_data_h )',
                            '`LATCH_N( snapshot_cmi_l, cmi_h, cmi_data_h )')
                    elif fault == 'unlatched-CMI-command':
                        text=text.replace('ena_func_h ? cmi_function_h','ena_func_h ? cmi_d_h')
                    elif fault == 'cancel-simultaneous-TB-misses':
                        text=text.replace("| (hit_h == 2'b0));","+ (hit_h == 2'b0));")
                    elif fault == 'missing-microtrap-vector-enable':
                        text=text.replace('utrap_h | pte_check_or_probe_h;',
                            'utrap_h & pte_check_or_probe_h;')
                    elif fault == 'incorrect-service-vector-bases':
                        for old,new in [("6'h10","6'h08"),("6'h20","6'h10"),("6'h30","6'h1c")]:
                            text=text.replace(old,new)
                    elif fault == 'inverted-microtrap-clock-enable':
                        text=text.replace('assign _e22_8_l = dpm_m_clk_en_h | utrap_l;',
                            'assign _e22_8_l = mclk_ena_l | utrap_l;')
                    elif fault == 'lost-completion-preset':
                        text=text.replace('always @(status_valid_h or b_clk_h)\n        if(b_clk_h) e4b_q_h <= 0;\n        else if(status_valid_h) e4b_q_h <= 1;',
                            "`FF_PRESET_RESET_EN_P( _nc_l, status_valid_h, b_clk_h , 1'b0, 1'b0, e4b_q_h )")
                    elif fault == 'MA-transparent-in-low-phase':
                        old = 'lma_h = lma_reg_h & b_clk_l;'
                        if text.count(old) != 1: raise ValueError('MA fault anchor changed')
                        text = text.replace(old, 'lma_h = lma_reg_h & ~b_clk_l;')
                    elif fault == 'UTR-vector-multiple-drivers':
                        start=text.index('assign micro_vector_out_h[3] =')
                        end=text.index("assign micro_vector_out_h[1:0] =",start)
                        end=text.index(';',end)+1
                        text=text[:start]+"assign micro_vector_out_h = ena_uvctr_hi_h ? mvec_d_h : 2'b11;\n    assign micro_vector_out_h = ena_uvctr_h ? uvector_h : 2'b11;"+text[end:]
                    else:
                        start = text.index('always @(negedge b_clk_l or posedge _ared_r_h)')
                        end = text.index('else add_reg_ena_del_h <= _ared_d_h;', start)+len('else add_reg_ena_del_h <= _ared_d_h;')
                        text = text[:start]+'`FF_RESET_N( b_clk_l, _ared_r_h, _ared_d_h, add_reg_ena_del_h )'+text[end:]
                    copy = path/source.name; copy.write_text(text)
                    sources = [copy if p == source else p for p in sources]
                else:
                    text = (rtl/'inc/cycseq.vh').read_text()
                    anchor = 'wire _seq_cyc_reset_h = status_val_h | proc_init_h;'
                    if text.count(anchor) != 2: raise ValueError('ADK reset fault anchor changed')
                    start = text.rfind(anchor)
                    text = text[:start]+text[start:].replace(anchor, 'wire _seq_cyc_reset_h = status_val_h;', 1)
                    (path/'cycseq.vh').write_text(text)
                    includes = ['-I', str(path)] + includes
            executable = path/'test.vvp'
            result = subprocess.run(['iverilog', '-g2012']+includes+['-s', top, '-o', str(executable),
                                    str(ROOT/'tests/ka750'/(top+'.v'))]+list(map(str, sources)),
                                    capture_output=True, text=True, timeout=30)
            (path/'compile.log').write_text(result.stdout+result.stderr)
            result.check_returncode()
            result = subprocess.run(['vvp', str(executable)], capture_output=True, text=True, timeout=20)
            (path/'execution.log').write_text(result.stdout+result.stderr)
            if (result.returncode == 0) != corrected:
                raise RuntimeError('Unexpected '+('failure' if corrected else 'pass')+' in '+top+': '+result.stdout)
            row['corrected_passed' if corrected else 'removal_detected'] = True
        rows.append(row)
        print('PASS:', top, 'and isolated correction removal', flush=True)
    report = {'status': 'passed', 'scope': 'Documented functional phases and reset behavior; no silicon timing equivalence claim',
              'request_spacing_resolved': False, 'request_spacing_scope': 'Component tests do not resolve it; see original 06B guard-removal counterexample', 'tests': rows}
    report_path.write_text(json.dumps(report, indent=2)+'\n')
    return report


if __name__ == '__main__':
    run(ROOT/'reports/ka750/mic-protocol')
