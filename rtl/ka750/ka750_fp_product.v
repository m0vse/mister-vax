// MP01269 L0001 FPA09-13. NSBUS byte zero is absent. MIER is
// the multiplier digit from the two DC639 chips on FPA08.
module ka750_fp_product(
    input wire clk, fp_clk_l_rise, ldppr, ppoen,
    input wire [63:8] nsbus,
    input wire [7:0] mier,
    output reg [63:0] ppr,
    output wire bbus_oe
);
    // FPA09/10 M01..M67. XM, YM, RS and RU are grounded.
    wire [15:0] product [1:7];
    genvar i;
    generate
        for (i=1; i<=7; i=i+1) begin: mult
            assign product[i] = nsbus[8*i +: 8] * mier;
        end
    endgenerate
    // FPA11/12 pair each upper byte with the next product's low
    // byte. One addition lets synthesis infer the FPGA carry chain.
    wire [63:0] partial;
    assign partial[7:0] = product[1][7:0];
    assign partial[63:8] =
        {product[7][15:8],product[6][15:8],product[5][15:8],product[4][15:8],
         product[3][15:8],product[2][15:8],product[1][15:8]} +
        {8'b0,product[7][7:0],product[6][7:0],product[5][7:0],
         product[4][7:0],product[3][7:0],product[2][7:0]};

    // E12 clocks the eight 74S374s on FP CLK H falling when enabled.
    // Keep data and drive enable separate for the shared BBUS.
    always @(posedge clk)
        if (fp_clk_l_rise && ldppr) ppr <= partial;
    assign bbus_oe = ppoen;
endmodule
