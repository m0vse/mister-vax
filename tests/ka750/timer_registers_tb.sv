`timescale 1ns/1ps
module timer_registers_tb;
    reg reset=0,m=1,b=1,en=1,usec=0;
    reg [5:0] wc=0;
    reg [31:0] wb=0;
    wire [31:0] out;
    wire service,int_l;
    ka750_timer dut(.reset(reset),.m_clk_l(m),.b_clk_l(b),.d_clk_enable_h(en),
        .usec_clk_h(usec),.cs_wctrl_h(wc),.wbus_h(wb),.wbus_out_h(out),
        .service_h(service),.timer_int_l(int_l));
    task latch(input [5:0] f);begin wc=f;m=0;#2;m=1;#2;end endtask
    task cycle;begin b=0;#2;b=1;#2;end endtask
    task write(input [5:0] f,input [31:0] v);begin latch(f);wb=v;cycle;latch(0);end endtask
    initial begin
        #1;reset=1;#2;reset=0;#2;
        if(service!==0 || int_l!==1) $fatal(1,"TOK reset did not clear requests");
        write(6'h0a,32'hffff);latch(6'h0e);#1;
        if(out[15:0]!==16'hffff) $fatal(1,"INIR register load/read");
        write(6'h0b,32'h00100000);cycle;
        if(dut.iicr!==16'hffff || dut.tr!==1 || dut.transfer!==1)
            $fatal(1,"T and TR must remain set when INC CLK loads IICR");
        cycle;
        if(dut.transfer!==0 || dut.iicr!==16'hffff)
            $fatal(1,"T did not clear on following B CLK");
        cycle;
        // Reload FFFF through T with VP clear. Parallel load is not an
        // arithmetic carry, even when the previous count was FFFF.
        write(6'h0b,32'h00140000);cycle;cycle;
        if(dut.sr!==0 || dut.error!==0 || dut.irq!==0)
            $fatal(1,"Parallel transfer falsely raised interval overflow");
        cycle;
        write(6'h0b,32'h002c0000);cycle;cycle;
        if(dut.iicr!==0 || dut.sr!==1 || service!==1 || int_l!==1)
            $fatal(1,"Single-step overflow did not request microcode service");
        write(6'h0b,32'h00080000);cycle;
        if(service!==0) $fatal(1,"W1C service request did not clear");
        write(6'h0b,32'h01500000);cycle;
        write(6'h0b,32'h01640000);cycle;cycle;
        if(dut.irq!==1 || int_l!==0 || dut.sr!==0 || dut.iicr!==16'hffff)
            $fatal(1,"Overflow with VP did not reload and interrupt");
        write(6'h0b,32'h00800000);cycle;
        if(int_l!==1 || dut.irq!==0) $fatal(1,"W1C interrupt request did not clear");
        $display("PASS: TOK INIR/transfer, single clock, overflow service/interrupt, reload and W1C controls");
        $finish;
    end
endmodule
