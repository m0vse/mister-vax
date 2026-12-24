`timescale 1ns/1ps
module phb_wctrl_reference_tb;
    reg clk=0,reset=0,en=1;
    reg [2:0] gs=0;
    reg [4:0] misc=5'h10;
    reg ld_ir_l=1,do_service_l=1,ibut=1;
    reg [5:0] but_code=0;
    reg [5:0] low=0;
    reg [1:0] high=0;
    reg fpd=0;
    wire [5:0] out;
    wire [1:0] hi_out;
    wire fpd_out,cm,tp,f;
    dc629_phb dut(.sac_reset_h(reset),.mclk_l(clk),.d_clk_en_h(en),
        .wbus_31_30_h(high),.wbus_31_30_out_h(hi_out),.wbus_27_h(fpd),.wbus_27_out_h(fpd_out),
        .wbus_5_0_h(low),.wbus_5_0_out_h(out),.misc_ctl_h(misc),.gd_sam_h(gs),
        .ibut_l(ibut),.ld_ir_l(ld_ir_l),.do_service_l(do_service_l),.ld_osr_l(1'b1),
        .interrupt_h(1'b0),.dis_cs_addr_h(1'b0),.but_h(but_code),
        .psl_cm_h(cm),.psl_tm_h(tp),.psl_fpd_h(f));
    integer value;
    task tick;begin #2;clk=1;#2;clk=0;#2;end endtask
    initial begin
        reset=1;tick;reset=0;
        for(value=0;value<64;value=value+1)begin
            // DC629 pp.257-259, GS5 flags and GS6 step counter are independent.
            gs=5;low=value;tick;gs=1;#2;
            if(out!==low)$fatal(1,"PHB GS5 flag write/read value=%h got=%h",low,out);
            gs=6;low=63-value;tick;gs=1;#2;
            if(out!==value[5:0])$fatal(1,"GS6 must preserve flags");
            gs=3;#2;if(out!=={value[5],low[4:0]})$fatal(1,"PHB step readback");
            gs=7;high=value[1:0];fpd=value[2];tick;gs=1;#2;
            if({hi_out,fpd_out}!=={high,fpd})$fatal(1,"GS7 PSL high flags");
            gs=2;#2;if(out!=={1'b1,low[4],4'hf})$fatal(1,"GS2 PSL T bit readback");
            gs=4;high=~high;fpd=~fpd;tick;gs=1;#2;
            if({hi_out,fpd_out}!=={~high,~fpd})$fatal(1,"GS4 PSW must preserve PSL high flags");
        end
        // DC629 pp.257–258: IRD1 and IRD1TEST clear flags and step
        // counter only when BUT decode and D-clock enable are asserted.
        for(value=0;value<2;value=value+1) begin
            gs=5;low=63;tick;gs=6;tick;gs=0;but_code=4+value;
            en=0;tick;en=1;ibut=0;tick;
            if(dut.sf_q_h!==63 || dut.sc_q_h!==31)$fatal(1,"Disabled IRD1 cleared PHB");
            ibut=1;tick;but_code=0;
            if(dut.sf_q_h!==0 || dut.sc_q_h!==0)$fatal(1,"IRD1/IRD1TEST did not clear PHB");
        end
        for(value=0;value<32;value=value+1) begin
            gs=6;low=value;tick;gs=0;misc=5'h13;tick;misc=5'h10;
            if(dut.sc_q_h!==5'(value-1))$fatal(1,"STEP CTR -1");
            gs=6;low=value;tick;gs=0;but_code=6'h0d;tick;but_code=0;
            if(dut.sc_q_h!==5'(value-4))$fatal(1,"STEP CTR -4");
        end
        gs=6;low=5;misc=5'h14;tick;gs=0;misc=5'h10;
        if(dut.sc_q_h!==7)$fatal(1,"STEP CTR simultaneous literal and WBUS");
        gs=5;low=1;misc=5'h09;tick;gs=0;misc=5'h10;
        if(dut.sf_q_h!==3)$fatal(1,"Status flag simultaneous SET and WBUS");
        // Hold read enable asserted while stored data change: catches the
        // incomplete readback sensitivity list, independent of opcode toggles.
        gs=1;force dut.sf_q_h=6'h15;#2;if(out!==6'h15)$fatal(1,"Stale PHB readback");
        force dut.sf_q_h=6'h2a;#2;if(out!==6'h2a)$fatal(1,"Stale PHB readback");
        release dut.sf_q_h;
        gs=4;low=6'h10;tick;gs=2;#2;if(out!==6'h3f)$fatal(1,"GS4 did not set T");
        en=0;gs=7;low=0;tick;gs=2;#2;if(out!==6'h3f)$fatal(1,"Disabled D clock changed T");
        en=1;gs=4;tick;gs=2;#2;if(out!==6'h2f)$fatal(1,"GS4 did not clear T");
        gs=7;high=2'b01;fpd=1;tick;
        gs=0;misc=5'h12;tick;if(tp!==0 || f!==1)$fatal(1,"MISC 12 did not clear TP");
        misc=5'h1c;tick;if(f!==0)$fatal(1,"MISC 1C did not clear FPD");
        misc=5'h1d;tick;if(f!==1)$fatal(1,"MISC 1D did not set FPD");
        misc=5'h10;gs=4;low=6'h10;tick;
        gs=0;ld_ir_l=0;tick;ld_ir_l=1;en=0;tick;
        if(tp!==1)$fatal(1,"Instruction service did not transfer T to TP");
        $display("PASS: PHB WCTRL flags/counter/PSL/PSW and live readback");$finish;
    end
endmodule
