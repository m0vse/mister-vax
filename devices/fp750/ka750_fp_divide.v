// Functional F/D restoring divide. Use FPA06/07 for one trial
// subtraction per enabled clock. This does not assume a PROM encoding
// or the original divider's cycle count.
module ka750_fp_divide(
    input wire clk, reset, advance, start, precision_d,
    input wire [63:0] nsbus, csbus, fpbus,
    input wire [15:7] first, second,
    input wire fs,
    output reg [56:0] remainder,
    output reg valid,
    output reg signed [9:0] exponent,
    output wire [56:0] norm
);
    wire [7:0] ea=first[14:7], eb=second[14:7];
    // B/A has a significand in [1/2,2). Normalize before the
    // first trial and keep one more digit than the packed precision.
    wire ge=csbus>=nsbus;
    reg [5:0] remaining;
    reg [56:0] quotient;
    wire [55:0] retained=fs ? remainder[55:0] : fpbus[55:0];
    always @(posedge clk) begin
        if(reset) begin
            valid<=0;
            remaining<=0;
        end else if(advance) begin
            if(start) begin
                exponent<=10'sd128+$signed({2'b0,eb})-$signed({2'b0,ea})+$signed({9'b0,ge});
                remainder<=ge ? {1'b0,csbus[63:8]} : {csbus[63:8],1'b0};
                quotient<=0;
                remaining<=precision_d ? 6'd57 : 6'd25;
                valid<=0;
            end else if(remaining!=0) begin
                // A negative trial leaves the previous remainder intact.
                remainder<={retained,1'b0};
                quotient<={quotient[55:0],!fs};
                remaining<=remaining-1'b1;
                valid<=remaining==1;
            end
        end
    end
    assign norm=precision_d ? quotient : {quotient[24:0],32'b0};
endmodule
