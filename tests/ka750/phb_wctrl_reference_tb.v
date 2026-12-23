`timescale 1ns/1ps
module phb_wctrl_reference_tb;
    reg clk=0,reset=0,en=1;
    reg [2:0] gs=0;
    reg [5:0] low=0;
    reg [1:0] high=0;
    reg fpd=0;
    wire [5:0] out;
    wire [1:0] hi_out;
    wire fpd_out,cm,tp,f;
    dc629_phb dut(.sac_reset_h(reset),.mclk_l(clk),.d_clk_en_h(en),
        .wbus_31_30_h(high),.wbus_31_30_out_h(hi_out),.wbus_27_h(fpd),.wbus_27_out_h(fpd_out),
        .wbus_5_0_h(low),.wbus_5_0_out_h(out),.misc_ctl_h(5'h10),.gd_sam_h(gs),
        .ibut_l(1'b1),.ld_ir_l(1'b1),.do_service_l(1'b1),.ld_osr_l(1'b1),
        .interrupt_h(1'b0),.dis_cs_addr_h(1'b0),.but_h(6'b0),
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
        // Hold read enable asserted while stored data change: catches the
        // incomplete readback sensitivity list, independent of opcode toggles.
        gs=1;force dut.sf_q_h=6'h15;#2;if(out!==6'h15)$fatal(1,"Stale PHB readback");
        force dut.sf_q_h=6'h2a;#2;if(out!==6'h2a)$fatal(1,"Stale PHB readback");
        release dut.sf_q_h;
        gs=4;low=6'h10;tick;gs=2;#2;if(out!==6'h3f)$fatal(1,"GS4 did not set T");
        en=0;gs=7;low=0;tick;gs=2;#2;if(out!==6'h3f)$fatal(1,"Disabled D clock changed T");
        en=1;gs=4;tick;gs=2;#2;if(out!==6'h2f)$fatal(1,"GS4 did not clear T");
        $display("PASS: PHB WCTRL flags/counter/PSL/PSW and live readback");$finish;
    end
endmodule
