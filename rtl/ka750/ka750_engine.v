// Microinstruction latch, sequencer, selected DPM operations and status.
// External address cycles fetch without retiring the previous instruction.
// Memory maintenance outputs use the pre-commit VA.
`ifndef KA750_IMAGE
`define KA750_IMAGE ""
`endif
module ka750_engine #(parameter IMAGE = `KA750_IMAGE) (
    input wire clk, reset, advance, external_enable,
    input wire [13:0] external_address,
    input wire [10:0] ird_address,
    input wire [2:0] ird_count,
    output wire [13:0] address,
    output wire [79:0] word,
    output wire [3:0] depth,
    output wire present, parity_error, commit, driven,
    output wire [31:0] wbus, va, d, long_literal,
    output wire [4:0] step_count, ipl, software_level,
    output wire [2:0] ast_level,
    output wire interrupt_stack, flag1,
    output wire clear_tb, clear_cache,
    output wire [31:0] tb_address
);
    wire [13:0] branch_mask;
    wire [5:0] but_code;
    wire execute_enable = advance && !reset && !external_enable && present && !parity_error;
    ka750_control #(.IMAGE(IMAGE)) control(
        .clk(clk), .reset(reset), .advance(commit || (external_enable && advance)),
        .external_enable(external_enable), .external_address(external_address),
        .branch_mask(branch_mask), .but_code(but_code), .ird_address(ird_address),
        .ird_count(ird_count), .enable_uvect(1'b0), .do_service(1'b0), .vector_bits(4'b0),
        .address(address), .word(word), .present(present),
        .parity_error(parity_error), .stack_pointer(depth));
    ka750_flow flow(
        .clk(clk), .reset(reset), .execute(execute_enable), .word(word),
        .but_code(but_code), .commit(commit), .wbus(wbus), .long_literal(long_literal),
        .driven(driven), .va(va), .d(d), .step_count(step_count), .flag1(flag1),
        .branch_mask(branch_mask), .clear_cache(clear_cache), .clear_tb(clear_tb),
        .tb_address(tb_address));
    ka750_status status(
        .clk(clk), .cold_reset(reset), .commit(commit && driven),
        .operation(word[30:25]), .bus(wbus), .ipl(ipl), .software_level(software_level),
        .ast_level(ast_level), .interrupt_stack(interrupt_stack),
        .value(), .mask(), .mode(), .prior_mode(), .rei());
endmodule
