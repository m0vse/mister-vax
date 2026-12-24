`timescale 1ns/1ps
module spa_wbus_tb;
    reg clk=0;
    reg [4:0] msrc=0;
    reg [5:0] rsrc=0;
    reg enable=1,ifetch=0,phase=0;
    reg [1:0] dsize=0;
    reg [3:0] data=0;
    wire [3:0] wb;
    wire [1:0] status;
    dc616_spa dut(.m_clk_l(clk),.d_clk_en_h(enable),.phase_h(phase),.dsize_h(dsize),
        .rsrc_h(rsrc),.msrc_h(msrc),.lit_0_h(1'b0),.spwm_l(1'b1),
        .dst_rmode_h(1'b1),.ird_rnum_h(4'b0),.ird_ld_rnum_h(1'b0),.ifetch_h(ifetch),
        .wbus_in_h(data),.wbus_out_h(wb),.spa_st_h(status));
    integer value,size;
    task pulse;begin #2;clk=1;#2;clk=0;#2;end endtask
    initial begin
        // The unreset DC616 stack must start deterministically after FPGA
        // configuration. READ RBS returns size and loads the saved RNUM.
        msrc=5'h1c;#2;
        if(wb!==1 || dut.rbs_q_h!==7'b0) $fatal(1,"SPA cold RBS readback mismatch");
        pulse;msrc=5'h16;#2;
        if(wb!==0) $fatal(1,"SPA cold RBS did not establish RNUM");
        ifetch=1;#2;ifetch=0;
        for(value=0;value<16;value=value+1) begin
            msrc=5'h1d;data=value;pulse;
            msrc=5'h16;#2;
            if(wb!==data) $fatal(1,"SPA RNUM readback mismatch");
        end
        msrc=5'h1e;#2;
        if(wb!==0) $fatal(1,"SPA RBSP readback mismatch");
        pulse;pulse;
        if(wb!==0) $fatal(1,"SPA RBSP readback modified pointer");
        for(value=1;value<=8;value=value+1)begin
            msrc=5'h1c;pulse;
            msrc=5'h1e;#2;
            if(wb!==(value%8)) $fatal(1,"SPA RBSP three-bit increment mismatch at %0d",value);
        end
        msrc=5'h1c;pulse;
        enable=0;pulse;
        msrc=5'h1e;#2;
        if(wb!==1) $fatal(1,"SPA disabled increment changed RBSP");
        clk=1;#2;ifetch=1;#2;
        if(wb!==1) $fatal(1,"SPA clear acted during high M CLK L");
        clk=0;#2;
        if(wb!==0) $fatal(1,"SPA IFETCH clear did not operate with D clock disabled");
        ifetch=0;enable=1;
        if(status!==2'b01) $fatal(1,"SPA zero RBSP status missing");
        // RNUM differs from the explicit RSPA address. Capture while the
        // latch window is open, including a change of address in that window.
        enable=0;rsrc=6'h12;msrc=5'h15;dsize=2;
        clk=1;#2;phase=1;#2;rsrc=6'h19;#2;clk=0;#2;phase=0;
        rsrc=0;msrc=5'h1c;#2;
        if(wb!==4 || status!==2'b10 || dut.rbs_q_h[3:0]!==9)
            $fatal(1,"SPA RBS address, size or push sign mismatch");
        enable=1;pulse;msrc=5'h16;#2;
        if(wb!==9) $fatal(1,"SPA read RBS did not load RNUM");
        rsrc=6'h31;msrc=5'h1d;data=6;pulse;
        msrc=0;#2;if(status!==2'b11)$fatal(1,"SPA RNUM=6 status");
        msrc=5'h1d;data=7;pulse;msrc=0;#2;if(status!==2'b10)$fatal(1,"SPA RNUM=7 status");
        msrc=5'h1d;data=14;pulse;msrc=0;#2;if(status!==2'b01)$fatal(1,"SPA RNUM=14 status");
        rsrc=0;msrc=5'h1d;
        for(value=0;value<16;value=value+1)begin
            data=value;#2;
            if(status!==(value<=4?2'b11:(value<=7 || value>=14)?2'b10:2'b00))
                $fatal(1,"SPA WBUS decode status mismatch");
        end
        // Six independent DC616 words. Give each a distinct address,
        // size and sign, then exercise all eight pointer codes.
        ifetch=1;#2;ifetch=0;
        for(value=0;value<8;value=value+1)begin
            msrc=0;clk=1;#2;
            rsrc=6'h10+value;msrc=value[0]?5'h15:5'h14;dsize=value[1:0];
            phase=1;#2;clk=0;#2;phase=0;
            clk=1;#2;msrc=0;clk=0;#2;
        end
        rsrc=0;
        for(value=0;value<8;value=value+1)begin
            size=value<2 ? value+6 : value;
            msrc=5'h1c;#2;
            if(dut.rbsp_h!==value[2:0] || dut.rbs_q_h!=={size[0],size[1:0],size[3:0]})
                $fatal(1,"SPA storage decode at pointer %0d",value);
            pulse;
        end
        // ECKAB 01F subtest 8 uses all eight logical addresses.
        dsize=0;
        ifetch=1;#2;ifetch=0;
        for(value=0;value<8;value=value+1)begin
            msrc=0;clk=1;#2;
            rsrc=value[0]?6'h0f:6'h00;msrc=value[0]?5'h15:5'h14;
            phase=1;#2;clk=0;#2;phase=0;
            clk=1;#2;msrc=0;clk=0;#2;
        end
        ifetch=1;#2;ifetch=0;rsrc=0;
        for(value=0;value<8;value=value+1)begin
            msrc=5'h1c;#2;
            if(dut.rbs_q_h[3:0]!==(value[0]?4'hf:4'h0))
                $fatal(1,"SPA RBS data mismatch at %0d",value);
            pulse;
        end
        // The final 01F reads leave pointer 7 and word 1 at F.
        // The first 020 push must replace that word before READ RBS.
        for(value=0;value<7;value=value+1) begin msrc=5'h1c;pulse;end
        if(dut.rbsp_h!==7 || dut.rbsmem.rbs_mem_h[1][3:0]!==4'hf)
            $fatal(1,"SPA handoff before push");
        for(value=0;value<2;value=value+1)begin
            msrc=0;#2;clk=1;#2;rsrc=0;msrc=5'h14;phase=1;#2;
            clk=0;#2;phase=0;clk=1;#2;msrc=0;clk=0;#2;
        end
        msrc=5'h1c;#2;
        if(dut.rbsp_h!==1 || dut.rbs_q_h[3:0]!==0)
            $fatal(1,"SPA wrong entry across pointer wrap pointer=%h data=%h",dut.rbsp_h,dut.rbs_q_h);
        pulse;msrc=5'h16;#2;
        if(wb!==0) $fatal(1,"SPA wrapped RNUM readback mismatch");
        // Re-running 020 starts at pointer 2.
        // Two pushes leave the previously saved number in slot 4 visible.
        for(value=0;value<2;value=value+1)begin
            msrc=0;#2;clk=1;#2;rsrc=0;msrc=5'h14;phase=1;#2;
            clk=0;#2;phase=0;clk=1;#2;msrc=0;clk=0;#2;
        end
        msrc=5'h1c;#2;
        if(dut.rbsp_h!==4 || dut.rbs_q_h[3:0]!==0)
            $fatal(1,"SPA retry read the wrong entry");
        pulse;msrc=5'h16;#2;
        if(wb!==0 || dut.rbsp_h!==5) $fatal(1,"SPA retry RNUM readback mismatch");
        // DC616 2.4.2.2 and ECKAB 072 clear the pointer, preserving data.
        ifetch=1;#2;ifetch=0;#2;
        if(dut.rbsp_h!==0 || dut.rbsmem.rbs_mem_h[5][3:0]!==4'hf)
            $fatal(1,"Instruction fetch must clear only the pointer");
        for(size=0;size<4;size=size+1) begin
            force dut.rbs_q_h=size<<4;
            msrc=5'h1c;#2;
            if(wb!==(4'b1<<size)) $fatal(1,"SPA RBS size readback mismatch");
            msrc=0;#2;
        end
        release dut.rbs_q_h;
        if(wb!==4'hf) $fatal(1,"SPA released WBUS mismatch");
        $display("PASS: SPA WBUS documented readback and pointer preservation");$finish;
    end
endmodule
