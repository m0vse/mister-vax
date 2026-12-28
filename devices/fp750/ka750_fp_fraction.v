// L0001 MP01269 FPA06/07. Combinational arithmetic model of the
// eight DC638 slices between the DC637 outputs and FPBUS. The pins
// are documented. Internal arithmetic is inferred for aligned add,
// subtract and sign correction only. No PRR, LOOP or rounding modes.
module ka750_fp_fraction(
    input wire [66:0] abus,
    input wire [63:0] bbus,
    input wire [1:0] fine,
    input wire bz, bt, fs,
    input wire [7:0] c_l, ic_l,
    output wire [7:0] p_l, g_l, ip_l,
    output wire [63:0] fpbus
);
    genvar i;
    generate
        for(i=0;i<8;i=i+1) begin: slice
            // Pins A8..10 overlap the next slice. The top slice
            // takes A64..66 directly from FPA03.
            wire [10:0] window = abus[8*i +: 11];
            wire [7:0] a = window[{2'b0,fine} +: 8];
            wire [7:0] b = bz ? 8'b0 : bbus[8*i +: 8];
            // E90's inverted mux output BT is low for B complement.
            // Form group signals before applying the byte carry.
            wire [7:0] operand = b ^ {8{!bt}};
            wire [8:0] partial = {1'b0,a} + {1'b0,operand};
            assign p_l[i] = !(&partial[7:0]);
            assign g_l[i] = !partial[8];
            wire [7:0] sum = partial[7:0] + {7'b0,!c_l[i]};

            // A negative difference is complemented. E49 and E120
            // supply the increment only when no discarded tail remains.
            wire [7:0] magnitude = sum ^ {8{fs}};
            assign ip_l[i] = !(&magnitude);
            assign fpbus[8*i +: 8] = magnitude + {7'b0,!ic_l[i]};
        end
    endgenerate
endmodule
