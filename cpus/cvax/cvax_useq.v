// CVAX design specification section 7. The ROM and CMAB capture the
// same address at the active edge. UTEST is supplied in positive logic.
module cvax_useq (
    input wire clk, reset, stall,
    input wire [12:0] seq,
    input wire [1:0] access_type, data_length,
    input wire [10:0] imab,
    input wire [2:0] utest,
    input wire trap,
    input wire [10:0] trap_base,
    input wire [2:0] trap_test,
    output reg [10:0] upc,
    output wire [10:0] fetch,
    output wire dispatch, illegal,
    output wire [4:0] bcs
);
    reg [10:0] stack [0:7];
    reg [2:0] top;
    wire [2:0] push_slot = top - 3'd1;
    wire call = !seq[12] && seq[11];
    assign bcs = seq[11:7];
    wire ret = seq[12] && bcs == 5'h04;
    wire is_case = seq[12] && bcs >= 5'h10 && bcs != 5'h14 && bcs != 5'h1f;
    wire conditional = seq[12] && bcs >= 5'ha && bcs <= 5'hf;
    wire bwl = data_length != 2'd3;
    wire rvm = access_type != 2'd0;
    wire read_src = access_type == 2'd2;
    reg take;
    always @* begin
        case (bcs)
            5'h08: take = 1;
            5'h0a: take = bwl && rvm;
            5'h0b: take = rvm;
            5'h0c: take = bwl && read_src;
            5'h0d: take = read_src;
            5'h0e: take = !access_type[1];
            5'h0f: take = bwl;
            default: take = 0;
        endcase
    end
    // A request remains visible while waiting for the instruction box.
    assign dispatch = !reset && !trap && seq[12] && take;
    assign illegal = seq[12] && !(ret || conditional || is_case || bcs == 5'h08);
    wire [10:0] local_pc = {upc[10:7], seq[6:0]} |
                           (is_case ? {7'b0, utest, 1'b0} : 11'b0);
    assign fetch = reset ? 11'b0 :
                   trap ? trap_base | {7'b0, trap_test, 1'b0} :
                   stall || illegal ? upc :
                   !seq[12] ? seq[10:0] :
                   ret ? stack[top] :
                   dispatch ? imab : local_pc;

    always @(posedge clk) begin
        upc <= fetch;
        if (reset)
            top <= 0;
        else if (trap || (!stall && call)) begin
            top <= push_slot;
            // A trap retries the current instruction. The CALL incrementer
            // has only seven bits. CALLOC excludes calls at page ends.
            stack[push_slot] <= trap ? upc : {upc[10:7], upc[6:0] + 7'd1};
        end else if (!stall && ret)
            top <= top + 3'd1;
    end
endmodule
