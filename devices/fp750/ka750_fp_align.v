// MP01269 FPA14/15. Model the circuitry around the DC642 (E3)
// and DC641 pair (E1/E2). Their outputs still enter at the chip pins.
module ka750_fp_align(
    input wire clk, fp_clk_l_rise,
    input wire [7:0] rom9, rom8, rom6, rom5, rom4,
    input wire [1:0] rom7_hi,
    input wire cpu_wr_sll, cpu_wr_dot_l, div_op, exa_eq_z, wr_dis_dirty0_l, fov,
    input wire [7:0] mbus_exp_l, csbus_hi,
    input wire [5:3] mbus_lit_l,
    input wire [9:0] exbus,
    input wire ageb, sge64_l, csl64,
    input wire [5:0] fqa_shift,
    input wire [3:0] pack_data, norm0, norm1,
    output wire [8:0] pack_addr,
    output wire [10:0] norm_addr,
    output wire [7:0] lit_mbus_l, norm_count,
    output wire [5:0] shift_count,
    output wire [2:0] fqa_bsel, bleg,
    output wire [1:0] fqa_asel, aleg, amux,
    output wire [4:0] unpack,
    output wire fqa_oen, fqa_en_and_ageb, bz, shiftb, cs_left64,
    output wire lda_l, ldx_l, ldb_l, bmux, fex_cin_l, decrement_cin,
    output reg sll
);
    // FPA15 E64/E60 record the preceding micro-order. E140/E138
    // replace exponent bits 14:7 with 10000 and literal bits 5:3.
    always @(posedge clk)
        if (fp_clk_l_rise) sll <= cpu_wr_sll && rom6[6];
    assign lit_mbus_l = sll ? {5'b01111,mbus_lit_l} : mbus_exp_l;

    // FPA14 E54, E58 and E46. E10 on FPA15 takes the two different
    // comparison wires before and after the dirty-zero override.
    wire add_sub = rom5[7];
    assign fqa_oen = rom5[1] && !exa_eq_z;
    wire compare_l = !(fqa_oen && ageb);
    assign fqa_en_and_ageb = !(compare_l && wr_dis_dirty0_l);
    assign fqa_asel = rom5[6:5];
    assign fqa_bsel = {rom5[4:3],rom5[2] && cpu_wr_dot_l};
    assign lda_l = add_sub ? fqa_en_and_ageb : rom9[1];
    assign aleg = {add_sub ? compare_l : rom8[6],rom8[5]};
    assign bleg = add_sub ? {compare_l,rom8[3],compare_l} : rom8[4:2];
    assign ldx_l = rom9[0];
    assign ldb_l = rom8[7];
    assign amux = rom9[3:2];

    // E42 select inputs are ADD/SUB and EXA EQ Z L.
    assign bz = rom4[3] || (add_sub && exa_eq_z);
    assign shiftb = add_sub ? (exa_eq_z || ageb) : rom4[4];
    assign cs_left64 = !sge64_l || (csl64 && fqa_oen);

    // E11 samples the old EXBUS when A loads. E39 and E57 replace
    // E3/E11 with the normalization PROMs and ground on N7:4.
    reg [7:0] expc;
    always @(posedge clk)
        if (fp_clk_l_rise && !lda_l) expc <= exbus[7:0];
    assign norm_addr = {rom4[7:5],csbus_hi};
    assign norm_count = fqa_oen ? expc : {4'b0,norm0};
    assign shift_count = fqa_oen ? fqa_shift : {rom4[7],norm1,norm0[0]};

    // E8 D2 drives UNPACK4. UNPACK3 is pulled high, UNPACK2 low.
    assign pack_addr = {wr_dis_dirty0_l,rom7_hi[1],amux,lda_l,ldx_l,ldb_l,
                        rom7_hi[0],div_op};
    assign bmux = pack_data[3];
    assign unpack = {pack_data[2],2'b10,pack_data[1:0]};
    assign fex_cin_l = rom8[1] && !(fov && rom8[0]);
    assign decrement_cin = |norm_count[4:0]; // E9/E53, E1 pin 15
endmodule
