// Functional control for the FPA14/15 align and normalize paths.
// The E15..24 PROMs and DC641/642 internals are unavailable. Drive
// the same FPA06/07 slices and carry chain as the multiplier.
module ka750_fp_add(
    input wire clk, reset, advance, start, subtract,
    input wire [63:0] nsbus, csbus, fpbus,
    input wire [15:7] first, second,
    input wire fov, fs,
    output reg [63:0] big, small_frac,
    output reg difference, sticky,
    output wire valid, zero,
    output reg negative,
    output reg signed [9:0] exponent,
    output wire [56:0] norm
);
    localparam IDLE=0, ALIGN=1, SUM=2, NORMALIZE=3, DONE=4;
    reg [2:0] state;
    reg [7:0] gap;
    reg [63:0] magnitude;
    wire [7:0] ea=first[14:7], eb=second[14:7];
    wire [63:0] a=ea==0 ? 64'b0 : nsbus;
    wire [63:0] b=eb==0 ? 64'b0 : csbus;
    // SUB computes B-A. For equal exponents the fraction slices
    // correct a negative difference and FS reverses the result sign.
    wire sign_a=first[15]^subtract;
    wire sign_b=second[15];
    assign valid=state==DONE;
    always @(posedge clk) begin
        if(reset) state<=IDLE;
        else if(advance) begin
            if(start) begin
                big<=ea>=eb ? a : b;
                small_frac<=ea>=eb ? b : a;
                negative<=ea>=eb ? sign_a : sign_b;
                difference<=sign_a^sign_b;
                gap<=ea>=eb ? ea-eb : eb-ea;
                exponent<=$signed({2'b0,ea>=eb ? ea : eb});
                sticky<=0;
                state<=ALIGN;
            end else case(state)
                ALIGN: begin
                    // Eight extra bits retain the rounding position.
                    // A discarded nonzero tail borrows one bit when
                    // subtracting. Never round the operand separately.
                    if(gap>=64) begin
                        sticky<=|small_frac;
                        small_frac<=0;
                        state<=SUM;
                    end else if(gap>=8) begin
                        sticky<=sticky || |small_frac[7:0];
                        small_frac<=small_frac>>8;
                        gap<=gap-8'd8;
                    end else begin
                        sticky<=sticky || |(small_frac[7:0] & ((8'd1<<gap[2:0])-1'b1));
                        small_frac<=small_frac>>gap[2:0];
                        state<=SUM;
                    end
                end
                SUM: begin
                    magnitude<=fov ? {1'b1,fpbus[63:1]} : fpbus;
                    if(fov) exponent<=exponent+1'b1;
                    negative<=negative^fs;
                    state<=NORMALIZE;
                end
                NORMALIZE: begin
                    if(magnitude[63] || magnitude==0) state<=DONE;
                    else if(magnitude[63:56]==0) begin
                        exponent<=exponent-10'sd8;
                        magnitude<=magnitude<<8;
                    end else begin
                        exponent<=exponent-1'b1;
                        magnitude<=magnitude<<1;
                    end
                end
                default: ;
            endcase
        end
    end
    assign norm=magnitude[63:7];
    assign zero=magnitude==0;
endmodule
