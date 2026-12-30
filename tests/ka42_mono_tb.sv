`timescale 1ns/1ps
// CPU register transactions with one elapsed microsecond per clock.
module ka42_mono_tb;
    bit clk,reset=1,valid,write,irq_ack;
    bit [31:0] address,wdata;
    bit [1:0] size;
    wire ready,clock_tick;
    wire [31:0] rdata;
    wire [4:0] level;
    wire [2:0] source;
    localparam TIMER=32'h2008001e, MASK=32'h2008000c, PENDING=32'h2008000f;
    localparam CUR=32'h200f0000, CFG=32'h20020000;
    ka42a_io #(.EXTERNAL_TIME(1)) board(.memory_code(3'd3),.serial_valid(1'b0),.serial_data(8'd0),
        .mouse(25'b0),.raster_active(1'b0),.frame_toggle(1'b0),
        .clk(clk),.reset(reset),.valid(valid),.write(write),.address(address),
        .wdata(wdata),.size(size),.ready(ready),.rdata(rdata),
        .elapsed_us(1'b1),.clock_tick(clock_tick),.irq_ack(irq_ack),
        .irq_level(level),.irq_source(source),.storage_present(1'b0),
        .rtc_load(1'b0),.nv_load(1'b0),.rx_valid(1'b0),.link_up(1'b0),
        .in_valid(1'b0),.out_ready(1'b0),.dma_ready(1'b0));
    integer ticks=0;
    always @(posedge clk) if(clock_tick) ticks<=ticks+1;
    task tick;
        begin #1 clk=1; #1 clk=0; end
    endtask
    task put(input [31:0] a,d,input [1:0] width);
        begin
            valid=1; write=1; address=a; wdata=d; size=width;
            #1; if (!ready) $fatal(1,"write %h",a);
            tick(); valid=0; write=0;
        end
    endtask
    task expect_bits(input [31:0] a,mask,value,input [1:0] width);
        begin
            address=a; size=width; valid=1;
            #1; if (!ready || (rdata & mask)!==value)
                $fatal(1,"%h read %h expected %h mask %h",a,rdata,value,mask);
            valid=0;
        end
    endtask
    task frame;
        begin
            put(PENDING,8,0);
            repeat(16667) tick();
            expect_bits(PENDING,8,8,0);
        end
    endtask
    integer i;
    initial begin
        tick(); reset=0;
        put(TIMER,0,2);
        repeat(999) tick(); expect_bits(TIMER,'1,0,1);
        tick(); expect_bits(TIMER,'1,1,1);
        repeat(15666) tick();
        expect_bits(PENDING,8,8,0);
        if(ticks!=1) $fatal(1,"interval clock");
        put(PENDING,8,0); expect_bits(PENDING,8,0,0);
        put(TIMER,0,2); put(MASK,8,0);
        repeat(16665) tick();
        expect_bits(TIMER,'1,16,2);
        if (source!==3 || level!==20) $fatal(1,"EOF priority");
        irq_ack=1; tick(); irq_ack=0;
        expect_bits(PENDING,8,0,0);
        if (level!==0 || ticks!=3) $fatal(1,"EOF acknowledge");
        put(CUR+4,216,1); put(CUR+8,33,1);
        put(CUR,'hf000,1);
        for(i=0;i<32;i=i+1) put(CUR+60,i==31 ? 'h8000 : 0,1);
        put(CUR,'h4001,1); frame(); expect_bits(CFG,16,16,2);
        put(CUR,'h4004,1); frame(); expect_bits(CFG,16,0,2);
        // The test pin sticks until a command write. Clip the last column.
        put(CUR+4,1225,1); frame(); expect_bits(CFG,16,0,2);
        put(CUR,'h4004,1); expect_bits(CFG,16,16,2);
        frame(); expect_bits(CFG,16,16,2);
        put(CUR,'h4002,1); frame(); expect_bits(CFG,16,0,2);
        put(CUR,'hc002,1); frame(); expect_bits(CFG,16,16,2);
        // Both region outputs feed the same latch. An empty region is silent.
        put(CUR+12,216,1); put(CUR+16,220,1);
        put(CUR+20,33,1); put(CUR+24,34,1);
        put(CUR,'h4100,1); frame(); expect_bits(CFG,16,0,0);
        put(CUR,'h4400,1); frame(); expect_bits(CFG,16,16,0);
        put(CUR+44,1236,1); put(CUR+48,1240,1);
        put(CUR+52,896,1); put(CUR+56,897,1);
        frame(); expect_bits(CFG,16,0,0);
        put(CUR+44,1240,1); put(CUR,'h4400,1);
        frame(); expect_bits(CFG,16,16,0);
        $display("PASS KA42 millisecond counter, EOF, cursor planes, clipping and test latch");
        $finish;
    end
endmodule
