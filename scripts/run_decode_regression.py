"""DEC-reference decoder/register regressions and isolated correction removals."""
import json
from pathlib import Path
import shutil
import subprocess
from prepare import ROOT,prepare,normalize_literals


def run():
    folder=ROOT/'reports/ka750/instruction-decode';folder.mkdir(parents=True,exist_ok=True)
    (folder/'execution.json').write_text('{"status":"incomplete"}\n')
    rtl,_=prepare('ka750')
    alp_sources=['src/dpm/alp/alp.v']+[p.relative_to(rtl).as_posix() for p in sorted((rtl/'src/dpm/alp').glob('*.v')) if p.name!='alp.v']
    cases=[('ird_native_tb',['src/dpm/ird/ird.v'],'stub-decoder'),
           ('phb_ird_tb',['src/dpm/phb/phb.v'],'undriven-operand-control'),
           ('but_ir0_tb',['src/dpm/but.v','src/dpm/phb/phb.v','src/logic_ic/sn74s151.v'],'missing-IR0-inverter'),
           ('mdr_xb_driver_tb',['src/mic/mdr/mdr.v'],'reversed-XB-enable'),
           ('ccc_state_tb',['src/dpm/ccc/ccc.v'],'lost-ALUS-state'),
           ('ccc_integer_tb',['src/dpm/ccc/ccc.v'],'missing-integer-CC'),
           ('microdec_cc_tb',['src/dpm/microdec.v'],'missing-BRATST-row'),
           ('microdec_size_tb',['src/dpm/microdec.v'],'stale-DSIZE'),
           ('ccc_ir_buffer_tb',['src/dpm/ccc/ir_buffer.v','src/dpm/ccc/ccc.v'],'missing-E13'),
           ('alp_extension_tb',alp_sources,'reversed-MBXE'),
           ('ird_prom_tb',['src/dpm/irdroms.v','src/logic_ic/rom_82S137.v','src/logic_ic/rom_82S185.v'],'upstream-IRDX-tables'),
           ('psl_registers_tb',[str(ROOT/'models/ka750/ubi/psl.v')],'missing-INT-registers')]
    # Test expected CS addresses/OSR controls directly against the board-level
    # PROM outputs, independently of the pin-image packing function.
    from ird_proms import CM_DIAGNOSTIC_CATALOG,diagnostic_catalog
    expected=diagnostic_catalog()
    for kind in ('ird1','irdx'):
        (rtl/f'rom/native-{kind}-expected.hex').write_text('\n'.join(expected[kind])+'\n')
    compatibility=[0]*2048
    for slot,(mask,value) in json.loads(CM_DIAGNOSTIC_CATALOG.read_text())['entries'].items():
        compatibility[int(slot,16)]=(int(mask,16)<<11)|int(value,16)
    (rtl/'rom/cm-ird-expected.hex').write_text(''.join(f'{entry:06x}\n' for entry in compatibility))
    rows=[]
    for top,relative,fault in cases:
        for removed in (False,True):
            path=folder/(top+('-removed' if removed else '-corrected'));path.mkdir(exist_ok=True)
            sources=[rtl/f for f in relative]
            if removed and fault=='upstream-IRDX-tables':
                shutil.copytree(rtl/'rom',path/'rom',dirs_exist_ok=True)
                for kind,parts in [('ird1',('hi','lo')),('irdx',('hi','mid','lo'))]:
                    for part in parts:
                        name='nm_'+kind+'_'+part+'.hex';shutil.copy2(ROOT/'comet-rtl/rom'/name,path/'rom'/name)
            elif removed:
                source=sources[0];text=source.read_text()
                if fault=='stub-decoder':text=normalize_literals((ROOT/'comet-rtl/src/dpm/ird/ird.v').read_text())
                elif fault=='missing-IR0-inverter':text=text.replace('~ir_h[0]        , fp_start_h[0]','ir_h[0]         , fp_start_h[0]')
                elif fault=='undriven-operand-control':text=text.replace('assign ird_add_ctl=operand_control_h;',"assign ird_add_ctl=2'bxx;")
                elif fault=='reversed-XB-enable':text=text.replace("xb_drv_h ? xb_data_h[1:0] : {1'b1, xb_data_h[0]}","xb_drv_h ? {1'b1, xb_data_h[0]} : xb_data_h[1:0]")
                elif fault=='lost-ALUS-state':text=text.replace('default: alu_state_h <= alu_state_h;',"default: alu_state_h <= 2'bxx;")
                elif fault=='missing-integer-CC':text=text.replace('`include "ccc_native_ops.vh"',"cc_op1_h=4'bxxxx;cc_op2_h=4'bxxxx;")
                elif fault=='missing-BRATST-row':text=text.replace("9'b101111zzz  : cc_rom_q_h <= 4'h1;", "9'b101111zzz  : cc_rom_q_h <= 4'h0;")
                elif fault=='stale-DSIZE':text=text.replace("always @*\n    case ( dsize_sel_h )", "always @(dtype_h or disp_isize_h or dsize_sel_h)\n    case ( dsize_sel_h )")
                elif fault=='missing-E13':text=text.replace('always @(posedge m_clk_l) q_h <= ir_h;', 'always @* q_h = ir_h;')
                elif fault=='reversed-MBXE':text=text.replace('.ext_ena_h  ( ~mbxe_l    )','.ext_ena_h  ( mbxe_l     )')
                elif fault=='missing-INT-registers':text=text.replace('wbus_out_h[26:22]={is,current_mode,previous_mode};',"wbus_out_h[26:22]=5'b11111;")
                if text==source.read_text():raise ValueError('Fault removal anchor changed: '+fault)
                copy=path/source.name;copy.write_text(text);sources[0]=copy
            executable=path/'test.vvp'
            result=subprocess.run(['iverilog','-g2012','-I',str(rtl/'inc'),'-s',top,'-o',str(executable),
                str(ROOT/'tests/ka750'/(top+'.v'))]+list(map(str,sources)),capture_output=True,text=True,timeout=30)
            (path/'compile.log').write_text(result.stdout+result.stderr);result.check_returncode()
            result=subprocess.run(['vvp',str(executable)],cwd=path if removed and fault=='upstream-IRDX-tables' else rtl,
                capture_output=True,text=True,timeout=20)
            (path/'execution.log').write_text(result.stdout+result.stderr)
            if (result.returncode==0)==removed:raise RuntimeError('Unexpected result in '+top+': '+result.stdout)
        rows.append({'bench':top,'corrected_passed':True,'removal_detected':fault})
        print('PASS:',top,'and isolated correction removal',flush=True)
    result={'status':'passed','tests':rows,'scope':'Documented decoder/register functions; ISA subset, not full processor verification'}
    (folder/'execution.json').write_text(json.dumps(result,indent=2)+'\n')
    return result


if __name__=='__main__':run()
