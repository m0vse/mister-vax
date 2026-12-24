`timescale 1ns/1ps
// Synthesizable integration boundary derived from the diagnostic fixture.
// Functional RDM/UBI subset; no 8085, PCS or peripheral devices.
module ka750_system #(parameter FP750_CONTROL=0,PANEL_INPUTS=0, CONSOLE=0, MAIN_RAM=0, PCS_INSTALLED=1)(
    input reference_osc, host_clk, reset, write,
    input [23:0] ram_bytes,
    input [19:0] target_blocks,input target_change,target_locked,
    output disk_unit,target_write,output [7:0] target_byte,
    input [19:0] disk_blocks,input disk_change,disk_locked,
    output [31:0] disk_lba,output disk_rd,input disk_ack,
    input [13:0] disk_offset,input disk_wr,input [7:0] disk_byte,
    input memory_power_reset,boot_rom_early,
    output ram_request,ram_write,
    output [21:0] ram_word_address,
    output [31:0] ram_write_data,
    output [3:0] ram_byte_enable,
    input ram_ready,
    input [31:0] ram_read_data,
    input [6:0] ram_read_checks,
    input [1:0] ram_response_status,
    output ram_disable_ecc,
    input [1:0] panel_boot_h, panel_start_h,
    input panel_lock_h,
    input [7:0] console_rx_data,
    input console_rx_valid,console_tx_ready,usec_clk_h,
    output console_rx_toggle,console_tx_toggle,console_halt_l,
    output [7:0] console_tx_data,
    input [7:0] tape_rx_data,
    input tape_rx_valid,tape_tx_ready,
    output tape_rx_toggle,tape_tx_toggle,
    output [7:0] tape_tx_data,
    input [15:0] address,
    input [7:0] write_data,
    output [7:0] host_read_data,
    output [13:0] debug_cs,
    output [31:0] debug_wbus, debug_mbus, debug_cmi, debug_wh,
    output debug_stopped, debug_parity, debug_b_clock, debug_m_clock
);
    wire [79:0] ccs_word;
    wire [13:0] cs_address;
    wire [13:0] ccs_address_drive;
    wire ccs_hnext_par, hnext_par;
    wire [31:0] mic_mbus_drive, mic_wbus_drive, dpm_mbus_drive;
    wire [31:0] external_mbus=mic_mbus_drive;
    wire [31:0] shared_mbus=dpm_mbus_drive & external_mbus;
    wire [31:0] external_wbus;
    wire [15:0] mic_xbuf;
    wire [31:0] cmi_mba_data;
    wire [1:0] cmi_mba_status;
    wire cmi_mba_dbbz_l;
    wire [31:0] cmi_local_data;
    wire [1:0] cmi_local_status;
    wire cmi_local_dbbz_l, cmi_local_hold_l;
    wire [31:0] cmi_mic_data,cmi_memory_data,cmi_ubi_data,cmi_control_data,cmi_rdm_data;
    wire [1:0] cmi_mic_status,cmi_memory_status,cmi_ubi_status,cmi_control_status;
    wire cmi_mic_dbbz_l,cmi_memory_dbbz_l,cmi_ubi_dbbz_l,cmi_control_dbbz_l;
    wire [3:0] ubi_device_br_h;
    wire cpu_ram_request,cpu_ram_write,cpu_ram_ready;
    wire dma_ram_request,dma_ram_write,dma_ram_ready;
    wire mba_write,mba_request,mba_ready,combined_request,combined_write,combined_ready;
    wire [21:0] mba_address,combined_address;
    wire [31:0] mba_data,combined_data;
    wire [3:0] mba_be,combined_be;
    wire [21:0] cpu_ram_address,dma_ram_address;
    wire [31:0] cpu_ram_data,dma_ram_data;
    wire [3:0] cpu_ram_be,dma_ram_be;
    wire [15:8] dpm_xbuf;
    wire mic_msrc_xb,mic_utrap_l,mic_stall,mic_dest_inh_l,mic_mbus15;
    wire [3:0] mic_vector;
    wire [2:0] int_vector;
    wire [3:0] micro_vector=mic_vector & {1'b1,int_vector};
    wire mic_pte_probe,mic_write_error_l,mic_corrected_data_l,int_pending_l,serial_int_l;
    wire mic_status_valid,mic_ub_request,mic_interrupt_inh;
    reg [4:0] ubi_misc=5'h10;
    reg [5:0] ubi_but=0;
    reg [1:0] ubi_lit=0;
    reg ubi_rtut_dinh_l=1,ubi_interrupt_inh_h=0;
    // UBI03 E18 (74S138), qualified by latched MISC<4:3> = 11.
    wire force_tb_pe_l=ubi_misc!=5'h1e;
    wire force_cache_pe_l=ubi_misc!=5'h1f;
    wire rsbc_l=ubi_misc!=5'h1b;
    wire rtut_l=!(ubi_but==6'h03 && ubi_lit!=2'b11);
    wire ubi_int_pending_l=int_pending_l | ubi_interrupt_inh_h;
    wire dpm_phase1,dpm_service,dpm_m_en,dpm_d_en,dpm_dst,dpm_cm,dpm_osr,dpm_ird1,dpm_fetch,dpm_mcs;
    wire [1:0] dpm_size,dpm_isize;
    wire [31:0] dpm_wbus;
    wire [31:0] resolved_wbus;
    wire [31:0] wd_data;
    wire wd_manual_enable, cf_drive_wbus, wd_write_valid;
    wire [31:0] rdm_wbus_drive = (cf_drive_wbus || wd_manual_enable) ? wd_data : 32'hffffffff;
    wire [31:0] console_wbus,tape_wbus,timer_wbus,psl_wbus;
    wire tape_int_l;
    wire timer_service,timer_int_l,proc_init_l;
    wire dpm_uvctr;
    wire [31:0] fp750_wbus;
    wire [7:0] fp_opcode;
    wire fp750_stall_l,fp750_z_l,fp750_v_l,fp750_fault_l,fp750_trap_l;
    assign external_wbus=fp750_wbus & rdm_wbus_drive & mic_wbus_drive &
        (CONSOLE ? console_wbus & tape_wbus & timer_wbus & psl_wbus : 32'hffffffff);
    assign resolved_wbus=dpm_wbus & external_wbus;
    wire cf_stop_clock, cf_trace_enable, exec_read_valid,trap_clock_stop,match_clock_stop,cf_vbus_load;
    wire [7:0] exec_read_data;
    wire [31:0] holding;
    wire [5:0] execute_pointer;
    wire [7:0] dcs_control;
    wire [13:0] trace_write_address;
    wire [7:0] maintenance_control;
    wire [79:0] physical_word, mapped_word;
    wire [79:0] pcs_word;
    wire pcs_patch;
    reg pcs_redirect=0;
    wire [79:0] control_word = cs_address<14'h1800 ? ccs_word :
        cs_address<14'h2000 ? mapped_word : pcs_word;
    wire [7:0] control_file,host_control_file;
    wire store_write_valid;
    wire rd_write_valid;
    wire cs_par_error;
    reg front_parity=0;
    reg [8:0] ubi_bus_fpa;
    wire ubi_busf_par = ~^ubi_bus_fpa;
    reg [7:0] high_next;
    reg dcs_high_next_active=0;
    wire [7:0] read_data, rd_control;
    wire [7:0] wd_read_data;
    wire wd_read_valid;
    wire read_valid, write_valid, clock_stopped, dc_low;
    wire [1:0] requested_clk_ctrl;
    wire parity_scan_halt;
    wire [1:0] clk_ctrl_h = (cf_stop_clock || trap_clock_stop || match_clock_stop || parity_scan_halt) ?
        2'b00 : requested_clk_ctrl;
    reg cpu_osc_enabled=1;
    // DC LOW holds the SAC halt latch reset during a parity scan. Apply
    // PAR STOP outside the SAC, after the oscillator pulse has ended.
    always @(negedge reference_osc or posedge reset)
        if(reset) cpu_osc_enabled<=1;
        else cpu_osc_enabled<=!parity_scan_halt;
    wire cpu_osc=reference_osc & cpu_osc_enabled;
    wire b_clk_l, m_clk_l, disable_hi_next_h;
    // UBI15 E28 (74S374) D0/Q0: register MIC GEN DEST INH L on M CLK L.
    reg prev_dest_inh_l=1'b1;
    always @(posedge m_clk_l) prev_dest_inh_l <= mic_dest_inh_l;
    // UBI14 E132 (74S175): DCLO BBSY L clears Q2 and Q1. D2 is
    // DCLO BBSY L and D1 is Q2, so release follows two M clock edges.
    reg mseq_init_stage=0, mseq_init_l=0;
    always @(posedge m_clk_l or posedge dc_low or posedge reset) begin
        if(reset || dc_low) begin
            mseq_init_stage <= 0;
            mseq_init_l <= 0;
        end else begin
            mseq_init_stage <= 1;
            mseq_init_l <= mseq_init_stage;
        end
    end
    wire micro_addr_inh_l;
    wire [13:0] dpm_address_drive, rdm_address_drive;
    // Comet models released open-collector CS address drivers as logic 1.
    wire [13:0] next_address_drive = !disable_hi_next_h ?
        {high_next,6'h3f} : 14'h3fff;
    wire [13:0] ordinary_next=next_address_drive & ccs_address_drive;
    wire [13:0] selected_next=pcs_redirect && !disable_hi_next_h ?
        {4'ha,ordinary_next[9:0]} : ordinary_next;
    assign cs_address = dpm_address_drive & rdm_address_drive & selected_next;
    // UBI15 E16, MIC04 E44/E84, and DPM21 E58/E50. Each 74LS165 shifts
    // DH first; UBI follows MIC which follows the DPM in the daisy chain.
    wire [39:0] visibility;
    assign visibility[7:0] = {console_halt_l,1'b0,ubi_int_pending_l,ubi_busf_par,
                              ubi_rtut_dinh_l,hnext_par,force_cache_pe_l,force_tb_pe_l};
    assign visibility[15:8] = {proc_init_l,mic_mbus15,mic_utrap_l,mic_dest_inh_l,
                               micro_vector[0],micro_vector[1],micro_vector[2],micro_vector[3]};
    assign visibility[23:16] = {2'b00,mic_write_error_l,mic_corrected_data_l,mic_ub_request,
                                mic_status_valid,mic_stall,mic_msrc_xb};
    assign visibility[31:24] = {dpm_cm,dpm_osr,cs_par_error,disable_hi_next_h,
                                dpm_uvctr,dpm_ird1,dpm_service,dpm_fetch};
    assign visibility[39:32] = {mseq_init_l,dpm_mcs,dpm_size[1],dpm_size[0],
                                timer_int_l,dpm_dst,dpm_isize[1],dpm_isize[0]};
    // MP01269 FPA21 C81/B17, DPM BUT/30. ECKAB6 lines 5208-5243
    // distinguish physical presence from the software enable latch.
    // Keep the partial accelerator out of normal builds.
    wire fp750_enabled_l;
    generate if(FP750_CONTROL) begin: fp750
        reg disabled=0;
        reg [5:0] wctrl=2;
        wire d_clk_l=b_clk_l | ~dpm_d_en;
        // DEFIN.MIC FPA orders 1 and 6 strobe a single operand.
        // ECKAB6 5565-5577 uses a wake-up strobe followed by a dual
        // transfer. MBUS is inverted at the backplane.
        reg [3:0] order=0;
        reg [7:0] operation=0;
        reg waiting=0,operand_valid=0;
        reg [31:0] lhs=0,rhs=0;
        // DPM11 DC616 changes MSPA to the write address in phase two.
        // Capture the M operand before that override. WBUS settles later.
        reg [31:0] m_operand=0;
        always @(posedge b_clk_l) if(dpm_phase1) m_operand<=~shared_mbus;
        wire [31:0] sum,add_result,product;
        wire modular=operation==8'h54;
        reg [31:0] emod_middle=0;
        reg emod_fraction=0;
        wire [31:0] emod_integer,emod_remainder;
        wire emod_overflow,emod_underflow;
        ka750_emodf emod(.clk(host_clk),.a(lhs),.extension(emod_middle[7:0]),.b(rhs),
            .integral(emod_integer),.fraction(emod_remainder),
            .overflow(emod_overflow),.underflow(emod_underflow));
        wire multiply=operation==8'h44 || operation==8'h45;
        wire narrow=operation==8'h76;
        wire add_overflow,add_underflow,mul_overflow,mul_underflow;
        ka750_f_product mul(.a(lhs),.b(rhs),.narrow_d(narrow),
            .result(product),.overflow(mul_overflow),.underflow(mul_underflow));
        assign sum=modular ? emod_remainder : multiply || narrow ? product : add_result;
        wire reserved,overflow,underflow;
        ka750_f_add add(.clk(host_clk),.a(lhs),.b(rhs),.subtract_a(operation==8'h42 || operation==8'h43),
            .result(add_result),.reserved(reserved),.overflow(add_overflow),.underflow(add_underflow));
        assign overflow=modular ? emod_overflow : multiply || narrow ? mul_overflow : add_overflow;
        assign underflow=modular ? emod_underflow : multiply || narrow ? mul_underflow : add_underflow;
        wire compare=operation==8'h51;
        wire convert=operation[7:2]==6'h12;
        wire [31:0] integer_result;
        wire convert_overflow,convert_negative,convert_zero;
        ka750_cvtfi cvtfi(.operand(lhs),.mode(operation[1:0]),.value(integer_result),
            .overflow(convert_overflow),.negative(convert_negative),.zero(convert_zero));
        // The slow D clock holds operands for multiple host clocks.
        // Register arithmetic before driving the shared WBUS. EMODF's
        // two destinations are selected on separate result orders.
        reg [31:0] answer_q,integer_q;
        reg [3:0] cc_q;
        reg invalid_q,overflow_q,underflow_q,integer_trap_q;
        wire [31:0] answer=modular && !emod_fraction ? integer_q : answer_q;
        wire equal=(lhs==rhs) || (lhs[14:7]==0 && rhs[14:7]==0);
        wire [30:0] magnitude_a={lhs[14:0],lhs[31:16]};
        wire [30:0] magnitude_b={rhs[14:0],rhs[31:16]};
        wire less=!equal && (lhs[15]!=rhs[15] ? lhs[15] :
                            lhs[15] ? magnitude_a>magnitude_b : magnitude_a<magnitude_b);
        wire z=modular ? sum==0 : compare ? equal : convert ? convert_zero : (sum==0 && !overflow);
        wire v=compare ? 1'b0 : convert ? convert_overflow : overflow;
        wire n=compare ? less : convert ? convert_negative : sum[15];
        wire [3:0] cc={n,z,v,1'b0};
        reg [2:0] trap_code=0;
        reg integer_enable=0,fu_enable=0,trap_pending=0;
        wire result_read=order==4 && !waiting && !disabled;
        wire invalid=convert || narrow ? lhs[15] && lhs[14:7]==0 : reserved;
        wire float_overflow=!modular && !convert && !compare && overflow;
        wire float_underflow=!convert && !compare && underflow && fu_enable;
        always @(posedge host_clk) begin
            answer_q<=convert ? integer_result : sum;
            integer_q<=emod_integer;
            cc_q<=cc;
            invalid_q<=invalid;
            overflow_q<=float_overflow;
            underflow_q<=float_underflow;
            integer_trap_q<=convert ? convert_overflow : modular && emod_overflow;
        end
        assign fp750_z_l=!(operand_valid && cc_q[2]);
        assign fp750_v_l=!(operand_valid && cc_q[1]);
        assign fp750_fault_l=!(result_read && (invalid_q || overflow_q || underflow_q));
        assign fp750_trap_l=!trap_pending;
        assign fp750_wbus=wctrl==3 ? {29'h1fffffff,trap_code} :
                          result_read ? answer :
                          order==5 && !waiting ? {28'hfffffff,cc_q} : 32'hffffffff;
        // ECKAB6 5680-5691 and 5865-5871 distinguish a fault on the
        // result cycle from an IV-enabled trap at the next instruction.
        // A fault inhibits the D clock on the same result cycle.
        // Sample on B so the trap code survives the suppressed write.
        always @(posedge b_clk_l or negedge mseq_init_l) begin
            if(!mseq_init_l) begin
                trap_code<=0;integer_enable<=0;fu_enable<=0;trap_pending<=0;
            end else begin
                if(dpm_d_en && wctrl==0) {fu_enable,integer_enable}<=resolved_wbus[6:5];
                if(dpm_d_en && wctrl==3) begin trap_code<=0;trap_pending<=0;end
                else if(result_read) begin
                    if(invalid_q) trap_code<=0;
                    else if(overflow_q) trap_code<=3;
                    else if(underflow_q) trap_code<=4;
                    else if(integer_enable && integer_trap_q && (!modular || emod_fraction)) begin
                        trap_pending<=1;trap_code<=1;
                    end
                end
            end
        end
        assign fp750_stall_l=!waiting || disabled;
        always @(posedge m_clk_l) begin
            wctrl<=control_word[30:25];
            order<=control_word[19:16];
        end
        always @(posedge d_clk_l or negedge mseq_init_l) begin
            if(!mseq_init_l) begin
                emod_middle<=0;emod_fraction<=0;
                operation<=0;waiting<=0;operand_valid<=0;lhs<=0;rhs<=0;
            end else if(dpm_ird1) begin
                operation<=fp_opcode;operand_valid<=0;emod_fraction<=0;
                waiting<=!disabled && (fp_opcode[7:2]==6'h10 || fp_opcode==8'h51 || fp_opcode[7:2]==6'h12 || fp_opcode==8'h76 || fp_opcode==8'h54 || fp_opcode[7:1]==7'h22);
            end else if(!disabled) begin
                // ECKAB6 6475-6495 sends a wake-up followed by the
                // multiplier, extension and multiplicand. Return the
                // integer first, then the fraction with condition codes.
                if(modular && result_read) emod_fraction<=1;
                if(order==3) begin
                    operand_valid<=1;
                    lhs<=m_operand;rhs<=resolved_wbus;waiting<=0;
                end else if(order==1 || order==6) begin
                    operand_valid<=1;
                    // For serial pairs the wake-up strobe is displaced
                    // by the two operand transfers (ECKAB6 6846-6858).
                    if(modular) begin
                        lhs<=emod_middle;emod_middle<=rhs;
                        rhs<=order==6 ? resolved_wbus : m_operand;waiting<=0;
                    end else if(multiply || narrow) begin
                        lhs<=rhs;rhs<=m_operand;waiting<=0;
                    end else begin
                        lhs<=m_operand;
                        if(convert) waiting<=0;
                    end
                end
            end
        end
        always @(posedge d_clk_l or negedge mseq_init_l) begin
            if(!mseq_init_l) disabled<=0;
            else if(wctrl==6'h15) disabled<=!resolved_wbus[5];
        end
        assign fp750_enabled_l=disabled;
    end else begin: no_fp750
        assign fp750_enabled_l=1'b1;
        assign fp750_stall_l=1'b1;
        assign fp750_z_l=1'b1;assign fp750_v_l=1'b1;
        assign fp750_fault_l=1'b1;assign fp750_trap_l=1'b1;
        assign fp750_wbus=32'hffffffff;
    end endgenerate
    // UBI03 E2/E4 latch BUS/FPA on M CLOCK and use EVEN output of 74S280.
    // High-NEXT parity follows the board which supplied the latched word.
    always @(posedge m_clk_l) begin
        ubi_bus_fpa <= control_word[24:16];
        high_next <= control_word[13:6];
        pcs_redirect <= pcs_patch;
        dcs_high_next_active <= (cs_address[13:11]==3'b011 && !dcs_control[2]) ||
                                cs_address[13:10]==4'ha;
    end
    // UBI03 E17/E29 capture MISC, BUT and LIT on M CLK L. E66 qualifies
    // return-with-destination-inhibit, and E130 retains the interrupt inhibit
    // until an instruction fetch. UBI15 E130 gates the raw INT pending pin.
    always @(posedge m_clk_l or posedge reset) begin
        if(reset) begin
            ubi_misc<=5'h10;ubi_but<=0;ubi_lit<=0;
            ubi_rtut_dinh_l<=1;ubi_interrupt_inh_h<=0;
        end else begin
            ubi_misc<=control_word[75:71];ubi_but<=control_word[47:42];ubi_lit<=control_word[77:76];
            ubi_rtut_dinh_l<=!(mic_utrap_l && (!rsbc_l || !rtut_l));
            ubi_interrupt_inh_h<=(ubi_interrupt_inh_h | mic_interrupt_inh) & ~dpm_fetch;
        end
    end
    wire pcs_dbbz_l;
    wire [1:0] pcs_status;
    wire [31:0] pcs_data;
    assign cmi_local_data=pcs_data & cmi_mic_data & cmi_memory_data & cmi_mba_data & cmi_ubi_data & cmi_control_data & cmi_rdm_data;
    assign cmi_local_status=pcs_status & cmi_mic_status & cmi_memory_status & cmi_mba_status & cmi_ubi_status & cmi_control_status;
    wire [31:0] checked_ram_data;
    wire [1:0] checked_ram_status;
    wire cmi_rdm_busy_l;
    wire cmi_master_dbbz_l=cmi_mic_dbbz_l & cmi_rdm_busy_l;
    assign cmi_local_dbbz_l=pcs_dbbz_l & cmi_master_dbbz_l & cmi_memory_dbbz_l & cmi_mba_dbbz_l & cmi_ubi_dbbz_l & cmi_control_dbbz_l;
    generate if(MAIN_RAM) begin: pcs
        wire request,write_enable;
        wire [21:0] word_address;
        wire [31:0] write_data;
        wire [3:0] byte_enable;
        wire [31:0] read_data;
        reg read_valid=0;
        always @(posedge host_clk) read_valid<=request && !write_enable;
        wire ready=write_enable || read_valid;
        ka750_cmi_ram #(.PCS_REGISTERS(1)) slave(.clk(host_clk),.reset(!mseq_init_l),
            .b_clk_l(b_clk_l),.ram_bytes(ram_bytes),.cmi_data_h(cmi_local_data),
            .master_dbbz_l(!PCS_INSTALLED || cmi_master_dbbz_l),.data_out_h(pcs_data),
            .status_out_l(pcs_status),.dbbz_out_l(pcs_dbbz_l),
            .request(request),.write_enable(write_enable),.word_address(word_address),
            .write_data(write_data),.byte_enable(byte_enable),.ready(ready),.read_data(read_data),
            .response_status(2'b11),.transactions());
        ka750_pcs750 board(.clk(host_clk),.reset(reset),
            .write(request && write_enable && (&byte_enable)),
            .address({word_address,2'b0}),.data(write_data),.fetch_address(cs_address),
            .read_data(read_data),.enabled(),.bitmap_write(),.patch(pcs_patch),.word(pcs_word));
    end else begin: no_pcs
        assign pcs_data=32'hffffffff;
        assign pcs_status=2'b11;
        assign pcs_dbbz_l=1;
        assign pcs_word={80{1'b1}};
        assign pcs_patch=0;
    end endgenerate
    generate if(MAIN_RAM) begin: memory
        ka750_cmi_ram slave(.clk(host_clk),.reset(!mseq_init_l),.b_clk_l(b_clk_l),
            .ram_bytes(ram_bytes),.cmi_data_h(cmi_local_data),.master_dbbz_l(cmi_master_dbbz_l),
            .data_out_h(cmi_memory_data),.status_out_l(cmi_memory_status),.dbbz_out_l(cmi_memory_dbbz_l),
            .request(cpu_ram_request),.write_enable(cpu_ram_write),.word_address(cpu_ram_address),
            .write_data(cpu_ram_data),.byte_enable(cpu_ram_be),.ready(cpu_ram_ready),
            .read_data(checked_ram_data),.response_status(checked_ram_status),.transactions());
        // Hold the selected bus master until RAM acknowledges, including
        // a partial write's ECC read/modify/write sequence.
        ka750_ram_arbiter adapters(.clk(host_clk),.reset(reset),
            .cpu_request(dma_ram_request),.cpu_write(dma_ram_write),.cpu_address(dma_ram_address),
            .cpu_data(dma_ram_data),.cpu_be(dma_ram_be),.cpu_ready(dma_ram_ready),
            .dma_request(mba_request),.dma_write(mba_write),.dma_address(mba_address),
            .dma_data(mba_data),.dma_be(mba_be),.dma_ready(mba_ready),
            .ram_request(combined_request),.ram_write(combined_write),.ram_address(combined_address),
            .ram_data(combined_data),.ram_be(combined_be),.ram_ready(combined_ready));
        ka750_ram_arbiter arbitration(.clk(host_clk),.reset(reset),
            .cpu_request(cpu_ram_request),.cpu_write(cpu_ram_write),.cpu_address(cpu_ram_address),
            .cpu_data(cpu_ram_data),.cpu_be(cpu_ram_be),.cpu_ready(cpu_ram_ready),
            .dma_request(combined_request),.dma_write(combined_write),.dma_address(combined_address),
            .dma_data(combined_data),.dma_be(combined_be),.dma_ready(combined_ready),
            .ram_request(ram_request),.ram_write(ram_write),.ram_address(ram_word_address),
            .ram_data(ram_write_data),.ram_be(ram_byte_enable),.ram_ready(ram_ready));
    end else begin: no_memory
        assign cmi_memory_data=32'hffffffff;
        assign cmi_memory_status=2'b11;
        assign cmi_memory_dbbz_l=1;
        assign ram_request=0;assign ram_write=0;assign ram_word_address=0;
        assign ram_write_data=0;assign ram_byte_enable=0;
        assign cpu_ram_request=0;assign cpu_ram_write=0;assign cpu_ram_address=0;
        assign cpu_ram_data=0;assign cpu_ram_be=0;assign cpu_ram_ready=0;
        assign dma_ram_ready=0;
    end endgenerate
    generate if(MAIN_RAM) begin: memory_control
        wire request,write_enable,ready;
        wire [21:0] word_address;
        wire [31:0] write_data,read_data;
        wire [3:0] byte_enable;
        wire [1:0] response_status;
        ka750_cmi_ram #(.MEMORY_CONTROL(1)) slave(.clk(host_clk),.reset(!mseq_init_l),
            .b_clk_l(b_clk_l),.ram_bytes(ram_bytes),.cmi_data_h(cmi_local_data),
            .master_dbbz_l(cmi_master_dbbz_l),.data_out_h(cmi_control_data),
            .status_out_l(cmi_control_status),.dbbz_out_l(cmi_control_dbbz_l),
            .request(request),.write_enable(write_enable),.word_address(word_address),
            .write_data(write_data),.byte_enable(byte_enable),.ready(ready),.read_data(read_data),
            .response_status(response_status),.transactions());
        ka750_ms750_control controller(.clk(host_clk),.reset(!mseq_init_l),
            .power_reset(PANEL_INPUTS ? memory_power_reset : reset),
            .early_rom(PANEL_INPUTS ? boot_rom_early : 1'b0),.ram_bytes(ram_bytes),
            .full_memory_write(ram_request && ram_ready && ram_write && (&ram_byte_enable) && ram_response_status==2'b11),
            .memory_complete(ram_request && ram_ready),.memory_write(ram_write),
            .memory_address(ram_word_address),.memory_data(ram_read_data),.memory_write_data(ram_write_data),
            .memory_checks(ram_read_checks),.memory_status(ram_response_status),
            .checked_memory_data(checked_ram_data),.checked_memory_status(checked_ram_status),
            .disable_ecc(ram_disable_ecc),
            .request(request),.write_enable(write_enable),.word_address(word_address),
            .write_data(write_data),.byte_enable(byte_enable),.ready(ready),
            .read_data(read_data),.response_status(response_status));
    end else begin: no_memory_control
        assign cmi_control_data=32'hffffffff;
        assign cmi_control_status=2'b11;
        assign cmi_control_dbbz_l=1'b1;
        assign checked_ram_data=ram_read_data;
        assign checked_ram_status=ram_response_status;
        assign ram_disable_ecc=1'b0;
    end endgenerate
    generate if(MAIN_RAM && CONSOLE) begin: mba0
        wire request,write_enable,ready;
        wire [21:0] word_address;
        wire [31:0] write_data,read_data;
        wire [3:0] byte_enable;
        wire [1:0] response_status;
        wire io_init=ubi_bus_fpa[8:4]==5'h03 || ubi_bus_fpa[8:4]==5'h01;
        ka750_cmi_ram #(.MBA_REGISTERS(1)) slave(.clk(host_clk),.reset(!mseq_init_l),
            .b_clk_l(b_clk_l),.ram_bytes(ram_bytes),.cmi_data_h(cmi_local_data),
            .master_dbbz_l(cmi_master_dbbz_l),.data_out_h(cmi_mba_data),
            .status_out_l(cmi_mba_status),.dbbz_out_l(cmi_mba_dbbz_l),
            .request(request),.write_enable(write_enable),.word_address(word_address),
            .write_data(write_data),.byte_enable(byte_enable),.ready(ready),.read_data(read_data),
            .response_status(response_status),.transactions());
        ka750_rh750 adapter(.clk(host_clk),.reset(!mseq_init_l),.io_init(io_init),
            .target_blocks(target_blocks),.target_change(target_change),.target_locked(target_locked),
            .unit(disk_unit),.target_write(target_write),.target_byte(target_byte),
            .dma_read_data(checked_ram_data),.dma_write(mba_write),
            .disk_blocks(disk_blocks),.disk_change(disk_change),.disk_locked(disk_locked),.disk_lba(disk_lba),.disk_rd(disk_rd),
            .disk_ack(disk_ack),.disk_offset(disk_offset),.disk_wr(disk_wr),.disk_byte(disk_byte),
            .dma_address(mba_address),.dma_request(mba_request),.dma_data(mba_data),.dma_be(mba_be),
            .ram_bytes(ram_bytes),.dma_ready(mba_ready),.dma_status(checked_ram_status),
            .request(request),.write_enable(write_enable),.word_address(word_address),
            .write_data(write_data),.byte_enable(byte_enable),.ready(ready),
            .read_data(read_data),.response_status(response_status));
    end else begin: no_mba0
        assign disk_unit=0;assign target_write=0;assign target_byte=0;assign mba_write=0;
        assign disk_lba=0;assign disk_rd=0;assign mba_request=0;
        assign mba_address=0;assign mba_data=0;assign mba_be=0;
        assign cmi_mba_data=32'hffffffff;
        assign cmi_mba_status=2'b11;
        assign cmi_mba_dbbz_l=1'b1;
    end endgenerate
    generate if(CONSOLE) begin: unibus_registers
        wire request,write_enable,ready;
        wire [21:0] word_address;
        wire [31:0] write_data,read_data;
        wire [3:0] byte_enable;
        wire [1:0] response_status;
        wire io_init=ubi_bus_fpa[8:4]==5'h03 || ubi_bus_fpa[8:4]==5'h01;
        ka750_cmi_ram #(.UBI_REGISTERS(1)) slave(.clk(host_clk),.reset(!mseq_init_l),
            .b_clk_l(b_clk_l),.ram_bytes(ram_bytes),.cmi_data_h(cmi_local_data),
            .master_dbbz_l(cmi_master_dbbz_l),.data_out_h(cmi_ubi_data),.status_out_l(cmi_ubi_status),
            .dbbz_out_l(cmi_ubi_dbbz_l),.request(request),.write_enable(write_enable),
            .word_address(word_address),.write_data(write_data),.byte_enable(byte_enable),.ready(ready),
            .read_data(read_data),.response_status(response_status),.transactions());
        ka750_ubi_registers #(.DMA_ENABLED(MAIN_RAM)) registers(.clk(host_clk),.reset(!mseq_init_l),.io_init(io_init),
            .request(request),.write_enable(write_enable),.word_address(word_address),
            .write_data(write_data),.byte_enable(byte_enable),.ready(ready),.read_data(read_data),
            .response_status(response_status),.br_request_h(ubi_device_br_h),.npr_request_h(),
            .unibus_address(),.unibus_data(),.unibus_command(),
            .dma_request(dma_ram_request),.dma_write(dma_ram_write),.dma_word_address(dma_ram_address),
            .dma_write_data(dma_ram_data),.dma_byte_enable(dma_ram_be),.dma_ready(dma_ram_ready),
            .dma_read_data(checked_ram_data),.dma_response_status(checked_ram_status));
    end else begin: no_unibus_registers
        assign cmi_ubi_data=32'hffffffff;
        assign cmi_ubi_status=2'b11;
        assign cmi_ubi_dbbz_l=1'b1;
        assign ubi_device_br_h=0;
        assign dma_ram_request=0;assign dma_ram_write=0;assign dma_ram_address=0;
        assign dma_ram_data=0;assign dma_ram_be=0;
    end endgenerate
    ka750_console console_device(.reset(!mseq_init_l),.m_clk_l(m_clk_l),.b_clk_l(b_clk_l),
        .d_clk_enable_h(dpm_d_en),.instr_fetch_h(dpm_fetch),
        .panel_lock_h(PANEL_INPUTS ? panel_lock_h : 1'b0),.tape_select(1'b0),
        .cs_wctrl_h(control_word[30:25]),.wbus_h(resolved_wbus),.wbus_out_h(console_wbus),
        .rx_data(console_rx_data),.rx_valid(CONSOLE && console_rx_valid),.tx_ready(console_tx_ready),
        .rx_toggle(console_rx_toggle),.tx_toggle(console_tx_toggle),.tx_data(console_tx_data),
        .con_halt_l(console_halt_l),.serial_int_l(serial_int_l),.debug_crar());
    ka750_console tape_device(.reset(!mseq_init_l),.m_clk_l(m_clk_l),.b_clk_l(b_clk_l),
        .d_clk_enable_h(dpm_d_en),.instr_fetch_h(dpm_fetch),.panel_lock_h(1'b1),.tape_select(1'b1),
        .cs_wctrl_h(control_word[30:25]),.wbus_h(resolved_wbus),.wbus_out_h(tape_wbus),
        .rx_data(tape_rx_data),.rx_valid(CONSOLE && tape_rx_valid),.tx_ready(tape_tx_ready),
        .rx_toggle(tape_rx_toggle),.tx_toggle(tape_tx_toggle),.tx_data(tape_tx_data),
        .con_halt_l(),.serial_int_l(tape_int_l),.debug_crar());
    ka750_timer timer_device(.reset(reset | !proc_init_l),.m_clk_l(m_clk_l),.b_clk_l(b_clk_l),
        .d_clk_enable_h(dpm_d_en),.usec_clk_h(usec_clk_h),
        .cs_wctrl_h(control_word[30:25]),.wbus_h(resolved_wbus),.wbus_out_h(timer_wbus),
        .service_h(timer_service),.timer_int_l(timer_int_l));
    wire sync_aclo_h,spfi_l;
    ka750_power_fail power_fail(.host_clk(host_clk),.m_clk_l(m_clk_l),.reset(reset),
        .dc_low(dc_low),.mseq_init_l(mseq_init_l),.received_aclo_h(rd_control[7]),
        .rtut_dinh_l(ubi_rtut_dinh_l),.rtut_dinh_request_h(mic_utrap_l && (!rsbc_l || !rtut_l)),
        .sync_aclo_h(sync_aclo_h),.spfi_l(spfi_l));
    ka750_psl psl_device(.reset(!mseq_init_l),.m_clk_l(m_clk_l),.b_clk_l(b_clk_l),
        .d_clk_enable_h(dpm_d_en),.cs_wctrl_h(control_word[30:25]),
        .wbus_h(resolved_wbus),.wbus_out_h(psl_wbus),.proc_init_l(proc_init_l),
        .do_service_l(dpm_service),.utrap_l(mic_utrap_l),.pte_check_or_probe_h(mic_pte_probe),
        .uvector_branch_h(dpm_uvctr),.power_fail_l(spfi_l),.write_error_l(mic_write_error_l),
        .corrected_data_l(mic_corrected_data_l),.timer_int_l(CONSOLE ? timer_int_l : 1'b1),
        .serial_int_l(CONSOLE ? serial_int_l : 1'b1),.bus_request_h(ubi_device_br_h | {CONSOLE && !tape_int_l,3'b0}),
        .int_pending_l(int_pending_l),.vector_out_h(int_vector));
    // DPM20 Q4 inverts the active-low high-NEXT parity contribution.
    assign hnext_par = ccs_hnext_par & ~(dcs_high_next_active && (^high_next));
    always @(posedge b_clk_l or posedge dc_low or posedge reset) begin
        if(reset || dc_low) front_parity <= 0;
        else if(dcs_control[3]) front_parity <= front_parity | cs_par_error;
    end
    ccs ccs_board(.cs_addr_h(cs_address),.cs_addr_out_h(ccs_address_drive),
        .m_clk_l(m_clk_l),.dis_hi_next_h(disable_hi_next_h),.cs_hnext_par_h(ccs_hnext_par),
        .cs_next_h(ccs_word[13:0]),
        .cs_jsr_h(ccs_word[14]),
        .cs_clkx_h(ccs_word[15]),
        .cs_fpa_h(ccs_word[19:16]),
        .cs_bus_h(ccs_word[24:20]),
        .cs_wctrl_h(ccs_word[30:25]),
        .cs_cc_h(ccs_word[32:31]),
        .cs_istrm_h(ccs_word[33]),
        .cs_rsrc_h(ccs_word[39:34]),
        .cs_dtype_h(ccs_word[41:40]),
        .cs_but_h(ccs_word[47:42]),
        .cs_alpctl_h(ccs_word[57:48]),
        .cs_rot_h(ccs_word[63:58]),
        .cs_msrc_h(ccs_word[68:64]),
        .cs_spw_h(ccs_word[70:69]),
        .cs_miscctl_h(ccs_word[75:71]),
        .cs_lit_h(ccs_word[77:76]),
        .cs_par_h(ccs_word[79:78]));
    // ECKAA START_EXECUTION uses F801 for the initial word while forcing
    // CS base 1800. This is the functional RDM boundary, not its full netlist.
    rdm_control_store dcs(.host_clk(host_clk),.reset(reset),.write(write),
        .address(address),.write_data(write_data),.cs_address(cs_address),.m_clk_l(m_clk_l),.sequential_execution(1'b1),
        .trace_enable(dcs_control[2]),.strobe_inhibit(maintenance_control[1]),.write_valid(store_write_valid),
        .trace_write_address(trace_write_address),
        .physical_word(physical_word),.control_file(control_file),.read_pointer(execute_pointer),
        .host_control_file(host_control_file));
    rdm_control_store_pins pins(physical_word,mapped_word);
    wire cf_chi_capture;
    rdm_microcycle_control execution(
        .host_clk(host_clk),.reset(reset),.enabled(1'b1),
        .strobe_inhibit(maintenance_control[1]),
        .capture_enable(1'b1),.write(write),
        .address(address),.write_data(write_data),.m_clk_l(m_clk_l),
        .cs_address(cs_address),.control_file(control_file),.dcs_control(dcs_control),
        .wbus(resolved_wbus),.stop_clock(cf_stop_clock),.trace_enable(cf_trace_enable),
        .read_data(exec_read_data),.read_valid(exec_read_valid),.holding(holding),
        .execute_pointer(),.drive_wbus(cf_drive_wbus),.vbus_load(cf_vbus_load),.chi_capture(cf_chi_capture));
    wire [7:0] cmi_rdm_read_data;
    wire cmi_rdm_read_valid,cmi_rdm_write_valid;
    wire [2:0] cmi_rdm_status;
    rdm_wbus_registers wd_registers(.clk(host_clk),.reset(reset),.write(write),
        .address(address),.write_data(write_data),.read_data(wd_read_data),.read_valid(wd_read_valid),
        .write_valid(wd_write_valid),.wbus_in(resolved_wbus),.wbus_data(wd_data),
        .wbus_enable(wd_manual_enable),.maintenance_control(maintenance_control));
    rdm_cmi_maintenance cmi_maintenance(.clk(host_clk),.reset(reset),.write(write),.b_clk_l(b_clk_l),
        .address(address),.write_data(write_data),.maintenance_control(maintenance_control),.chi_capture(cf_chi_capture),
        .cmi_data(cmi_local_data),.cmi_status_l(cmi_local_status),.cmi_drive(cmi_rdm_data),
        .cmi_busy_l(cmi_rdm_busy_l),.transfer_status(cmi_rdm_status),.read_data(cmi_rdm_read_data),
        .read_valid(cmi_rdm_read_valid),.write_valid(cmi_rdm_write_valid));
    rdm_clock_registers rdm(
        .host_clk(host_clk), .reset(reset), .write(write), .address(address),
        .write_data(write_data), .read_data(read_data), .read_valid(read_valid),
        .write_valid(rd_write_valid), .reference_osc(reference_osc), .b_clk_l(b_clk_l),
        .m_clk_l(m_clk_l), .cf_trace_enable(cf_trace_enable), .microtrap_l(mic_utrap_l),.cf_vbus_load(cf_vbus_load), .cs_address(cs_address), .vbus_parallel(visibility),
        .cs_parity_error(cs_par_error),.clk_ctrl_h(requested_clk_ctrl), .dc_low(dc_low), .rd_control(rd_control),
        .clock_stopped(clock_stopped), .micro_addr_inh_l(micro_addr_inh_l),
        .address_drive(rdm_address_drive), .dcs_control(dcs_control),.trace_write_address(trace_write_address),
        .parity_scan_halt(parity_scan_halt),.match_clock_stop(match_clock_stop),.trap_clock_stop(trap_clock_stop));
    assign write_valid = rd_write_valid | wd_write_valid | store_write_valid | cmi_rdm_write_valid;
    ka750_mic mic(
        .sac_reset_h(reset),.proc_init_l(proc_init_l),.b_clk_l(b_clk_l),.dpm_mcs_tmp_l(dpm_mcs),
        .dpm_phase1_h(dpm_phase1),.dpm_do_service_l(dpm_service),
        .dpm_m_clk_en_h(dpm_m_en),.dpm_d_clk_en_h(dpm_d_en),.dpm_dst_rmode_h(dpm_dst),
        .dpm_d_size_h(dpm_size),.dpm_mseq_init_l(mseq_init_l),.cs_parity_error_h(cs_par_error),
        .fp_res_op_l(fp750_fault_l),.ubi_force_tb_pe_l(force_tb_pe_l),.ubi_force_cache_pe_l(force_cache_pe_l),
        .micro_vector_h(mic_vector),.cs_msrc_h(control_word[68:64]),
        .cs_wctrl_h(control_word[30:25]),.cs_bus_h(control_word[24:20]),
        .mbus_l(shared_mbus),.mbus_out_l(mic_mbus_drive),.wbus_h(resolved_wbus),.wbus_out_h(mic_wbus_drive),
        .ubi_int_grant_h(1'b0),.dpm_psl_cm_h(dpm_cm),.dpm_ld_osr_l(dpm_osr),
        .xbuf_out_h(mic_xbuf),.xbuf_h(dpm_xbuf),.msrc_xb_h(mic_msrc_xb),.utrap_l(mic_utrap_l),
        .dpm_ird1_h(dpm_ird1),.ubi_rtut_dinh_l(ubi_rtut_dinh_l),
        .cmi_wait_l(1'b1),.cmi_data_h(cmi_local_data),.cmi_arb_l(8'hff),
        .cmi_data_out_h(cmi_mic_data),.cmi_status_out_l(cmi_mic_status),
        .cmi_dbbz_out_l(cmi_mic_dbbz_l),.cmi_hold_out_l(cmi_local_hold_l),
        .cmi_dbbz_l(cmi_local_dbbz_l),
        .cmi_hold_l(cmi_local_hold_l),
        .cmi_status_l(cmi_local_status),.ubi_cmi_ub_inh_l(1'b1),
        .dpm_instr_fetch_h(dpm_fetch),.dpm_isize_l(dpm_isize),.latched_mbus15_l(mic_mbus15),
        .sncd_ub_h(1'b0),.mem_stall_h(mic_stall),.gen_dest_inh_l(mic_dest_inh_l),
        .pte_check_or_probe_h(mic_pte_probe),.wr_bus_err_int_l(mic_write_error_l),
        .corr_data_int_l(mic_corrected_data_l),.status_valid_h(mic_status_valid),
        .ub_req_h(mic_ub_request),.interrupt_inh_h(mic_interrupt_inh));
    ka750_dpm dpm(.fp_opcode(fp_opcode),.fp_z_l(fp750_z_l),.fp_v_l(fp750_v_l),.proc_init_l(proc_init_l),
        .sac_reset_h(reset),
        .phase_1_h(dpm_phase1),.do_service_l(dpm_service),.uvctr_branch_h(dpm_uvctr),.m_clk_enable_h(dpm_m_en),
        .d_clk_enable_h(dpm_d_en),.dst_rmode_h(dpm_dst),.d_size_h(dpm_size),
        .psl_cm_h(dpm_cm),.ld_osr_l(dpm_osr),.ird1_h(dpm_ird1),.instr_fetch_h(dpm_fetch),
        .isize_l(dpm_isize),.mcs_tmp_l(dpm_mcs),.mbus_l_out(dpm_mbus_drive),.xbuf_out_h(dpm_xbuf),
        .cs_addr_in_h(cs_address),
        .ubi_busf_par_h(ubi_busf_par),
        .micro_vector_h(micro_vector),
        .mseq_init_l(mseq_init_l),
        .micro_addr_inh_l(micro_addr_inh_l),
        .xbuf_h(mic_xbuf),
        .con_halt_l(CONSOLE ? console_halt_l : 1'b1),.timer_service_h(CONSOLE ? timer_service : 1'b0),
        .fpa_present_l(!FP750_CONTROL),
        .sync_aclo_h(sync_aclo_h),
        .fp_boot_h(PANEL_INPUTS ? panel_boot_h : 2'b0),
        .fp_start_h(PANEL_INPUTS ? panel_start_h : CONSOLE ? 2'b11 : 2'b00),
        .mic_latched_mbus_15_l(mic_mbus15),
        .int_pend_l(ubi_int_pending_l),
        .fpa_enabled_l(fp750_enabled_l),
        .frnt_pnl_lock_h(PANEL_INPUTS ? panel_lock_h : 1'b0),
        .prev_dest_inh_l(prev_dest_inh_l),
        .cs_but_h(control_word[47:42]),
        .cs_dtype_h(control_word[41:40]),
        .cs_msrc_h(control_word[68:64]),
        .cs_rsrc_h(control_word[39:34]),
        .cs_rot_h(control_word[63:58]),
        .cs_alpctl_h(control_word[57:48]),
        .cs_spw_h(control_word[70:69]),
        .cs_par_h(control_word[79:78]),
        .cs_hnext_par_h(hnext_par),
        .cs_cc_h(control_word[32:31]),
        .cs_istrm_h(control_word[33]),
        .cs_lit_h(control_word[77:76]),
        .cs_misc_ctl_h(control_word[75:71]),
        .cs_clkx_h(control_word[15]),
        .cs_next_h(control_word[5:0]),
        .cs_jsr_h(control_word[14]),
        .cs_wctrl_h(control_word[30:25]),
        .cpu_osc_in_h(cpu_osc),
        .mic_mem_stall_h(mic_stall),
        .wbus_h_in(external_wbus),
        .mbus_l_in(external_mbus),
        .msrc_xb_h(mic_msrc_xb),
        .mic_utrap_l(mic_utrap_l),
        .gen_dest_inh_l(mic_dest_inh_l),
        .fpa_trap_l(fp750_trap_l),
        .fpa_stall_l(fp750_stall_l),
        .clk_ctrl_h(clk_ctrl_h),
        .wcs_present_l(1'b1),
        .b_clk_l(b_clk_l),
        .m_clk_l(m_clk_l),
        .cs_addr_h(dpm_address_drive),
        .disable_hi_next_h(disable_hi_next_h),
        .cs_par_err_h(cs_par_error),
        .wbus_h_out(dpm_wbus)
    );
    // ECKAF 003 reads CLK CTRL 0 at F827 bit 6 and CTRL 1 at bit 7.
    // Report the effective clock-control lines, including CF STOP.
    assign host_read_data = address==16'hf803 ? host_control_file : address==16'hf827 ? {~clk_ctrl_h,execute_pointer} : exec_read_valid ? exec_read_data :
        address==16'hf806 ? read_data | {2'b0,cmi_rdm_status,1'b0,maintenance_control[0],1'b0} :
        read_valid ? read_data : wd_read_valid ? wd_read_data :
        cmi_rdm_read_valid ? cmi_rdm_read_data : 8'hff;
    assign debug_cs=cs_address;
    assign debug_wh=holding;
    assign debug_wbus=resolved_wbus;
    assign debug_mbus=shared_mbus;
    assign debug_cmi=cmi_local_data;
    assign debug_stopped=clock_stopped;
    assign debug_parity=front_parity;
    assign debug_b_clock=b_clk_l;
    assign debug_m_clock=m_clk_l;
endmodule
