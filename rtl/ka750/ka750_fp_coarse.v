// MP01269 FPA03, DC637 E98/E83/E89/E105. Right alignment only.
// Each lane carries every fourth CSBUS bit to the corresponding
// ABUS bit. The internal DC637 equations and E143 PROM are unknown.
// Model their combined discarded-tail effect for add/subtract.
module ka750_fp_coarse(
    input wire [63:0] csbus,
    input wire [7:0] gap,
    output wire [63:0] aligned,
    output wire sticky
);
    wire [63:0] coarse;
    wire [3:0] lost;
    genvar lane, bitno;
    generate for(lane=0;lane<4;lane=lane+1) begin: fcs
        // Separate nets also expose the acyclic stages to Verilator 5.020.
        wire [15:0] pins_in, by1, by2, by4, by8;
        wire [3:0] dropped;
        for(bitno=0;bitno<16;bitno=bitno+1) begin: pins
            assign pins_in[bitno]=csbus[4*bitno+lane];
            assign coarse[4*bitno+lane]=by8[bitno];
        end
        assign by1=gap[2] ? pins_in>>1 : pins_in;
        assign by2=gap[3] ? by1>>2 : by1;
        assign by4=gap[4] ? by2>>4 : by2;
        assign by8=gap[5] ? by4>>8 : by4;
        assign dropped[0]=gap[2] && pins_in[0];
        assign dropped[1]=gap[3] && |by1[1:0];
        assign dropped[2]=gap[4] && |by2[3:0];
        assign dropped[3]=gap[5] && |by4[7:0];
        assign lost[lane]=|dropped;
    end endgenerate
    // S1:0 select the fine bit position. ABUS 64..66 are zero
    // during unsigned right alignment. Saturate before count wrap.
    wire all_out=|gap[7:6];
    wire [2:0] tail_mask=(3'b001<<gap[1:0])-3'b001;
    assign aligned=all_out ? 64'b0 : coarse>>gap[1:0];
    assign sticky=all_out ? |csbus : (|lost || |(coarse[2:0]&tail_mask));
endmodule
