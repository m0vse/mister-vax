// Microinstruction latch, sequencer, selected DPM operations and status.
// External address cycles fetch without retiring the previous instruction.
// Memory maintenance outputs use the pre-commit VA.
`ifndef KA750_IMAGE
`define KA750_IMAGE ""
`endif
module ka750_engine #(parameter IMAGE = `KA750_IMAGE, parameter integer BIT_CLOCKS=434) (
    input wire clk, reset, advance, external_enable,
    input wire [13:0] external_address,
    input wire [1:0] panel_action,
    input wire rx_valid,
    input wire [7:0] rx_data,
    output wire rx_take, tx, tx_ready,
    input wire [31:0] memscr, tu58_data,
    output wire tu58_read, memscr_write,
    output wire memory_request, memory_write, unsupported,
    output wire [31:0] memory_address, memory_write_data,
    input wire memory_ready, memory_fault,
    output wire [3:0] memory_lanes,
    output wire force_parity, caer_write,
    input wire [3:0] caer,
    input wire [31:0] memory_read_data,
    input wire panel_halt, panel_locked, aclo,
    output reg [3:0] memscar,
    output reg cache_disabled, cache_write_only,
    input wire [10:0] ird_address,
    output wire [2:0] ird_count,
    output wire [31:0] pc,
    output wire prefetch,
    output wire [7:0] ir, osr,
    output wire [31:0] scbb, fpd_offset,
    output wire [13:0] address,
    output wire [79:0] word,
    output wire [3:0] depth,
    output wire present, parity_error, commit, driven,
    output wire [31:0] wbus, va, d, long_literal,
    output wire [4:0] step_count, ipl, software_level,
    output wire [2:0] ast_level,
    output wire interrupt_stack, flag1,
    output wire processor_init, io_init, console_write, tu58_write,
    output reg [1:0] crar, trar,
    output wire clear_tb, clear_cache,
    output wire [31:0] tb_address
);
    wire [13:0] branch_mask, flow_mask;
    wire [5:0] but_code;
    wire [4:0] ms = word[68:64];
    wire [31:0] stream;
    wire available;
    wire decode = but_code == 4 || but_code == 5;
    // CMT098 pp.506–507. HALT and NOP have no specifier,
    // but IRD1 takes both bytes. Their microroutines adjust PC.
    wire native = but_code == 4;
    wire unsupported_memory;
    wire recognized = stream[7:0] == 0 || stream[7:0] == 1;
    wire [10:0] dispatch = native ? (stream[7:0] == 0 ? 11'h310 : 11'h3c0) : ird_address;
    assign unsupported = unsupported_memory || (native && available && !recognized);
    wire operand = but_code == 6 || but_code == 7;
    wire stream_op = ms == 5'h17 || decode || operand;
    wire [3:0] mode_offset;
    wire [1:0] operand_size;
    wire size_known;
    wire [1:0] dsize = word[41:40] == 3 && size_known ? operand_size : word[41:40];
    wire [2:0] bytes = decode ? 3'd2 : operand || !word[33] ? 3'd1 :
                       dsize == 0 ? 3'd1 : dsize == 1 ? 3'd2 : 3'd4;
    wire [31:0] fetch_address, data_address;
    wire data_request, data_write;
    wire load_pc = commit && driven && word[30:25] == 6'h24;
    wire run = advance && !reset && !external_enable && present;
    // EK-KA750-TD-002 fig. 2-59. Probe the TB before issuing
    // a translated data cycle. Keep sampling while the VA is held.
    reg mme, replace_group;
    reg [3:0] tbgdr, tbgpr;
    wire mapped = mme && (word[24:20] == 5'h10 || word[24:20] == 5'h18);
    wire tb_ready, modified, trap;
    wire [1:0] hits, tag_fault;
    wire [2:0] data_fault;
    wire [23:0] physical;
    wire tb_write = commit && driven && word[30:25] == 6'h28;
    wire group = tbgdr[3] ? tbgdr[2] : replace_group;
    wire [1:0] update = clear_tb ? 2'b11 : tb_write ? {group,!group} : 2'b00;
    ka750_tb_store translations(.clk(clk), .lookup(run && !parity_error && mapped && !commit && !trap),
        .force_parity(tb_write && word[75:71] == 5'h1e), .disabled(tbgdr[1:0]),
        .address(clear_tb ? tb_address : va), .update(update),
        .rotated_pte(clear_tb ? 24'b0 : wbus[23:0]), .ready(tb_ready),
        .hits(hits), .physical(physical), .modified(modified), .protection(),
        .tag_fault(tag_fault), .data_fault(data_fault));
    wire check_translation = run && !parity_error && mapped && tb_ready;
    wire [3:0] group_faults = {tag_fault, hits & {2{|data_fault}}};
    always @(posedge clk) begin
        if (reset || processor_init) begin
            mme <= 0;
            tbgdr <= 0;
            tbgpr <= 0;
            replace_group <= 0;
        end else begin
            if (tb_write) replace_group <= !group;
            if (memscr_write && memscar == 0) mme <= wbus[24];
            if (memscr_write && memscar == 3) tbgdr <= wbus[27:24];
            if (check_translation) tbgpr <= tbgpr | group_faults;
            else if (memscr_write && memscar == 13) tbgpr <= wbus[27:24];
        end
    end
    reg tb_error;
    always @(posedge clk) begin
        if (reset || processor_init) tb_error <= 0;
        else if (check_translation && |group_faults) tb_error <= 1;
        else if (memscr_write && memscar == 8) tb_error <= wbus[26];
    end

    // DC628 request 5 is deferred until the bad MDR is selected.
    // A trap substitutes a vector fetch for the entire microinstruction.
    reg mdr_fault, bus_error;
    wire [22:1] requests;
    wire [3:0] vector_bits;
    wire inhibit;
    ka750_trap_requests traps(.bus_enable(check_translation), .writing(word[23]), .check_tb(1'b1),
        .modified(modified), .hits(hits), .bad_translation(|group_faults), .access_fault(1'b0),
        .bus_error(mdr_fault && ms == 5'h12 && word[77:76] != 3),
        .unaligned_ub(1'b0), .exception(parity_error ? 3'd7 : 3'd0), .select_xb(1'b0), .xb_active(2'b0),
        .xb_bad_translation(2'b0), .xb_bus_error(2'b0), .xb_unaligned(2'b0),
        .xb_missing(2'b0), .xb_denied(2'b0), .tb_miss(), .requests(requests));
    ka750_trap_priority priority_logic(.requests(requests), .number(),
        .microvector(vector_bits), .inhibit(inhibit));
    assign trap = run && inhibit;
    wire execute_enable = run && (!native || recognized) && !inhibit && (!mapped || tb_ready) && (!stream_op || available);
    assign force_parity = word[75:71] == 5'h1f;
    assign caer_write = memscr_write && memscar == 4;
    wire [31:0] selected_scr = memscar == 4 ? {4'b0,caer,24'b0} :
        memscar == 8 ? {4'b0,bus_error,tb_error,memscr[25:0]} :
        memscar == 13 ? {4'b0,tbgpr,24'b0} :
        memscar == 3 ? {4'b0,tbgdr,24'b0} :
        memscar == 0 ? {7'b0,mme,24'b0} : memscr;
    wire data_response = data_request && !prefetch && !data_write && (memory_ready || memory_fault);
    always @(posedge clk) begin
        if (reset || processor_init) begin
            mdr_fault <= 0;
            bus_error <= 0;
        end else begin
            if (data_response) mdr_fault <= memory_fault;
            else if (trap || (commit && (word[30:25] == 6'h27 || word[30:25] == 6'h2b ||
                     word[30:25] == 6'h2f || (word[30:25] == 6'h23 && driven)))) mdr_fault <= 0;
            if (data_response && memory_fault) bus_error <= 1;
            else if (memscr_write && memscar == 8) bus_error <= wbus[27];
        end
    end
    // Never preempt an issued request. A data cycle in the current
    // microword takes priority over starting a speculative fetch.
    assign memory_request = prefetch || data_request;
    assign memory_write = !prefetch && data_write;
    assign memory_address = prefetch ? fetch_address : data_address;
    ka750_xb xb(.clk(clk), .reset(reset), .load_pc(load_pc), .new_pc(wbus),
        .consume(commit && stream_op), .bytes(bytes), .pc(pc),
        .permit(run && !mme && !inhibit && !data_request && (!word[24] || (stream_op && !available))),
        .stream(stream), .available(available), .request(prefetch),
        .location(fetch_address), .ready(memory_ready), .read_data(memory_read_data));
    ka750_operand operands(.clk(clk), .reset(reset), .commit(commit),
        .but_code(but_code), .stream(stream[15:0]), .ir(ir), .osr(osr),
        .count(ird_count), .size(operand_size), .size_known(size_known), .offset(mode_offset));
    wire retire;
    ka750_memory_port memory(
        .clk(clk), .reset(reset), .execute(execute_enable),
        .bus_op(word[24:20]), .wctrl(word[30:25]), .size(dsize),
        // The parity diagnostic issues WRITE with ALPCTL/NOP. Model
        // its unspecified payload as zero only for a local forced write.
        .va(mapped ? {8'b0,physical} : va), .wbus(wbus), .cache_write_only(cache_write_only), .lanes(memory_lanes),
        .driven(driven || (cache_write_only && force_parity && word[57:48] == 10'h364)),
        .retire(retire),
        .unsupported(unsupported_memory), .request(data_request), .writing(data_write),
        .location(data_address), .write_data(memory_write_data), .ready((memory_ready || memory_fault) && !prefetch));

    // FPS1 uses the action selector in START<1:0> and the independent
    // HALT input on branch bit 2 (CMT098 DEFIN.MIC, BUT note 10).
    assign branch_mask = operand || but_code == 6'h18 ? {10'b0,mode_offset} :
                         but_code == 6'h31 ? {12'b0,operand_size} :
                         but_code == 6'h34 ?
                         {11'b0, !panel_halt, panel_action} :
                         but_code == 6'h32 ? {12'b0,aclo,panel_locked} : flow_mask;

    // TEMP0..7 are common to M and R. TEMP8..15 are separate.
    // M uses locations 0..15. R8..47 occupy 16..55.
    reg [31:0] scratch [0:55];
    wire [5:0] rs = word[77:76] == 1 || word[77:76] == 3 ? 6'd7 : word[39:34];
    reg [3:0] rnum;
    reg [31:0] mdr;
    wire [5:0] r_addr = rs == 6'h30 ? {2'b0,rnum} :
                        rs == 6'h33 ? {2'b01,rnum} :
                        rs == 6'h32 ? {2'b10,rnum} : rs;
    wire [5:0] r_index = r_addr < 8 ? r_addr : r_addr < 48 ? r_addr + 6'd8 : 6'd0;
    wire [5:0] m_index = ms < 16 ? {1'b0,ms} : ms == 16 ? {2'b0,rnum} : 6'd0;
    wire [31:0] mbus = ms == 5'h12 ? mdr : ms == 5'h17 ? stream : ms == 5'h1a ? pc : ms == 5'h1b ? va : scratch[m_index];
    wire [31:0] rbus = scratch[r_index];
    assign scbb = scratch[14];
    assign fpd_offset = scratch[12];
    always @(posedge clk) begin
        if (commit && word[30:25] == 6'h27) mdr <= 0;
        else if (commit && word[30:25] == 6'h2b) mdr <= {24'b0,ir};
        else if (commit && word[30:25] == 6'h2f) mdr <= {24'b0,osr};
        else if (data_request && memory_ready && !prefetch && !data_write) mdr <= memory_read_data;
        else if (commit && driven && word[30:25] == 6'h23) mdr <= wbus;
        if (reset) rnum <= 0;
        else if (commit && decode) rnum <= stream[11:8];
        else if (commit && operand) rnum <= stream[3:0];
        else if (commit && driven && ms == 5'h1d) rnum <= wbus[3:0];
        if (commit && driven && word[70:69] == 3)
            scratch[m_index] <= wbus;
        else if (commit && driven && word[70:69] == 2)
            scratch[r_index] <= wbus;
    end
    wire [31:0] console_data, status_data;
    ka750_console #(.BIT_CLOCKS(BIT_CLOCKS)) console(
        .clk(clk), .reset(reset), .crar(crar),
        .read_enable(commit && word[30:25] == 6'h1e), .write_enable(console_write),
        .write_data(wbus), .read_data(console_data), .rx_valid(rx_valid),
        .rx_data(rx_data), .rx_take(rx_take), .tx(tx), .tx_ready(tx_ready));

    // BUS/PRINIT includes IOINIT. Preserve the separately programmed
    // address registers until a LOADCRAR or LOADTRAR microorder.
    assign processor_init = commit && word[24:20] == 5'h01;
    assign io_init = processor_init || (commit && word[24:20] == 5'h03);
    assign console_write = commit && driven && word[30:25] == 6'h16;
    assign tu58_read = commit && word[30:25] == 6'h1f;
    assign memscr_write = commit && driven && word[30:25] == 6'h30;
    assign tu58_write = commit && driven && word[30:25] == 6'h17;
    always @(posedge clk) begin
        if (reset) begin
            crar <= 0;
            trar <= 0;
        end else if (commit && driven) begin
            if (word[30:25] == 6'h12) crar <= wbus[23:22];
            if (word[30:25] == 6'h13) trar <= wbus[23:22];
        end
    end

    // MEMSCAR selects four-bit windows on WBUS<27:24>.
    always @(posedge clk) begin
        if (reset || processor_init) begin
            memscar <= 0;
            cache_disabled <= 0;
            cache_write_only <= 0;
        end else if (commit && driven && word[30:25] == 6'h34)
            memscar <= wbus[27:24];
        else if (memscr_write) begin
            if (memscar == 6) cache_disabled <= wbus[24];
            if (memscar == 14) cache_write_only <= wbus[24];
        end
    end

    ka750_control #(.IMAGE(IMAGE)) control(
        .clk(clk), .reset(reset), .advance(commit || trap || (external_enable && advance)),
        .external_enable(external_enable), .external_address(external_address),
        .branch_mask(branch_mask), .but_code(but_code), .ird_address(dispatch),
        .ird_count(ird_count), .enable_uvect(trap), .do_service(1'b0), .vector_bits(vector_bits),
        .address(address), .word(word), .present(present),
        .parity_error(parity_error), .stack_pointer(depth));
    // Resolve IDEP only in the datapath. Long literals repurpose the
    // size bits as data, and control store parity covers the raw word.
    wire [79:0] datapath_word = word[77:76] == 3 ? word : {word[79:42],dsize,word[39:0]};
    ka750_flow flow(
        .clk(clk), .reset(reset), .execute(retire), .word(datapath_word),
        .mbus(mbus), .rbus(rbus), .console_data(console_data), .memscr(selected_scr), .status_data(status_data),
        .tu58_data(tu58_data),
        .but_code(but_code), .commit(commit), .wbus(wbus), .long_literal(long_literal),
        .driven(driven), .va(va), .d(d), .step_count(step_count), .flag1(flag1),
        .branch_mask(flow_mask), .clear_cache(clear_cache), .clear_tb(clear_tb),
        .tb_address(tb_address));
    ka750_status status(
        .clk(clk), .cold_reset(reset), .commit(commit && driven),
        .operation(word[30:25]), .bus(wbus), .ipl(ipl), .software_level(software_level),
        .ast_level(ast_level), .interrupt_stack(interrupt_stack),
        .value(status_data), .mask(), .mode(), .prior_mode(), .rei());
endmodule
