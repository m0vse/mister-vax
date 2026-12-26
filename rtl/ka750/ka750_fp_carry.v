// MP01269 FPA06/07. Both DC612s have BCD L pulled high. The two
// generate pins on each slice are strapped together. GA750 CLA table 2
// numbers carries by the byte they ENTER, with CI supplying C0.
module ka750_fp_carry(
    input wire add_sub, exa_eq_z, ir02, ffadif, bcompl, alu_cin,
    input wire sticky_l, sge64_l, wr_dis_dirty0_l,
    input wire [7:0] p_l, g_l, ip_l,
    input wire [63:55] fpbus_hi,
    output wire [7:0] c_l, ic_l,
    output wire bt, fs, fov, clean_fov_l, done_next_l
);
    // E43 drives both MUX SEL pins. GA750 p.111 selects A at low
    // and B at high, with inverted outputs on pin 45.
    wire hwdif_l = !(add_sub && !exa_eq_z);
    wire muxci_l = !(hwdif_l ? ffadif : alu_cin);
    assign bt = !(hwdif_l ? ffadif : bcompl);

    wire [8:0] carry;
    assign carry[0] = !muxci_l;
    assign c_l = ~carry[7:0];
    genvar i;
    generate
        for (i=0; i<8; i=i+1) begin: frac
            assign carry[i+1] = !g_l[i] || (!p_l[i] && carry[i]);
        end
    endgenerate
    // E90 SB H is inverted BT. FOV is carry with SB low. E64/E67
    // form FS from the strapped carry outputs and SB, leaving pin 8 open.
    assign fov = carry[8] && bt;
    assign clean_fov_l = !(fov && wr_dis_dirty0_l);
    assign fs = !carry[8] && !bt;

    // E49 drives E120. All generate inputs are high, and the final
    // increment carry out is unused on FPA07.
    assign ic_l[0] = !(add_sub && fs && sticky_l && sge64_l);
    generate
        for (i=1; i<8; i=i+1) begin: incr
            assign ic_l[i] = ic_l[i-1] || ip_l[i-1];
        end
    endgenerate

    // E141, E59, E67 and E36. The second NOR has one grounded input.
    assign done_next_l = !((|fpbus_hi) && (wr_dis_dirty0_l || !(ir02 || exa_eq_z)));
endmodule
