`timescale 1ns/1ps
`include "front_panel_emu_tb.sv"
`include "mister_ddram_model.sv"
module mister_rom_console_tb #(
    parameter FP750_CONTROL=0,
    parameter TAPE_CHARACTER_CYCLES=13021,
    parameter TAPE_TURNAROUND_CYCLES=52084
);
    reg clk=0,rst=1;
    always #20 clk=~clk;
    wire [45:0] hps;
    wire ddr_clk,ddr_busy,ddr_rd,ddr_we,ddr_valid;
    wire [28:0] ddr_address;
    wire [7:0] ddr_burst,ddr_be;
    wire [63:0] ddr_din,ddr_dout;
    emu #(.FP750_CONTROL(FP750_CONTROL),.RDM_TAPE_CHARACTER_CYCLES(TAPE_CHARACTER_CYCLES),
          .RDM_TAPE_TURNAROUND_CYCLES(TAPE_TURNAROUND_CYCLES))
    dut(.CLK_50M(clk),.RESET(rst),.HPS_BUS(hps),
        .DDRAM_CLK(ddr_clk),.DDRAM_BUSY(ddr_busy),.DDRAM_RD(ddr_rd),.DDRAM_WE(ddr_we),
        .DDRAM_ADDR(ddr_address),.DDRAM_BURSTCNT(ddr_burst),.DDRAM_BE(ddr_be),
        .DDRAM_DIN(ddr_din),.DDRAM_DOUT(ddr_dout),.DDRAM_DOUT_READY(ddr_valid));
    mister_ddram_model ddr(.clk(ddr_clk),.reset(rst),.address(ddr_address),
        .burst_count(ddr_burst),.be(ddr_be),.rd(ddr_rd),.we(ddr_we),.din(ddr_din),
        .busy(ddr_busy),.dout(ddr_dout),.dout_ready(ddr_valid));
    string transcript="";
    reg previous_tx=0;
    integer characters=0,rom_cycles=0;
    reg saw_init=0,saw_console=0;
    reg boot_probe=0,probe_active=0,boot_detail=0,checkpoint_only=0,checkpoint_seen=0,bootstrap_seen=0;
    reg manual_loader=0,early_boot_rom=0;
    reg loader_waiting_for_input=0;
    integer probe_cycles=0,boot_host_budget=40000000;
    wire [31:0] probe_pc={dut.machine.mic.ADP.ADD3.pc_q_h,dut.machine.mic.ADP.ADD2.pc_q_h,
                          dut.machine.mic.ADP.ADD1.pc_q_h,dut.machine.mic.ADP.ADD0.pc_q_h};
    string boot_tape_path;
    reg [7:0] boot_tape[0:262143];
    reg [31:0] expected_boot_rom[0:511];
    reg require_rom_copy=0,copy_checked=0,copy_verified=0;
    reg require_tape_read=0,first_read_seen=0,require_tape_data=0;
    reg first_payload_verified=0,payload_pending=0;
    reg require_directory_copy=0,first_directory_checked=0,second_directory_checked=0;
    reg require_boot58=0,boot58_entry=0,require_boot58_prompt=0;
    reg require_vmb_copy=0;
    reg [7:0] expected_payload_byte;
    integer first_read_offset,first_read_count,payload_received=0;
    integer first_directory_errors,second_directory_errors;
    integer second_read_offset,second_read_count;
    integer previous_read_count=0;
    reg previous_boot_tape_rx=0;
    integer copy_word,copy_errors,rom_offset;
    function automatic [31:0] guest_ram_word(input integer byte_address);
        return ddr.memory[byte_address>>2][31:0];
    endfunction
    function automatic [7:0] guest_ram_byte(input integer byte_address);
        return ddr.memory[byte_address>>2][8*(byte_address&3)+:8];
    endfunction
    function automatic [31:0] probe_gpr(input integer index);
        return {dut.machine.dpm.spad_r.gpr_24_h.stor[index],dut.machine.dpm.spad_r.gpr_24_l.stor[index],
                dut.machine.dpm.spad_r.gpr_16_h.stor[index],dut.machine.dpm.spad_r.gpr_16_l.stor[index],
                dut.machine.dpm.spad_r.gpr_8_h.stor[index],dut.machine.dpm.spad_r.gpr_8_l.stor[index],
                dut.machine.dpm.spad_r.gpr_0_h.stor[index],dut.machine.dpm.spad_r.gpr_0_l.stor[index]};
    endfunction
    always @(negedge clk) begin
        if(dut.reset || dut.boot_reset || dut.test_reset) previous_tx=dut.console_tx_toggle;
        else if(previous_tx!=dut.console_tx_toggle) begin
            previous_tx=dut.console_tx_toggle;
            if((^dut.console_tx_data)===1'bx) $fatal(1,"Unknown firmware output byte");
            transcript={transcript,$sformatf("%c",dut.console_tx_data)};
            characters=characters+1;
            if(probe_active && boot_detail)
                $display("BOOT TERMINAL TX: %02h PC=%h CS=%h",dut.console_tx_data,probe_pc,dut.cs);
        end
    end
    always @(posedge clk) if(probe_active) begin
        if(dut.rdm_tape_reads!=previous_read_count) begin
            previous_read_count=dut.rdm_tape_reads;
            if(!first_read_seen) begin
                first_read_seen=1;
                first_read_offset=dut.rdm.tape.offset;
                first_read_count=dut.rdm.tape.remaining;
            end
            $display("BOOT TU58 READ: offset=%h count=%0d MRSP=%b",
                dut.rdm.tape.offset,dut.rdm.tape.remaining,dut.rdm.tape.mrsp);
        end
        // The new MS750 bootstrap reads the two directory sectors into
        // F600 and F800 while looking for a PCS loader. Observe DDR after
        // each completed call when the next READ has been accepted.
        if(!early_boot_rom && dut.rdm_tape_reads==2 && !first_directory_checked) begin
            first_directory_checked=1;
            second_read_offset=dut.rdm.tape.offset;second_read_count=dut.rdm.tape.remaining;
            first_directory_errors=0;
            for(integer byte_index=0;byte_index<512;byte_index=byte_index+1)
                if(guest_ram_byte(32'hf600+byte_index)!==boot_tape[first_read_offset+byte_index]) begin
                    first_directory_errors=first_directory_errors+1;
                    if(first_directory_errors<=8)$display("BOOT DIRECTORY F600 WRONG byte %0d actual=%h expected=%h",byte_index,
                        guest_ram_byte(32'hf600+byte_index),boot_tape[first_read_offset+byte_index]);
                end
            $display("BOOT DIRECTORY F600: mismatch=%0d next READ offset=%h count=%0d",first_directory_errors,second_read_offset,second_read_count);
        end
        if(!early_boot_rom && dut.rdm_tape_reads==3 && !second_directory_checked) begin
            second_directory_checked=1;second_directory_errors=0;
            for(integer byte_index=0;byte_index<512;byte_index=byte_index+1)
                if(guest_ram_byte(32'hf800+byte_index)!==boot_tape[second_read_offset+byte_index]) begin
                    second_directory_errors=second_directory_errors+1;
                    if(second_directory_errors<=8)$display("BOOT DIRECTORY F800 WRONG byte %0d actual=%h expected=%h",byte_index,
                        guest_ram_byte(32'hf800+byte_index),boot_tape[second_read_offset+byte_index]);
                end
            $display("BOOT DIRECTORY F800: mismatch=%0d next READ offset=%h count=%0d",second_directory_errors,dut.rdm.tape.offset,dut.rdm.tape.remaining);
        end
        if(boot_detail && dut.cpu_tape_tx_valid)
            $display("BOOT TU58 TX: %h PC=%h state=%d RXINDEX=%d",dut.cpu_tape_tx_data,probe_pc,dut.rdm.tape.state,dut.rdm.tape.rx_index);
        if(boot_detail && dut.tape_device_valid && dut.cpu_tape_rx_ready)
            $display("BOOT TU58 RX: %h PC=%h state=%d INDEX=%d",dut.tape_device_data,probe_pc,dut.rdm.tape.state,dut.rdm.tape.index);
        if(first_read_seen && !first_payload_verified && dut.tape_device_valid && dut.cpu_tape_rx_ready && dut.rdm.tape.media_request) begin
            if(payload_pending || dut.rdm.tape.media_address!=first_read_offset+payload_received)
                $fatal(1,"Original TU58 payload addressing or receive handshake mismatch");
            expected_payload_byte=boot_tape[first_read_offset+payload_received];
            if(dut.tape_device_data!==expected_payload_byte)
                $fatal(1,"Original TU58 payload differs from preserved image at byte %0d",payload_received);
            payload_pending=1;
        end
        if(boot_detail && previous_boot_tape_rx!=dut.cpu_tape_rx_toggle)
            $display("BOOT TU58 CONSUME: %h PC=%h",dut.cpu_tape_rx_data,probe_pc);
        if(payload_pending && previous_boot_tape_rx!=dut.cpu_tape_rx_toggle) begin
            if(dut.cpu_tape_rx_data!==expected_payload_byte)
                $fatal(1,"CPU did not consume the preserved TU58 byte");
            payload_received=payload_received+1;
            payload_pending=0;
            if(payload_received==first_read_count) begin
                first_payload_verified=1;
                $display("BOOT TU58 PAYLOAD VERIFIED: %0d bytes consumed by CPU",payload_received);
            end
        end
        previous_boot_tape_rx=dut.cpu_tape_rx_toggle;
    end
    always @(posedge dut.m_clock) if(dut.console_active && !dut.boot_reset && !dut.reset) begin
        if(dut.cs==14'h879) saw_init=1;
        if(dut.cs==14'h884) saw_console=1;
        if(dut.cs<14'h1800) rom_cycles=rom_cycles+1;
        if(probe_active) begin
            probe_cycles=probe_cycles+1;
            // UVERFY.MIC reaches 1731 only after XB comparisons and both
            // TB group parity and error-summary comparisons succeeded.
            if(dut.cs==14'h1731 && !checkpoint_seen) begin
                checkpoint_seen=1;
                $display("BOOT CHECKPOINT: XB and both TB group parity checks complete");
            end
            if(probe_pc>=32'h00f20400 && probe_pc<32'h00f20800 && !bootstrap_seen) begin
                bootstrap_seen=1;
                $display("BOOT PROM ENTRY: PC=%h M=%0d",probe_pc,probe_cycles);
            end
            // The final copy write can still be retiring at 0855. Verify
            // DDR after the first instruction fetch from the relocated PROM.
            if(bootstrap_seen && dut.machine.dpm_fetch && probe_pc>=32'hfa00 &&
               probe_pc<32'hfe00 && !copy_checked) begin
                copy_errors=0;
                rom_offset=dut.hps_io.controls[18] ? 256 : 0;
                for(copy_word=0;copy_word<128;copy_word=copy_word+1)
                    if({guest_ram_word(32'hfa04+copy_word*8),guest_ram_word(32'hfa00+copy_word*8)} !==
                      {expected_boot_rom[rom_offset+2*copy_word+1],expected_boot_rom[rom_offset+2*copy_word]}) begin
                        copy_errors=copy_errors+1;
                        if(copy_errors<=8)
                            $display("BOOT COPY WRONG byte=%h DDR=%h expected=%h%h",32'hfa00+copy_word*8,
                                {guest_ram_word(32'hfa04+copy_word*8),guest_ram_word(32'hfa00+copy_word*8)},
                                expected_boot_rom[rom_offset+2*copy_word+1],
                                expected_boot_rom[rom_offset+2*copy_word]);
                    end
                copy_checked=1;copy_verified=copy_errors==0;
                if(copy_verified) $display("BOOT COPY VERIFIED: all 1024 preserved ROM bytes in CMI RAM");
                else $display("BOOT COPY MISMATCH: %0d doublewords",copy_errors);
            end
            // CON05 block zero loads its 23-block image from LBN 8 at C000.
            // Check RAM when the CPU first fetches from the image.
            if(require_boot58 && dut.rdm_tape_reads>=(early_boot_rom ? 24 : 26) && dut.machine.dpm_fetch &&
               probe_pc>=32'hc000 && probe_pc<32'hc010 && !boot58_entry) begin
                for(integer byte_index=0;byte_index<23*512;byte_index=byte_index+1)
                    if(guest_ram_byte(32'hc000+byte_index)!==boot_tape[8*512+byte_index])
                        $fatal(1,"BOOT58 image differs from CON05 at byte %0d",byte_index);
                boot58_entry=1;
                $display("BOOT58 ENTRY VERIFIED: PC=%h, all %0d preserved bytes in RAM",
                         probe_pc,23*512);
                for(integer reg_number=0;reg_number<15;reg_number=reg_number+1)
                    $display("BOOT58 REGISTER R%0d=%08h",reg_number,probe_gpr(reg_number));
            end
            if(bootstrap_seen && boot_detail && (probe_cycles<200000 || probe_cycles%1024==0 ||
                (probe_pc>=32'hfd44 && probe_pc<32'hfe00)))
                $display("BOOT PROM TRACE M=%0d CS=%h PC=%h IR=%h FETCH=%b WB=%h MB=%h WCTRL=%h BUS=%h",
                    probe_cycles,dut.cs,probe_pc,dut.machine.dpm.instruction_h,dut.machine.dpm_fetch,
                    dut.wbus,dut.mbus,dut.machine.control_word[30:25],dut.machine.control_word[24:20]);
            if(boot_detail && probe_pc>=32'hc000 && probe_pc<32'hee00 &&
               dut.machine.dpm_fetch && !loader_waiting_for_input)
                $display("BOOT58 FETCH: PC=%08h CS=%04h IR=%02h",probe_pc,dut.cs,dut.machine.dpm.instruction_h);
            if(probe_pc==32'hc995 && !loader_waiting_for_input) begin
                loader_waiting_for_input=1;
                $display("BOOT58 CONSOLE INPUT: PC=%08h",probe_pc);
            end
            if((boot_detail && probe_cycles<20000) || probe_cycles%4096==0)
                $display("BOOT TRACE M=%0d CS=%04h PC=%h MK=%b TRAP=%b READS=%0d WBUS=%h MBUS=%h MAD=%h CACHE=%h HIT=%b XBS=%b",
                  probe_cycles,dut.cs,{dut.machine.mic.ADP.ADD3.pc_q_h,dut.machine.mic.ADP.ADD2.pc_q_h,
                  dut.machine.mic.ADP.ADD1.pc_q_h,dut.machine.mic.ADP.ADD0.pc_q_h},
                  dut.machine.mic_stall,dut.machine.mic_utrap_l,dut.rdm_tape_reads,
                  dut.wbus,dut.mbus,dut.machine.mic.mad_h,dut.machine.mic.cache_h,
                  dut.machine.mic.ca_hit_h,dut.machine.mic.xb_select_h);
        end
    end
    always @(posedge dut.b_clock) if(probe_active && boot_detail && probe_cycles<20000 &&
        ((dut.cs>=14'h17b0 && dut.cs<=14'h17bf) || (dut.cs>=14'h170c && dut.cs<=14'h1717) ||
         dut.cs==14'h17dd || dut.cs==14'h03ef))
        $display("BOOT XB CS=%h XB0=%h XB1=%h SEL=%b PC=%b LDD=%b%b CLK=%b DBSEL=%b CACHE=%h WBUS=%h MBUS=%h RBUS=%h MSRC=%h RSRC=%h PRE=%b VAL=%b LOADPC=%b RESET=%b%b XBSD=%b PAD=%h",
          dut.cs,{dut.machine.mic.MDP.MDR7.xb0_h,dut.machine.mic.MDP.MDR6.xb0_h,
          dut.machine.mic.MDP.MDR5.xb0_h,dut.machine.mic.MDP.MDR4.xb0_h,
          dut.machine.mic.MDP.MDR3.xb0_h,dut.machine.mic.MDP.MDR2.xb0_h,
          dut.machine.mic.MDP.MDR1.xb0_h,dut.machine.mic.MDP.MDR0.xb0_h},
          {dut.machine.mic.MDP.MDR7.xb1_h,dut.machine.mic.MDP.MDR6.xb1_h,
          dut.machine.mic.MDP.MDR5.xb1_h,dut.machine.mic.MDP.MDR4.xb1_h,
          dut.machine.mic.MDP.MDR3.xb1_h,dut.machine.mic.MDP.MDR2.xb1_h,
          dut.machine.mic.MDP.MDR1.xb1_h,dut.machine.mic.MDP.MDR0.xb1_h},
          dut.machine.mic.xb_select_h,dut.machine.mic.xb_pc_h,
          dut.machine.mic.PRK.xb0_ldd_h,dut.machine.mic.PRK.xb1_ldd_h,
          dut.machine.mic.clk_sel_h,dut.machine.mic._adk_dbus_sel_h,dut.machine.mic.cache_h,dut.wbus,dut.mbus,
          dut.machine.dpm._spad_rbus_l,dut.machine.dpm.msrc_h,dut.machine.dpm.rsrc_h,
          dut.machine.mic.PRK.prefetch_cyc_h,dut.machine.mic.PRK.status_val_h,
          dut.machine.mic.PRK.load_pc_h,dut.machine.mic.PRK.reset_xb0_ldd_h,
          dut.machine.mic.PRK.reset_xb1_ldd_h,dut.machine.mic.PRK.xb_sel_del_h,dut.machine.mic.pad_h);
    always @(dut.b_clock) if(probe_active && boot_detail && probe_cycles<20000 &&
        (dut.cs==14'h170c || dut.cs==14'h170d || dut.cs==14'h170e ||
         dut.cs==14'h17dd || dut.cs==14'h17ba))
        $display("BOOT MA CS=%h VA=%h MA=%h PAD=%h SEL=%b LMA=%b LMAD=%b AREG=%b ADKAREG=%b PRE=%b CYCLE=%b BUS=%h STALL=%b B=%b P1=%b MEMREQ=%b ADKMEM=%b LMAJK=%b%b INC=%b PREDEL=%b STAT=%b INHLMA=%b",
          dut.cs,{dut.machine.mic.ADP.ADD3.va_h,dut.machine.mic.ADP.ADD2.va_h,
          dut.machine.mic.ADP.ADD1.va_h,dut.machine.mic.ADP.ADD0.va_h},dut.machine.mic.mad_h,dut.machine.mic.pad_h,
          dut.machine.mic.ma_select_h,dut.machine.mic.latch_ma_l,dut.machine.mic.PRK.latch_ma_del_h,
          dut.machine.mic.PRK.add_reg_ena_h,dut.machine.mic.ADK.add_reg_ena_h,
          dut.machine.mic.PRK.prefetch_h,dut.machine.mic.PRK.cyc_in_prog_h,dut.machine.mic.latched_bus_h,dut.machine.mic_stall,
          dut.b_clock,dut.machine.mic.PRK.phase_1_h,dut.machine.mic.PRK.mem_req_h,dut.machine.mic.ADK.mem_req_h,
          dut.machine.mic.PRK._lma_j_h,dut.machine.mic.PRK._lma_k_h,dut.machine.mic.PRK.inval_check_h,
          dut.machine.mic.PRK.prefetch_del_h,dut.machine.mic.PRK.status_val_h,dut.machine.mic.inh_latch_ma_h);
    always @(dut.b_clock) if(probe_active && boot_detail && probe_cycles<20000 &&
        ((dut.cs>=14'h17c9 && dut.cs<=14'h17d0) || (dut.cs>=14'h1680 && dut.cs<=14'h169a) ||
         (dut.cs>=14'h17d2 && dut.cs<=14'h17d6)))
        $display("BOOT TB CS=%h B=%b P1=%b MAD=%h PAD=%h CTL=%h WR=%b HIT=%b RAWHIT=%b TP=%b DP=%b FORCE=%b PEENA=%b PEREG=%h LPER=%b%b%b LHIT=%b WB=%h UWB=%h SC=%h UT=%b",
          dut.cs,dut.b_clock,dut.machine.mic.ADK.phase_1_h,dut.machine.mic.mad_h,dut.machine.mic.pad_h,
          dut.machine.mic.ADK.tb_ctl_h,dut.machine.mic.tb_grp_wr_h,dut.machine.mic.tb_hit_h,dut.machine.mic._tlb_tb_hit_h,
          dut.machine.mic.tb_tag_perr_h,dut.machine.mic.tb_data_perr_h,dut.machine.mic.ubi_force_tb_pe_l,dut.machine.mic.tb_parity_ena_h,
          dut.machine.mic.UTR._per_q_h,dut.machine.mic.UTR.tag_1_perr_h,dut.machine.mic.UTR.tag_0_perr_h,dut.machine.mic.UTR.data_perr_h,
          dut.machine.mic.UTR.hit_h,dut.wbus,dut.machine.mic._utr_wbus_h,dut.machine.mic.UTR.sc_add_h,dut.machine.mic_utrap_l);
    always @(posedge clk) if(probe_active && boot_detail && probe_cycles<20000 &&
        ((dut.cs>=14'h1680 && dut.cs<=14'h168b) || dut.cs==14'h0028 || dut.cs==14'h17cc))
        if(dut.machine.mic.UTR.status_val_h || dut.machine.mic.UTR.set_non_exist_h || dut.machine.mic.UTR.set_uncorr_h)
            $display("BOOT STATUS CS=%h B=%b USTAT=%b STAT=%b CMP=%b NONEX=%b UNCORR=%b XB0=%b XB1=%b CMIFINAL=%b TIMEOUT=%b CACHEINT=%b",
              dut.cs,dut.b_clock,dut.machine.mic.UTR.stat_h,dut.machine.mic.UTR.status_h,dut.machine.mic.UTR.status_val_h,
              dut.machine.mic.UTR.set_non_exist_h,dut.machine.mic.UTR.set_uncorr_h,dut.machine.mic.UTR.xb0_utrap_h,dut.machine.mic.UTR.xb1_utrap_h,
              dut.machine.mic.CMK.final_cyc_dec_h,dut.machine.mic.CMK.timeout_h,dut.machine.mic.CMK.cache_int_l);
    always @(dut.machine.mic.UTR.bus_error_bit_h) if(probe_active && boot_detail && probe_cycles<20000)
        $display("BOOT BUSERR CS=%h ERR=%b STAT=%b SRC=%b VAL=%b NEX=%b UNC=%b CORR=%b XB0=%b XBSTAT0=%b XB1=%b XBSTAT1=%b ESRWRITE=%b WB=%h",
          dut.cs,dut.machine.mic.UTR.bus_error_bit_h,dut.machine.mic.UTR.stat_h,dut.machine.mic.UTR.status_h,dut.machine.mic.UTR.status_val_h,
          dut.machine.mic.UTR.set_non_exist_h,dut.machine.mic.UTR.set_uncorr_h,dut.machine.mic.UTR.set_corr_data_h,
          dut.machine.mic.UTR.xb0_utrap_h,dut.machine.mic.UTR.xb0_status_h,dut.machine.mic.UTR.xb1_utrap_h,dut.machine.mic.UTR.xb1_status_h,
          dut.machine.mic.UTR._esr_e_h,dut.wbus);
    always @(posedge clk) if(probe_active && boot_detail && probe_cycles<20000 && (dut.cs==14'h1690 || dut.cs==14'h1680 || dut.cs==14'h0028))
        $display("BOOT TBTIME CS=%h B=%b P1=%b WR=%b HIT=%b LHIT=%b FENA=%b AREGL=%b ADEL=%b EXAM=%b TAG=%b DATA=%b ERR=%h UTRAP=%b",
          dut.cs,dut.b_clock,dut.machine.mic.UTR.phase_1_h,dut.machine.mic.tb_grp_wr_h,dut.machine.mic.tb_hit_h,dut.machine.mic.UTR.hit_h,
          dut.machine.mic.UTR.func_latch_ena_h,dut.machine.mic.UTR.add_reg_ena_l,dut.machine.mic.UTR.add_reg_ena_del_h,
          dut.machine.mic.UTR.exam_tb_err_h,dut.machine.mic.tb_tag_perr_h,dut.machine.mic.tb_data_perr_h,
          dut.machine.mic.UTR._per_q_h,dut.machine.mic_utrap_l);
    always @(posedge clk) if(bootstrap_seen && boot_detail && probe_pc<32'h00f20480 && probe_pc>=32'h00f20400) begin
        if(dut.machine.memory_control.request && dut.machine.memory_control.ready)
            $display("BOOT ROM READ CS=%h PC=%h ADDR=%h DATA=%h",dut.cs,probe_pc,
                {dut.machine.memory_control.word_address,2'b00},dut.machine.memory_control.read_data);
        if(dut.machine.cpu_ram_request && dut.machine.cpu_ram_ready && dut.machine.cpu_ram_write)
            $display("BOOT RAM WRITE CS=%h PC=%h ADDR=%h DATA=%h BE=%b",dut.cs,probe_pc,
                {dut.machine.cpu_ram_address,2'b00},dut.machine.cpu_ram_data,dut.machine.cpu_ram_be);
    end
    always @(dut.b_clock) if(bootstrap_seen && boot_detail && probe_pc<32'h00f20430 && probe_pc>=32'h00f20400)
        $display("BOOT COPY XB CS=%h PC=%h B=%b P1=%b PAD=%h SEL=%b LD=%b%b REQ=%b FILL=%b RESET=%b%b PRE=%b PREDEL=%b PRECYC=%b STATUS=%b AREG=%b CYC=%b CLKSEL=%b XSTALL=%b DBSEL=%b WBUS=%h",
          dut.cs,probe_pc,dut.b_clock,dut.machine.mic.PRK.phase_1_h,dut.machine.mic.pad_h,
          dut.machine.mic.PRK.xb_sel_h,dut.machine.mic.PRK.xb0_ldd_h,dut.machine.mic.PRK.xb1_ldd_h,
          dut.machine.mic.PRK.xb_req_h,dut.machine.mic.PRK.fill_xb_req_h,dut.machine.mic.PRK.reset_xb0_ldd_h,dut.machine.mic.PRK.reset_xb1_ldd_h,
          dut.machine.mic.PRK.prefetch_h,dut.machine.mic.PRK.prefetch_del_h,dut.machine.mic.PRK.prefetch_cyc_h,dut.machine.mic.PRK.status_val_h,
          dut.machine.mic.PRK.add_reg_ena_h,dut.machine.mic.PRK.cyc_in_prog_h,dut.machine.mic.clk_sel_h,dut.machine.mic.PRK.xb_stall_h,
          dut.machine.mic._adk_dbus_sel_h,dut.wbus);
    always @(dut.m_clock) if(bootstrap_seen && boot_detail && dut.machine.dpm.instruction_h==8'hda)
        $display("BOOT USTK CS=%h M=%b P1=%b PTR=%h A=%h IN=%h LO=%h HI=%h JS=%b DEC=%b SEL=%b NEXT=%h",
          dut.cs,dut.m_clock,dut.machine.dpm_phase1,dut.machine.dpm.msid_instance.MSQ.ustkptr_h,
          dut.machine.dpm.msid_instance.ustk_addr_h,dut.machine.dpm.msid_instance._cs_addr_h,
          dut.machine.dpm.msid_instance.ustk_q_h,dut.machine.dpm.msid_instance._cs_addr_ustk_h,
          dut.machine.dpm.msid_instance.MSQ._jsr_h,dut.machine.dpm.msid_instance.MSQ.dec_ret_h,
          dut.machine.dpm.msid_instance.MSQ.am_ret_h,dut.machine.dpm.msid_instance.MSQ.next_h);
    function contains(input string needle);
        integer i;
        begin
            contains=0;
            for(i=0;i+needle.len()<=transcript.len();i=i+1)
                if(transcript.substr(i,i+needle.len()-1)==needle) contains=1;
        end
    endfunction
    task expect_text(input string needle);
        integer budget;
        begin
            budget=0;
            while(!contains(needle) && budget<(pcs_test ? 100000000 : 2000000)) begin
                repeat(256) @(negedge clk);budget=budget+256;
            end
            if(!contains(needle)) $fatal(1,"ROM console timeout CS=%h CRAR=%h WCTRL=%h output=%s wanted=%s",dut.cs,dut.machine.console_device.crar,dut.machine.console_device.wctrl,transcript,needle);
            if(dut.parity_error) $fatal(1,"ROM console parity error");
        end
    endtask
    function [7:0] scan(input [7:0] ch);
        case(ch)
            "I":scan=8'h43;"D":scan=8'h23;"E":scan=8'h24;"G":scan=8'h34;"A":scan=8'h1c;"S":scan=8'h1b;
            "L":scan=8'h4b;"P":scan=8'h4d;"W":scan=8'h1d;"B":scan=8'h32;"C":scan=8'h21;"F":scan=8'h2b;
            "N":scan=8'h31;"O":scan=8'h44;"V":scan=8'h2a;"M":scan=8'h3a;"X":scan=8'h22;"T":scan=8'h2c;"R":scan=8'h2d;
            ".":scan=8'h49;":":scan=8'h4c;
            "0":scan=8'h45;"1":scan=8'h16;"2":scan=8'h1e;"3":scan=8'h26;
            "4":scan=8'h25;"5":scan=8'h2e;"6":scan=8'h36;"7":scan=8'h3d;
            "8":scan=8'h3e;"9":scan=8'h46;"/":scan=8'h4a;" ":scan=8'h29;
            13:scan=8'h5a;
            default:scan=0;
        endcase
    endfunction
    task key(input [7:0] ch);
        begin
            if(scan(ch)==0) $fatal(1,"Unsupported test key");
            if(ch==":") begin
                dut.hps_io.keyboard={~dut.hps_io.keyboard[10],1'b1,1'b0,8'h12};
                repeat(32) @(negedge clk);
            end
            dut.hps_io.keyboard={~dut.hps_io.keyboard[10],1'b1,1'b0,scan(ch)};
            repeat(32) @(negedge clk);
            dut.hps_io.keyboard={~dut.hps_io.keyboard[10],1'b0,1'b0,scan(ch)};
            repeat(32) @(negedge clk);
            if(ch==":") begin
                dut.hps_io.keyboard={~dut.hps_io.keyboard[10],1'b0,1'b0,8'h12};
                repeat(32) @(negedge clk);
            end
        end
    endtask
    task mount_boot_tape;
        integer n;
        begin
            $readmemh(boot_tape_path,boot_tape);
            dut.hps_io.index=2;dut.hps_io.downloading=1;@(negedge clk);
            for(n=0;n<262144;n=n+1) begin
                while(dut.hps_io.ioctl_wait) @(negedge clk);
                dut.hps_io.address=n;dut.hps_io.data=boot_tape[n];dut.hps_io.wr=1;@(negedge clk);
                dut.hps_io.wr=0;@(negedge clk);
            end
            while(dut.hps_io.ioctl_wait) @(negedge clk);
            dut.hps_io.downloading=0;
            repeat(16)@(negedge clk);
            if(!dut.cartridge_present || dut.cartridge_bad) $fatal(1,"Boot cartridge mount failed");
        end
    endtask
    task command(input string text,input string response);
        integer i;
        reg [31:0] before_pcs;
        reg [31:0] before_transactions,before_ubi_transactions,before_control_transactions;
        begin
            before_pcs=dut.machine.pcs.slave.transactions;
            before_transactions=dut.machine.memory.slave.transactions;
            before_ubi_transactions=dut.machine.unibus_registers.slave.transactions;
            before_control_transactions=dut.machine.memory_control.slave.transactions;
            transcript="";
            for(i=0;i<text.len();i=i+1) key(text[i]);
            key(13);expect_text(">>>");
            if(!contains(response)) $fatal(1,"Wrong original console response: %s",transcript);
            if(text.len()>3 && text.substr(1,2)=="/P" &&
               dut.machine.memory.slave.transactions+dut.machine.unibus_registers.slave.transactions+
                   dut.machine.memory_control.slave.transactions+dut.machine.pcs.slave.transactions!=before_pcs+
                   before_transactions+before_ubi_transactions+before_control_transactions+(text=="E/P/L 200000" ? 0 : 1))
                $fatal(1,"Console command did not complete exactly one real CMI transaction");
            $display("ROM command %s -> %s",text,transcript);$fflush();
        end
    endtask
    task automatic mapped_page_copy;
        // VMS 4.6 uses BISL3 with a deferred indexed destination at
        // 8000569B to populate P0 PTEs, then MOVC3 at 80005766. Keep the
        // VAs and operand bytes, using a short loop and 2 MiB physical layout.
        command("D/I C 1FBC00",">>>");
        command("D/I D 1100",">>>");
        command("D/I 8 8014EE0C",">>>");
        command("D/I 9 800",">>>");
        command("D/G E 35FC",">>>");
        command("D/P 1FE5F8 B0000F00",">>>");
        command("D/P 1E01E4 F00003F6",">>>");
        command("D/P 7ECA4 173801DA",">>>"); // MTPR #1,MAPEN and JMP
        command("D/P 7ECA8 00569B9F",">>>");
        command("D/P 7ECAC 80",">>>");
        command("D/P 1FBCAC F000002B",">>>");
        command("D/P 1FBC7C B400001F",">>>");
        command("D/P 3F04 8014EE0C",">>>");
        command("D/P 1FE5DC B4000E00",">>>");
        command("D/P 5698 C9000000",">>>"); // BISL3 #B0000000,R0,@3F04[R9]
        command("D/P 569C 8F",">>>");
        command("D/P 56A0 DF4950B0",">>>");
        command("D/P 56A4 50D7E85E",">>>"); // DECL R0
        command("D/P 56A8 EF5907F2",">>>"); // AOBLSS #7,R9,569B
        command("D/P 56AC 0E008FD0",">>>"); // MOVL #E00,R0
        command("D/P 56B0 17500000",">>>");
        command("D/P 56B4 0057669F",">>>"); // JMP @#80005766
        command("D/P 56B8 80",">>>");
        command("D/P 5764 50280000",">>>"); // MOVC3 R0,(R7),(R1)
        command("D/P 5768 6167",">>>");     // HALT
        for(integer page=0;page<7;page++) begin
            string deposit_cmd;
            deposit_cmd=$sformatf("D/P %0x %0x",'h1fc030+4*page,'hb000010c+page);
            command(deposit_cmd.toupper(),">>>");
            deposit_cmd=$sformatf("D/P %0x 0",'h1c000c+4*page);
            command(deposit_cmd.toupper(),">>>");
        end
        command("D/G 0 BB5",">>>");
        command("D/G 1 0",">>>");
        command("D/G 7 80021800",">>>");
        command("D/G 9 0",">>>");
        command("D/P 21800 87654321",">>>");
        command("D/P 225FC 12345678",">>>");
        command("S 7ECA4","8000576B  06");
        command("E/G 3","00000003      00000E00");
        for(integer page=0;page<7;page++) begin
            if(guest_ram_word('h1c000c+4*page)!==(32'hb4000bb5-page))
                $fatal(1,"Bad P0 PTE after indexed write and MOVC3 at page %0d",page);
            for(integer offset=0;offset<512;offset+=4)
                if(guest_ram_word('h176a00-512*page+offset)!==guest_ram_word('h21800+512*page+offset))
                    $fatal(1,"MOVC3 mismatch at page %0d offset %0h",page,offset);
        end
        $display("PASS indexed P0 page table writes and seven-page MOVC3");
    endtask
    task automatic mapped_alias_write;
        // Reuse mapped_page_copy's tables and MAPEN trampoline. Three
        // different system pages compete for TB index 90. Only the last
        // one is written. The first two have M clear on purpose.
        command("D/P 7ECA8 006A359F",">>>");
        command("D/P 1FBCD4 F0000035",">>>");
        command("D/P 1FBE40 F0000D25",">>>");
        command("D/P 1FBC40 F0000D25",">>>");
        command("D/P 1FE440 B0000CD6",">>>");
        command("D/P 3FBC 8013F550",">>>");
        command("D/P 1A4A70 8000206C",">>>");
        command("D/P 19AC70 15920000",">>>");
        command("D/P 6A34 3900DA00",">>>"); // MTPR #0,TBIA
        command("D/P 6A38 20709FD5",">>>"); // TSTL @#80012070
        command("D/P 6A3C 9FD58001",">>>"); // TSTL @#80002070
        command("D/P 6A40 80002070",">>>");
        command("D/P 6A44 DF4051B0",">>>"); // MOVW R1,@3FBC[R0] to 80142070
        command("D/P 6A48 9FD1D572",">>>"); // CMPL @#80002070,R4
        command("D/P 6A4C 80002070",">>>");
        command("D/P 6A50 B10C1254",">>>"); // BNEQ halt, CMPW @#80142070,R1
        command("D/P 6A54 1420709F",">>>");
        command("D/P 6A58 03125180",">>>"); // BNEQ halt
        command("D/P 6A5C 00D655F5",">>>"); // SOBGTR R5,6A35 and HALT
        command("D/G 0 1590",">>>");
        command("D/G 1 1591",">>>");
        command("D/G 4 8000206C",">>>");
        command("D/G 5 10",">>>");
        command("S 7ECA4","80006A60  06");
        if(guest_ram_word('h1a4a70)!==32'h8000206c ||
           guest_ram_word('h19ac70)!==32'h15921591 ||
           guest_ram_word('h1fe440)!==32'hb4000cd6)
            $fatal(1,"TB alias queue=%h link=%h PTE=%h",guest_ram_word('h1a4a70),
                   guest_ram_word('h19ac70),guest_ram_word('h1fe440));
        command("E/G 5","00000005      00000000");
        $display("PASS indexed word write across three system pages at one TB index");
    endtask
    task automatic boot58_type(input string line);
        integer wait_count;
        if(!contains("BOOT58>")) $fatal(1,"Cannot send command without BOOT58>");
        transcript="";
        loader_waiting_for_input=0;
        // BOOT58's echo routine reads RXDB to check for XOFF if a
        // second key is pending. Wait for each echo as an operator would.
        for(integer letter=0;letter<line.len();letter=letter+1) begin
            key(line[letter]);
            for(wait_count=0;wait_count<1000000 && transcript.len()<=letter;wait_count=wait_count+256)
                repeat(256) @(negedge clk);
            if(transcript.len()<=letter || transcript[letter]!==line[letter])
                $fatal(1,"BOOT58 command echo mismatch at byte %0d: %s",letter,transcript);
            repeat(20000) @(negedge clk);
        end
        $display("BOOT58 COMMAND TYPED: %s",transcript);
    endtask
    task automatic deposit(input string line);
        boot58_type(line);
        key(13);
        for(integer elapsed=0;elapsed<16000000 && !contains("BOOT58>") && !contains(">>>");elapsed=elapsed+4096)
            repeat(4096) @(negedge clk);
        if(!contains("BOOT58>")) $fatal(1,"Deposit timeout PC=%h: %s",probe_pc,transcript);
        if(contains("?") || contains("%")) $fatal(1,"Deposit rejected: %s",transcript);
    endtask
    string disk_image;
    reg [7:0] db0[0:8191];
    reg kit=0,conversational=0,vms_queue=0,queue_seen=0,queue_done=0;
    wire [31:0] sysboot_base=(conversational || vms_queue) ? 32'h3600 : 32'h3000;
    integer kit_file;
    // VAXVMS047A ODS-2 file header LBN 155650, map at word 100:
    // format 1, 405c 005d => 93 blocks beginning at LBN 93.
    reg [7:0] sysboot[0:47615];
    reg [92:0] kit_reads=0;
    reg boot_disk=0,starting_vmb=0,vmb_entry=0,disk_entry=0;
    integer disk_reads=0;
    initial forever begin
        wait(dut.sd_rd[1]);@(negedge clk);
        if(!boot_disk || dut.hps_io.sd_wr[1] || (!kit && dut.sd_lba[1]!==0) || !vmb_entry)
            $fatal(1,"Unexpected DB0 request for block %h",dut.sd_lba[1]);
        if(kit) begin
            if(dut.sd_lba[1]>=311200 || $fseek(kit_file,dut.sd_lba[1]*512,0)!=0)
                $fatal(1,"Invalid DB0 LBN %d",dut.sd_lba[1]);
            if($fread(db0,kit_file,0,512)!=512) $fatal(1,"Short DB0 sector");
            if(dut.sd_lba[1]>=93 && dut.sd_lba[1]<=185)
                kit_reads[dut.sd_lba[1]-93]=1;
        end
        disk_reads=disk_reads+1;
        dut.hps_io.sd_ack=2;
        for(integer n=0;n<512;n=n+1)begin
            dut.hps_io.sd_buff_addr=n[13:0];
            dut.hps_io.sd_buff_dout=db0[n];
            dut.hps_io.sd_buff_wr=1;@(negedge clk);
        end
        dut.hps_io.sd_buff_wr=0;@(negedge clk);dut.hps_io.sd_ack=0;
    end
    always @(posedge dut.m_clock) if(starting_vmb && dut.machine.dpm_fetch) begin
        if(!vmb_entry && probe_pc==32'h200) begin
            for(integer r=0;r<=5;r=r+1)
                if(probe_gpr(r)!==(r==1 ? 32'hf28000 : r==5 ? (kit ? (conversational ? 32'h81 : 32'h80) : 32'h88) : 0))
                    $fatal(1,"Wrong VMB R%0d=%h",r,probe_gpr(r));
            if(probe_gpr(14)!==32'h200) $fatal(1,"Wrong VMB SP=%h",probe_gpr(14));
            vmb_entry=1;
            $display("VMB ENTRY VERIFIED: PC=%h R1=%h SP=%h",probe_pc,probe_gpr(1),probe_gpr(14));
        end
        if(kit && vmb_entry && disk_reads>0 && probe_pc==sysboot_base && !disk_entry) begin
            if(!(&kit_reads)) $fatal(1,"Missing SYSBOOT sectors");
            for(integer n=0;n<47616;n=n+1)
                if(guest_ram_byte(sysboot_base+n)!==sysboot[n])
                    $fatal(1,"SYSBOOT.EXE mismatch at byte %d",n);
            disk_entry=1;
            $display("SYSBOOT ENTRY VERIFIED: PC=%h, 93 blocks in RAM",probe_pc);
        end
        // VAXVMS047A, 8 MiB, R5=80. Observe guest RAM without changing
        // the instruction stream, translation buffer or device traffic.
        if(vms_queue && disk_entry && !queue_seen && probe_pc==32'h8000a487) begin
            if(probe_gpr(4)!==32'h800024a8 || probe_gpr(1)!==32'h80002070 ||
               guest_ram_word('h3a4a70)!==32'h8000206c ||
               guest_ram_word('h3a4a6c)!==32'h8000206c ||
               guest_ram_word('h39ac70)!==32'h15921591)
                $fatal(1,"VMS queue before INSQUE head=%h tail=%h PFN links=%h PTE=%h",
                       guest_ram_word('h3a4a6c),guest_ram_word('h3a4a70),
                       guest_ram_word('h39ac70),guest_ram_word('h3fe440));
            queue_seen=1;
        end
        if(vms_queue && queue_seen && !queue_done && probe_pc==32'h8000a48a) begin
            if(guest_ram_word('h3a4a6c)!==32'h800024a8 ||
               guest_ram_word('h3a4a70)!==32'h800024a8 ||
               guest_ram_word('h3a4ea8)!==32'h8000206c ||
               guest_ram_word('h3a4eac)!==32'h8000206c)
                $fatal(1,"VMS queue links after INSQUE");
            queue_done=1;
        end
        if(!kit && vmb_entry && disk_reads>0 && probe_pc==32'h3002 && !disk_entry) begin
            for(integer n=0;n<512;n=n+1)
                if(guest_ram_byte(32'h3000+n)!==db0[n])
                    $fatal(1,"DB0 boot sector differs at byte %0d",n);
            disk_entry=1;
            $display("DB0 ENTRY VERIFIED: PC=%h, all 512 bytes in RAM",probe_pc);
        end
    end
    localparam string VMB_LOAD_COMMAND="LOAD VMB.EXE/START:200";
    integer fp_writes=0;
    generate if(FP750_CONTROL) begin: check_fpa
        // Observe each completed read from the accelerator. A correct
        // answer from the software floating point path cannot pass this.
        always @(posedge dut.m_clock) if(dut.machine.fp750.result_read &&
            probe_pc>=32'h2000 && probe_pc<=32'h201b) begin
            case(fp_writes)
                0: if(dut.machine.fp750_wbus!==32'h4180) $fatal(1,"ADDF3 WBUS");
                1: if(dut.machine.fp750_wbus!==32'h4080) $fatal(1,"SUBF3 WBUS");
                2: if(dut.machine.fp750_wbus!==32'h4170) $fatal(1,"MULF3 WBUS");
                3: if(dut.machine.fp750_wbus!==3) $fatal(1,"EMODF integer WBUS");
                4: if(dut.machine.fp750_wbus!==32'h4040) $fatal(1,"EMODF fraction WBUS");
                5: if(dut.machine.fp750_wbus!==1) $fatal(1,"CVTFW WBUS");
                6: if(dut.machine.fp750_wbus!==2) $fatal(1,"CVTFL WBUS");
                7: if(dut.machine.fp750_wbus!==3) $fatal(1,"CVTRFL WBUS");
                default: $fatal(1,"Extra FP750 result cycle");
            endcase
            fp_writes<=fp_writes+1;
        end
    end endgenerate
    integer f,pixels,reads_before_vmb;
    string pcs_file;
    reg [31:0] fixture_data;
    wire [6:0] fixture_checks;
    ka750_ms750_ecc fixture_ecc(.data(fixture_data),.stored_checks(7'b0),.generated_checks(fixture_checks));
    reg pcs_test=0,boot_pcs=0;
    integer pcs_writes=0;
    reg [31:0] expected_pcs[0:12290];
    reg saw_revision=0;
    always @(posedge dut.m_clock) if(pcs_test && dut.machine.cs_address==14'h2bf6) begin
        saw_revision<=1;
        $display("PCS revision fetch %h",dut.machine.control_word);
    end
    // Two bitmap enable writes bracket 8192 bits. The last write
    // revisits slice zero to bring the patch store online.
    wire [31:0] pcs_expected_address =
        pcs_writes==0 || pcs_writes==8193 ? 32'hf0c000 :
        pcs_writes<=8192 ? 32'hf00000 + (pcs_writes-1)*4 :
        pcs_writes==12290 ? 32'hf08000 : 32'hf08000 + (pcs_writes-8194)*4;
    always @(posedge clk) if(pcs_test && dut.machine.pcs.request) begin
        if({dut.machine.pcs.word_address,2'b0}!==pcs_expected_address[23:0])
            $fatal(1,"PCS transfer %d expected address %h, received %h",pcs_writes,
                pcs_expected_address,{dut.machine.pcs.word_address,2'b0});
        if(!dut.machine.pcs.write_enable || dut.machine.pcs.byte_enable!=15 ||
           pcs_writes>=12291 || dut.machine.pcs.write_data!==expected_pcs[pcs_writes])
            $fatal(1,"PCS transfer %d addr=%h data=%h",pcs_writes,
                {dut.machine.pcs.word_address,2'b0},dut.machine.pcs.write_data);
        pcs_writes<=pcs_writes+1;
    end
    integer delay_cycles=0;
    reg saw_zero=0,saw_verify=0,auto_boot=0;
    always @(posedge dut.m_clock) if(dut.console_active && !dut.boot_reset && !dut.reset) begin
        if(rom_cycles<=2 && dut.cs==0) saw_zero=1;
        if(!saw_verify && dut.cs==14'h800) delay_cycles=delay_cycles+1;
        if(dut.cs==14'h162c) saw_verify=1;
    end
    initial begin
        pcs_test=$value$plusargs("PCS_LOAD=%s",pcs_file);
        boot_pcs=$value$plusargs("VAX_BOOT_PCS=%s",pcs_file);
        if(boot_pcs) begin
            pcs_test=1;
            $readmemh({pcs_file,".writes"},expected_pcs);
        end
        boot_probe=$value$plusargs("VAX_BOOT_TAPE=%s",boot_tape_path);
        boot_detail=$test$plusargs("VAX_BOOT_TRACE");
        manual_loader=$test$plusargs("VAX_BOOT_MANUAL_LOADER");
        conversational=$test$plusargs("VAX_BOOT_CONVERSATIONAL");
        vms_queue=$test$plusargs("VAX_BOOT_QUEUE");
        if(conversational || vms_queue) dut.hps_io.controls[14:12]=6;
        early_boot_rom=$test$plusargs("VAX_BOOT_EARLY_ROM");
        dut.hps_io.controls[18]=early_boot_rom;
        checkpoint_only=$test$plusargs("VAX_BOOT_CHECKPOINT");
        require_rom_copy=$test$plusargs("VAX_BOOT_REQUIRE_COPY");
        require_tape_read=$test$plusargs("VAX_BOOT_REQUIRE_TAPE_READ");
        require_tape_data=$test$plusargs("VAX_BOOT_REQUIRE_TAPE_DATA");
        require_directory_copy=$test$plusargs("VAX_BOOT_REQUIRE_DIRECTORY_COPY");
        require_boot58=$test$plusargs("VAX_BOOT_REQUIRE_BOOT58");
        require_boot58_prompt=$test$plusargs("VAX_BOOT_REQUIRE_BOOT58_PROMPT");
        require_vmb_copy=$test$plusargs("VAX_BOOT_REQUIRE_VMB_COPY");
        auto_boot=$test$plusargs("VAX_BOOT_AUTOMATIC");
        if(auto_boot) dut.hps_io.controls[5:4]=1;
        dut.pll.pixel_enabled=0;
        if(boot_probe) $readmemh("rom/ka750_boot.hex",expected_boot_rom);
        if($value$plusargs("VAX_BOOT_BUDGET=%d",boot_host_budget)) begin end
        repeat(8) @(negedge clk);rst=0;repeat(1100) @(negedge clk);
        boot_disk=$value$plusargs("VAX_BOOT_DB0=%s",disk_image);
        kit=$value$plusargs("VAX_BOOT_KIT=%s",disk_image);
        if(kit) begin
            boot_disk=1;
            kit_file=$fopen(disk_image,"rb");
            if(!kit_file || $fseek(kit_file,93*512,0)!=0) $fatal(1,"Cannot open DB0 kit");
            if($fread(sysboot,kit_file)!=47616) $fatal(1,"Short SYSBOOT file");
            dut.hps_io.img_size=159334400;dut.hps_io.img_mounted=2;
            repeat(4) @(negedge clk);dut.hps_io.img_mounted=0;
        end else if(boot_disk) begin
            $readmemh(disk_image,db0);
            dut.hps_io.img_size=8192;dut.hps_io.img_mounted=2;
            repeat(4) @(negedge clk);dut.hps_io.img_mounted=0;
        end
        if(boot_probe) mount_boot_tape;

        // INIT.MIC executes the complete 0x80000 countdown. No clock
        // override, injected key, PC deposit or diagnostic-store program.
        for(pixels=0;pixels<95000000 && !(auto_boot ? saw_verify : contains(">>>"));pixels=pixels+4096)
            repeat(4096) @(negedge clk);
        if(!saw_zero || delay_cycles!=524288 || !saw_verify || dut.boot_failed)
            $fatal(1,"Cold start missing zero=%b delay=%d verify=%b CS=%h",saw_zero,delay_cycles,saw_verify,dut.cs);
        if(!auto_boot && (!contains("%%") || !contains("00000000  16") || !contains(">>>") ||
                          !saw_init || !saw_console || dut.console_halt_l))
            $fatal(1,"Expected microverify and power-on HALT: %s",transcript);
        $display("ROM startup: %s",transcript);$fflush();
        if(!boot_probe) dut.pll.pixel_enabled=1;
        if(boot_probe) begin
            if(boot_pcs) command("E/I 3E","02005FFF");
            transcript="";probe_active=1;
            if(!auto_boot) begin
                key("B");
                if(manual_loader)begin key("/");key("8");key("0");key("0");end
                key(13);
            end
            for(pixels=0;pixels<boot_host_budget && !contains(">>>") && !contains("BOOT58>") &&
                !(checkpoint_only && !require_boot58_prompt && checkpoint_seen &&
                  (!require_rom_copy || copy_checked) && (!require_tape_read || first_read_seen) &&
                  (!require_tape_data || first_payload_verified) &&
                  (!require_directory_copy || second_directory_checked) &&
                  (!require_boot58 || boot58_entry));pixels=pixels+4096)
                repeat(4096) @(negedge clk);
            if(checkpoint_only && !checkpoint_seen)
                $fatal(1,"Original ROM did not complete the XB and TB group parity comparisons: %s",transcript);
            if(require_rom_copy && !copy_verified)
                $fatal(1,"Original ROM did not copy the complete MS750 bootstrap into RAM");
            if(require_tape_read && !first_read_seen)
                $fatal(1,"Original bootstrap did not submit a valid TU58 READ command");
            if(require_tape_data && !first_payload_verified)
                $fatal(1,"Original bootstrap did not consume the complete TU58 payload (%0d bytes)",payload_received);
            if(require_directory_copy && (!second_directory_checked || first_directory_errors!=0 ||
               second_directory_errors!=0 || first_read_offset!=3072 || first_read_count!=512 ||
               second_read_offset!=3584 || second_read_count!=512))
                $fatal(1,"Original bootstrap did not copy both TU58 directory blocks into CMI RAM");
            if(require_boot58 && !boot58_entry)
                $fatal(1,"Original bootstrap did not enter the verified BOOT58 image");
            if(require_boot58_prompt && !contains("BOOT58>"))
                $fatal(1,"Preserved loader did not reach BOOT58>: %s",transcript);
            if(boot_pcs) begin
                // Use the same BOOT58 keystrokes as the physical console.
                // Neither the packed image nor the loader is injected into RAM.
                integer commands;
                string line;
                boot58_type("LOAD PCS750.BIN/START:4000");
                reads_before_vmb=dut.rdm_tape_reads;
                key(13);
                for(pixels=0;pixels<boot_host_budget && !contains("BOOT58>") && !contains(">>>");pixels=pixels+4096)
                    repeat(4096) @(negedge clk);
                if(!contains("BOOT58>") || contains("?") || contains("%") || dut.rdm_tape_reads==reads_before_vmb)
                    $fatal(1,"PCS750.BIN load failed: %s",transcript);
                commands=$fopen({pcs_file,".commands"},"r");
                if(!commands) $fatal(1,"Missing PCS loader commands");
                while($fgets(line,commands)>0) deposit(line.substr(0,line.len()-2));
                $fclose(commands);
                boot58_type("START 2000");
                key(13);
                expect_text(">>>");
                if(!contains("00002052  06") || pcs_writes!=12291 || !dut.machine.pcs.board.enabled)
                    $fatal(1,"Incomplete PCS transfer: %0d writes %s",pcs_writes,transcript);
                command("E/I 3E","020062FF");
                if(!saw_revision) $fatal(1,"No revision word fetch");
                transcript="";
                key("B");key("/");key("8");key("0");key("0");key(13);
                for(pixels=0;pixels<boot_host_budget && !contains("BOOT58>") && !contains(">>>");pixels=pixels+4096)
                    repeat(4096) @(negedge clk);
                if(!contains("BOOT58>") || !dut.machine.pcs.board.enabled)
                    $fatal(1,"CMT098 second B/800 failed: %s",transcript);
                $display("CMT098 REBOOT VERIFIED: %0d PCS writes, overlay enabled",pcs_writes);
                $fflush();
            end
            if(require_vmb_copy) begin
                boot58_type(VMB_LOAD_COMMAND);
                reads_before_vmb=dut.rdm_tape_reads;
                key(13);
                for(pixels=0;pixels<8000000 && dut.rdm_tape_reads==reads_before_vmb && !contains("BOOT58>") && !contains(">>>");pixels=pixels+4096)
                    repeat(4096) @(negedge clk);
                if(dut.rdm_tape_reads==reads_before_vmb)
                    $fatal(1,"BOOT58 did not open VMB on TU58: %s",transcript);
                for(pixels=0;pixels<boot_host_budget && !contains("BOOT58>") && !contains(">>>");pixels=pixels+4096)
                    repeat(4096) @(negedge clk);
                if(!contains("BOOT58>")) $fatal(1,"BOOT58 VMB load timeout: %s",transcript);
                $display("BOOT58 VMB response: %s",transcript);
                for(integer byte_index=0;byte_index<40*512;byte_index=byte_index+1)
                    if(guest_ram_byte(32'h200+byte_index)!==boot_tape[34*512+byte_index])
                        $fatal(1,"BOOT58 loaded wrong VMB data at byte %0d",byte_index);
                $display("VMB COPY VERIFIED: all %0d preserved bytes loaded at 0200 by BOOT58",40*512);
                if(boot_disk) begin
                    // CON05 DB0BOO.CMD with R5 bits 7 (omit the long RAM
                    // test) and 3 (boot by LBN instead of Files-11 lookup).
                    deposit("D/G 0 0");
                    deposit("D/G 1 F28000");
                    deposit("D/G 2 0");
                    deposit("D/G 3 0");
                    deposit("D/G 4 0");
                    if(conversational) deposit("D/G 5 81");
                    else if(kit) deposit("D/G 5 80");
                    else deposit("D/G 5 88");
                    deposit("D/G E 200");
                    boot58_type("START 200");
                    starting_vmb=1;
                    key(13);
                    if(kit) begin
                        for(pixels=0;pixels<30000000 && !disk_entry;pixels=pixels+4096)
                            repeat(4096) @(negedge clk);
                        if(!disk_entry) $fatal(1,"SYSBOOT timeout PC=%h: %s",probe_pc,transcript);
                        if(conversational) begin
                            for(pixels=0;pixels<boot_host_budget && !contains("SYSBOOT>") && !contains(">>>");pixels=pixels+4096)
                                repeat(4096) @(negedge clk);
                            if(!contains("SYSBOOT>") || contains(">>>") || contains("-F-"))
                                $fatal(1,"Conversational boot failed PC=%h: %s",probe_pc,transcript);
                            $display("SYSBOOT PROMPT VERIFIED: R5=81 RAM=8MB");
                        end
                        if(vms_queue) begin
                            for(pixels=0;pixels<boot_host_budget && !queue_done && !contains(">>>");pixels=pixels+4096)
                                repeat(4096) @(negedge clk);
                            if(!queue_done || !contains("VAX/VMS Version V4.6"))
                                $fatal(1,"VMS queue timeout or halt PC=%h: %s",probe_pc,transcript);
                            $display("VMS QUEUE VERIFIED: INSQUE 8000A487 RAM=8MB");
                        end
                        $fclose(kit_file);
                    end else begin
                        for(pixels=0;pixels<30000000 && !contains(">>>") && !contains("BOOT58>");pixels=pixels+4096)
                            repeat(4096) @(negedge clk);
                        if(!vmb_entry || !disk_entry || disk_reads!=1 ||
                           !contains("VAX-11/750  DB0 BOOT OK") || !contains("0000301F  06") ||
                           !contains(">>>") || probe_gpr(0)!==32'h00110750)
                            $fatal(1,"DB0 execution failed PC=%h R0=%h: %s",probe_pc,probe_gpr(0),transcript);
                        $display("DB0 EXECUTION VERIFIED: R0=%h",probe_gpr(0));
                    end
                end
            end
            $display("NATIVE BOOT PROBE %0d M clocks, CS=%h TU58 reads=%0d transcript=%s",
                probe_cycles,dut.cs,dut.rdm_tape_reads,transcript);
            $finish;
        end
        // DEC 1175XRVA, SID bits 15:8 identify the power-up microcode.
        // Leave the hardware revision switches (bits 7:0) independent.
        command("E/I 3E","0000003E      02005F");
        if(pcs_test) begin
            // Preload the same guest loader and packed file as BOOT58.
            // Only VAX instructions can write to the patch store.
            $readmemh({pcs_file,".ram"},ddr.memory,2048,6911);
            $readmemh({pcs_file,".writes"},expected_pcs);
            for(integer i=2048;i<6912;i=i+1) begin
                fixture_data=ddr.memory[i][31:0];
                @(negedge clk);
                ddr.memory[i][38:32]=fixture_checks;
            end
            command("D/G E 1F000",">>>");
            command("S 2000","00002052  06");
            if(pcs_writes!=12291 || !dut.machine.pcs.board.enabled)
                $fatal(1,"Incomplete PCS load: %d writes",pcs_writes);
            command("E/I 3E","020062");
            if(!saw_revision) $fatal(1,"No revision word fetch");
            $display("PASS PCS load through CPU and CMI");
            $finish;
        end
        if(FP750_CONTROL) begin
            command("D/G 1 40C0",">>>"); // 1.5
            command("D/G 2 4120",">>>"); // 2.5
            command("D/G 8 0",">>>"); // CVTFW preserves the upper word
            command("D/G E 1F000",">>>");
            command("D/P 2000 53525141",">>>"); // ADDF3 R1,R2,R3
            command("D/P 2004 54525143",">>>"); // SUBF3 R1,R2,R4
            command("D/P 2008 55525145",">>>"); // MULF3 R1,R2,R5
            command("D/P 200C 52005154",">>>"); // EMODF R1,#0,R2,R6,R7
            command("D/P 2010 51495756",">>>"); // CVTFW R1,R8
            command("D/P 2014 59524A58",">>>"); // CVTFL R2,R9
            command("D/P 2018 005A524B",">>>"); // CVTRFL R2,R10 then HALT
            command("S 2000","0000201C  06");
            if(fp_writes!=8) $fatal(1,"Expected eight FP750 output cycles, got %d",fp_writes);
            command("E/G 3","00000003      00004180");
            command("E/G 4","00000004      00004080");
            command("E/G 5","00000005      00004170");
            command("E/G 6","00000006      00000003");
            command("E/G 7","00000007      00004040");
            command("E/G 8","00000008      00000001");
            command("E/G 9","00000009      00000002");
            command("E/G A","0000000A      00000003");
            $display("PASS FP750 console arithmetic and WBUS results");
            $finish;
        end
        command("D/G 0 12345678",">>>");
        command("E/G 0","00000000      12345678");
        command("D/G 1 89ABCDEF",">>>");
        command("E/G 1","00000001      89ABCDEF");
        command("E/G 0","00000000      12345678");
        // Same cache index, different tag forces the subsequent read to RAM.
        command("D/P 1000 12345678",">>>");
        command("D/P/L 5000 89ABCDEF",">>>");
        command("E/P/L 1000","00001000      12345678");
        command("D/P/B 1001 AA",">>>");
        command("D/P/W 1002 BEEF",">>>");
        command("D/P/L 5000 89ABCDEF",">>>");
        command("E/P/L 1000","00001000      BEEFAA78");
        command("E/P/L 5000","00005000      89ABCDEF");
        command("E/P/L 200000","?20");
        command("E/P/L 1000","00001000      BEEFAA78");
        // Access the real UBI address block through the CPU's physical CMI
        // read/write microcode, including the independently addressed MAP RAM.
        command("D/P/L F30800 82601234",">>>");
        command("E/P/L F30800","00F30800      82601234");
        command("D/P/L F30FFC 800000AA",">>>");
        command("E/P/L F30FFC","00F30FFC      800000AA");
        command("E/P/L F30800","00F30800      82601234");
        // Exercise the M9313 as a bus master through original console I/O
        // cycles. Its DMA writes main memory through the shared RAM arbiter.
        command("D/P/L F30800 80000002",">>>");
        command("D/P/L 400 11223344",">>>");
        command("D/P/L FFF460 A55A0002",">>>");
        command("D/P/W FFF464 5",">>>");
        command("D/P/W FFF464 0",">>>");
        command("D/P/L 4400 0",">>>");
        command("E/P/L 400","00000400      A55A3344");
        command("D/P/L FFF460 00000002",">>>");
        command("D/P/W FFF464 1",">>>");
        command("D/P/W FFF464 0",">>>");
        command("E/P/L FFF460","00FFF460      A55A0002");
        // Read the real MS750 control register and preserved bootstrap ROMs.
        command("E/P/L F20008","00F20008      0000FFFF");
        command("E/P/L F20400","00F20400      8FC34444");
        command("E/P/L F20500","00F20500      8FC34442");
        command("E/P/L F20600","00F20600      8FC34455");
        command("E/P/L F20700","00F20700      9A004353");
        dut.hps_io.controls[18]=1;repeat(8)@(negedge clk);
        command("E/P/L F20400","00F20400      8FC04444");
        dut.hps_io.controls[18]=0;repeat(8)@(negedge clk);
        command("D/P/L 1000 56788FD0",">>>");
        command("D/P/L 1004 00501234",">>>");
        command("D/P/L 1008 000050D6",">>>");
        command("D/G 0 0",">>>");
        command("S 1000","00001008  06");
        command("E/G 0","00000000      12345678");
        command("C","0000100B  06");
        command("E/G 0","00000000      12345679");
        // The real console must reject input in Secure and recover in Local.
        dut.hps_io.controls[8:6]=1;repeat(8) @(negedge clk);transcript="";
        key("E");expect_text("\007");
        if(contains("E") || dut.machine.dpm.frnt_pnl_lock_h!==1)
            $fatal(1,"Secure console accepted a command character");
        dut.hps_io.controls[8:6]=0;repeat(8) @(negedge clk);
        command("E/G 0","00000000      12345679");
        if(dut.terminal.input_overrun) $fatal(1,"Keyboard FIFO lost input");
        // Capture actual combined panel/terminal pixels after commands complete.
        @(negedge dut.VGA_VS);@(posedge dut.VGA_VS);
        f=$fopen("rom-console-screen.ppm","w");$fwrite(f,"P3\n1024 768\n255\n");pixels=0;
        while(pixels<1024*768) begin
            @(posedge dut.CLK_VIDEO);#1;
            if(dut.VGA_DE) begin
                $fwrite(f,"%0d %0d %0d\n",dut.VGA_R,dut.VGA_G,dut.VGA_B);pixels=pixels+1;
            end
        end
        $fclose(f);
        // An indexed, deferred CALLG fetches the pointer across aligned
        // longwords at EB9E and restores R8 per the procedure mask.
        command("D/P/L 1000 B84867FA",">>>");
        command("D/P/L 1004 FC",">>>");
        command("D/P/L 1100 0",">>>");
        command("D/P/L EB9C D7600038",">>>");
        command("D/P/L EBA0 FFFF",">>>");
        command("D/P/L C300 0FFC0000",">>>");
        command("D/P/L C304 CDEF8FD0",">>>");
        command("D/P/L C308 D05089AB",">>>");
        command("D/P/L C30C 45800",">>>");
        command("D/G 7 1100",">>>");
        command("D/G 8 EBA2",">>>");
        command("D/G E F4E4",">>>");
        command("S 1000","00001006  06");
        command("E/G 0","00000000      89ABCDEF");
        command("E/G 8","00000008      0000EBA2");
        // MTPR R7,TBIS followed by HALT. The PC must advance past
        // the HALT, even when another HALT sits at the invalidated VA.
        command("D/P 2000 003A57DA",">>>");
        command("D/P 6000 0",">>>");
        command("D/G 7 6000",">>>");
        command("D/G E 1F000",">>>");
        command("S 2000","00002004  06");
        $display("PASS TBIS preserves the instruction stream");
        // A P0 instruction crosses into mapped execution after MTPR
        // #1,MAPEN. The first fetch must refill the TB before checking
        // protection. P0BR + 4*3F6 = 8021B89C, whose system PTE is at
        // 1FFF70. The P0 page and system page 127 alias physical page 3F6.
        command("D/I C 1FBC00",">>>");
        command("D/I D 1100",">>>");
        command("D/I 8 8021A8C4",">>>");
        command("D/I 9 400",">>>");
        command("D/G E 35FC",">>>");
        command("D/P/L 1FFF70 B0000FE0",">>>");
        command("D/P/L 1FC09C F00003F6",">>>");
        command("D/P/L 7ECA4 173801DA",">>>"); // MTPR and JMP
        command("D/P/L 7ECA8 024EAD9F",">>>"); // absolute 80024EAD
        command("D/P/L 7ECAC 80",">>>");       // HALT at 7ECAD
        command("S 7ECA4","80024EAE  06");
        $display("PASS mapped P0 refill and system-space jump");
        // The BISL3 opcode occupies the final byte of a mapped page.
        // Fetch the immediate specifier through a cold system translation.
        // Keep both physical pages inside the standard 2 MiB configuration.
        command("D/P/L 1FC0A0 F0000BF7",">>>");
        command("D/P/L 1FC0A4 F0000BF8",">>>");
        command("D/P/L 7ECA8 0251F89F",">>>");
        command("D/G 0 FFE01BE1",">>>");
        command("D/G 1 0",">>>");
        command("D/P 17EFF8 8FCA",">>>");     // BICL2 #FFE00000,R0
        command("D/P 17EFFC C950FFE0",">>>"); // BISL3 #B0000000,R0,R1
        command("D/P 17F000 8F",">>>");
        command("D/P 17F004 5150B0",">>>");   // HALT
        command("S 7ECA4","80025208  06");
        command("E/G 0","00000000      00001BE1");
        command("E/G 1","00000001      B0001BE1");
        $display("PASS mapped instruction spanning a cold page");
        // A ready TX with IE rising interrupts once via SCB+FC. The
        // original interrupt microcode acknowledges T INT before REI.
        // A second entry hits a distinct HALT instead of looping forever.
        // Read the state left by INIT.MIC before any guest setup. REI
        // leaves the interrupt stack for kernel mode at IPL zero.
        command("D/P 1FF8 13DB56DC",">>>"); // MOVPSL R6, MFPR #ASTLVL,R7
        command("D/P 1FFC 257",">>>");      // R7, REI
        command("D/I 0 3600",">>>");        // KSP
        command("D/P 3500 2000",">>>");
        command("D/P 3504 0",">>>");
        command("D/I 11 2600",">>>");
        command("D/I 4 31DC",">>>");
        command("D/G E 3500",">>>");
        command("D/G 1 40",">>>");
        command("D/G 4 0",">>>");
        command("D/P 26FC 2201",">>>");
        command("D/P 2200 54D154D6",">>>"); // INCL R4, CMPL R4,#1
        command("D/P 2204 02011201",">>>"); // BNEQ 2208, REI
        command("D/P 2208 0",">>>");
        command("D/P 2000 DA1200DA",">>>"); // MTPR #0,IPL
        command("D/P 2004 01012251",">>>"); // MTPR R1,TXCS, NOP, NOP
        command("D/P 2008 002200DA",">>>"); // MTPR #0,TXCS, HALT
        command("S 1FF8","0000200C  06");
        command("E/G 6","00000006      041F0000");
        command("E/G 7","00000007      00000004");
        $display("PASS original INIT sets IS, IPL and ASTLVL before START");
        command("E/G 4","00000004      00000001");
        $display("PASS single TX interrupt through SCB and REI");
        // BPT selects the interrupt stack via SCB+2C bit 0. On a KA750
        // without G/H hardware the two extended opcodes fault via SCB+10.
        // BBSS sets a separate bit for each fault. Skip four bytes in
        // the stacked PC and REI to the instruction following the fault.
        command("D/I 11 2600",">>>");
        command("D/P 2610 40D8",">>>");
        command("D/P 262C 40C5",">>>");
        command("D/P 2000 3",">>>");           // BPT
        command("D/P 40C4 50FD0101",">>>");  // NOP, NOP, MOVG #0,R0
        command("D/P 40C8 56D65000",">>>");  // INCL R6
        command("D/P 40CC 500070FD",">>>");  // MOVH #0,R0
        command("D/P 40D0 6D8C9FD0",">>>");  // MOVL @#6D8C,R2
        command("D/P 40D4 00520000",">>>");  // HALT
        command("D/P 40D8 AFCF56E2",">>>");  // BBSS R6,6D8C,+0
        command("D/P 40DC 57C0002C",">>>");  // ADDL2 R7,(SP)
        command("D/P 40E0 026E",">>>");      // REI
        command("D/P 6D8C 0",">>>");
        command("D/G 6 A",">>>");
        command("D/G 7 4",">>>");
        command("D/I 4 31DC",">>>");
        command("D/G E 3500",">>>");
        command("S 2000","000040D8  06");
        command("E/G 2","00000002      00000C00");
        command("E/G 6","00000006      0000000B");
        $display("PASS reserved instruction faults on the interrupt stack and REI");
        mapped_page_copy();
        mapped_alias_write();
        // Capacity changes must hold the slow CPU in reset until DDR clear
        // completes. Capture above preserves the useful console transcript.
        dut.hps_io.controls[14:12]=1;repeat(8) @(negedge clk);
        if(dut.ram_bytes!==24'h020000 || dut.ram_initialized!==0)
            $fatal(1,"OSD RAM size change did not reach the backend");
        while(!dut.ram_initialized) begin
            if(dut.machine.reset!==1) $fatal(1,"CPU left reset during RAM reconfiguration");
            @(negedge clk);
        end
        repeat(8) @(negedge clk);
        if(!dut.boot_busy)$fatal(1,"RAM change did not restart CPU");
        wait(!dut.boot_busy);
        if(dut.machine.reset!==0 || dut.machine.memory.slave.ram_bytes!==24'h020000 ||
           guest_ram_word(32'h1000)!==32'b0)
            $fatal(1,"RAM reconfiguration did not clear memory and release CPU");
        $display("PASS: unchanged ROM console; PS/2 START/CONTINUE execute RAM MOVL/INCL/HALT; CMI RAM, partial writes, NXM recovery; panel and terminal captured");
        $finish;
    end
    initial begin
        #1;
        // boot_disk is assigned after power-on. Select the watchdog from
        // the same plusargs here, before the cold boot starts.
        if(boot_probe) #(64'(boot_host_budget)*((conversational || vms_queue) ? 240 :
            ($test$plusargs("VAX_BOOT_KIT") || $test$plusargs("VAX_BOOT_DB0")) ? 128 :
            require_vmb_copy ? 80 : 40));
        if(pcs_test) #(64'd12000000000);
        #4000000000;
        #1500000000;
        $fatal(1,"ROM console test global timeout");
    end
endmodule
