`timescale 1ns/1ps
module ccs_reference_tb;
    reg [13:0] address=0;
    reg clk=0,disable_next=1;
    wire [13:0] drive;
    wire [79:0] word;
    wire [13:6] next_hi;
    wire hnext_par,cs_hnext_par;
    ccs dut(.cs_addr_h(address),.cs_addr_out_h(drive),.m_clk_l(clk),
        .dis_hi_next_h(disable_next),.next_h(next_hi),.cs_hnext_par_h(cs_hnext_par),.hnext_par_h(hnext_par),
        .cs_next_h(word[13:0]),.cs_jsr_h(word[14]),.cs_clkx_h(word[15]),
        .cs_fpa_h(word[19:16]),.cs_bus_h(word[24:20]),.cs_wctrl_h(word[30:25]),
        .cs_cc_h(word[32:31]),.cs_istrm_h(word[33]),.cs_rsrc_h(word[39:34]),
        .cs_dtype_h(word[41:40]),.cs_but_h(word[47:42]),.cs_alpctl_h(word[57:48]),
        .cs_rot_h(word[63:58]),.cs_msrc_h(word[68:64]),.cs_spw_h(word[70:69]),
        .cs_miscctl_h(word[75:71]),.cs_lit_h(word[77:76]),.cs_par_h(word[79:78]));
    reg [93:0] vectors[0:11];
    integer i;
    task tick;begin #1;clk=1;#1;clk=0;#1;end endtask
    initial begin
        $readmemh("vectors.hex",vectors);
        #2;
        for(i=0;i<12;i=i+1)begin
            address=vectors[i][93:80];#2;
            if(word!==vectors[i][79:0])$fatal(1,"CCS field wiring addr=%h got=%h expected=%h",address,word,vectors[i][79:0]);
            tick;
            if(next_hi!==vectors[i][13:6])$fatal(1,"CCS high NEXT latch");
        end
        // A selected missing ROM word must stay unknown. A fragment is not
        // a full ROM and must never become a successful complete parity scan.
        address=0;#2;if((^word)!==1'bx)$fatal(1,"Missing CCS word was fabricated");
        // DCS/WCS and unmapped addresses do not enable any of the six ROM banks.
        address=14'h1800;#2;if(word!=={80{1'b1}})$fatal(1,"CCS must release all80 DCS lines");
        address=14'h1fff;#2;if(word!=={80{1'b1}})$fatal(1,"CCS must release WCS lines");
        address=14'h2000;#2;if(word!=={80{1'b1}})$fatal(1,"CCS high disabled bank");
        address=14'h3fff;#2;if(word!=={80{1'b1}})$fatal(1,"CCS disabled bank");
        // Model the alias seen on the CCS pins when a patch redirects
        // the already driven 0FF6 to 2BF6. CCS must release NEXT on the
        // following edge even though the wired address reads row 0BF6.
        dut.stor['hebb]=80'h08613b70010004700ff6;
        dut.stor['hbf6]=80'h581ac1000300c87015ae;
        address=14'h0ebb;#2;tick;disable_next=0;#2;
        if(drive!==14'h0fff)$fatal(1,"CCS failed to drive source NEXT");
        address=14'h2bf6;#2;tick;
        if(drive!==14'h3fff || cs_hnext_par!==1)
            $fatal(1,"CCS aliased over PCS high NEXT");
        $display("PASS: CCS 12 verified ROM words, 80 field pins, missing-word X and six-bank decode");$finish;
    end
endmodule
