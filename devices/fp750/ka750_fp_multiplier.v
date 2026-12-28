// MP01269 FPA08-13. Functional FMR and partial-product feedback for
// unsigned F/D fractions. The DC639 MR/MM/Q truth table is unknown.
// Start and precision are decoded inputs, not guessed E17 bit patterns.
// Keep NSBUS stable during the operation, as required by M01..M67.
module ka750_fp_multiplier(
    input wire clk, mseq_init_l, fp_clk_l_rise,
    input wire multiply_start, multiply_single,
    input wire ldppr, ppoen,
    input wire [63:0] csbus, fpbus,
    output wire [7:0] mier,
    output wire multiply_busy,
    output reg multiply_valid,
    output reg [111:0] fraction_product
);
    reg [2:0] remaining;
    reg pending;
    assign multiply_busy = |remaining;
    // E97 takes the low nibble of each CSBUS byte and E88 the high
    // nibble. F uses bytes 5..7 and D uses bytes 1..7. Each accepted
    // product releases one digit. Keep it selected if PPR is reloaded
    // while disconnected from BBUS.
    reg [27:0] low_digits, high_digits;
    wire consume = pending && ppoen;
    assign mier = consume ? {high_digits[7:4],low_digits[7:4]} :
                            {high_digits[3:0],low_digits[3:0]};
    wire [55:0] multiplier = multiply_single ? {32'b0,csbus[63:40]} : csbus[63:8];
    integer i;
    always @(posedge clk) begin
        if (!mseq_init_l) begin
            remaining <= 0;
            pending <= 0;
            multiply_valid <= 0;
        end else if (fp_clk_l_rise) begin
            if (!multiply_busy) begin
                if (multiply_start) begin
                    for (i=0; i<7; i=i+1) begin
                        low_digits[4*i +: 4] <= multiplier[8*i +: 4];
                        high_digits[4*i +: 4] <= multiplier[8*i+4 +: 4];
                    end
                    remaining <= multiply_single ? 3'd3 : 3'd7;
                    fraction_product <= 0;
                    multiply_valid <= 0;
                    pending <= 0;
                end
            end else begin
                if (ldppr || consume) pending <= ldppr;
                if (consume) begin
                    // High 56 bits return to the fraction adder. The
                    // low byte joins the previously completed digits.
                    // F operands have 32 trailing zeros on NSBUS, so
                    // three steps put their 48-bit result in [111:64].
                    fraction_product <= {fpbus,fraction_product[55:8]};
                    low_digits <= {4'b0,low_digits[27:4]};
                    high_digits <= {4'b0,high_digits[27:4]};
                    remaining <= remaining-1'b1;
                    if (remaining==1) begin
                        multiply_valid <= 1;
                        pending <= 0;
                    end
                end
            end
        end
    end
endmodule
