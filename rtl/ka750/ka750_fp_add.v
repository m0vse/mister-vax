// Functional control for the FPA14/15 align and normalize paths.
// The E15..24 PROMs and DC641/642 internals are unavailable. Drive
// the same FPA06/07 slices and carry chain as the multiplier.
module ka750_fp_add(
    input wire clk, reset, advance, start, subtract, from_int, to_int,
    input wire [1:0] int_size,
    output wire int_overflow,
    output wire [31:0] integer_result,
    input wire [31:0] integer_data,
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
    localparam IDLE=0, ALIGN=1, SUM=2, NORMALIZE=3, DONE=4, FIX=5, SIGN=6;
    reg [2:0] state;
    reg [7:0] gap;
    reg [63:0] magnitude;
    wire [7:0] ea=first[14:7], eb=second[14:7];
    // Shift the binary point to exponent 192, keeping the last
    // discarded bit for CVTR. One extra sign bit detects overflow
    // after rounding, including a carry out of the low longword.
    reg guard_bit;
    reg [32:0] signed_value;
    wire round_up=int_size==3 && guard_bit;
    assign integer_result=signed_value[31:0];
    assign int_overflow=ea>160 ||
        (int_size==0 ? signed_value[32:8]!={25{signed_value[7]}} :
         int_size==1 ? signed_value[32:16]!={17{signed_value[15]}} :
                       signed_value[32]!=signed_value[31]);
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
            if(start && to_int) begin
                negative<=first[15];
                guard_bit<=0;
                magnitude<=ea<128 ? 64'b0 : nsbus;
                exponent<=$signed({2'b0,ea});
                state<=ea<128 ? SIGN : FIX;
            end else if(start && from_int) begin
                // A 32-bit magnitude starts at excess-128 exponent 160.
                // Negate at full width so the most negative input fits.
                magnitude<={integer_data[31] ? -integer_data : integer_data,32'b0};
                exponent<=10'sd160;
                negative<=integer_data[31];
                state<=NORMALIZE;
            end else if(start) begin
                big<=ea>=eb ? a : b;
                small_frac<=ea>=eb ? b : a;
                negative<=ea>=eb ? sign_a : sign_b;
                difference<=sign_a^sign_b;
                gap<=ea>=eb ? ea-eb : eb-ea;
                exponent<=$signed({2'b0,ea>=eb ? ea : eb});
                sticky<=0;
                state<=ALIGN;
            end else case(state)
                FIX: begin
                    if(exponent==192) state<=SIGN;
                    else if(exponent>=200) begin
                        magnitude<=magnitude<<8;
                        exponent<=exponent-10'sd8;
                    end else if(exponent>192) begin
                        magnitude<=magnitude<<1;
                        exponent<=exponent-1'b1;
                    end else if(exponent<=184) begin
                        guard_bit<=magnitude[7];
                        magnitude<=magnitude>>8;
                        exponent<=exponent+10'sd8;
                    end else begin
                        guard_bit<=magnitude[0];
                        magnitude<=magnitude>>1;
                        exponent<=exponent+1'b1;
                    end
                end
                SIGN: begin
                    signed_value<=({1'b0,magnitude[31:0]} ^ {33{negative}}) +
                                  {32'b0,negative ^ round_up};
                    state<=DONE;
                end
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
