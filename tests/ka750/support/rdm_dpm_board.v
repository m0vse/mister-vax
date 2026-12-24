`timescale 1ns/1ps
// Native RDM byte-bus adapter using the existing functional maintenance
// registers and actual Comet DPM. No host interpretation of monitor services.
module rdm_dpm_board(input clk,reset,write,input [15:0] address,
 input [7:0] write_data,output [7:0] read_data,output read_valid,write_valid,
 output parity_error);
wire [7:0] clock_data,exec_data,wd_read,rd_control,dcs_control,maintenance;
wire clock_valid,clock_write,exec_valid,wd_valid,wd_write,store_write;
wire clock_stopped,dc_low,micro_addr_inh_l,b_clk_l,m_clk_l,disable_hi_next_h;
wire [1:0] requested_clk_ctrl;
wire [13:0] rdm_address,dpm_address,cs_address;
wire [31:0] dpm_wbus,wd_data,external_wbus,resolved_wbus;
wire wd_enable,cf_drive,cf_stop,cf_trace;
wire [1:0] effective_clk_ctrl=cf_stop ? 2'b00 : requested_clk_ctrl;
wire [79:0] physical_word,control_word;
wire [7:0] control_file;
wire [39:0] visibility;
reg [8:0] bus_fpa;reg [7:0] high_next;
integer b_edges=0,m_edges=0;
always @(negedge b_clk_l or posedge reset)if(reset)b_edges<=0;else b_edges<=b_edges+1;
always @(negedge m_clk_l or posedge reset)if(reset)m_edges<=0;else m_edges<=m_edges+1;
assign visibility={~dc_low,10'bx,disable_hi_next_h,28'bx};
assign cs_address=rdm_address & dpm_address &
                  (disable_hi_next_h?14'h3fff:{high_next,6'h3f});
assign external_wbus=(wd_enable || cf_drive)?wd_data:32'hffffffff;
assign resolved_wbus=dpm_wbus & external_wbus;
assign read_valid=clock_valid || exec_valid || wd_valid;
// STATUS TRAP_OFF is high with no diagnostic breakpoint/trap source active;
// CMI is idle. The remaining status bits come from clock/visibility registers.
assign read_data=address==16'hf806 ? (clock_data|8'h02) :
                 address==16'hf827 ? {~effective_clk_ctrl[0],~effective_clk_ctrl[1],exec_data[5:0]} :
                 exec_valid?exec_data:clock_valid?clock_data:wd_read;
assign write_valid=clock_write || wd_write || store_write;
rdm_clock_registers clocks(.host_clk(clk),.reset(reset),.write(write),
 .address(address),.write_data(write_data),.read_data(clock_data),.read_valid(clock_valid),
 .write_valid(clock_write),.reference_osc(clk),.b_clk_l(b_clk_l),.m_clk_l(m_clk_l),
 .cf_trace_enable(cf_trace),.microtrap_l(1'b1),.cf_vbus_load(1'b0),.cs_address(cs_address),.vbus_parallel(visibility),
 .clk_ctrl_h(requested_clk_ctrl),.dc_low(dc_low),.rd_control(rd_control),
 .clock_stopped(clock_stopped),.micro_addr_inh_l(micro_addr_inh_l),
 .address_drive(rdm_address),.dcs_control(dcs_control));
rdm_control_store store(.host_clk(clk),.reset(reset),.write(write),.m_clk_l(m_clk_l),.sequential_execution(1'b0),
 .address(address),.write_data(write_data),.cs_address(cs_address),
 .trace_enable(dcs_control[2]),.strobe_inhibit(1'b0),.trace_write_address(14'b0),.write_valid(store_write),
 .physical_word(physical_word),.control_file(control_file),.read_pointer());
rdm_control_store_pins pins(physical_word,control_word);
rdm_microcycle_control execution(.host_clk(clk),.reset(reset),.enabled(1'b1),
 .strobe_inhibit(1'b0),
 .capture_enable(1'b1),.write(write),.address(address),.write_data(write_data),
 .m_clk_l(m_clk_l),.cs_address(cs_address),.control_file(control_file),
 .dcs_control(dcs_control),.wbus(resolved_wbus),.stop_clock(cf_stop),
 .trace_enable(cf_trace),.read_data(exec_data),.read_valid(exec_valid),
 .holding(),.execute_pointer(),.drive_wbus(cf_drive));
rdm_wbus_registers wd(.clk(clk),.reset(reset),.write(write),.address(address),
 .write_data(write_data),.read_data(wd_read),.read_valid(wd_valid),.write_valid(wd_write),
 .wbus_in(resolved_wbus),.wbus_data(wd_data),.wbus_enable(wd_enable),
 .maintenance_control(maintenance));
always @(posedge m_clk_l)begin bus_fpa<=control_word[24:16];high_next<=control_word[13:6];end
ka750_dpm dpm(.proc_init_l(!reset),.sac_reset_h(reset),.cs_addr_in_h(cs_address),
 .ubi_busf_par_h(~^bus_fpa),.micro_vector_h(4'b0),.mseq_init_l(~(reset|dc_low)),
 .micro_addr_inh_l(micro_addr_inh_l),.xbuf_h(16'b0),.con_halt_l(1'b1),
 .timer_service_h(1'b0),.fpa_present_l(1'b1),.sync_aclo_h(1'b0),
 .fp_boot_h(2'b0),.fp_start_h(2'b0),.mic_latched_mbus_15_l(1'b1),
 .int_pend_l(1'b1),.fpa_enabled_l(1'b1),.frnt_pnl_lock_h(1'b0),
 .prev_dest_inh_l(1'b1),.cs_but_h(control_word[47:42]),.cs_dtype_h(control_word[41:40]),
 .cs_msrc_h(control_word[68:64]),.cs_rsrc_h(control_word[39:34]),
 .cs_rot_h(control_word[63:58]),.cs_alpctl_h(control_word[57:48]),
 .cs_spw_h(control_word[70:69]),.cs_par_h(control_word[79:78]),
 .cs_hnext_par_h(~^high_next),.cs_cc_h(control_word[32:31]),.cs_istrm_h(control_word[33]),
 .cs_lit_h(control_word[77:76]),.cs_misc_ctl_h(control_word[75:71]),
 .cs_clkx_h(control_word[15]),.cs_next_h(control_word[5:0]),.cs_jsr_h(control_word[14]),
 .cs_wctrl_h(control_word[30:25]),.cpu_osc_in_h(clk),.mic_mem_stall_h(1'b0),
 .wbus_h_in(external_wbus),.mbus_l_in(32'hffffffff),.msrc_xb_h(1'b0),
 .mic_utrap_l(1'b1),.gen_dest_inh_l(1'b1),.fpa_trap_l(1'b1),.fpa_stall_l(1'b1),
 .clk_ctrl_h(effective_clk_ctrl),.wcs_present_l(1'b1),
 .b_clk_l(b_clk_l),.m_clk_l(m_clk_l),.cs_addr_h(dpm_address),
 .disable_hi_next_h(disable_hi_next_h),.cs_par_err_h(parity_error),.wbus_h_out(dpm_wbus));
endmodule
