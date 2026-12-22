`timescale 1ns/1ps
module console_registers_tb;
    reg reset=0,m=1,b=1,en=1,fetch=0,lock=0;
    reg [5:0] wc=0;
    reg [31:0] wb=32'hffffffff;
    reg [7:0] rx=0;
    reg valid=0,ready=1;
    wire [31:0] out;
    wire rt,tt,halt_l;
    wire [7:0] tx;
    ka750_console dut(.reset(reset),.m_clk_l(m),.b_clk_l(b),.d_clk_enable_h(en),
        .instr_fetch_h(fetch),.panel_lock_h(lock),.cs_wctrl_h(wc),.wbus_h(wb),.wbus_out_h(out),
        .rx_data(rx),.rx_valid(valid),.tx_ready(ready),.rx_toggle(rt),.tx_toggle(tt),
        .tx_data(tx),.con_halt_l(halt_l),.debug_crar());
    task latch(input [5:0] f);begin wc=f;m=0;#2;m=1;#2;end endtask
    task data(input [7:0] v);begin wb={8'hff,v,16'hffff};b=0;#2;b=1;#2;end endtask
    task address(input [1:0] a);begin latch(6'h12);data({a,6'b0});end endtask
    initial begin
        #1;reset=1;#2;reset=0;#2;
        if(!halt_l || rt!==0 || tt!==0) $fatal(1,"Console reset");
        address(1);latch(6'h1e);
        if(out!==32'hff80ffff) $fatal(1,"TX ready byte lane");
        ready=0;#1;if(out!==32'hff00ffff) $fatal(1,"TX backpressure invisible");
        address(0);latch(6'h16);data("X");
        if(tt!==0) $fatal(1,"TX emitted while not ready");
        ready=1;data("A");
        if(tt!==1 || tx!=="A") $fatal(1,"Actual transmit byte lost");
        rx="Z";valid=1;address(2);latch(6'h1e);#1;
        if(out!==32'hff80ffff || rt!==0) $fatal(1,"Status read consumed RX");
        address(0);latch(6'h1e);#1;
        if(out!==32'hff5affff) $fatal(1,"RX data byte lane");
        data(0);if(rt!==1) $fatal(1,"RX read did not acknowledge");valid=0;
        address(3);latch(6'h16);data(8'h10);latch(0);
        if(halt_l!==0) $fatal(1,"CSR SET HALT is bit20");
        address(3);latch(6'h16);data(8'h40);latch(0);
        if(halt_l!==1) $fatal(1,"CSR CLEAR HALT is bit22");
        address(2);latch(6'h1a);#1;
        if(out!==32'hfeffffff) $fatal(1,"CRAR read belongs to WBUS25:24");
        rx=8'h10;valid=1;lock=1;fetch=1;data(0);
        if(dut.halt_pending!==0 || rt!==1) $fatal(1,"Locked Ctrl/P requested a halt");
        lock=0;data(0);valid=0;latch(0);latch(0);
        if(dut.halt_pending!==1 || rt!==0 || halt_l!==0)
            $fatal(1,"Unlocked Ctrl/P did not request and enter halt");
        $display("PASS: original CON register lanes, data/status alias, RX acknowledgement, TX backpressure, halt set/clear");
        $finish;
    end
endmodule
