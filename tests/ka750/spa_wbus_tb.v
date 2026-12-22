`timescale 1ns/1ps
module spa_wbus_tb;
    reg clk=0;
    reg [4:0] msrc=0;
    reg [3:0] data=0;
    wire [3:0] wb;
    dc616_spa dut(.m_clk_l(clk),.d_clk_en_h(1'b1),.phase_h(1'b0),.dsize_h(2'b0),
        .rsrc_h(6'b0),.msrc_h(msrc),.lit_0_h(1'b0),.spwm_l(1'b1),
        .dst_rmode_h(1'b1),.ird_rnum_h(4'b0),.ird_ld_rnum_h(1'b0),.ifetch_h(1'b0),
        .wbus_in_h(data),.wbus_out_h(wb));
    integer value,size;
    task pulse;begin #2;clk=1;#2;clk=0;#2;end endtask
    initial begin
        for(value=0;value<16;value=value+1) begin
            msrc=5'h1d;data=value;pulse;
            msrc=5'h16;#2;
            if(wb!==data) $fatal(1,"SPA RNUM readback mismatch");
        end
        msrc=5'h1e;#2;
        if(wb!==0) $fatal(1,"SPA RBSP readback mismatch");
        pulse;pulse;
        if(wb!==0) $fatal(1,"SPA RBSP readback modified pointer");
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
