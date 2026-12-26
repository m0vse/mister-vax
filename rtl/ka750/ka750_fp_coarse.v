// MP01269 FPA03, DC637 E98/E83/E89/E105.
// Each lane carries every fourth CSBUS bit to the corresponding
// ABUS bit. The internal DC637 equations and E143 PROM are unknown.
// Model their combined discarded-tail effect for add/subtract.
module ka750_fp_coarse(
    input wire [63:0] csbus,
    input wire [7:0] gap,
    input wire normalize,
    output reg [3:0] count,
    output wire [63:0] aligned,
    output wire sticky
);
    // MP01269 FPA14 E61/E62, inputs CSBUS63:56. Infer only the
    // leading-zero normalization function, not the PROM encodings.
    always @* begin
        casez(csbus[63:56])
            8'b1???????: count=0;
            8'b01??????: count=1;
            8'b001?????: count=2;
            8'b0001????: count=3;
            8'b00001???: count=4;
            8'b000001??: count=5;
            8'b0000001?: count=6;
            8'b00000001: count=7;
            default: count=8;
        endcase
    end
    // For a left shift, advance by whole nibbles then select the
    // overlapping window on FPA06/07. ABUS64:66 keep the three bits
    // above the fraction until the fine right shift has completed.
    wire [66:0] coarse;
    wire [1:0] fine=normalize ? -count[1:0] : gap[1:0];
    wire [3:0] lost;
    genvar lane, bitno;
    generate for(lane=0;lane<4;lane=lane+1) begin: fcs
        // Separate nets also expose the acyclic stages to Verilator 5.020.
        wire [15:0] pins_in, by1, by2, by4, by8;
        wire [3:0] dropped;
        wire [16:0] left=count>4 ? {pins_in[14:0],2'b0} :
                         count!=0 ? {pins_in,1'b0} : {1'b0,pins_in};
        if(lane<3) assign coarse[64+lane]=normalize && left[16];
        for(bitno=0;bitno<16;bitno=bitno+1) begin: pins
            assign pins_in[bitno]=csbus[4*bitno+lane];
            assign coarse[4*bitno+lane]=normalize ? left[bitno] : by8[bitno];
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
    wire all_out=!normalize && |gap[7:6];
    wire [2:0] tail_mask=(3'b001<<gap[1:0])-3'b001;
    assign aligned=all_out ? 64'b0 : coarse[{5'b0,fine}+:64];
    assign sticky=!normalize && (all_out ? |csbus : (|lost || |(coarse[2:0]&tail_mask)));
endmodule
