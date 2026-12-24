`timescale 1ns/1ps
module console_registers_tb;
    reg reset=0,m=1,b=1,en=1,fetch=0,lock=0;
    reg [5:0] wc=0;
    reg [31:0] wb=32'hffffffff;
    reg [7:0] rx=0;
    reg valid=0,ready=1;
    wire [31:0] out;
    wire rt,tt,halt_l,irq_l;
    wire [7:0] tx;
    wire [31:0] tape_out;
    wire tape_rt,tape_tt,tape_irq;
    wire [7:0] tape_tx;
    ka750_console dut(.reset(reset),.m_clk_l(m),.b_clk_l(b),.d_clk_enable_h(en),
        .instr_fetch_h(fetch),.panel_lock_h(lock),.tape_select(1'b0),.cs_wctrl_h(wc),.wbus_h(wb),.wbus_out_h(out),
        .rx_data(rx),.rx_valid(valid),.tx_ready(ready),.rx_toggle(rt),.tx_toggle(tt),
        .tx_data(tx),.con_halt_l(halt_l),.serial_int_l(irq_l),.debug_crar());
    ka750_console tape(.reset(reset),.m_clk_l(m),.b_clk_l(b),.d_clk_enable_h(en),
        .instr_fetch_h(fetch),.panel_lock_h(1'b1),.tape_select(1'b1),.cs_wctrl_h(wc),.wbus_h(wb),.wbus_out_h(tape_out),
        .rx_data(rx),.rx_valid(valid),.tx_ready(ready),.rx_toggle(tape_rt),.tx_toggle(tape_tt),
        .tx_data(tape_tx),.con_halt_l(),.serial_int_l(tape_irq),.debug_crar());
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
        // Clear HALT and exercise both independent interrupt latches.
        address(3);latch(6'h16);data(8'h40);latch(0);
        address(1);latch(6'h16);data(8'h40);
        if(irq_l!==0)$fatal(1,"Enabling ready TX must interrupt");
        address(3);latch(6'h1e);#1;
        if(!out[21])$fatal(1,"Missing T INT in CSR bit 5");
        latch(6'h16);data(8'h20);
        address(1);latch(6'h1e);data(0);
        if(irq_l!==1 || out!==32'hffc0ffff)$fatal(1,"TX ack must leave READY and IE high without retrigger");
        address(0);latch(6'h16);data("B");latch(0);data(0);
        if(irq_l!==0)$fatal(1,"TX buffer did not rearm");
        address(2);valid=1;latch(6'h16);data(8'h40);
        address(3);latch(6'h16);data(8'h20);
        if(irq_l!==0)$fatal(1,"TX ack lost pending RX");
        address(0);latch(6'h1e);data(0);valid=0;
        if(irq_l!==1)$fatal(1,"RX data read did not acknowledge");
        address(3);latch(6'h16);data(8'h10);latch(0);
        ready=0;data(0);ready=1;data(0);
        if(irq_l!==1)$fatal(1,"HALT accepted TX interrupt");
        // The second CON array decodes the odd WCTRL orders and has its own
        // address and IE storage, while sharing the same WBUS pins.
        latch(6'h13);data(8'h40);latch(6'h1b);#1;
        if(tape_out!==32'hfdffffff || out!==32'hffffffff)$fatal(1,"TRAR readback or chip selection");
        latch(6'h17);data(8'h40);latch(6'h1f);#1;
        if(tape_out!==32'hffc0ffff || tape_irq!==0)$fatal(1,"TU58 TX status/interrupt enable");
        latch(6'h13);data(8'h00);latch(6'h17);data(8'h04);
        if(tape_tt!==1 || tape_tx!==8'h04)$fatal(1,"TU58 transmitter data register");
        rx=8'h10;valid=1;latch(6'h1f);#1;
        if(tape_out!==32'hff10ffff || tape_rt!==0)$fatal(1,"TU58 receiver data register");
        data(0);if(tape_rt!==1)$fatal(1,"TU58 receiver did not acknowledge read");
        if(tape.halt_pending!==0)$fatal(1,"TU58 byte incorrectly treated as console halt");
        $display("PASS: original CON register lanes, data/status alias, RX acknowledgement, TX backpressure, halt set/clear");
        $finish;
    end
endmodule
