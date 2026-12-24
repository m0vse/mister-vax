"""Component regressions plus cycle-sequencer event checks; not CPU self-test."""
import subprocess
from pathlib import Path
from prepare import ROOT, prepare

rtl, _ = prepare('ka750')
reports = ROOT/'reports/ka750'
reports.mkdir(parents=True, exist_ok=True)

def run_tb(top, sources):
    output = reports/(top+'.vvp')
    cmd = ['iverilog','-g2012','-I',str(rtl/'inc'),'-s',top,'-o',str(output)] + list(map(str,sources))
    result = subprocess.run(cmd, capture_output=True, text=True)
    log = result.stdout + result.stderr
    if not result.returncode:
        result = subprocess.run(['vvp',str(output)],capture_output=True,text=True,timeout=20)
        log += result.stdout + result.stderr
    (reports/(top+'.log')).write_text(log)
    print(log)
    if result.returncode:
        raise SystemExit(result.returncode)

run_tb('components_tb', [ROOT/'tests/ka750/components_tb.v'] + sorted((rtl/'src/logic_ic').glob('*.v')))
run_tb('utr_tb_hit_tb', [ROOT/'tests/ka750/utr_tb_hit_tb.v', rtl/'src/mic/utr/utr.v'])
run_tb('utr_vector_tb', [ROOT/'tests/ka750/utr_vector_tb.v', rtl/'src/mic/utr/utr.v'])
run_tb('srk_field_status_tb', [ROOT/'tests/ka750/srk_field_status_tb.v', rtl/'src/dpm/srk/srk.v'])
run_tb('ccc_arithmetic_trap_tb', [ROOT/'tests/ka750/ccc_arithmetic_trap_tb.v', rtl/'src/dpm/ccc/ccc.v'])
run_tb('sac_ird_counter_tb', [ROOT/'tests/ka750/sac_ird_counter_tb.v', rtl/'src/dpm/sac/sac.v'])
run_tb('sac_service_vector_tb', [ROOT/'tests/ka750/sac_service_vector_tb.v', rtl/'src/dpm/sac/sac.v'])
run_tb('mic_cmi_bus_tb', [ROOT/'tests/ka750/mic_cmi_bus_tb.v'] +
       sorted((rtl/'src/mic').rglob('*.v')) + sorted((rtl/'src/logic_ic').glob('*.v')))

# All four selectors appear in one compilation unit: this also checks that the
# reconstructed header does not leak CHIP_* macros into later instances.
wrappers = '`include "chipmacros.vh"\n'
for variant in ['ADK','CAK','CMK','PRK']:
    wrappers += f'''module seq_{variant.lower()}(
input b_clk_l, m_clk_en_h, prefetch_l, proc_init_h, bus_cyc_dec_h,
input status_val_h, status_valid_h, mmux_sel_s1_h, snapshot_cmi_l,
input snapshot_cmi_h, busy_h, cmi_in_prog_h, read_h,
output req, add, delayed, invalid);
'''
    wrappers += 'wire status_valid_l = ~status_valid_h;\n'
    if variant in ['CAK','PRK']:
        wrappers += 'wire prefetch_h = ~prefetch_l;\n'
    wrappers += f'''`define CHIP_{variant}
`include "cycseq.vh"
assign req=mem_req_h;
assign add=add_reg_ena_h;
assign delayed=prefetch_del_h;
assign invalid=inval_check_h;
endmodule
'''
bench = '''
`timescale 1ns/1ps
module sequencer_tb;
reg clk=0, en=0, pl=1, init=0, busreq=0, status=0, mux=1, snapl=1;
reg busy=0, cmip=0, read=0;
wire [3:0] req, add, delayed, invalid;
'''
for index, variant in enumerate(['adk','cak','cmk','prk']):
    bench += f'''seq_{variant} {variant}(clk,en,pl,init,busreq,status,status,mux,snapl,
~snapl,busy,cmip,read,req[{index}],add[{index}],delayed[{index}],invalid[{index}]);\n'''
bench += '''
task tick; begin #2 clk=1; #2 clk=0; #2; end endtask
initial begin
 #2; busreq=1; #2;
 if(req !== 4'b1111) $fatal(1,"request idle cycle");
 tick;
 if(add !== 4'b1111) $fatal(1,"address register enable missing");
 en=1;tick;busreq=0;en=0;status=1;#2;status=0;#2;
 if(add !== 0) $fatal(1,"address enable did not clear");
 if(req !== 0) $fatal(1,"request did not clear");
 // Functional policy: no new address-enable during old completion.
 status=1;busreq=1;tick;
 if(add !== 0) $fatal(1,"request overlapped active STATUS VALID");
 status=0;tick;
 if(add !== 4'b1111) $fatal(1,"request did not resume after STATUS VALID");
 en=1;tick;busreq=0;en=0;status=1;#2;status=0;#2;
 // DMA invalidation must be captured by all four local sequencers.
 mux=0;snapl=0;tick;
 if(invalid !== 4'b1111) $fatal(1,"DMA invalidation not captured");
 snapl=1;tick;
 if(invalid !== 0) $fatal(1,"DMA invalidation not released");
 // CMK uniquely blocks requests while CMI is busy/in progress.
 mux=1;busreq=1;busy=1;#2;
 if(req !== 4'b1011) $fatal(1,"CMK busy gate");
 busy=0;cmip=1;#2;
 if(req !== 4'b1011) $fatal(1,"CMK CMI-in-progress gate");
 cmip=0;busreq=0;
 // A retiring memory completion cannot start a new prefetch delay.
 status=1;pl=0;tick;
 if(delayed !== 0) $fatal(1,"new prefetch reclassified an old completion");
 status=0;tick;
 // Prefetch delay has asynchronous clear, not a clock-enabled hold.

 if(delayed !== 4'b1111) $fatal(1,"prefetch delay did not set");
 pl=1;#2;
 if(delayed !== 0) $fatal(1,"prefetch delay did not asynchronously clear");
 $display("PASS: four sequencer variants, DMA handshake, CMK busy gating, prefetch clear");
 $finish;
end
initial begin #1000;$fatal(1,"sequencer timeout");end
endmodule
'''
source = reports/'sequencer_tb.v'
source.write_text(wrappers+bench)
run_tb('sequencer_tb',[source])
