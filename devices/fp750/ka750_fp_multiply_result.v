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
    wire signed [9:0] base_exp = $signed({1'b0,exponent_sum}) - 10'sd129 +
                                 $signed({9'b0,high_bit});
    assign multiply_reserved = reserved;
    ka750_fp_round packer(.norm(norm),.single_precision(single_precision),
        .zero(zero),.negative(negative),.base_exp(base_exp),.result(multiply_result),
        .overflow(multiply_overflow),.underflow(multiply_underflow));
endmodule
