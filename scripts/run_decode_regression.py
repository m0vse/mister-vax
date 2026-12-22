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
    cases=[('ird_native_tb',['src/dpm/ird/ird.v'],'stub-decoder'),
           ('phb_ird_tb',['src/dpm/phb/phb.v'],'undriven-operand-control'),
           ('mdr_xb_driver_tb',['src/mic/mdr/mdr.v'],'reversed-XB-enable'),
           ('ccc_state_tb',['src/dpm/ccc/ccc.v'],'lost-ALUS-state'),
           ('ird_prom_tb',['src/dpm/irdroms.v','src/logic_ic/rom_82S137.v','src/logic_ic/rom_82S185.v'],'upstream-IRDX-tables'),
           ('psl_registers_tb',[str(ROOT/'models/ka750/ubi/psl.v')],'missing-INT-registers')]
    rows=[]
    for top,relative,fault in cases:
        for removed in (False,True):
            path=folder/(top+('-removed' if removed else '-corrected'));path.mkdir(exist_ok=True)
            sources=[rtl/f for f in relative]
            if removed and fault=='upstream-IRDX-tables':
                shutil.copytree(rtl/'rom',path/'rom',dirs_exist_ok=True)
                for part in ('hi','mid','lo'):
                    name='nm_irdx_'+part+'.hex';shutil.copy2(ROOT/'comet-rtl/rom'/name,path/'rom'/name)
            elif removed:
                source=sources[0];text=source.read_text()
                if fault=='stub-decoder':text=normalize_literals((ROOT/'comet-rtl/src/dpm/ird/ird.v').read_text())
                elif fault=='undriven-operand-control':text=text.replace('assign ird_add_ctl=operand_control_h;',"assign ird_add_ctl=2'bxx;")
                elif fault=='reversed-XB-enable':text=text.replace("xb_drv_h ? xb_data_h[1:0] : {1'b1, xb_data_h[0]}","xb_drv_h ? {1'b1, xb_data_h[0]} : xb_data_h[1:0]")
                elif fault=='lost-ALUS-state':text=text.replace('default: alu_state_h <= alu_state_h;',"default: alu_state_h <= 2'bxx;")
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
