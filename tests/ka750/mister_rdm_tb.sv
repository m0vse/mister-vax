`timescale 1ns/1ps
// HPS/PLL stimulus only. CPU, memories, tape controller, terminal and VAX
// sampled-state boards are exactly the prepared synthesis sources.
`include "support/mister_pll_model.sv"
module hps_io #(parameter CONF_STR="",VDNUM=3)(
    output reg img_readonly=0,output reg [VDNUM-1:0] img_mounted=0,output reg [63:0] img_size=0,
    input [31:0] sd_lba[VDNUM],input [5:0] sd_blk_cnt[VDNUM],input [7:0] sd_buff_din[VDNUM],
    input [VDNUM-1:0] sd_rd,sd_wr,output reg [VDNUM-1:0] sd_ack=0,output reg sd_buff_wr=0,
    output reg [13:0] sd_buff_addr=0,output reg [7:0] sd_buff_dout=0,
 output [10:0] ps2_key,input clk_sys,inout [45:0] HPS_BUS,
 output [127:0] status,output [1:0] buttons,
 output ioctl_download,ioctl_wr,output [15:0] ioctl_index,
 output [26:0] ioctl_addr,output [7:0] ioctl_dout,
 input ioctl_wait,input [7:0] ioctl_din,input ioctl_upload_req,
 input [15:0] status_menumask,input status_set,info_req);
reg [127:0] controls=0;reg [10:0] keyboard=0;
reg downloading=0,wr=0;reg [15:0] index=2;
reg [26:0] address=0;reg [7:0] data=0;
assign status=controls,buttons=0,ps2_key=keyboard;
assign ioctl_download=downloading,ioctl_wr=wr,ioctl_index=index,ioctl_addr=address,ioctl_dout=data;
endmodule
`include "mister_ddram_model.sv"
`include "tristate_startup_tb.sv"
module mister_rdm_tb #(parameter FP750_CONTROL=0,PCS_INSTALLED=1);
reg serial_in=1;
wire serial_out;
tristate_startup_probe startup_probe();
reg clk=0,rst=1;always #20 clk=~clk;
wire [45:0] hps;
wire ddr_clk,ddr_busy,ddr_rd,ddr_we,ddr_valid;
wire [28:0] ddr_address;wire [7:0] ddr_burst,ddr_be;wire [63:0] ddr_din,ddr_dout;
`ifdef MIC_REAL_TAPE_TIMING
emu #(.FP750_CONTROL(FP750_CONTROL),.PCS_INSTALLED(PCS_INSTALLED)) dut(
`else
emu #(.FP750_CONTROL(FP750_CONTROL),.PCS_INSTALLED(PCS_INSTALLED),.RDM_TAPE_CHARACTER_CYCLES(2048),.RDM_TAPE_TURNAROUND_CYCLES(32768)) dut(
`endif
 .CLK_50M(clk),.RESET(rst),.HPS_BUS(hps),.UART_RXD(serial_in),.UART_TXD(serial_out),
 .DDRAM_CLK(ddr_clk),.DDRAM_BUSY(ddr_busy),.DDRAM_RD(ddr_rd),.DDRAM_WE(ddr_we),
 .DDRAM_ADDR(ddr_address),.DDRAM_BURSTCNT(ddr_burst),.DDRAM_BE(ddr_be),
 .DDRAM_DIN(ddr_din),.DDRAM_DOUT(ddr_dout),.DDRAM_DOUT_READY(ddr_valid));
mister_ddram_model ddr(.clk(ddr_clk),.reset(rst),.address(ddr_address),.burst_count(ddr_burst),
 .be(ddr_be),.rd(ddr_rd),.we(ddr_we),.din(ddr_din),.busy(ddr_busy),.dout(ddr_dout),.dout_ready(ddr_valid));
string transcript="";
reg [23:0] cpu_tail=0;
wire cpu_prompt_seen=cpu_tail==24'h3e3e3e;
always @(posedge dut.clk_sys) if(!dut.rdm_active && !dut.terminal_reset &&
    dut.paper_ready && dut.terminal.tx_seen!=dut.active_toggle)
    cpu_tail<={cpu_tail[15:0],dut.active_data};
// Record bytes accepted by the paper terminal from either producer.
// ROM initialization prints its prompt before RDM takes ownership.
always @(posedge dut.clk_sys)
 if (!dut.terminal_reset && dut.paper_ready && dut.terminal.tx_seen!=dut.active_toggle)
  $display("TERM %02h",dut.active_data);

// Sample the HPS wire independently, including start and stop bits.
initial forever begin : serial_monitor
 reg [7:0] received,expected_byte;
 @(negedge serial_out);
 expected_byte=dut.active_data;
 repeat(108) @(negedge clk);
 if(serial_out!==0)$fatal(1,"Serial start bit");
 for(integer bit_no=0;bit_no<8;bit_no=bit_no+1)begin
  repeat(217)@(negedge clk);
  received[bit_no]=serial_out;
 end
 repeat(217)@(negedge clk);
 if(!dut.terminal_reset && (serial_out!==1 || received!==expected_byte))
    $fatal(1,"Serial framing/data mismatch %h vs %h",received,expected_byte);
 $display("SERIAL TX %02h",received);
end
reg previous_tx=0,entered=0;
reg [39:0] terminal_tail=0;
reg rdm_prompt_seen=0,mic_prompt_seen=0;
reg tape_motion_seen=0,video_tape_motion_seen=0;
integer mic_prompts=0;
reg diagnostic_active=0;
generate if(FP750_CONTROL) begin: trace_fp
    always @(posedge dut.machine.b_clk_l)
        if(diagnostic_active && $test$plusargs("MIC_TRACE") && dut.machine.cs_address[13:5]==9'h0c0)
            $display("FP cs=%h en=%b op=%h order=%h wctrl=%h lhs=%h rhs=%h wb=%h cc=%h iv=%b trap=%b code=%h svc_l=%b ird=%b",
                dut.machine.cs_address,dut.machine.dpm_d_en,dut.machine.fp750.operation,
                dut.machine.fp750.order,dut.machine.fp750.wctrl,dut.machine.fp750.lhs,
                dut.machine.fp750.rhs,dut.machine.resolved_wbus,dut.machine.fp750.cc,
                dut.machine.fp750.integer_enable,dut.machine.fp750.trap_pending,
                dut.machine.fp750.trap_code,dut.machine.dpm_service,dut.machine.dpm_ird1);
end endgenerate
integer no_manual_wh=0;
integer native_start=3,native_end=3;
integer mic_phase_offset=0;
integer mic_repeat=1,mic_attempt;
string mic_before="";
integer before_count,cmd_start,cmd_end;
integer range_mode=0;
longint cycle_limit=130000000,cycles=0;
integer f,i,x,y;
integer b_edges=0,m_edges=0;
integer ram_selection;
always @(posedge dut.machine.host_clk) if(range_mode && $test$plusargs("MIC_TRACE") &&
    dut.machine.ram_request && dut.machine.ram_ready)
 $display("MIC RAM PA=%06h WRITE=%b DATA=%08h STATUS=%b",
    {dut.machine.ram_word_address,2'b0},dut.machine.ram_write,dut.machine.ram_write_data,
    dut.machine.ram_response_status);

// ECKAB1 lines 121-157, 192-253 and 258-292. Observe transactions
// at the same CMI boundary as the L0008, independently of monitor output.
integer patch_count=0;
integer pcs_transfers=0;
wire [23:0] pcs_addr={dut.machine.pcs.word_address,2'b0};
// ECKAB3, test 068. Distinguish a failed bus access from a data
// comparison by recording the last address before a machine check.
always @(posedge dut.machine.host_clk) if(range_mode && cmd_start=='h68 &&
    !$test$plusargs("MIC_BOARD_TAPE") && dut.machine.pcs.request && dut.machine.pcs.ready) begin
 pcs_transfers<=pcs_transfers+1;
 if(pcs_transfers<12 || pcs_addr>=24'hf0bff0 || pcs_addr<=24'hf08010 || $test$plusargs("MIC_TRACE"))
  $display("PCS068 %d CS=%h PA=%h WRITE=%b DATA=%h",pcs_transfers,dut.machine.cs_address,
    pcs_addr,dut.machine.pcs.write_enable,
    dut.machine.pcs.write_enable ? dut.machine.pcs.write_data : dut.machine.pcs.read_data);
end
always @(posedge dut.m_clock) if(diagnostic_active && native_start=='h68 &&
    (!dut.machine.mic_utrap_l || dut.machine.trap_clock_stop))
 $display("TRAP068 %d CS=%h PA=%h VA=%h PRI=%d",pcs_transfers,dut.machine.cs_address,
    dut.machine.mic.pad_h,dut.machine.mic.mad_h,dut.machine.mic.UTR.utr_trap_pri_h);
always @(posedge dut.machine.host_clk) if(range_mode && cmd_start==1 &&
    !$test$plusargs("MIC_BOARD_TAPE") && !$test$plusargs("MIC_RDM_TESTS") &&
    dut.machine.pcs.request && dut.machine.pcs.ready) begin
 if(!dut.machine.pcs.write_enable)
  $display("PCS READ %06h %08h",pcs_addr,dut.machine.pcs.read_data);
 else if(pcs_addr>=24'hf08000) begin
  $display("PCS WRITE %06h %08h",pcs_addr,dut.machine.pcs.write_data);
  if(pcs_addr==24'hf0c000 && dut.machine.pcs.write_data[0])patch_count<=0;
 end else begin
  if(!dut.machine.pcs.board.bitmap_write || !dut.machine.pcs.write_data[0] ||
      pcs_addr!=32'hf00000+patch_count*4 || dut.machine.pcs.byte_enable!=15)
   $fatal(1,"Invalid PCS bitmap write %d at %h",patch_count,pcs_addr);
  patch_count<=patch_count+1;
  if(patch_count==8191)$display("PCS BITMAP 8192 END %06h",pcs_addr);
 end
end

// ECKAC V07.03 092 (V08 listing lines 7687–7719). Observe the
// address and following data at the same boundary as the CMI slave.
reg wcs_address_seen=0;
always @(posedge dut.machine.host_clk) if(range_mode && $test$plusargs("MIC_BOARD_TAPE") &&
    dut.machine.memory.slave.edge_b) begin
 if(wcs_address_seen)
  $display("WCS WRITE DATA=%08h",dut.machine.memory.slave.previous_data);
 wcs_address_seen<=!dut.machine.memory.slave.previous_busy &&
                   dut.machine.memory.slave.previous_data[27] &&
                   dut.machine.memory.slave.previous_data[23:0]==24'hf00000;
end
always @(posedge dut.m_clock) if(range_mode && $test$plusargs("MIC_BOARD_TAPE") &&
    dut.machine.dpm.but_h==6'h27)
 $display("WCS BRANCH PRESENT_L=%b CS=%04h",dut.machine.dpm.wcs_present_l,dut.machine.cs_address);
always @(negedge dut.b_clock)b_edges=b_edges+1;
always @(negedge dut.m_clock)m_edges=m_edges+1;
always @(posedge dut.b_clock) if(range_mode && diagnostic_active && $test$plusargs("MIC_TRACE") &&
    dut.machine.cs_address>=14'h1800 && dut.machine.cs_address<14'h1840)
 $display("MIC B EDGE CS=%h PRK=%b%b%b%b ADK=%b%b%b%b CMK=%b%b%b%b CAK=%b%b%b%b ST=%b SNAP=%b",
    dut.machine.cs_address,
    dut.machine.mic.PRK.prefetch_del_h,dut.machine.mic.PRK.add_reg_ena_h,dut.machine.mic.PRK.cyc_in_prog_h,dut.machine.mic.PRK.status_val_h,
    dut.machine.mic.ADK.prefetch_del_h,dut.machine.mic.ADK.add_reg_ena_h,dut.machine.mic.ADK.cyc_in_prog_h,dut.machine.mic.ADK.status_val_h,
    dut.machine.mic.CMK.prefetch_del_h,dut.machine.mic.CMK.add_reg_ena_h,dut.machine.mic.CMK.cmi_in_prog_h,dut.machine.mic.CMK.status_valid_h,
    dut.machine.mic.CAK.prefetch_del_h,dut.machine.mic.CAK.add_reg_ena_h,dut.machine.mic.CAK.cyc_in_prog_h,dut.machine.mic.CAK.status_val_h,
    dut.machine.mic.status_valid_l,dut.machine.mic.snapshot_cmi_l);
always @(posedge dut.b_clock) if(range_mode && diagnostic_active && $test$plusargs("MIC_TRACE") &&
    dut.machine.cs_address>=14'h1800 && dut.machine.cs_address<14'h1820 && native_start==10'h07a)
 $display("TOK CS=%h CTL=%h WBUS=%h TCSR=%b%b%b%b%b%b%b%b%b%b IICR=%h SERVICE=%b INT=%b PENDING=%b BUT=%h",
    dut.machine.cs_address,dut.machine.timer_device.wctrl,dut.wbus,dut.machine.timer_device.error,
    dut.machine.timer_device.tvp,dut.machine.timer_device.irq,dut.machine.timer_device.ie,dut.machine.timer_device.sc,
    dut.machine.timer_device.transfer,dut.machine.timer_device.sr,dut.machine.timer_device.tr,dut.machine.timer_device.vp,
    dut.machine.timer_device.run,dut.machine.timer_device.iicr,dut.machine.timer_service,dut.machine.timer_int_l,
    dut.machine.ubi_int_pending_l,dut.machine.dpm.msid_instance.but_instance.but_h);
always @(posedge dut.m_clock) if(range_mode && diagnostic_active && $test$plusargs("MIC_TRACE") && native_start==10'h07c)
 $display("ACLO CS=%h RDCTRL=%h MSEQ=%b RTUT=%b MISC=%h SYNC=%b PREV=%b GATE=%b SPFI=%b PEND=%b IPL=%h RAWINT=%b",
    dut.machine.cs_address,dut.machine.rd_control,dut.machine.mseq_init_l,dut.machine.ubi_rtut_dinh_l,
    dut.machine.ubi_misc,dut.machine.sync_aclo_h,dut.machine.power_fail.previous_aclo_h,dut.machine.power_fail.init_time_l,
    dut.machine.spfi_l,dut.machine.psl_device.power_pending,dut.machine.psl_device.ipl,dut.machine.int_pending_l);
always @(posedge dut.b_clock) if(range_mode && diagnostic_active && $test$plusargs("MIC_TRACE") &&
    native_start>=10'h08f && native_start<=10'h098 &&
    (dut.machine.dpm.dc610_ccc_instance.cc_ctrl_h==4'hc || dut.machine.dpm.dc610_ccc_instance.cc_ctrl_h==4'he))
 $display("CCC CC CS=%h IR=%h CTL=%h SIZE=%b WB=%h NATIVE=%b PSW=%b OLD=%b CC1=%b CC2=%b NEW=%b",
    dut.machine.cs_address,dut.machine.dpm.dc610_ccc_instance.ir_h,dut.machine.dpm.dc610_ccc_instance.cc_ctrl_h,
    dut.machine.dpm.dc610_ccc_instance.d_size_h,dut.wbus,!dut.machine.dpm.dc610_ccc_instance.comp_h,
    dut.machine.dpm.dc610_ccc_instance.dz_psw_h,dut.machine.dpm.dc610_ccc_instance.cc_h,
    dut.machine.dpm.dc610_ccc_instance.cc_op1_h,dut.machine.dpm.dc610_ccc_instance.cc_op2_h,dut.machine.dpm.dc610_ccc_instance.cc_d_h);
always @(dut.m_clock) if(range_mode && diagnostic_active && $test$plusargs("MIC_TRACE") && native_start==10'h065)
 $display("USTK CS=%h M=%b P1=%b PTR=%h A=%h IN=%h OUT=%h JS=%b DEC=%b SEL=%b NEXT=%h",
    dut.machine.cs_address,dut.m_clock,dut.machine.dpm_phase1,
    dut.machine.dpm.msid_instance.MSQ.ustkptr_h,dut.machine.dpm.msid_instance.ustk_addr_h,
    dut.machine.dpm.msid_instance._cs_addr_h,dut.machine.dpm.msid_instance.ustk_q_h,
    dut.machine.dpm.msid_instance.MSQ._jsr_h,dut.machine.dpm.msid_instance.MSQ.dec_ret_h,
    dut.machine.dpm.msid_instance.MSQ.am_ret_h,dut.machine.dpm.msid_instance.MSQ.next_h);
always @(dut.b_clock) if(range_mode && diagnostic_active && $test$plusargs("MIC_TRACE") && native_start==10'h0a7 &&
    dut.machine.cs_address>=14'h1800 && dut.machine.cs_address<14'h1810)
 $display("BUTXB CS=%h B=%b GDI=%b UTRAP=%b PEND=%b PRI=%0d SRC=%b INUSE=%b SEL=%b PEND0=%b PEND1=%b STAT0=%b STAT1=%b STATUS=%b PREF=%b VAL=%b MME=%b/%b PAR=%b HIT=%b/%b WB=%h WC=%h",
    dut.machine.cs_address,dut.b_clock,dut.machine.mic_dest_inh_l,dut.machine.mic_utrap_l,
    dut.machine.mic.UTR.utrap_pend_h,dut.machine.mic.UTR.utr_trap_pri_h,dut.machine.mic.UTR.msrc_xb_h,
    dut.machine.mic.UTR.xb_in_use_l,dut.machine.mic.UTR.xb_select_h,dut.machine.mic.UTR.xb0_utrap_pend_h,dut.machine.mic.UTR.xb1_utrap_pend_h,
    dut.machine.mic.UTR.xb0_status_h,dut.machine.mic.UTR.xb1_status_h,dut.machine.mic.UTR.status_h,
    dut.machine.mic.UTR.prefetch_cyc_h,dut.machine.mic.UTR.status_val_h,
    dut.machine.mic.ADK.mme_h,dut.machine.mic.ACV.mme_h,dut.machine.mic.tb_parity_ena_h,
    dut.machine.mic.UTR.xb0_tb_hit_h,dut.machine.mic.UTR.xb1_tb_hit_h,
    dut.machine.resolved_wbus,dut.machine.mic.latched_wctrl_h);
always @(posedge dut.CLK_VIDEO)if(dut.video_tape_motion)video_tape_motion_seen=1;
always @(posedge dut.m_clock)if(range_mode && (diagnostic_active || ($test$plusargs("MIC_FULL_PASS") && dut.machine.cs_address==14'h28)))
 $display("MIC M EDGE CS=%04h CF=%02h ACTIVE=%02h PTR=%02h B=%0d M=%0d UTRAP=%b LATCH=%b VECTOR=%h",
  dut.machine.cs_address,dut.machine.control_file,dut.machine.execution.active_cf,
  dut.machine.execute_pointer,b_edges,m_edges,dut.machine.mic_utrap_l,dut.machine.dpm.msid_instance.latch_utrap_l,dut.machine.mic_vector);
always @(posedge dut.m_clock)if(range_mode && diagnostic_active)
 $display("MIC SPA CS=%04h RSP=%h RNUM=%h ENTRY=%02h STATUS=%h RSPA=%h MSRC=%h PHASE=%b IFETCH=%b CLEAR=%b INC=%b WB_RBSP=%b WBUS=%08h",
  dut.machine.cs_address,dut.machine.dpm.SPA.rbsp_h,dut.machine.dpm.SPA.rnum_h,
  dut.machine.dpm.SPA.rbs_q_h,dut.machine.dpm.spa_st_h,dut.machine.dpm.SPA.rspa_h,
  dut.machine.dpm.msrc_h,dut.machine.dpm.dp_phase_h,
  dut.machine.dpm.SPA.ifetch_h,dut.machine.dpm.SPA.dec_zerorbsp_h,
  dut.machine.dpm.SPA.dec_inc_rbsp_h,dut.machine.dpm.SPA.dec_ldrbsp_h,
  dut.machine.resolved_wbus);
always @(posedge dut.m_clock)if(range_mode && diagnostic_active && dut.machine.dpm.msrc_h==5'h16)
 $display("MIC WBUS RNUM CS=%04h SPA=%08h ALU=%08h BUT=%08h CCC=%08h RDM=%08h MIC=%08h EXTERNAL=%08h",
  dut.machine.cs_address,dut.machine.dpm._spa_wbus_h,dut.machine.dpm._alu_wbus_h,
  dut.machine.dpm._but_wbus_h,dut.machine.dpm._ccc_wbus_h,dut.machine.rdm_wbus_drive,
  dut.machine.mic_wbus_drive,dut.machine.external_wbus);
always @(posedge dut.m_clock)if(range_mode && diagnostic_active)
 $display("MIC RTEMP CS=%04h T0=%h%h T1=%h%h RBUS=%08h WBUS=%08h",
  dut.machine.cs_address,dut.machine.dpm.spad_r.tmp_0_h.stor[0],dut.machine.dpm.spad_r.tmp_0_l.stor[0],
  dut.machine.dpm.spad_r.tmp_0_h.stor[1],dut.machine.dpm.spad_r.tmp_0_l.stor[1],
  dut.machine.dpm._spad_rbus_l,dut.machine.resolved_wbus);
always @(posedge dut.m_clock)if(range_mode && diagnostic_active && native_start<=10'h02a && native_end>=10'h02a &&
    (dut.machine.dpm.msid_instance.but_instance.PHB.dec_clr_tp_h || dut.machine.dpm.msid_instance.but_instance.PHB.dec_wr_psl_h ||
     dut.machine.dpm.msid_instance.but_instance.PHB.dec_rd_pslhi_h))
 $display("MIC PHB CS=%04h GS=%h MISC=%h D=%b BUTS=%b LD_IR=%b DO_SRVC=%b T=%b TP=%b TPEN=%b TPD=%b WB=%h",
  dut.machine.cs_address,dut.machine.dpm.msid_instance.but_instance.PHB.gd_sam_h,
  dut.machine.dpm.msid_instance.but_instance.PHB.misc_ctl_h,dut.machine.dpm.msid_instance.but_instance.PHB.d_clk_en_h,
  dut.machine.dpm.msid_instance.but_instance.PHB.but_service_h,dut.machine.dpm.msid_instance.but_instance.PHB.ld_ir_l,
  dut.machine.dpm.msid_instance.but_instance.PHB.do_service_l,dut.machine.dpm.msid_instance.but_instance.PHB.psl_t_h,
  dut.machine.dpm.msid_instance.but_instance.PHB.psl_tm_h,dut.machine.dpm.msid_instance.but_instance.PHB.tp_enable_h,
  dut.machine.dpm.msid_instance.but_instance.PHB.tp_data_h,dut.machine.resolved_wbus);
always @(posedge dut.machine.dpm.alps.qd_clk_l)if(range_mode && diagnostic_active && $test$plusargs("MIC_TRACE"))
 $display("MIC ALK CS=%04h OP=%03h ROT=%02h C31=%b CIN=%b ALKC=%b ALUD=%b P=%02h G=%02h ALUSO=%b",
  dut.machine.cs_address,dut.machine.dpm.alps.alpctl_h,dut.machine.dpm.alps.rot_h,
  dut.machine.dpm.alps.alu_c31_l,dut.machine.dpm.alps.alk_cout_l,
  dut.machine.dpm.alps.ALK.alkc_flag_h,dut.machine.dpm.alps.ALK.alkc_flag.alkc_ff_d_h,
  dut.machine.dpm.alps.p_l,dut.machine.dpm.alps.g_l,dut.machine.dpm.alps.ALK.aluso_flag_h);
always @(posedge dut.machine.dpm.alps.qd_clk_l)if(range_mode && diagnostic_active && $test$plusargs("MIC_TRACE"))
 $display("MIC SHIFT CS=%04h QIN=%b ASIN=%b Q31=%b QS=%b%b AS=%b%b QEN=%b%b SRK=%h/%h/%h SBUS=%h SRKSB=%h SRMSB=%h MBUS=%h",
  dut.machine.cs_address,dut.machine.dpm.alps.ALK.q_sin_h,dut.machine.dpm.alps.ALK.alu_sin_h,
  dut.machine.dpm.alps.q_sio_31_l,dut.machine.dpm.alps.ALK.q_sout_shl_h,dut.machine.dpm.alps.ALK.q_sout_shr_h,
  dut.machine.dpm.alps.ALK.alu_sout_shl_h,dut.machine.dpm.alps.ALK.alu_sout_shr_h,
  dut.machine.dpm.alps.ALK.dq_q_shl_l,dut.machine.dpm.alps.ALK.dq_q_shr_l,
  dut.machine.dpm.alps.rotator.pri_l,dut.machine.dpm.alps.rotator.sec_l,dut.machine.dpm.alps.rotator.shf_l,
  dut.machine.dpm.alps.sbus_h,dut.machine.dpm.alps.rotator._srk_sbus_h,dut.machine.dpm.alps.rotator._srm_sbus_h,
  dut.machine.dpm.alps.mbus_l);
reg previous_stall=0;
integer stall_age=0;
reg [31:0] previous_trap_state=0;
wire [31:0] trap_state={dut.machine.rdm.cs_trap,dut.machine.cs_address,
    dut.machine.mic_utrap_l,dut.machine.dpm.msid_instance.latch_utrap_l,
    dut.machine.trap_clock_stop,dut.m_clock};
always @(negedge clk)begin
 cycles=cycles+1;
 if(range_mode && diagnostic_active && (native_start==1 || $test$plusargs("MIC_TRACE")) && trap_state!=previous_trap_state &&
    (!dut.machine.mic_utrap_l || dut.machine.trap_clock_stop || !previous_trap_state[3] || previous_trap_state[1]))
  $display("MIC TRAP CYCLE=%0d CS=%04h UTRAP=%b LATCH=%b M=%b HALT=%b CSTRP=%04h RDCTRL=%02h",
    cycles,dut.machine.cs_address,dut.machine.mic_utrap_l,dut.machine.dpm.msid_instance.latch_utrap_l,
    dut.m_clock,dut.machine.trap_clock_stop,dut.machine.rdm.cs_trap,dut.machine.rd_control);
 previous_trap_state=trap_state;
 if(dut.rdm_tape_motion)tape_motion_seen=1;
 if(range_mode && diagnostic_active && dut.machine.mic_stall && !previous_stall)
  $display("MIC STALL CS=%04h BUS=%h MSRC=%h PRK=%b%b%b%b%b%b%b%b XSTALL=%b UTRAP=%b",
    dut.machine.cs_address,dut.machine.mic.latched_bus_h,dut.machine.mic.latched_msrc_h,
    dut.machine.mic.PRK.delay_stall_h,dut.machine.mic.PRK.bus_cyc_stall_h,
    dut.machine.mic.PRK.xb_stall_h,dut.machine.mic.PRK.pa_bus_ph1_stall_h,
    dut.machine.mic.PRK.pa_bus_ph2_stall_h,dut.machine.mic.PRK.msrc_stall_h,
    dut.machine.mic.PRK.mdr_stall_h,dut.machine.mic.PRK.mem_cyc_stall_h,
    dut.machine.mic.x_stall_h,dut.machine.mic.latched_utrap_h);
 if(range_mode && diagnostic_active && $test$plusargs("MIC_TRACE") &&
    dut.machine.mic_stall && !previous_stall)
  $display("MIC STALL RESOURCES PH1=%b PREFETCH=%b XB=%b LATXB=%b SNAP=%b CYCLE=%b ADRENA=%b MMUX=%b MEMREQ=%b XB0/1=%b%b",
    dut.machine.mic.PRK.phase_1_h,dut.machine.mic.PRK.prefetch_h,
    dut.machine.mic.PRK.xb_stall_h,dut.machine.mic.PRK.latched_xb_stall_h,
    dut.machine.mic.PRK.snapshot_cmi_l,dut.machine.mic.PRK.cyc_in_prog_h,
    dut.machine.mic.PRK.add_reg_ena_h,dut.machine.mic.PRK.mmux_sel_s1_h,
    dut.machine.mic.PRK.mem_req_h,dut.machine.mic.PRK.xb0_ldd_h,dut.machine.mic.PRK.xb1_ldd_h);
 if(dut.machine.mic_stall) stall_age=stall_age+1; else stall_age=0;
 if(range_mode && diagnostic_active && $test$plusargs("MIC_TRACE") && (stall_age==20 || stall_age==100))
  $display("MIC STALL CMI CS=%h PRE=%b PREDEL=%b PRECYC=%b CYCLE=%b ADDR_EN=%b MEMREQ=%b VAL=%b CMK_CYC=%b BUSY=%b DBBZ=%b CMI=%h STATUS=%b",
    dut.machine.cs_address,dut.machine.mic.PRK.prefetch_h,dut.machine.mic.PRK.prefetch_del_h,
    dut.machine.mic.PRK.prefetch_cyc_h,dut.machine.mic.PRK.cyc_in_prog_h,
    dut.machine.mic.PRK.add_reg_ena_h,dut.machine.mic.PRK.mem_req_h,dut.machine.mic.PRK.status_val_h,
    dut.machine.mic.CMK.cmi_in_prog_h,dut.machine.mic.CMK.busy_h,dut.machine.cmi_local_dbbz_l,
    dut.machine.cmi_local_data,dut.machine.cmi_local_status);
 previous_stall=dut.machine.mic_stall;
 if(dut.rdm.bus_wr && dut.rdm.bus_addr==16'hf80a)begin $display("LOCAL TX WRITE %h PC=%h",dut.rdm.bus_data_out,dut.rdm_pc);$fflush();end
 if(dut.rdm.local_receive)begin $display("LOCAL RX %h PC=%h",dut.console_rx_data,dut.rdm_pc);$fflush();end
 if(cycles%1000000==0)begin $display("PROGRESS cycles=%0d PC=%h reads=%0d",cycles,dut.rdm_pc,dut.rdm_tape_reads);$fflush();end
 if(!dut.rdm_reset && dut.rdm_tx_toggle!=previous_tx)begin
  transcript={transcript,$sformatf("%c",dut.rdm_tx_data)};
  terminal_tail={terminal_tail[31:0],dut.rdm_tx_data};
  if(terminal_tail==40'h52444d3e20)rdm_prompt_seen=1; // RDM> followed by a space
  if(terminal_tail[31:0]==32'h4d49433e)begin mic_prompt_seen=1;mic_prompts=mic_prompts+1;end // MIC>
 end
 previous_tx=dut.rdm_tx_toggle;
 if(diagnostic_active && dut.rdm.bus_wr && dut.rdm.bus_addr>=16'hf800)
  $display("DIAG WRITE %h %h WBUS=%h WH=%h",dut.rdm.bus_addr,dut.rdm.bus_data_out,dut.machine.resolved_wbus,dut.machine.holding);
 if(range_mode && diagnostic_active && dut.rdm.bus_wr && dut.rdm.bus_addr==16'hf81e && dut.rdm.bus_data_out[4])
  $display("MIC VBUS CAPTURE vbus=%010h dtype=%h isize=%h dsize=%h select=%h xb=%b longlit_l=%b istrm=%b lit=%h",
    dut.machine.visibility,dut.machine.dpm.msid_instance.microdec_instance.dtype_h,
    dut.machine.dpm_isize,dut.machine.dpm_size,
    dut.machine.dpm.msid_instance.microdec_instance.dsize_sel_h,
    dut.machine.mic_msrc_xb,dut.machine.dpm.msid_instance.microdec_instance.long_lit_l,
    dut.machine.dpm.msid_instance.microdec_instance.istrm_h,
    dut.machine.dpm.msid_instance.microdec_instance.lit_h);
 if(diagnostic_active && dut.rdm.bus_wr && dut.rdm.bus_addr==16'hf81d)
  $display("DIAG DRIVERS CS=%h WORD=%h DPM=%h MIC=%h CON=%h TIMER=%h PSL=%h WD=%h",dut.machine.cs_address,dut.machine.control_word,dut.machine.dpm_wbus,dut.machine.mic_wbus_drive,dut.machine.console_wbus,dut.machine.timer_wbus,dut.machine.psl_wbus,dut.machine.wd_data);
 if(diagnostic_active && dut.rdm.bus_wr && dut.rdm.bus_addr==16'hf81d)
  $display("DIAG DPM ALPCTL=%h WCTRL=%h ALU=%h BUT=%h CCC=%h SPA=%h ALK=%h",dut.machine.dpm.alpctl_h,dut.machine.dpm.wctrl_h,dut.machine.dpm._alu_wbus_h,dut.machine.dpm._but_wbus_h,dut.machine.dpm._ccc_wbus_h,dut.machine.dpm._spa_wbus_h,dut.machine.dpm.alps._alk_wbus_h);
 if(diagnostic_active && dut.rdm.bus_wr && (dut.rdm.bus_addr==16'hf802 || dut.rdm.bus_addr==16'hf81e))
  $display("DIAG CLOCK cycles=%0d CS=%h B=%0d M=%0d STALL=%b CTRL=%h",cycles,dut.machine.cs_address,b_edges,m_edges,dut.machine.mic_stall,dut.machine.dcs_control);
 if(range_mode && diagnostic_active && dut.rdm.reply_ready &&
    (dut.rdm.bus_addr==16'hf806 || dut.rdm.bus_addr==16'hf827 || dut.rdm.bus_addr==16'hf803 ||
     dut.rdm.bus_addr==16'hf822 || dut.rdm.bus_addr==16'hf823))
  $display("MIC STATUS READ %h %h CS=%04h STOP=%b PTR=%02h AGE=%0d CTRL=%02h B=%0d M=%0d",
    dut.rdm.bus_addr,dut.rdm.machine_read,dut.machine.cs_address,dut.machine.clock_stopped,
    dut.machine.execute_pointer,dut.machine.rdm.age,dut.machine.dcs_control,b_edges,m_edges);
 if((diagnostic_active || $test$plusargs("MIC_FULL_PASS")) && dut.rdm.read_pending && dut.rdm.bus_addr>=16'hf830 && dut.rdm.bus_addr<=16'hf833)
  $display("DIAG READ %h %h",dut.rdm.bus_addr,dut.rdm.machine_read);
 if(!dut.rdm_reset && dut.rdm_pc==16'h8400 && !entered)begin
  entered=1;
  if(!no_manual_wh)begin
   f=$fopen("rdm-loaded.mem","w");
   for(i=16'h8400;i<16'hb200;i=i+1)begin
    if(i%2)$fdisplay(f,"%02h",dut.rdm.ram_odd[(i-32768)/2]);
    else $fdisplay(f,"%02h",dut.rdm.ram_even[(i-32768)/2]);
   end
   $fclose(f);
  end
  $display("Original ECKAA entry on MiSTer RTL");
 end
 if(cycles>cycle_limit+95000000 || (!cpu_prompt_seen && cycles>95000000))$fatal(1,"RDM timeout PC=%h reads=%0d output=%s",dut.rdm_pc,dut.rdm_tape_reads,transcript);
end
task keycode(input [7:0] scan,input pressed);
 begin dut.hps_io.keyboard={~dut.hps_io.keyboard[10],pressed,1'b0,scan};repeat(32)@(negedge clk);end
endtask
task automatic serial_byte(input [7:0] value);
 begin
  serial_in=0;repeat(217)@(negedge clk);
  for(integer b=0;b<8;b=b+1)begin serial_in=value[b];repeat(217)@(negedge clk);end
  serial_in=1;repeat(217)@(negedge clk);
 end
endtask
task control_d;
 if($test$plusargs("SERIAL_CONSOLE"))serial_byte(4);
 else begin keycode(8'h14,1);keycode(8'h23,1);keycode(8'h23,0);keycode(8'h14,0);end
endtask
// Pace interactive commands like a 19200-baud terminal, allowing the ROM's
// line-input service to finish arming after printing its prompt.
task terminal_key(input [7:0] scan);
 begin
  if($test$plusargs("SERIAL_CONSOLE")) begin
   keycode(scan,0);
   serial_byte(dut.terminal.ascii_key);
  end else begin keycode(scan,1);keycode(scan,0);end
  repeat(13021)@(negedge clk);
 end
endtask
// Hexadecimal arguments are sent through the same PS/2 keys as an operator.
task hex_digit(input [3:0] digit);
 begin
  case(digit)
   0:terminal_key(8'h45);1:terminal_key(8'h16);2:terminal_key(8'h1e);3:terminal_key(8'h26);
   4:terminal_key(8'h25);5:terminal_key(8'h2e);6:terminal_key(8'h36);7:terminal_key(8'h3d);
   8:terminal_key(8'h3e);9:terminal_key(8'h46);10:terminal_key(8'h1c);11:terminal_key(8'h32);
   12:terminal_key(8'h21);13:terminal_key(8'h23);14:terminal_key(8'h24);15:terminal_key(8'h2b);
  endcase
 end
endtask
task hex_number(input integer number);
 begin
  if(number>=256)hex_digit(number[11:8]);
  if(number>=16)hex_digit(number[7:4]);
  hex_digit(number[3:0]);
 end
endtask
task automatic screenshot(input string name);
 integer file_handle;
 begin
  file_handle=$fopen(name,"w");
  if(!file_handle)$fatal(1,"Could not open screenshot %s",name);
  $fwrite(file_handle,"P3\n1024 768\n255\n");
  @(negedge dut.VGA_VS);@(posedge dut.VGA_DE);@(negedge dut.CLK_VIDEO);
  repeat(768*1024)begin
   while(!dut.VGA_DE)@(negedge dut.CLK_VIDEO);
   $fwrite(file_handle,"%0d %0d %0d\n",dut.VGA_R,dut.VGA_G,dut.VGA_B);
   @(negedge dut.CLK_VIDEO);
  end
  $fflush(file_handle);
  $fclose(file_handle);
 end
endtask
reg checking_swap=0;
always @(posedge clk) if(checking_swap &&
    (dut.rdm_reset || dut.terminal_reset || dut.reset || !dut.rdm_active || dut.boot_reset))
    $fatal(1,"Media change reset the running machine");
reg [7:0] replacement[0:262143];reg [4095:0] replacement_path;
task insert_cartridge(input [4:0] expected_label);
 integer n;
 begin
  dut.hps_io.img_size=262144;dut.hps_io.img_mounted=1;repeat(4)@(negedge clk);
  dut.hps_io.img_mounted=0;
  for(integer block=0;block<512;block=block+1)begin
   wait(dut.hps_io.sd_rd);@(negedge clk);
   if(dut.hps_io.sd_lba[0]!==block || dut.hps_io.sd_wr || dut.cartridge_present)
    $fatal(1,"Bad S0 block %0d",block);
   dut.hps_io.sd_ack=1;
   for(n=0;n<512;n=n+1)begin
    dut.hps_io.sd_buff_addr=n[13:0];
    dut.hps_io.sd_buff_dout=replacement[block*512+n];
    dut.hps_io.sd_buff_wr=1;@(negedge clk);
   end
   dut.hps_io.sd_buff_wr=0;@(negedge clk);dut.hps_io.sd_ack=0;
  end
  wait(!dut.mount_busy);repeat(8)@(negedge clk);
  if(!dut.cartridge_present || dut.cartridge_label!=expected_label || dut.cartridge_bad)
   $fatal(1,"DDR cartridge/label failed");
  for(n=0;n<262144;n=n+1)
   if(ddr.memory[32'h380000+n/8][(n%8)*8 +:8]!==replacement[n])
    $fatal(1,"Downloaded DDR cartridge byte %0d differs",n);
 end
endtask
initial begin
 range_mode=$value$plusargs("MIC_START=%h",native_start);
 // Diagnostic-only runs have no screen assertions. Pause the independent
 // pixel PLL model to avoid millions of irrelevant raster events.
 if(range_mode && $test$plusargs("MIC_NO_VIDEO"))dut.pll.pixel_enabled=0;
 if(range_mode && !$value$plusargs("MIC_END=%h",native_end))native_end=native_start;
 if(range_mode && (native_start<1 || native_end<native_start || native_end>232))
  $fatal(1,"Invalid diagnostic span");
 if($value$plusargs("CYCLE_LIMIT=%d",cycle_limit))begin end
 if($value$plusargs("MIC_PHASE_OFFSET=%d",mic_phase_offset) && mic_phase_offset<0)
  $fatal(1,"Invalid MIC command phase offset");
 if($value$plusargs("MIC_REPEAT=%d",mic_repeat) && (mic_repeat<1 || (!range_mode && mic_repeat!=1)))
  $fatal(1,"Invalid MIC repeat count");
 if($value$plusargs("MIC_BEFORE=%s",mic_before) && (!range_mode || mic_before.len()%2))
  $fatal(1,"Invalid diagnostic prefix");
 before_count=mic_before.len()/2;
 if($value$plusargs("NO_MANUAL_WH=%d",no_manual_wh) && no_manual_wh)begin
  force dut.machine.execution.manual_wh_strobe=1'b0;
  dut.pll.pixel_enabled=0;
 end
 if($value$plusargs("RAM_SELECTION=%d",ram_selection))
  dut.hps_io.controls[14:12]=ram_selection[2:0];
 repeat(10)@(negedge clk);rst=0;repeat(1100)@(negedge clk);
 $display("RAM CONFIG %06h",dut.ram_bytes);
 if(dut.rdm_active)$fatal(1,"Unexpected RDM ownership before Ctrl-D");
 if(dut.cartridge_present)$fatal(1,"Slot must be empty at cold boot");
 wait(dut.boot_busy);
 wait(!dut.boot_busy);
 wait(cpu_prompt_seen);
 repeat(20000)@(negedge clk);
 if(dut.boot_failed || !dut.console_active || dut.console_halt_l)
  $fatal(1,"Automatic CPU initialization failed before RDM entry");
 $display("MIC CPU INITIALIZED through original console ROM");
 if($value$plusargs("MIC_BOARD_TAPE=%s",replacement_path))begin
  if(!range_mode)$fatal(1,"MIC board tape requires a bounded diagnostic run");
  $readmemh(replacement_path,replacement);insert_cartridge(2);
 end else begin
  $readmemh("rdm/cartridge.mem",replacement);insert_cartridge(1);
 end
 if(dut.rdm_tape_motion)$fatal(1,"TU58 motion indicated while merely mounted");
 if(!dut.console_active || dut.rdm_active)$fatal(1,"Mount stole console");
 control_d;
 wait(rdm_prompt_seen);@(negedge clk);
 $display("REACHED RDM> PC=%h",dut.rdm_pc);$fflush();
 keycode(8'h2c,1);keycode(8'h2c,0); // T
 keycode(8'h24,1);keycode(8'h24,0); // E
 keycode(8'h4a,1);keycode(8'h4a,0); // /
 keycode(8'h21,1);keycode(8'h21,0); // C
 keycode(8'h5a,1);keycode(8'h5a,0);
 wait(mic_prompt_seen);@(negedge clk);
 $display("REACHED MIC> PC=%h",dut.rdm_pc);$fflush();
 if(!entered || dut.rdm_tape_reads!=2 || dut.rdm_tape_error || dut.rdm_fault)$fatal(1,"Invalid firmware boot result");
 if(!tape_motion_seen || dut.rdm_tape_motion)$fatal(1,"TU58 motion indicator did not follow firmware reads");
 if(!range_mode && !no_manual_wh && !video_tape_motion_seen)$fatal(1,"TU58 motion indicator did not reach the panel");
 diagnostic_active=!range_mode || $test$plusargs("MIC_TRACE");
 for(mic_attempt=1;mic_attempt<=before_count+mic_repeat;mic_attempt=mic_attempt+1)begin
  cmd_start=native_start;
  cmd_end=native_end;
  if(mic_attempt<=before_count)begin
   if($sscanf(mic_before.substr(2*mic_attempt-2,2*mic_attempt-1),"%h",cmd_start)!=1 ||
      cmd_start<1 || cmd_start>232)$fatal(1,"Invalid preceding diagnostic");
   cmd_end=cmd_start;
  end
  $display("MIC ATTEMPT START %0d",mic_attempt);$fflush();
  repeat(130210+mic_phase_offset+(mic_attempt-1)*7)@(negedge clk);
  terminal_key(8'h23); // D
  terminal_key(8'h43); // I
  if(!$test$plusargs("MIC_FULL_PASS"))begin
   terminal_key(8'h29);
   if($test$plusargs("MIC_RDM_TESTS")) begin
    terminal_key(8'h23);terminal_key(8'h3a);terminal_key(8'h29); // DM
   end
   terminal_key(8'h2c); // T
   terminal_key(8'h24); // E
   if($test$plusargs("SERIAL_CONSOLE"))serial_byte(8'h3a);
   else begin keycode(8'h12,1);keycode(8'h4c,1);keycode(8'h4c,0);keycode(8'h12,0);end // :
   repeat(13021)@(negedge clk);
   hex_number(cmd_start);
   terminal_key(8'h29);
   hex_number(cmd_end);
  end
  terminal_key(8'h5a);
  wait(mic_prompts==mic_attempt+1);@(negedge clk);
 end
 $display("WBUS monitor result: %s",transcript);$fflush();
 diagnostic_active=0;
 if(range_mode)begin
  if($test$plusargs("SERIAL_CONSOLE"))begin
   wait(dut.remote_tx_ready);
   if(dut.remote.error)$fatal(1,"Remote UART framing or overrun error");
  end
  $display("MIC RANGE %03x %03x TERMINATED",native_start,native_end);$finish;
 end
 if(no_manual_wh)begin $display("PASS original monitor fault run completed");$finish;end
 screenshot("rdm-screen.ppm");
 dut.hps_io.controls[17]=1;repeat(8)@(negedge clk);
 if(!dut.terminal.columns_132)$fatal(1,"132-column OSD selection did not reach terminal");
 screenshot("rdm-screen-132.ppm");
 dut.hps_io.controls[17]=0;repeat(8)@(negedge clk);
 checking_swap=1;
 // Use the mounted image interface to replace the cartridge and identify its label.
 if(!$value$plusargs("REPLACEMENT=%s",replacement_path))$fatal(1,"Missing replacement tape");
 $readmemh(replacement_path,replacement);
 insert_cartridge(2);
 dut.hps_io.img_size=0;dut.hps_io.img_mounted=1;repeat(8)@(negedge clk);dut.hps_io.img_mounted=0;
 if(dut.cartridge_present)$fatal(1,"Cartridge eject failed");
 // Truncated downloads cannot leave the previous cartridge mounted.
 dut.hps_io.downloading=1;@(negedge clk);
 dut.hps_io.address=0;dut.hps_io.data=0;dut.hps_io.wr=1;@(negedge clk);
 dut.hps_io.wr=0;dut.hps_io.downloading=0;repeat(8)@(negedge clk);
 if(dut.cartridge_present)$fatal(1,"Truncated cartridge mounted");
 $display("PASS original RDM cold boot, TE/C, ECKAA, MIC>, real terminal, cartridge replacement, label, eject, truncation");$finish;
end
endmodule
