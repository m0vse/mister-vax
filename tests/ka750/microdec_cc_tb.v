`timescale 1ns/1ps
// CMT098 DEFIN.MIC WCTRL 2F: MDR<-ZEXT(OSR), CCBR=BRATST.
// MP01024 DPM20 E13 decodes the entire WCTRL address, not only its low bits.
module microdec_cc_tb;
    reg [5:0] wctrl=0;
    reg [1:0] cc=0,lit=0;
    wire [3:0] ctl;
    microdec dut(.wctrl_h(wctrl),.cc_h(cc),.dtype_h(2'b10),.lit_h(lit),
        .istrm_h(1'b0),.long_lit_l(1'b1),.msrc_xb_h(1'b0),
        .dsize_lat_h(2'b10),.disp_isize_h(2'b00),.cc_ctrl_h(ctl));
    integer c,l,w;
    reg [3:0] want;
    initial begin
        for(c=0;c<4;c=c+1) for(l=0;l<4;l=l+1) begin
            wctrl=6'h2f;cc=c;lit=l;#2;
            if(ctl!==1)$fatal(1,"MDR_OSR/BRATST decode CC=%d LIT=%d got=%h",c,l,ctl);
        end
        // General CC fields combine with WCTRL writes (DEFIN.MIC CC/WCTRL).
        for(w=0;w<64;w=w+1) if(w!=0 && w!=1 && w!=4 && w!=5 && w!=6 && w!=7 && w!=47)
        for(c=0;c<4;c=c+1) begin
            wctrl=w;cc=c;lit=0;#2;
            case(c) 0:want=0;1:want=12;2:want=14;3:want=4;endcase
            if(ctl!==want)$fatal(1,"General CC decode WCTRL=%h CC=%d got=%h expected=%h",wctrl,c,ctl,want);
        end
        wctrl=7;lit=0;cc=3;#2;if(ctl!==1)$fatal(1,"NOP/BRATST");
        wctrl=6'h2b;cc=0;#2;if(ctl!==0)$fatal(1,"MDR_IR must not imply branch test");
        $display("PASS: DEC Good Samaritan MDR_OSR/BRATST PROM decode");$finish;
    end
endmodule
