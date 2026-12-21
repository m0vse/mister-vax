// TI SDLS206, pp.1-2: active-low group inputs, positive carry in/out.
module sn74s182(input [3:0] nG, nP, input C,
                output [2:0] Co, output nCP, nCG);
    wire [3:0] g = ~nG;
    wire [3:0] p = ~nP;
    assign Co[0] = g[0] | p[0] & C;
    assign Co[1] = g[1] | p[1] & g[0] | p[1] & p[0] & C;
    assign Co[2] = g[2] | p[2] & g[1] | p[2] & p[1] & g[0] | p[2] & p[1] & p[0] & C;
    assign nCP = ~&p;
    assign nCG = ~(g[3] | p[3] & g[2] | p[3] & p[2] & g[1] | p[3] & p[2] & p[1] & g[0]);
endmodule
