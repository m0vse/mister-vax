// Functional F/D multiply result for the standalone accelerator.
// Sample the operand exponents and the FPA16 signs on the FMR load.
// This models VAX arithmetic, not the DC641 or DC643 pin timing.
module ka750_fp_multiply_result(
    input wire clk, fp_clk_l_rise, multiply_start, multiply_busy, multiply_single,
    input wire signa, signb,
    input wire [7:0] lit_mbus_l,
    input wire [15:7] wbus,
    input wire [111:0] fraction_product,
    output wire [63:0] multiply_result,
    output wire multiply_reserved, multiply_underflow, multiply_overflow
);
    wire [7:0] ea = ~lit_mbus_l;
    wire [7:0] eb = wbus[14:7];
    reg [8:0] exponent_sum;
    reg negative, single_precision, zero, reserved;
    always @(posedge clk)
        if (fp_clk_l_rise && multiply_start && !multiply_busy) begin
            exponent_sum <= {1'b0,ea} + {1'b0,eb};
            negative <= signa ^ signb;
            single_precision <= multiply_single;
            zero <= ea==0 || eb==0;
            reserved <= (signa && ea==0) || (signb && eb==0);
        end

    // Each operand lies in [1/2,1). At most one left shift is
    // required. Add half an ulp before truncation, including ties.
    wire high_bit = fraction_product[111];
    wire [56:0] norm = high_bit ? fraction_product[111:55] : fraction_product[110:54];
    wire [55:0] kept = single_precision ? {norm[56:33],32'b0} : norm[56:1];
    wire [55:0] increment = single_precision ? {23'b0,norm[32],32'b0} : {55'b0,norm[0]};
    wire [56:0] rounded = {1'b0,kept} + {1'b0,increment};
    wire signed [9:0] exponent = $signed({1'b0,exponent_sum}) - 10'sd129 +
                                 $signed({9'b0,high_bit}) + $signed({9'b0,rounded[56]});
    assign multiply_reserved = reserved;
    assign multiply_overflow = !zero && exponent>255;
    assign multiply_underflow = !zero && exponent<=0;
    // Status and data are meaningful only with multiply_valid. The
    // CPU decides whether underflow traps or returns canonical zero.
    assign multiply_result = zero || multiply_overflow || multiply_underflow ? 64'b0 :
        {rounded[15:0],rounded[31:16],rounded[47:32],negative,exponent[7:0],rounded[54:48]};
endmodule
