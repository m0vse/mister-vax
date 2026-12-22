`timescale 1ns/1ps
module terminal_tb;
    reg clk=0,reset=1,active=0,tt=0,rt=0;
    reg [10:0] key=0;
    reg [7:0] tx=0;
    always #5 clk=~clk;
    wire ready,valid,overrun;
    wire [7:0] rx;
    mister_terminal dut(.clk(clk),.reset(reset),.active(active),.starting(1'b0),.failed(1'b0),
        .ps2_key(key),.tx_data(tx),.tx_toggle(tt),.rx_toggle(rt),
        .tx_ready(ready),.rx_valid(valid),.rx_data(rx),.input_overrun(overrun),
        .x(10'd0),.y(10'd0),.rgb());
    task tick;begin @(negedge clk);end endtask
    task event_key(input [7:0] code,input pressed);
        begin key={~key[10],pressed,1'b0,code};tick;tick;end
    endtask
    task stroke(input [7:0] code);begin event_key(code,1);event_key(code,0);end endtask
    task receive(input [7:0] wanted);
        begin
            if(valid!==1 || rx!==wanted) $fatal(1,"Keyboard byte %h wanted %h",rx,wanted);
            rt=~rt;tick;tick;
        end
    endtask
    task send(input [7:0] ch);
        begin
            while(!ready) tick;
            tx=ch;tt=~tt;tick;tick;
        end
    endtask
    integer i;
    initial begin
        repeat(4) tick;reset=0;active=1;repeat(802) tick;
        if(!ready) $fatal(1,"Terminal clear did not release backpressure");
        stroke(8'h23);stroke(8'h4a);receive("D");receive("/");
        event_key(8'h12,1);stroke(8'h16);event_key(8'h12,0);receive("!");
        event_key(8'h14,1);stroke(8'h3c);event_key(8'h14,0);receive(8'h15);
        stroke(8'h66);receive(127);
        if(valid || overrun) $fatal(1,"Key releases produced input");
        for(i=0;i<64;i=i+1) stroke(8'h1c);
        stroke(8'h32);
        if(!overrun) $fatal(1,"Full input FIFO did not report overflow");
        for(i=0;i<64;i=i+1) receive("A");
        if(valid) $fatal(1,"Overflow overwrote buffered keys");
        active=0;tick;tick;active=1;repeat(802) tick;
        for(i=0;i<21;i=i+1) begin send("A"+i);send(13);send(10);end
        while(!ready) tick;
        if(dut.top!==2 || dut.cy!==19 || dut.cx!==0 ||
           dut.cells[80]!=="C" || dut.cells[0]!=="U" || dut.cells[40]!==" ")
            $fatal(1,"Terminal scroll dropped/reordered lines");
        $display("PASS: keyboard modifiers, rubout, bounded FIFO/overflow, terminal scrolling and backpressure");
        $finish;
    end
endmodule
