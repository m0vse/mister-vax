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

    // Compute the entire vector in one block. Each byte depends
    // only on its predecessor, starting at the low-order end.
    reg [8:0] carry;
    integer i;
    always @* begin
        carry[0] = !muxci_l;
        for (i=0; i<8; i=i+1)
            carry[i+1] = !g_l[i] || (!p_l[i] && carry[i]);
    end
    assign c_l = ~carry[7:0];
    // E90 SB H is inverted BT. FOV is carry with SB low. E64/E67
    // form FS from the strapped carry outputs and SB, leaving pin 8 open.
    assign fov = carry[8] && bt;
    assign clean_fov_l = !(fov && wr_dis_dirty0_l);
    assign fs = !carry[8] && !bt;

    // E49 drives E120. All generate inputs are high, and the final
    // increment carry out is unused on FPA07.
    wire inhibit = !(add_sub && fs && sticky_l && sge64_l);
    assign ic_l[0] = inhibit;
    genvar j;
    generate
        for (j=1; j<8; j=j+1) begin: incr
            assign ic_l[j] = inhibit || (|ip_l[j-1:0]);
        end
    endgenerate

    // E141, E59, E67 and E36. The second NOR has one grounded input.
    assign done_next_l = !((|fpbus_hi) && (wr_dis_dirty0_l || !(ir02 || exa_eq_z)));
endmodule
