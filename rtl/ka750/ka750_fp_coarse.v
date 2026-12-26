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
    genvar lane, bitno, stage;
    generate for(lane=0;lane<4;lane=lane+1) begin: fcs
        wire [15:0] path[0:4];
        wire [3:0] dropped;
        for(bitno=0;bitno<16;bitno=bitno+1) begin: pins
            assign path[0][bitno]=csbus[4*bitno+lane];
            assign coarse[4*bitno+lane]=path[4][bitno];
        end
        for(stage=0;stage<4;stage=stage+1) begin: shift
            localparam integer DIST=1<<stage;
            assign path[stage+1]=gap[stage+2] ? path[stage]>>DIST : path[stage];
            assign dropped[stage]=gap[stage+2] && |path[stage][DIST-1:0];
        end
        assign lost[lane]=|dropped;
    end endgenerate
    // S1:0 select the fine bit position. ABUS 64..66 are zero
    // during unsigned right alignment. Saturate before count wrap.
    wire all_out=|gap[7:6];
    wire [2:0] tail_mask=(3'b001<<gap[1:0])-3'b001;
    assign aligned=all_out ? 64'b0 : coarse>>gap[1:0];
    assign sticky=all_out ? |csbus : (|lost || |(coarse[2:0]&tail_mask));
endmodule
