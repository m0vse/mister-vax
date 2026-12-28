// KA750 with a physical serial console and cached external RAM.
// reset resets the DDR interface too. cpu_reset leaves DDR running.
// Connect the tape signals to one hps_io virtual drive in byte mode.
`ifndef KA750_IMAGE
`define KA750_IMAGE ""
`endif
module ka750_system #(parameter IMAGE = `KA750_IMAGE, parameter integer BIT_CLOCKS=434,
    parameter BOOT_IMAGE="", parameter integer TAPE_FRAME_CLOCKS=13020, parameter integer CLOCKS_PER_US=50,
    parameter WITH_ECC=0, parameter WITH_FP_ARITH=0, parameter WITH_DEUNA=0) (
    input wire toy_seed,
    input wire [31:0] toy_base,
    input wire peer_lock_request, peer_unlock,
    output wire peer_lock_granted,
    input wire link_up, in_valid, in_last, out_ready,
    input wire [7:0] in_data,
    output wire in_ready, out_valid, out_last, net_enabled,
    output wire [7:0] out_data,
    output wire [63:0] io_sample,
    input wire clk, reset, fp_absent, cpu_reset, cpu_advance, aclo, panel_halt, panel_locked,
    input wire [1:0] panel_action, boot_device,
    input wire rx,
    input wire key_valid,
    input wire [7:0] key_data,
    output wire key_take,
    output wire tx, framing, overrun,
    input wire [7:0] base_page,
    input wire [24:0] installed_bytes,
    input wire [31:0] memscr,
    input wire mba_mount, mba_ack,
    output wire mba_rd, mba_send,
    output wire [7:0] mba_byte,
    output wire [31:0] mba_sector,
    input wire [1:0] disk_mount,
    input wire disk_readonly,
    input wire [63:0] disk_size,
    output wire [1:0] disk_rd, disk_send,
    output wire [7:0] disk_out,
    output wire [31:0] disk_sector,
    input wire [1:0] disk_ack,
    input wire disk_wr,
    input wire [13:0] disk_addr,
    input wire [7:0] disk_data,
    input wire img_mounted,
    input wire [63:0] img_size,
    input wire sd_ack, sd_buff_wr,
    input wire [13:0] sd_buff_addr,
    input wire [7:0] sd_buff_dout,
    output wire [31:0] sd_lba,
    output wire [5:0] sd_blk_cnt,
    output wire sd_rd, tape_mounted, tape_error, tape_active, tape_irq,
    output wire [31:0] wbus, pc,
    output wire [13:0] address,
    output wire [7:0] ir,
    output wire [3:0] memscar,
    output wire memscr_write, io_init,
    output wire unsupported, parity_error, present, dispatching, micro_commit,
    output wire DDRAM_CLK,
    input wire DDRAM_BUSY,
    output wire [7:0] DDRAM_BURSTCNT,
    output wire [28:0] DDRAM_ADDR,
    input wire [63:0] DDRAM_DOUT,
    input wire DDRAM_DOUT_READY,
    output wire DDRAM_RD,
    output wire [63:0] DDRAM_DIN,
    output wire [7:0] DDRAM_BE,
    output wire DDRAM_WE
);
    wire [1:0] trar;
    wire [31:0] tu58_data;
    wire tu58_read, tu58_write;
    wire [7:0] tape_data;
    wire tape_ready, tape_request;
    wire [17:0] tape_address;
    ka750_cartridge cartridge(.clk(clk), .reset(reset), .img_mounted(img_mounted),
        .img_size(img_size), .mounted(tape_mounted), .media_error(tape_error),
        .sd_lba(sd_lba), .sd_blk_cnt(sd_blk_cnt), .sd_rd(sd_rd), .sd_ack(sd_ack),
        .sd_buff_wr(sd_buff_wr), .sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout),
        .request(tape_request), .address(tape_address), .ready(tape_ready), .data(tape_data));
    wire [7:0] tape_rx_data, tape_tx_data;
    wire tape_rx_valid, tape_tx_ready, tape_tx_valid, tape_rx_ready, tape_break;
    ka750_transport drive(.clk(clk), .reset(reset), .start_break(tape_break),
        .tx_data(tape_tx_data), .tx_valid(tape_tx_valid), .tx_ready(tape_tx_ready),
        .rx_data(tape_rx_data), .rx_valid(tape_rx_valid), .rx_ready(tape_rx_ready),
        .mounted(tape_mounted), .request(tape_request), .address(tape_address),
        .ready(tape_ready), .data(tape_data), .active(tape_active));
    // BREAK holds the outgoing line low while the transmitter still
    // clocks out the fill bytes. Discard any reply interrupted by BREAK.
    wire [7:0] port_rx_data, port_tx_data;
    wire port_rx_valid, port_rx_ready, port_tx_valid, port_tx_ready;
    wire link_reset = reset || io_init;
    ka750_serial_byte #(.FRAME_CLOCKS(TAPE_FRAME_CLOCKS)) outgoing(
        .clk(clk), .reset(link_reset), .in_data(tape_break ? 8'b0 : port_tx_data),
        .in_valid(port_tx_valid), .in_ready(port_tx_ready),
        .out_data(tape_tx_data), .out_valid(tape_tx_valid), .out_ready(tape_tx_ready));
    ka750_serial_byte #(.FRAME_CLOCKS(TAPE_FRAME_CLOCKS)) incoming(
        .clk(clk), .reset(link_reset || tape_break), .in_data(tape_rx_data),
        .in_valid(tape_rx_valid), .in_ready(tape_rx_ready),
        .out_data(port_rx_data), .out_valid(port_rx_valid), .out_ready(port_rx_ready));
    wire cpu_tape_send,cpu_tape_ready,cpu_tape_valid,cpu_break,cpu_tape_accept;
    wire [7:0] cpu_tape_data;
    ka750_tu58 tape(.clk(clk), .reset(reset), .io_init(io_init), .trar(trar),
        .read_reg(tu58_read), .write_reg(tu58_write), .wbus(wbus), .read_data(tu58_data),
        .irq(tape_irq), .rx_data(port_rx_data), .rx_valid(cpu_tape_valid),
        .rx_ready(cpu_tape_accept), .tx_data(cpu_tape_data), .tx_valid(cpu_tape_send),
        .tx_ready(cpu_tape_ready), .start_break(cpu_break));
    wire restarting = reset || cpu_reset;
    // Keep the selected character stable until the CPU takes it. Serial
    // wins simultaneous arrivals. The other input stays queued.
    wire serial_valid,rx_take;
    wire [7:0] serial_data;
    reg key_selected;
    always @(posedge clk) begin
        if(restarting || rx_take) key_selected<=0;
        else if(!serial_valid && key_valid) key_selected<=1;
    end
    wire use_key=key_selected || (!serial_valid && key_valid);
    wire rx_valid=serial_valid || key_valid;
    wire [7:0] rx_data=use_key ? key_data : serial_data;
    assign key_take=rx_take && use_key;
    wire [31:0] wd;
    wire cmi_vector;
    // KA750 TD p.2-140, CMI functions 001 and 101. RDM is
    // another master of the same interlock as the external peer.
    wire rdm_lock,rdm_unlock,shared_grant;
    reg rdm_owns_lock;
    assign peer_lock_granted=shared_grant && !rdm_owns_lock;

    wire cmi_req,cmi_wr,cmi_done,cmi_fault;
    wire [31:0] cmi_ma,cmi_md,cmi_in;
    reg cmi_owner;
    wire wd_drive, master_halt,rdm_aclo;
    wire cpu_rx_valid,cpu_rx_take,cpu_tx,cpu_idle,rdm_active;
    wire [7:0] cpu_rx_data,rdm_tape_data;
    wire rdm_tape_send,rdm_tape_accept,rdm_break;
`ifdef KA750_RDM
    wire received_aclo;
    reg sync_aclo;
    always @(posedge clk) begin
        if(restarting) sync_aclo<=0;
        else sync_aclo<=received_aclo;
    end
    assign rdm_aclo=rdm_active && sync_aclo;
    wire execute,dcs_selected,dcs_advance,ccs_scan,scan_error;
    wire [13:0] scan_address;
    wire [79:0] diagnostic_word,scan_word;
    wire [3:0] probe_vector;
    wire probe_irq_l,probe_timer_l,probe_trap,probe_init_l,probe_dinh_l,probe_gen_dest_l,probe_force_tb_l,probe_force_cache_l,probe_mbus15_l,probe_xb,probe_cm,probe_dst_rmode,probe_ld_osr_l,probe_ird1,probe_fetch,probe_service,probe_halt;
    wire [1:0] probe_dsize,probe_isize_l;
    wire [13:0] cpu_next;
    ka750_rdm #(.BIT_CLOCKS(BIT_CLOCKS)) rdm(.cmi_req(cmi_req),.cmi_wr(cmi_wr),.cmi_ma(cmi_ma),.cmi_md(cmi_md),
        .cmi_done(cmi_done),.cmi_fault(cmi_fault),.cmi_in(cmi_in),.clk(clk),.reset(restarting),.received_aclo(received_aclo),
        .probe_service(probe_service),.probe_halt(probe_halt),
        .probe_ld_osr_l(probe_ld_osr_l),.probe_ird1(probe_ird1),.probe_fetch(probe_fetch),
        .probe_irq_l(probe_irq_l),.probe_timer_l(probe_timer_l),
        .probe_vector(probe_vector),.probe_trap(probe_trap),.probe_init_l(probe_init_l),
        .probe_dinh_l(probe_dinh_l),.probe_gen_dest_l(probe_gen_dest_l),.probe_force_tb_l(probe_force_tb_l),.probe_force_cache_l(probe_force_cache_l),
        .probe_mbus15_l(probe_mbus15_l),.probe_xb(probe_xb),.probe_cm(probe_cm),.probe_dst_rmode(probe_dst_rmode),.probe_dsize(probe_dsize),.probe_isize_l(probe_isize_l),
        .ccs_scan(ccs_scan),.scan_address(scan_address),.scan_error(scan_error),.scan_word(scan_word),
        .execute(execute),.dcs_selected(dcs_selected),.retired(dcs_advance),.cpu_next(cpu_next),.diagnostic_word(diagnostic_word),
        .wbus(wbus),.wd(wd),.drive(wd_drive),.master_halt(master_halt),
        .locked(panel_locked),.console_poll(address==14'h964),
        .boot_device(boot_device),.panel_action(panel_action),.micro_address(address),
        .valid(rx_valid),.data(rx_data),.take(rx_take),.cpu_tx(cpu_tx),.cpu_idle(cpu_idle),
        .cpu_take(cpu_rx_take),.cpu_valid(cpu_rx_valid),.cpu_data(cpu_rx_data),
        .tx(tx),.active(rdm_active),.tape_in(port_rx_data),
        .tape_valid(port_rx_valid && rdm_active),.tape_ready(tape_tx_valid && tape_tx_ready && rdm_active),
        .tape_out(rdm_tape_data),.tape_send(rdm_tape_send),.tape_accept(rdm_tape_accept),
        .tape_break(rdm_break));
`else
    assign {cmi_req,cmi_wr,cmi_ma,cmi_md}=66'b0;
    assign rdm_aclo=0;
    assign {wd,wd_drive,master_halt}=0;
    assign {rdm_active,rdm_tape_data,rdm_tape_send,rdm_tape_accept,rdm_break}=12'b0;
    assign {cpu_rx_valid,cpu_rx_data,rx_take,tx}={rx_valid,rx_data,cpu_rx_take,cpu_tx};
`endif
    // The 8251 already owns a holding register and a shift register.
    // Keep the shift byte busy for its entire frame. Acknowledge it at
    // the transport, and do not enqueue it again on the completion edge.
    assign port_tx_valid=rdm_active ? rdm_tape_send && !tape_tx_valid : cpu_tape_send;
    assign port_tx_data=rdm_active ? rdm_tape_data : cpu_tape_data;
    assign port_rx_ready=rdm_active ? rdm_tape_accept : cpu_tape_accept;
    assign tape_break=rdm_active ? rdm_break : cpu_break;
    assign cpu_tape_ready=port_tx_ready && !rdm_active;
    assign cpu_tape_valid=port_rx_valid && !rdm_active;
    wire [31:0] va, memory_address, memory_write_data, memory_read_data;
    wire [3:0] memory_lanes, caer;
    wire memory_read_lock, memory_write_unlock;
    wire memory_request, memory_write, memory_ready, memory_fault, ram_nxm, prefetch, dma_owner;
    wire mba_owner;
    wire array_read, array_write, array_merge, corrected_status, rds_status;
    wire [23:0] array_address;
    wire [31:0] array_data, checked_data;
    wire [6:0] array_checks;
    wire io_owner=cmi_owner || dma_owner || mba_owner;
    wire processor_init, force_parity, caer_write, clear_cache, cache_disabled, cache_write_only;
    ka750_receiver #(.BIT_CLOCKS(BIT_CLOCKS)) receiver(
        .clk(clk), .reset(restarting), .rx(rx), .take(rx_take && !use_key), .valid(serial_valid),
        .data(serial_data), .overrun(overrun), .framing(framing));
    wire [12:0] patch_lookup;
    wire [79:0] patch_slices;
    wire patch_redirect;
    // EK-UDA50-UG-002 section 2.3.4, factory level 5 priority plug.
    wire init_irq, ring_irq, br5_grant;
    wire [8:0] uda_vector;
    // IPL 15, MBA0 at nexus 4. UNIBUS vectors have a 200 hex bias.
    // Hold the chosen source until grant or withdrawal.
    wire [4:0] cpu_ipl;
    wire [47:0] port_sample;
    assign io_sample={8'hde,cpu_ipl,memory_request,memory_write,prefetch,port_sample};
    wire mba_irq, deuna_irq;
    reg deuna_vector;
    reg [9:0] br5_request;
    wire [15:0] uet_data;
    wire [3:0] uet_br;
    wire [1:0] uet_level=uet_br[3] ? 3 : uet_br[2] ? 2 : uet_br[1] ? 1 : 0;
    wire uet_irq=|uet_br && (uet_level>1 || br5_request==0);
    wire [3:0] uet_grant=br5_grant && uet_irq ? (4'b1 << uet_level) : 0;
    wire standard_grant=br5_grant && !uet_irq;
    wire mba_grant=standard_grant && !br5_request[9];
    wire uda_grant=standard_grant && br5_request[9] && !deuna_vector;
    always @(posedge clk) begin
        if(restarting || io_init || standard_grant) begin
            br5_request<=0; deuna_vector<=0;
        end
        else if(br5_request!=0) begin
            if(deuna_vector ? !deuna_irq : br5_request[9] ? !(init_irq || ring_irq) : !mba_irq) begin
                br5_request<=0; deuna_vector<=0;
            end
        end else if(mba_irq) br5_request<=10'h150;
        else if((init_irq || ring_irq) && |uda_vector) br5_request<={1'b1,uda_vector};
        else if(deuna_irq) begin
            br5_request<={1'b1,9'o120}; deuna_vector<=1;
        end
    end
    ka750_engine #(.IMAGE(IMAGE), .BIT_CLOCKS(BIT_CLOCKS), .WITH_PCS(1), .WITH_MAINT(1), .WITH_CMI_PEER(1), .WITH_ECC(WITH_ECC), .CLOCKS_PER_US(CLOCKS_PER_US),
                   .WITH_FP_MULF(WITH_FP_ARITH), .WITH_FP_MULD(WITH_FP_ARITH),
                   .WITH_FP_ADD(WITH_FP_ARITH), .WITH_FP_DIV(WITH_FP_ARITH),
                   .WITH_FP_CVT(WITH_FP_ARITH)) cpu(
`ifdef KA750_RDM
        .probe_service(probe_service),.probe_halt(probe_halt),
        .probe_ld_osr_l(probe_ld_osr_l),.probe_ird1(probe_ird1),.probe_fetch(probe_fetch),
        .probe_irq_l(probe_irq_l),.probe_timer_l(probe_timer_l),
        .probe_vector(probe_vector),.probe_trap(probe_trap),.probe_init_l(probe_init_l),
        .probe_dinh_l(probe_dinh_l),.probe_gen_dest_l(probe_gen_dest_l),.probe_force_tb_l(probe_force_tb_l),.probe_force_cache_l(probe_force_cache_l),
        .probe_mbus15_l(probe_mbus15_l),.probe_xb(probe_xb),.probe_cm(probe_cm),.probe_dst_rmode(probe_dst_rmode),.probe_dsize(probe_dsize),.probe_isize_l(probe_isize_l),
        .ccs_scan(ccs_scan),.scan_address(scan_address),.scan_error(scan_error),.scan_word(scan_word),
        .dcs_execute(rdm_active && dcs_selected),.dcs_advance(dcs_advance),.diagnostic_word(diagnostic_word),.cpu_next(cpu_next),
        .advance((rdm_active && execute) || (cpu_advance && !master_halt)),
        .wd_drive(master_halt && wd_drive),
`else
        .advance(cpu_advance && !master_halt),.wd_drive(master_halt && wd_drive),
`endif
        .pme(),.wd(wd),
        .patch_lookup(patch_lookup), .patch_redirect(patch_redirect), .patch_slices(patch_slices),
        .clk(clk), .reset(restarting), .fp_absent(fp_absent), .external_enable(1'b0),
        .external_address(14'b0), .aclo(aclo || rdm_aclo), .panel_action(panel_action),
        .boot_device(boot_device), .panel_halt(panel_halt), .panel_locked(panel_locked),
        .rx_valid(cpu_rx_valid), .rx_data(cpu_rx_data), .rx_take(cpu_rx_take), .tx(cpu_tx), .tx_ready(cpu_idle),
        .rdm_vector(cmi_vector),.rdm_data(cmi_md),.br_level(uet_irq ? uet_level : 2'd1),
        .br5_vector(uet_irq ? {1'b1,uet_data[8:0]} : br5_request), .br5_grant(br5_grant),
        .memscr(memscr), .memscar(memscar), .memscr_write(memscr_write),
        .tu58_data(tu58_data), .trar(trar), .tu58_write(tu58_write), .tu58_read(tu58_read),
        .io_init(io_init), .wbus(wbus), .pc(pc), .address(address), .present(present),
        .parity_error(parity_error), .unsupported(unsupported), .dispatching(dispatching),
        .toy_seed(toy_seed), .toy_base(toy_base),
        .peer_lock_request(peer_lock_request || rdm_lock),
        .peer_unlock(rdm_owns_lock ? rdm_unlock : peer_unlock),
        .peer_lock_granted(shared_grant),
        .memory_read_lock(memory_read_lock), .memory_write_unlock(memory_write_unlock),
        .memory_request(memory_request), .memory_write(memory_write),
        .memory_address(memory_address), .memory_write_data(memory_write_data),
        .memory_read_data(memory_read_data), .memory_lanes(memory_lanes),
        .memory_ready(memory_ready), .memory_corrected(corrected_status && !io_owner), .memory_fault(memory_fault), .memory_nxm(ram_nxm && !io_owner),
        .clear_cache(clear_cache), .va(va), .cache_disabled(cache_disabled),
        .cache_write_only(cache_write_only), .force_parity(force_parity),
        .caer(caer), .caer_write(caer_write), .ird_count(), .prefetch(prefetch), .ir(ir), .osr(),
        .scbb(), .fpd_offset(), .word(), .depth(), .commit(micro_commit), .driven(), .d(),
        .long_literal(), .step_count(), .ipl(cpu_ipl), .software_level(), .ast_level(),
        .interrupt_stack(), .flag1(), .processor_init(processor_init), .console_write(), .crar(),
        .clear_tb(), .tb_address());
    // PCS transfers bypass the cache and its installed-RAM bounds check.
    wire pcs_selected, pcs_ready, ram_ready, ram_fault;
    wire [31:0] pcs_data, ram_data;
    ka750_pcs pcs(
        .clk(clk), .reset(restarting), .request(memory_request), .writing(memory_write),
        .address(memory_address), .write_data(memory_write_data), .lanes(memory_lanes),
        .selected(pcs_selected), .ready(pcs_ready), .read_data(pcs_data),
        .lookup(patch_lookup), .slices(patch_slices), .patched(patch_redirect));
    wire csr_selected;
    wire [31:0] csr_data;
    wire map_selected, map_ready, map_fault;
    wire [31:0] map_data;
    wire uda_selected, uda_ready, uda_dma, uda_write, dma_done, dma_fault;
    wire [17:0] uda_address;
    wire [31:0] uda_data;
    wire running, poll, init_dma, init_write, packet_dma, packet_write;
    wire [17:0] ring_base, init_address, packet_address;
    wire [2:0] command_log, response_log;
    wire [15:0] packet_data, dma_read;
    wire [10:0] port_error;
    assign uda_dma = init_dma || packet_dma;
    assign uda_address = running ? packet_address : init_address;
    assign uda_write = running ? packet_write : init_write;
    wire [1:0] disk_media;
    wire disk_drive, disk_ready, disk_failed, disk_fetch;
    wire [31:0] disk_blocks, disk_lba;
    wire disk_protected, disk_stage_ready, disk_flush, disk_stage;
    wire [15:0] disk_word, disk_stage_data;
    wire [7:0] disk_index;
    ka750_disk disk(.clk(clk), .reset(reset), .mount(disk_mount), .size(disk_size),
        .readonly(disk_readonly), .send(disk_send), .out_byte(disk_out),
        .blocks(disk_blocks), .media(disk_media), .drive(disk_drive), .fetch(disk_fetch), .lba(disk_lba),
        .stage(disk_stage), .stage_data(disk_stage_data), .stage_ready(disk_stage_ready),
        .flush(disk_flush), .protected_media(disk_protected),
        .index(disk_index), .word_data(disk_word), .ready(disk_ready), .failed(disk_failed),
        .rd(disk_rd), .sector(disk_sector), .ack(disk_ack), .wr(disk_wr), .addr(disk_addr), .data(disk_data));
    ka750_mscp server(
        // AA-L621A-TK p.37. IE controls initialization only.
        .irq_enable(|uda_vector), .irq_ack(uda_grant), .ring_irq(ring_irq),
        .media(disk_media), .drive(disk_drive), .blocks(disk_blocks), .ready(disk_ready), .failed(disk_failed),
        .fetch(disk_fetch), .lba(disk_lba),
        .stage(disk_stage), .stage_data(disk_stage_data), .stage_ready(disk_stage_ready),
        .flush(disk_flush), .protected_media(disk_protected), .index(disk_index), .word_data(disk_word),
        .clk(clk), .running(running), .poll(poll), .ring_base(ring_base),
        .command_log(command_log), .response_log(response_log),
        .request(packet_dma), .writing(packet_write), .address(packet_address),
        .payload(packet_data), .done(dma_done), .fault(dma_fault),
        .data(dma_read), .error(port_error));
    ka750_uda_port uda(
        .clk(clk), .reset(restarting || io_init),
        .request(memory_request && !prefetch), .writing(memory_write),
        .address(memory_address), .write_data(memory_write_data), .lanes(memory_lanes),
        .selected(uda_selected), .ready(uda_ready), .read_data(uda_data),
        .dma(init_dma), .dma_write(init_write), .dma_address(init_address),
        .dma_done(dma_done), .dma_fault(dma_fault), .running(running), .poll(poll), .port_error(port_error), .init_irq(init_irq),
        .irq_ack(uda_grant), .vector(uda_vector), .ring_base(ring_base), .command_log(command_log), .response_log(response_log));
    wire deuna_selected, deuna_ready, deuna_dma, deuna_write;
    wire [31:0] deuna_data;
    wire [17:0] deuna_address;
    wire [15:0] deuna_payload;
    wire bus_done,bus_fault;
    reg network_turn, granted, prefer_network;
    // One map lookup and physical beat per grant. Hold the selected
    // requester across both phases, even if the other device wakes up.
    wire uet_selected, pending_uet, uet_write, uet_byte;
    wire [17:0] uet_address;
    wire [31:0] uet_read;
    reg uet_turn;
    wire uet_select = uet_selected && !prefetch;
    ka750_m9313 exerciser(
        .clk(clk), .reset(restarting || io_init), .access(memory_request && !prefetch),
        .address(memory_address), .lanes(memory_lanes), .writing(memory_write),
        .data(memory_write_data), .selected(uet_selected), .read_data(uet_read),
        .request(pending_uet), .bus_address(uet_address), .bus_write(uet_write),
        .byte_write(uet_byte), .payload(uet_data), .data_in(dma_read),
        .done(uet_turn && bus_done), .fault(uet_turn && bus_fault),
        .br(uet_br), .grant(uet_grant));
    wire network=WITH_DEUNA && network_turn;
    wire bus_request=granted && (uet_turn ? pending_uet : network ? deuna_dma : uda_dma);
    assign dma_done=!uet_turn && !network && bus_done;
    assign dma_fault=!uet_turn && !network && bus_fault;
    always @(posedge clk) begin
        if(restarting || io_init) begin
            granted<=0; network_turn<=0;uet_turn<=0; prefer_network<=0;
        end else if(!granted) begin
            if(!dma_owner && (pending_uet || uda_dma || deuna_dma)) begin
                uet_turn<=pending_uet; network_turn<=!pending_uet && deuna_dma && (!uda_dma || prefer_network);
                granted<=1;
            end
        end else if(!bus_request || bus_done || bus_fault) begin
            granted<=0; prefer_network<=!network_turn;
        end
    end
    generate if(WITH_DEUNA) begin : ethernet
        ka750_deuna #(.CLOCKS_PER_US(CLOCKS_PER_US)) port(.clk(clk),.reset(restarting || io_init),
            .link_up(link_up),.in_valid(in_valid),.in_last(in_last),.in_data(in_data),.in_ready(in_ready),
            .out_ready(out_ready),.out_valid(out_valid),.out_data(out_data),.out_last(out_last),.net_enabled(net_enabled),
            .request(memory_request && !prefetch),.writing(memory_write),
            .address(memory_address),.write_data(memory_write_data),.lanes(memory_lanes),
            .irq_ack(standard_grant && deuna_vector),
            .port_sample(port_sample),.selected(deuna_selected),.ready(deuna_ready),.read_data(deuna_data),.irq(deuna_irq),
            .dma(deuna_dma),.dma_write(deuna_write),.dma_address(deuna_address),
            .dma_payload(deuna_payload),.dma_read(dma_read),
            .dma_done(network && bus_done),.dma_fault(network && bus_fault));
    end else begin : no_ethernet
        assign in_ready=0; assign out_valid=0; assign out_data=0; assign out_last=0; assign net_enabled=0;
        assign deuna_selected=0;
        assign deuna_ready=0;
        assign deuna_data=0;
        assign port_sample=0;
        assign deuna_irq=0;
        assign deuna_dma=0;
        assign deuna_write=0;
        assign deuna_address=0;
        assign deuna_payload=0;
    end endgenerate
    wire lookup, lookup_ready, translated, mapped;
    wire [23:0] physical;
    wire [1:0] path;
    ka750_ubi_map ubi_map(
        .clk(clk), .reset(restarting || io_init), .request(memory_request),
        .writing(memory_write), .address(memory_address), .write_data(memory_write_data),
        .lanes(memory_lanes), .selected(map_selected), .ready(map_ready),
        .fault(map_fault), .read_data(map_data),
        .lookup(lookup), .lookup_ready(lookup_ready), .ub_address(uet_turn ? uet_address : network ? deuna_address : uda_address),
        .response(translated), .valid(mapped), .path(path), .physical(physical));
    // UI750 TD §§2.5.3.1–3. ADDC also responds to the unused
    // direct-path CSR at the base of the standard adapter.
    wire ubi_csr = memory_address[31:12]==20'h00f30 && !memory_address[11];
    wire [31:0] ubi_status;
    wire port_access = (uda_selected || deuna_selected) && !prefetch;
    // EK-KA750-TD-002 memory map, F20400..F207FF (slots A through D).
    wire boot_selected = BOOT_IMAGE!="" && memory_address[31:10]==22'h3c81;
    reg [63:0] boot_rom [0:127];
    reg [63:0] boot_pair;
    reg boot_ready;
    generate if (BOOT_IMAGE!="") begin : boot_init
        initial $readmemh(BOOT_IMAGE,boot_rom);
    end endgenerate
    always @(posedge clk) begin
        boot_pair <= boot_rom[memory_address[9:3]];
        boot_ready <= !restarting && memory_request && boot_selected && !boot_ready;
    end
    wire [31:0] boot_data = memory_address[2] ? boot_pair[63:32] : boot_pair[31:0];
    wire mba_selected, mba_ready, mba_writing;
    wire [31:0] mba_data, mba_address, mba_payload;
    wire [3:0] mba_lanes;
    wire mba_access=mba_selected && !prefetch;
    wire ram_request = !uet_select && memory_request && !mba_access && !boot_selected && !pcs_selected && !csr_selected && !map_selected && !ubi_csr && !port_access;
    // A maintenance transfer owns the memory port through completion.
    // Keep non-memory commands (including write vector) off the RAM bus.
    // EK-KA750-TD-002 pp. 2-140, 2-143. Decode function only.
    wire cmi_memory=cmi_ma[27:26]=={cmi_wr,1'b0};
    assign rdm_lock=cmi_req && !cmi_wr && cmi_ma[27:25]==3'b001 &&
                    !peer_lock_request && (!shared_grant || rdm_owns_lock);
    assign rdm_unlock=cmi_done && (cmi_fault || (cmi_wr && cmi_ma[27:25]==3'b101));
    always @(posedge clk) begin
        if(restarting || processor_init || rdm_unlock) rdm_owns_lock<=0;
        else if(!shared_grant) rdm_owns_lock<=rdm_lock;
    end
    wire lock_wait=!cmi_wr && cmi_ma[27:25]==3'b001 && !(rdm_owns_lock && shared_grant);
    assign cmi_vector=cmi_owner && cmi_wr && cmi_ma[27:25]==3'b110;
    always @(posedge clk) begin
        if(restarting || cmi_done) cmi_owner<=0;
        else if(cmi_req && !lock_wait && !io_owner && !ram_request && !clear_cache && !ram_ready)
            cmi_owner<=1;
    end
    assign cmi_done=cmi_owner && (!cmi_memory || ram_ready || ram_fault);
    assign cmi_fault=cmi_memory ? ram_fault : !cmi_vector;
    // The DCS RDM_CMI strobe follows the CPU data phase (ECKAC 076,
    // orders 06/07). Preserve the driven data until the next transfer.
    reg [31:0] cmi_hold;
    always @(posedge clk) begin
        if(restarting) cmi_hold<=0;
        else if(!io_owner && ram_request && ram_ready && !ram_fault)
            cmi_hold<=memory_write ? memory_write_data : ram_data;
    end
    assign cmi_in=cmi_owner ? ram_data : cmi_hold;
    wire [31:0] dma_address, dma_payload;
    wire [3:0] dma_lanes;
    wire dma_writing;
    // UBI has priority before acquisition. Neither controller may
    // displace a stalled DDR transaction from the other or the CPU.
    ka750_rh750 mba(
        .clk(clk),.reset(reset),.io_init(io_init || cpu_reset),
        .request(memory_request && !prefetch),.writing(memory_write),
        .address(memory_address),.write_data(memory_write_data),.lanes(memory_lanes),
        .selected(mba_selected),.ready(mba_ready),.read_data(mba_data),
        .irq(mba_irq),.irq_ack(mba_grant),
        .bus_free(!(cmi_req || cmi_owner || ram_request || clear_cache || dma_owner || pending_uet || uda_dma || deuna_dma)),
        .ram_ready(ram_ready),.ram_fault(ram_fault),.ram_data(ram_data),
        .owner(mba_owner),.ram_write(mba_writing),.ram_address(mba_address),
        .payload(mba_payload),.ram_lanes(mba_lanes),
        .mount(mba_mount),.readonly(disk_readonly),.size(disk_size),
        .rd(mba_rd),.send(mba_send),.sector(mba_sector),.out_byte(mba_byte),
        .ack(mba_ack),.wr(disk_wr),.addr(disk_addr),.data(disk_data));
    ka750_ubi_dma dma(
        .io_init(io_init), .ram_nxm(ram_nxm),
        .csr_write(ubi_csr && memory_request && memory_write),
        .csr_index(memory_address[4:2]), .csr_data(memory_write_data),
        .csr_lanes(memory_lanes), .csr_status(ubi_status),
        .clk(clk), .reset(restarting), .request(bus_request), .byte_write(uet_turn && uet_byte), .writing(uet_turn ? uet_write : network ? deuna_write : uda_write),
        .write_data(uet_turn ? uet_data : network ? deuna_payload : running ? packet_data : 16'b0), .done(bus_done), .fault(bus_fault), .read_data(dma_read),
        .lookup(lookup), .lookup_ready(lookup_ready), .response(translated),
        .valid(mapped), .path(path), .physical(physical), .cpu_busy(cmi_req || cmi_owner || ram_request || clear_cache || mba_owner),
        .ram_ready(ram_ready), .ram_fault(ram_fault), .ram_data(ram_data), .owner(dma_owner),
        .address(dma_address), .write(dma_writing), .payload(dma_payload), .lanes(dma_lanes));
    ka750_ms750 controller(
        .array_read(array_read), .array_write(array_write), .array_merge(array_merge),
        .array_address(array_address), .array_data(array_data), .array_checks(array_checks),
        .checked_data(checked_data), .rds_status(rds_status),
        .corrected_status(corrected_status),
        .clk(clk), .reset(reset), .io_init(io_init), .installed_bytes(installed_bytes),
        .request(memory_request), .writing(memory_write), .address(memory_address),
        .write_data(memory_write_data), .lanes(memory_lanes),
        .ram_write_done(!io_owner && ram_request && memory_write && ram_ready && !ram_fault),
        .selected(csr_selected), .read_data(csr_data));
    assign memory_ready = uet_select ? memory_request : mba_access ? mba_ready : boot_selected ? boot_ready : pcs_selected ? pcs_ready : csr_selected ? memory_request :
                          ubi_csr ? memory_request : map_selected ? map_ready : port_access ? (deuna_selected ? deuna_ready : uda_ready) : !io_owner && ram_ready;
    assign memory_read_data = uet_select ? uet_read : mba_access ? mba_data : boot_selected ? boot_data : pcs_selected ? pcs_data : csr_selected ? csr_data :
                              ubi_csr ? ubi_status : map_selected ? map_data : port_access ? (deuna_selected ? deuna_data : uda_data) : ram_data;
    assign memory_fault = boot_selected ? memory_write : map_selected ? map_fault : ram_request && !io_owner && ram_fault;
    ka750_main_memory #(.WITH_ECC(WITH_ECC)) memory(
        .prefetch(prefetch), .external_master(io_owner), .array_read(array_read), .array_write(array_write), .array_merge(array_merge),
        .array_address(array_address), .array_data(array_data), .array_checks(array_checks),
        .checked_data(checked_data), .rds_status(rds_status),
        .clk(clk), .reset(reset), .cpu_reset(cpu_reset), .base_page(base_page),
        .installed_bytes(installed_bytes), .request(cmi_owner ? cmi_memory : ram_request || io_owner),
        .writing(cmi_owner ? cmi_wr : mba_owner ? mba_writing : dma_owner ? dma_writing : memory_write),
        .address(cmi_owner ? {8'b0,cmi_ma[23:2],2'b0} : mba_owner ? mba_address : dma_owner ? dma_address : memory_address),
        .write_data(cmi_owner ? cmi_md : mba_owner ? mba_payload : dma_owner ? dma_payload : memory_write_data),
        .lanes(cmi_owner ? cmi_ma[31:28] : mba_owner ? mba_lanes : dma_owner ? dma_lanes : memory_lanes),
        .ready(ram_ready), .read_data(ram_data), .fault(ram_fault), .nxm(ram_nxm),
        // BUS 13 and 1B must reach CMI. The peer lock input excludes lock reads only.
        // KA750 TD pp.2-134–135 excludes competing locks, allowing normal DMA.
        .clear_cache(clear_cache), .clear_address(va[23:0]),
        .cache_disabled(cache_disabled || io_owner || memory_read_lock),
        .cache_write_only(cache_write_only && !io_owner && !memory_write_unlock), .force_parity(force_parity && !io_owner),
        .caer(caer), // ECKAC 005 (lines 764-774). PRINIT clears CAER but does
        // not invalidate the data array or restart the DDR bridge.
        .caer_write(caer_write || processor_init), .caer_in(processor_init ? 4'b0 : wbus[27:24]),
        .DDRAM_CLK(DDRAM_CLK), .DDRAM_BUSY(DDRAM_BUSY), .DDRAM_BURSTCNT(DDRAM_BURSTCNT),
        .DDRAM_ADDR(DDRAM_ADDR), .DDRAM_DOUT(DDRAM_DOUT), .DDRAM_DOUT_READY(DDRAM_DOUT_READY),
        .DDRAM_RD(DDRAM_RD), .DDRAM_DIN(DDRAM_DIN), .DDRAM_BE(DDRAM_BE), .DDRAM_WE(DDRAM_WE));
endmodule
