`timescale 1ns/1ps
module phb_ird_tb;
    reg clk=0,en=1,inhibit=0,ibut=1,osr_l=1;
    reg [5:0] but=4;
    reg [4:0] misc=16;
    reg [2:0] gs=0;
    reg [1:0] wbhigh=0;
    wire cm,load;
    wire [1:0] control;
    dc629_phb dut(.sac_reset_h(1'b0),.mclk_l(clk),.d_clk_en_h(en),
        .wbus_31_30_h(wbhigh),.wbus_27_h(1'b0),.wbus_5_0_h(6'b0),
        .misc_ctl_h(misc),.gd_sam_h(gs),.ibut_l(ibut),.ld_ir_l(1'b1),.do_service_l(1'b1),
        .ld_osr_l(osr_l),.interrupt_h(1'b0),.dis_cs_addr_h(inhibit),.but_h(but),
        .psl_cm_h(cm),.ird_add_ctl(control),.ird_ldrnum_h(load));
    integer mode,first,b,i,o,x,e,m;
    reg [1:0] want;
    reg want_load;
    task tick;begin #2;clk=1;#2;clk=0;#2;end endtask
    initial begin
        for(mode=0;mode<2;mode=mode+1) for(first=0;first<2;first=first+1) begin
            en=1;ibut=1;but=4;gs=7;wbhigh={mode[0],1'b0};tick;
            gs=0;if(first)begin but=1;tick;end
            for(b=0;b<64;b=b+1) for(i=0;i<2;i=i+1)
            for(o=0;o<2;o=o+1) for(x=0;x<2;x=x+1) begin
                but=b;ibut=i;osr_l=o;inhibit=x;en=1;misc=16;#2;
                // DC629 p.265, literal truth-table rows in printed order.
                want=0;
                if(!x) begin
                    if(i && !mode && !o && b!=5 && b!=24 && b!=25)want=1;
                    if(i && mode && (b==4 || b==5))want=1;
                    if(i && b==24 && (mode || o))want=2;
                    if(i && b==1 && mode && !first)want=2;
                    if(i && b==25)want=3;
                    if(!i && !mode && !o)want=1;
                    if(i && b==24 && !mode && !o)want=3;
                end
                if(control!==want)$fatal(1,"PHB operand control mode=%d first=%d BUT=%h",mode,first,b);
                for(e=0;e<2;e=e+1) for(m=16;m<18;m=m+1) begin
                    en=e;misc=m;#2;
                    want_load=!o || (e && (m==17 || (i && b==1 && mode && !first)));
                    if(load!==want_load)$fatal(1,"PHB RNUM load gate");
                end
            end
        end
        $display("PASS: DC629 exhaustive IRD control and RNUM load table");$finish;
    end
endmodule
