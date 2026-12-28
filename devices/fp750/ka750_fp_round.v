// VAX F/D magnitude with hidden bit and one rounding bit. Ties
// round away from zero. Apply the exponent limits after rounding.
module ka750_fp_round(
    input wire [56:0] norm,
    input wire single_precision, zero, negative,
    input wire signed [9:0] base_exp,
    output wire [63:0] result,
    output wire overflow, underflow
);
    wire [55:0] kept = single_precision ? {norm[56:33],32'b0} : norm[56:1];
    wire [55:0] increment = single_precision ? {23'b0,norm[32],32'b0} : {55'b0,norm[0]};
    wire [56:0] rounded = {1'b0,kept} + {1'b0,increment};
    wire signed [9:0] exponent = base_exp + $signed({9'b0,rounded[56]});
    assign overflow = !zero && exponent>255;
    assign underflow = !zero && exponent<=0;
    assign result = zero || overflow || underflow ? 64'b0 :
        {rounded[15:0],rounded[31:16],rounded[47:32],negative,exponent[7:0],rounded[54:48]};
endmodule
