`timescale 1ns/1ps
module terminal_tb;
    reg pixel_clk=0;
    always #7 pixel_clk=~pixel_clk;
    reg clk=0,reset=1,active=0,tt=0,rt=0,wide=0;
    reg [10:0] key=0;
    reg [7:0] tx=0;
    always #5 clk=~clk;
    wire ready,valid,overrun;
    wire [7:0] rx;
    mister_terminal dut(.clk(clk),.pixel_clk(pixel_clk),.reset(reset),.active(active),.starting(1'b0),.failed(1'b0),.columns_132(wide),.rdm_active(1'b0),.tape_fault(1'b0),.cartridge_present(1'b0),
        .ps2_key(key),.tx_data(tx),.tx_toggle(tt),.rx_toggle(rt),
        .serial_valid(1'b0),.serial_data(8'd0),.serial_ready(),
        .tx_ready(ready),.rx_valid(valid),.rx_data(rx),.input_overrun(overrun),
        .x(11'd100),.y(10'd300),.rgb());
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
        // Check every ROM entry used by the raster, including margins.
        #1;
        for(i=0;i<2048;i=i+1) begin
            if(dut.geometry80[i] !== ((i>=72 && i<952) ?
                (12'h800 | (((i-72)/11)<<3) | ((((i-72)%11)*2)/3)) : 0))
                $fatal(1,"80-column geometry at %d",i);
            if(dut.geometry132[i] !== ((i>=50 && i<974) ?
                (12'h800 | (((i-50)/7)<<3) | ((i-50)%7)) : 0))
                $fatal(1,"132-column geometry at %d",i);
        end
        for(i=0;i<1024;i=i+1)
            if(dut.geometry_y[i] !== ((i>=208 && i<768) ?
                (11'h400 | (((i-208)/22)<<4) | ((((i-208)%22)*2)/3)) : 0))
                $fatal(1,"Vertical geometry at %d",i);
        repeat(4) tick;reset=0;active=1;repeat(4226) tick;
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
        active=0;tick;tick;active=1;repeat(4226) tick;
        for(i=0;i<79;i=i+1) send("X");
        if(dut.cx!==79 || dut.cy!==0) $fatal(1,"Terminal wrapped before column 80");
        send("Y");
        if(dut.cx!==0 || dut.cy!==1 || dut.cells[79]!=="Y") $fatal(1,"80-column wrap failed");
        send("Z");
        if(dut.cells[132]!=="Z") $fatal(1,"Wrapped character address wrong");
        active=0;tick;tick;active=1;repeat(4226) tick;
        for(i=0;i<33;i=i+1) begin send("A"+i);send(13);send(10);end
        while(!ready) tick;
        if(dut.top!==2 || dut.cy!==31 || dut.cx!==0 ||
           dut.cells[264]!=="C" || dut.cells[0]!=="a" || dut.cells[132]!==" ")
            $fatal(1,"Terminal scroll dropped/reordered lines");
        repeat(8)@(negedge pixel_clk);
        if(dut.view_skip!==8)$fatal(1,"80-column viewport did not follow bottom cursor");
        if(dut.row!==4 || dut.fy2!==2)$fatal(1,"80-column glyph height/line pitch");
        wide=1;repeat(8)@(negedge pixel_clk);
        if(dut.row!==4 || dut.fy2!==2 || dut.view_skip!==8)
            $fatal(1,"132 columns changed text height, line pitch or viewport");
        wide=1;active=0;tick;tick;active=1;repeat(4226) tick;
        for(i=0;i<131;i=i+1) send("X");
        if(dut.cx!==131 || dut.cy!==0) $fatal(1,"Terminal wrapped before column 132");
        send("Y");send("Z");
        if(dut.cx!==1 || dut.cy!==1 || dut.cells[131]!=="Y" || dut.cells[132]!=="Z")
            $fatal(1,"132-column wrap failed");
        send(13);
        for(i=0;i<100;i=i+1)send("K");
        wide=0;tick;tick;
        if(dut.cx!==79 || !ready || dut.cells[131]!=="Y" || dut.cells[231]!=="K")
            $fatal(1,"Width change lost paper or left cursor off-screen");
        send("W");
        if(dut.cx!==0 || dut.cy!==2)$fatal(1,"80-column wrap after width change failed");
        $display("PASS: keyboard modifiers, rubout, bounded FIFO/overflow, 80/132-column wrapping and width switching, terminal scrolling and backpressure");
        $finish;
    end
endmodule
