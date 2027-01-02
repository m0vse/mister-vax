`timescale 1ns/1ps
module ka42_spx_board_tb;
    bit clk,valid,write;
    bit reset=1;
    bit [31:0] address,wdata;
    bit [1:0] size;
    bit [10:0] x,y;
    wire [23:0] rgb;
    wire [31:0] q;
    wire ready;
    wire [2:0] source;
    wire [4:0] level;
    localparam FB=32'h38000000,REG=32'h39302000,DAC=32'h39b10000;
    ka42a_io #(.SPX(1)) board(.memory_code(3'd3),.serial_valid(1'b0),.serial_data(8'd0),
        .mouse(25'b0),.raster_active(1'b0),.frame_toggle(1'b0),
        .clk(clk),.reset(reset),.valid(valid),.write(write),.address(address),
        .wdata(wdata),.size(size),.ready(ready),.rdata(q),
        .elapsed_us(1'b0),.irq_ack(1'b0),.irq_source(source),.irq_level(level),.storage_present(1'b1),.storage_data(16'h0202),
        .rtc_load(1'b0),.nv_load(1'b0),.rx_valid(1'b0),.link_up(1'b0),
        .in_valid(1'b0),.out_ready(1'b0),.dma_ready(1'b0),
        .spx_x(x),.spx_y(y),.spx_rgb(rgb));
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task bus(input bit wr,input [31:0] a,d,input [1:0] width);
        begin
            address=a; wdata=wr ? d : 0; valid=1; write=wr; size=width; #1;
            if(ready!==1 || (!wr && q!==d)) $fatal(1,"SPX %h expected %h got %h ready %b",a,d,q,ready);
            tick(); valid=0; write=0;
        end
    endtask
    task scan(input [15:0] bank,input [31:0] value);
        begin
            bus(1,'h39b00040,{16'h0100,bank},2);
            bus(1,'h39b00040,value,2);
        end
    endtask
    task fifo3(input [31:0] target,value);
        begin
            bus(1,'h39b000a0,target,2);
            bus(1,'h39b000a0,value,2);
        end
    endtask
    task select_dac(input [11:0] regno);
        begin
            bus(1,DAC,regno & 255,0);
            bus(1,DAC+'h4000,regno>>8,0);
        end
    endtask
    task rgb_at(input integer col,row,input [23:0] expected);
        begin
            x=col; y=row; #1;
            if(rgb!==expected) $fatal(1,"pixel %d,%d expected %h got %h",col,row,expected,rgb);
        end
    endtask
    initial begin
        tick(); reset=0; tick();
        bus(0,'h20140000,'hffff0202,2);
        bus(0,'h20140001,2,0);
        bus(0,'h39bc0000,'hc0000202,2);
        bus(0,'h39bc0002,0,0);
        bus(0,'h39bc0002,'hc000,1);
        bus(0,'h39bc0003,'hc0,0);
        address='h3c000006; size=1; valid=1; #1;
        if(ready) $fatal(1,"GPX selected with SPX");
        valid=0;
        bus(1,'h39302200,'h11223344,2);
        bus(1,'h39382302,'haa,0);
        bus(0,'h39382200,'h11aa3344,2);
        bus(0,'h39382000,'hff00ffff,2);
        bus(1,'h39386000,'h55555555,2);
        bus(1,'h3938613c,'haaaaaaaa,2);
        bus(0,'h39386000,'h55555555,2);
        bus(0,'h3938613c,'haaaaaaaa,2);
        bus(1,'h3938a000,'hff00,2);
        bus(0,'h3938a000,'hffff00ff,2);
        bus(1,FB,'h04030201,2); bus(1,FB+1,7,0);
        bus(1,FB+2,'h0908,1); bus(0,FB,'h09080701,2);
        bus(1,'h3930316c,'h0e0c0000,2);
        bus(1,'h39303174,'h00ff00ff,2); bus(0,FB,'h00080001,2);
        bus(1,'h39303174,'hffffffff,2);
        bus(1,FB+'h27fffc,'h55aa5aa5,2); bus(0,FB+'h27fffc,'h55aa5aa5,2);
        for(integer i=0;i<4;i++) bus(1,'h39b2003c+i*32768,i+5,2);
        for(integer i=0;i<4;i++) bus(0,'h39b2003c+i*32768,i+5,2);
        // The firmware tests the four thresholds, then resets the queues.
        for(integer i=0;i<4;i++) bus(1,'h39b00050+i*32,4<<i,2);
        for(integer i=0;i<4;i++) bus(0,'h39b00050+i*32,4<<i,2);
        bus(1,'h39b00050,'h2000,2); bus(0,'h39b00050,'h2000,2);
        bus(1,'h39b00040,'h12345678,2);
        bus(0,'h39b0004c,16380,2); bus(0,'h39b20000,'h12345678,2);
        bus(0,'h39b00040,'h12345678,2); bus(0,'h39b0004c,16384,2);
        bus(1,'h39b0000c,1,2); bus(0,'h39b00050,0,2); bus(0,'h39b00070,8,2);
        // Indirect writes queue destination then data. Enable queue
        // zero to deliver a semaphore write to another channel.
        address='h39200074; valid=1; write=1; size=2; wdata='h11223344;
        tick(); tick(); valid=0; write=0;
        bus(0,'h39b20000,'h1200074,2); bus(0,'h39b20004,'h11223344,2);
        bus(0,'h39b00044,8,2);
        bus(1,'h39b00004,1,2);
        repeat(10) tick();
        bus(0,'h39b00048,8,2);
        bus(0,'h39b00074,'h11223344,2);
        bus(1,'h39b00004,2,2);
        bus(1,'h39b0000c,'h1f,2);
        // The alternate scan port must enqueue an intact pair on
        // each channel, including the trigger bit in the address.
        for(integer i=0;i<4;i++) begin
            address='h391001fc+(i<<22); valid=1; write=1; size=2; wdata='h23c0;
            tick(); valid=0; write=0;
            repeat(i+1) tick();
            valid=1; write=1; #1;
            if(!ready) $fatal(1,"SPX replayed address after a stalled store");
            tick(); valid=0; write=0;
            bus(0,'h39b20000+i*32768,'h11001fc+(i<<22),2);
            bus(0,'h39b20004+i*32768,'h23c0,2);
            bus(0,'h39b0004c+i*32,16376,2);
        end
        bus(1,'h39b00004,9,2);
        repeat(12) tick();
        bus(0,'h39b0004c,16384,2);
        bus(0,'h393021fc,'h23c0,2);
        bus(1,'h39b00004,2,2);
        bus(1,'h39b0000c,'h1f,2);
        // Publish a direct RAM pair across the circular boundary.
        bus(1,'h39b00044,16380,2); bus(1,'h39b00048,16380,2);
        bus(1,'h39b23ffc,'h1200074,2); bus(1,'h39b20000,'h55aa9966,2);
        bus(1,'h39b00004,9,2); bus(1,'h39b00044,4,2);
        bus(0,'h39b0004c,16376,2); repeat(10) tick();
        bus(0,'h39b0004c,16384,2); bus(0,'h39b00074,'h55aa9966,2);
        // The server publishes a queued reset after its last upload.
        // It polls both pointers for zero before submitting more work.
        bus(1,'h39b20004,'h0120000c,2); bus(1,'h39b20008,15,2);
        bus(1,'h39b00044,12,2); repeat(12) tick();
        bus(0,'h39b00044,0,2); bus(0,'h39b00048,0,2);
        bus(0,'h39b0004c,16384,2); bus(0,'h39b00074,0,2);
        bus(1,'h39b00004,2,2); bus(1,'h39b0000c,'h1f,2);
        // A packed upload followed by download through another queue.
        bus(1,'h39b00040,'h1234abcd,2); bus(1,'h39b00040,'hcdef9876,2);
        bus(1,'h397021d0,0,2); bus(1,'h397021d8,'h70000,2);
        bus(1,'h397021e0,'h3f000800,2); bus(1,'h397021fc,'h23a2,2);
        bus(1,'h39b00004,'h00800009,2); bus(1,'h39b00004,'h40000000,2);
        repeat(12) tick();
        bus(0,FB+'h800,'h1234abcd,2); bus(0,FB+'h804,'hcdef9876,2);
        bus(1,'h397021e4,'h3f000800,2); bus(1,'h397021fc,'h239c,2);
        bus(1,'h39b00004,'h050000a0,2); bus(1,'h39b00004,'h80000000,2);
        repeat(12) tick();
        bus(0,'h39b00060,'h1234abcd,2); bus(0,'h39b00060,'hcdef9876,2);
        bus(1,'h39b00004,'h42,2); bus(1,'h39b0000c,'h1f,2);
        // VMS DDX reads a 32 x 14 rectangle through FIFO 1. The
        // previous 21D8 endpoint is still 7 and must not size this read.
        bus(1,'h39b00004,'he90000,2);
        bus(1,FB+'h17c7e0,'h44332211,2);
        fifo3('h10011ec,'h84874208);
        fifo3('h10013e8,16);
        fifo3('h100e7b8,'h3d17c7e0);
        fifo3('h100e330,0);
        fifo3('h100e300,'h000d001f);
        fifo3('h11001fc,'h214d);
        fifo3('h1200004,'ha0);
        fifo3('h1200004,'h05000000);
        fifo3('h1200004,'h80000000);
        fifo3('h12000b4,'hfeedbeef);
        repeat(320) tick();
        bus(0,'h39b00064,448,2);
        bus(0,'h39b00060,'h44332211,2);
        bus(0,'h39b0006c,16384-444,2);
        bus(1,'h39b00068,448,2);
        bus(0,'h39b0006c,16384,2);
        bus(0,'h39b000b4,'hfeedbeef,2);
        bus(1,'h39b00004,'h42,2); bus(1,'h39b0000c,'h1f,2);
        // SYSBOOT interleaves command pairs and packed glyph rows on
        // FIFO 3. All ones in the payload must never become an address.
        bus(1,'h39b00004,'he90000,2);
        fifo3('h10021e0,'h3c000900);
        fifo3('h10023e8,8);
        fifo3('h10023d0,0); fifo3('h10023d8,'h30000);
        fifo3('h10023d4,0); fifo3('h10023dc,'h20000);
        fifo3('h11001fc,'h23a2);
        fifo3('h1200004,'h40000000);
        repeat(60) tick();
        bus(1,'h39b000a0,'hffffffff,2);
        repeat(9) tick();
        fifo3('hff00ff00,'h00ff00ff);
        fifo3('h12000b4,'h76543210);
        repeat(28) tick();
        bus(0,'h39b000ac,16384,2);
        bus(0,'h39b000b4,'h76543210,2);
        bus(0,FB+'h900,'hffffffff,2);
        bus(0,FB+'h908,'hff00ff00,2);
        bus(0,FB+'h910,'h00ff00ff,2);
        bus(1,'h39b00004,'h20000,2); bus(1,'h39b0000c,'h1f,2);
        // GEBDRIVER uses the direct parameter window on shutdown.
        bus(1,'h3930e7b0,'h11223344,2); bus(1,'h3930e7b1,'ha5,0);
        bus(1,'h3930d7b0,42,2); bus(1,'h3930e3b0,31,2);
        bus(0,'h3930e7b0,'h1122a544,2);
        // DECwindows publishes 14 bitmap rows and a reset in 64 bytes.
        for(integer i=0;i<112;i++) bus(1,FB+'h17cbf0+4*i,'h85858585,2);
        bus(1,'h39b00004,'h800009,2);
        bus(1,'h39b00040,'h10021ec,2); bus(1,'h39b00040,'h040a4248,2);
        bus(1,'h39b00040,'h10021f0,2); bus(1,'h39b00040,'h20202020,2);
        bus(1,'h39b00040,'h100e7b8,2); bus(1,'h39b00040,'h3d17cbf0,2);
        bus(1,'h39b00040,'h10023e8,2); bus(1,'h39b00040,32,2);
        bus(1,'h39b00040,'h10023d8,2); bus(1,'h39b00040,31<<16,2);
        bus(1,'h39b00040,'h10023dc,2); bus(1,'h39b00040,13<<16,2);
        bus(1,'h39b00040,'h11001fc,2); bus(1,'h39b00040,'h239c,2);
        bus(1,'h39b00040,'h1200004,2); bus(1,'h39b00040,'h40000000,2);
        repeat(80) tick();
        bus(0,'h3930e7b8,'h3d17cbf0,2);
        bus(1,'h39b0000c,3,2);
        for(integer i=0;i<14;i++) bus(1,'h39b20000+4*i,32'h80000001>>i,2);
        bus(1,'h39b20038,'h120000c,2); bus(1,'h39b2003c,15,2);
        bus(1,'h39b00044,64,2);
        repeat(120) begin repeat(4) tick(); bus(0,'h3930d7b0,42,2); end
        bus(0,'h39b00048,0,2); bus(0,'h39b00044,0,2);
        for(integer i=0;i<14;i++)
            for(integer j=0;j<32;j++)
                bus(0,FB+'h17cbf0+i*32+j,(((32'h80000001>>i)>>j)&1)!=0 ? 'ha5 : 'h85,0);
        // A full-plane 239C upload from DECwindows sends 100 bytes.
        // Publish 64, reset queue pointers, then publish 36 plus reset.
        bus(1,'h39b00040,'h10021ec,2); bus(1,'h39b00040,'h848b4208,2);
        bus(1,'h39b00040,'h10021f0,2); bus(1,'h39b00040,'hffffffff,2);
        bus(1,'h39b00040,'h100e7b8,2); bus(1,'h39b00040,'h3f1432f0,2);
        bus(1,'h39b00040,'h10023e8,2); bus(1,'h39b00040,100,2);
        bus(1,'h39b00040,'h10023d8,2); bus(1,'h39b00040,99<<16,2);
        bus(1,'h39b00040,'h10023dc,2); bus(1,'h39b00040,0,2);
        bus(1,'h39b00040,'h11001fc,2); bus(1,'h39b00040,'h239c,2);
        bus(1,'h39b00040,'h1200004,2); bus(1,'h39b00040,'h40000000,2);
        repeat(80) tick();
        for(integer i=0;i<16;i++) bus(1,'h39b20040+4*i,'h300005+i,2);
        bus(1,'h39b00044,128,2);
        repeat(120) tick();
        bus(0,'h39b00048,128,2);
        bus(1,'h39b0000c,3,2);
        for(integer i=0;i<9;i++) bus(1,'h39b20000+4*i,'h300015+i,2);
        bus(1,'h39b20024,'h120000c,2); bus(1,'h39b20028,15,2);
        bus(1,'h39b00044,44,2);
        repeat(100) tick();
        bus(0,'h39b00048,0,2); bus(0,'h39b00044,0,2);
        for(integer i=0;i<25;i++) bus(0,FB+'h1432f0+4*i,'h300005+i,2);
        // A single plane can still take byte pixels. The reset is
        // after 32 bytes of data, not after the first four bytes.
        for(integer i=0;i<8;i++) bus(1,FB+'h140000+4*i,'haaaaaaaa,2);
        bus(1,'h39b00040,'h10021ec,2); bus(1,'h39b00040,'h848b4208,2);
        bus(1,'h39b00040,'h10023e8,2); bus(1,'h39b00040,1280,2);
        bus(1,'h39b00040,'h10021f0,2); bus(1,'h39b00040,'h01010101,2);
        bus(1,'h39b00040,'h100e7b8,2); bus(1,'h39b00040,'h3f140000,2);
        bus(1,'h39b00040,'h10023d8,2); bus(1,'h39b00040,31<<16,2);
        bus(1,'h39b00040,'h10023dc,2); bus(1,'h39b00040,0,2);
        bus(1,'h39b00040,'h11001fc,2); bus(1,'h39b00040,'h239c,2);
        bus(1,'h39b00040,'h1200004,2); bus(1,'h39b00040,'h40000000,2);
        repeat(80) tick();
        bus(1,'h39b0000c,3,2);
        for(integer i=0;i<8;i++) bus(1,'h39b20000+4*i,'hff00ff00+i,2);
        bus(1,'h39b20020,'h120000c,2); bus(1,'h39b20024,15,2);
        bus(1,'h39b00044,40,2);
        repeat(120) tick();
        bus(0,'h39b00048,0,2); bus(0,'h39b00044,0,2);
        for(integer i=0;i<8;i++) bus(0,FB+'h140000+4*i,'habaaabaa+(i&1),2);
        bus(1,'h39b00004,2,2);
        // SPX111 trace. Publish ten setup pairs and 128 raw bytes
        // through PUT while the queue is disabled. The first word
        // must be a pixel, even if the preceding command used bitmaps.
        bus(1,'h39b0000c,1,2);
        bus(1,'h39b00040,'h10011ec,2); bus(1,'h39b00040,'h848b4208,2);
        bus(1,'h39b00040,'h100227c,2); bus(1,'h39b00040,'ha010e010,2);
        bus(1,'h39b00040,'h10013e8,2); bus(1,'h39b00040,32,2);
        bus(1,'h39b00040,'h10021f0,2); bus(1,'h39b00040,'hffffffff,2);
        bus(1,'h39b00040,'h100e7b8,2); bus(1,'h39b00040,'h3f147e40,2);
        bus(1,'h39b00040,'h1002208,2); bus(1,'h39b00040,0,2);
        bus(1,'h39b00040,'h100e330,2); bus(1,'h39b00040,0,2);
        bus(1,'h39b00040,'h100e300,2); bus(1,'h39b00040,'h0003001f,2);
        bus(1,'h39b00040,'h11001fc,2); bus(1,'h39b00040,'h239c,2);
        bus(1,'h39b00040,'h1200004,2); bus(1,'h39b00040,'h40000000,2);
        for(integer i=0;i<32;i++) bus(1,'h39b20050+4*i,'h12345600+i,2);
        bus(1,'h39b00044,208,2); bus(1,'h39b00004,1,2);
        repeat(320) tick();
        bus(0,'h39b00048,208,2); bus(0,'h39b0004c,16384,2);
        for(integer i=0;i<32;i++) bus(0,FB+'h147e40+4*i,'h12345600+i,2);
        bus(1,'h39b00004,2,2);
        select_dac('h200); bus(0,DAC+'h8000,'h4a,0);
        bus(1,'h39b00014,'hffffffff,2); bus(0,'h39b00014,'h00ffff1f,2);
        bus(1,'h39b00014,0,2);
        bus(1,'h3930316c,'h0c0c0000,2);
        bus(0,'h3930316c,'h0c0c0000,2);
        bus(1,'h3930316e,'h8f,0);
        bus(0,'h3930316c,'h0c8f0000,2); bus(0,'h3930316e,'h8f,0);
        bus(1,'h39303170,'h01010101,2); bus(1,'h39303174,'h01010101,2);
        bus(1,'h39303172,'habcd,1); bus(0,'h39303170,'habcd0101,2);
        bus(1,'h39303175,'h55,0); bus(0,'h39303174,'h5501,1);
        bus(1,'h3930316e,'h0c0c,1); bus(0,'h3930316c,'h0c0c0000,2);
        bus(1,'h39303170,'hffffffff,2); bus(1,'h39303174,'hffffffff,2);
        // Scan program load and timing setup use different widths.
        bus(1,'h3930212c,'h03c00006,2); bus(1,'h393023f8,'h48000000,2);
        bus(1,'h393021fc,'h23c0,2);
        bus(1,'h39b0011c,'h03d0,1); bus(1,'h39302118,'h48000000,2);
        bus(1,'h39302200,0,2); bus(1,'h39302000,'hff0000,2);
        bus(1,'h39302190,'h08000667,2); bus(1,'h39302090,'hff0000,2);
        bus(1,'h39302208,1,2);
        bus(0,'h39302101,2,0);
        bus(0,'h39302103,0,0);
        select_dac('h206); bus(1,DAC+'h8000,'ha5,0);
        select_dac('h206); bus(0,DAC+'h8000,'ha5,0);
        select_dac('h20b); bus(1,DAC+'h8000,1,0);
        select_dac('h20b); bus(0,DAC+'h8000,1,0);
        select_dac('h20c);
        for(integer k=1;k<=3;k++) bus(1,DAC+'h8000,k,0);
        select_dac('h20c);
        for(integer k=1;k<=3;k++) bus(0,DAC+'h8000,k,0);
        select_dac('h100);
        for(integer k=1;k<=6;k++) bus(1,DAC+'h8000,k,0);
        select_dac('h100);
        for(integer k=1;k<=6;k++) bus(0,DAC+'h8000,k,0);
        select_dac(1);
        for(integer i=1;i<=6;i++) bus(1,DAC+'hc000,i,0);
        bus(0,DAC,3,0);
        select_dac(1);
        for(integer k=0;k<6;k++) bus(0,DAC+'hc000+4*k,k+1,2);
        select_dac(1);
        for(integer i=1;i<=6;i++) bus(0,DAC+'hc000,i,0);
        rgb_at(0,0,'h010203);
        // The VMS graphics driver disables delivery and verifies that
        // acknowledging all interrupt sources leaves no pending bits.
        bus(1,'h39b00014,0,2);
        bus(1,'h39b00018,'h00ffff1f,2);
        repeat(12) tick();
        bus(0,'h39b00018,0,2);
        // CSR bit tests in GEBDRIVER use nonzero byte addresses.
        bus(1,'h39b00007,6,0);
        bus(0,'h39b00001,2,0);
        bus(1,'h39b00006,9,0); bus(0,'h39b00002,'h28,0);
        bus(0,'h39b00001,'h2802,2);
        bus(1,'h39b00006,2,0);
        bus(1,'h39b00010,'h12345678,2); bus(1,'h39b00011,'haa,0);
        bus(0,'h39b00010,'h1234aa78,2); bus(0,'h39b00012,'h1234,1);
        bus(1,'h39b00016,'h55,0); bus(0,'h39b00014,'h550000,2);
        bus(0,'h39b000ad,'h40,0); bus(0,'h39b000ac,16384,2);
        // SPGFX enables idle sources and masks them in its handler.
        bus(1,'h39b00014,'hffff1f,2); bus(0,'h39b00018,3,2);
        bus(1,'h39b00014,'hffff1c,2); bus(1,'h39b00018,3,2);
        bus(0,'h39b00018,0,2);
        bus(1,'h39b00014,'h888810,2);
        // Two pixels at the lower right. CPU VRAM cycles hold the accelerator.
        bus(1,REG+'h1d0,1278<<16,2); bus(1,REG+'h1d4,1023<<16,2);
        bus(1,REG+'h1d8,1280<<16,2); bus(1,REG+'h1dc,1024<<16,2);
        bus(1,REG+'h1e0,1280*1024-2,2); bus(1,REG+'h260,2,2);
        bus(1,REG+'h1fc,'h2019,2);
        repeat(3) bus(0,FB,'h09080701,2);
        bus(0,'h39b00018,0,2); tick(); bus(0,'h39b00018,2,2);
        bus(1,'h39b00018,2,2); bus(0,'h39b00018,0,2);
        rgb_at(1279,1023,'h040506); rgb_at(1280,1023,0);
        // Position one cursor pixel at the origin.
        select_dac('h183);
        for(integer i=7;i<=9;i++) bus(1,DAC+'h8000,i,0);
        select_dac('h400); bus(1,DAC+'h8000,'hc0,0);
        select_dac('h300); bus(1,DAC+'h8000,'hc1,0);
        bus(1,DAC+'h8000,39,0); bus(1,DAC+'h8000,1,0);
        bus(1,DAC+'h8000,31,0); bus(1,DAC+'h8000,0,0);
        rgb_at(0,0,'h070809);
        select_dac('h300); bus(1,DAC+'h8000,1,0);
        rgb_at(0,0,'h010203);
        // Ignore the leading edge, then verify that end-of-frame
        // raises vector 244 alone. A scan probe must still raise 248.
        bus(1,'h2008000c,'h0c,0);
        repeat(148000) tick();
        bus(1,'h2008000f,'h0c,0);
        repeat(5000) tick();
        if(source!==3 || level!==20) $fatal(1,"SPX missing TBC IRQ");
        bus(1,'h2008000f,8,0); tick();
        if(level!==0) $fatal(1,"SPX refresh signalled a scan fault");
        bus(0,'h39302180,0,2); tick();
        if(source!==2 || level!==20) $fatal(1,"SPX missing scan IRQ");
        // DECwindows uses a relative endpoint, then a clipped extent.
        // Keep the FIFO active across back-to-back drawing operations.
        bus(1,FB+'h10010,0,2); bus(1,FB+'h10014,0,2);
        bus(1,FB+'h10020,0,2); bus(1,FB+'h10024,0,2);
        bus(1,'h39b00004,9,2);
        scan('h21f0,'hffffffff); scan('h2270,3);
        scan('h23e8,16); scan('h2208,'h00010001);
        scan('h23c0,'h00010002); scan('h23c4,'h00030007);
        scan('he7b8,'h3f010000); scan('h1260,'h55);
        scan('h11fc,'h608f); scan('hd330,0); scan('he310,'h00020008);
        scan('h1260,'h33); scan('hd330,'h00010002); scan('he324,'h00010002);
        repeat(100) tick();
        bus(0,FB+'h10010,'h55550000,2); bus(0,FB+'h10014,'h00555555,2);
        bus(0,FB+'h10020,'h33550000,2); bus(0,FB+'h10024,'h00555533,2);
        // Two consecutive glyphs, transparent zero bits, different offsets.
        bus(1,FB+'h11010,1,2); bus(1,FB+'h11020,2,2);
        scan('he7b8,'h3f010002); scan('hd7c0,'h3f011000);
        scan('h23d8,'h20000); scan('h23d4,'h10000); scan('h23d0,'h20000);
        scan('h11fc,'h21b0); scan('hce70,'h20001); scan('hce70,'h20002);
        repeat(100) tick();
        bus(0,FB+'h10010,'h55330000,2); bus(0,FB+'h10014,'h00553355,2);
        // Source plane seven with foreground and opaque background.
        bus(1,FB+'h11000,'h00800080,2);
        scan('hd7b8,'h3f010000); scan('hd7c0,'h3f011000);
        scan('h1268,0); scan('h2264,'h44); scan('h23e8,'h00100010);
        scan('h11fc,'h6010); scan('he330,1); scan('he324,'h10004);
        repeat(100) tick();
        bus(0,FB+'h10010,'h44330000,2); bus(0,FB+'h10014,'h00554433,2);
        // The cursor font starts above the offscreen pixmap. Row 13
        // must land at the base, without touching the unsigned alias.
        bus(1,FB+'h17c7e0,0,2); bus(1,FB+'h37c7e0,'h44332211,2);
        bus(1,FB+'h11034,5,2);
        scan('h23c0,0); scan('h23c4,'h100020);
        scan('h23e8,'h200020); scan('he7b8,'h3f17c7e0);
        scan('h23d8,0); scan('h23d4,'hfff30000); scan('h23d0,'h10000);
        scan('h11fc,'h21b0); scan('hce70,'h40000);
        repeat(240) tick();
        bus(0,FB+'h17c7e0,'h00330033,2); bus(0,FB+'h37c7e0,'h44332211,2);
        // Resume a run after a flush, with a one-pixel adjustment
        // and a D7B8 scratch write in between the glyphs.
        bus(1,FB+'h10000,0,2);
        scan('he7b8,'h3f010000); scan('h23d4,0);
        scan('h11fc,'h21b0); scan('hce70,'h20001);
        scan('hd7b8,0); scan('h11fc,'h3c7);
        scan('hceb0,'hffffffff); scan('hce70,'h20002);
        scan('h21fc,'h3b7); scan('hceb0,0); scan('hce70,'h10001);
        repeat(140) tick();
        bus(0,FB+'h10000,'h33330033,2);
        // Two disjoint strips, one empty intersection, then sentinel.
        bus(1,FB+'h12000,0,2); bus(1,FB+'h12004,'h10001,2);
        bus(1,FB+'h12010,8,2); bus(1,FB+'h12014,'h10009,2);
        bus(1,FB+'h12020,3,2); bus(1,FB+'h12024,'h10007,2);
        bus(1,FB+'h12030,'h7fff7fff,2); bus(1,FB+'h12034,'h7fff7fff,2);
        bus(1,FB+'h10000,0,2); bus(1,FB+'h10004,0,2);
        scan('he7b8,'h3f010000); scan('h2208,0); scan('h400c,'hbf004800); scan('h11fc,'h608f);
        scan('hd7a4,'h50); scan('hd330,0); scan('he324,'h10004);
        repeat(160) tick();
        bus(0,FB+'h10000,'h33000033,2); bus(0,FB+'h10004,0,2);
        // A reverse tile copy starts just outside the lower right.
        bus(1,FB+'h11000,'h12345678,2); bus(1,FB+'h11004,'h89abcdef,2);
        scan('h1268,'h20220011); scan('h11fc,'h6010); scan('h11ec,'h848b4643);
        scan('h23e8,'h40020); scan('hd7c0,'h3f01100c);
        scan('he330,'h20004); scan('he310,0);
        repeat(100) tick();
        bus(0,FB+'h10000,'h12345678,2); bus(0,FB+'h10020,'h89abcdef,2);
        // Scrollbar outline with two diagonal segments.
        scan('h11fc,'h639c); scan('hd7a4,'h3b3); scan('hd300,0);
        scan('hd308,'h20002); scan('hd308,4);
        repeat(100) tick();
        bus(0,FB+'h10000,'h12345633,2); bus(0,FB+'h10020,'h33ab33ef,2);
        // Dragging an outline twice must restore the original plane.
        scan('h2270,'h601023dc); scan('h21f0,'h01010101);
        scan('hd330,3); scan('he310,0);
        repeat(50) tick(); bus(0,FB+'h10000,'h13355733,2);
        scan('hd330,3); scan('he310,0);
        repeat(50) tick(); bus(0,FB+'h10000,'h12345633,2);
        // Upward overlapping move with forward X, exclusive endpoints.
        scan('h2270,'h272003); scan('h21f0,'hffffffff);
        scan('h11fc,'h6010); scan('h11ec,'h848b4640);
        scan('h23e8,'h200020); scan('hd7c0,'h3f010020);
        scan('he330,0); scan('he310,'h10004);
        repeat(90) tick(); bus(0,FB+'h10000,'h33ab33ef,2);
        // Repaint only the two disjoint strips of one glyph.
        bus(1,FB+'h11000,15,2); bus(1,FB+'h10000,0,2);
        scan('h2274,'h5f21cb); scan('h23d8,0); scan('he7b8,'h3f010000);
        scan('hd7c0,'h3f011000); scan('h11fc,'h21b0);
        scan('hce70,'h40000);
        repeat(140) tick(); bus(0,FB+'h10000,'h33000033,2);
        // Wrapping a desktop pattern at column 16 with a phase of 14.
        bus(1,FB+'h1300c,'h22110000,2); bus(1,FB+'h13000,'h4433,2);
        scan('he7c0,'h3f013000); scan('h21fc,'h2147);
        scan('h1270,'h272130); scan('h21fc,'h639c); scan('he7a4,'h3b2);
        scan('hd330,0); scan('h2268,14); scan('h226c,0); scan('he310,'h10004);
        repeat(400) tick(); bus(0,FB+'h10000,'h44332211,2);
        bus(1,'h39b00004,2,2);
        // Wait for an empty FIFO, then acknowledge the threshold.
        bus(1,'h39b00014,0,2);
        bus(1,'h39b00018,'hffff1f,2);
        bus(1,'h39b00050,16384,2);
        bus(1,'h39b00004,9,2);
        bus(1,'h39b00014,'h100,2);
        tick(); bus(0,'h39b00019,1,0);
        bus(1,'h39b00018,'h100,2);
        repeat(4) tick(); bus(0,'h39b00019,0,0);
        scan('h1260,1);
        bus(0,'h39b00019,0,0);
        repeat(12) tick(); bus(0,'h39b00019,1,0);
        // Queued palette changes reach the same RAM as CPU accesses.
        scan('h0234,'h3f140050); scan('h0238,'h07563412); scan('h21fc,'h239c);
        scan('h0238,'h07efcdab); scan('h21fc,'h239c);
        scan('h0234,'h3f140058); scan('h21fc,'h239c);
        scan('h0234,'h3f142ff0); scan('h0238,'h07332211); scan('h21fc,'h239c);
        repeat(120) tick();
        select_dac(1);
        bus(0,DAC+'hc000,'h12,0); bus(0,DAC+'hc000,'h34,0); bus(0,DAC+'hc000,'h56,0);
        bus(0,DAC+'hc000,'hab,0); bus(0,DAC+'hc000,'hcd,0); bus(0,DAC+'hc000,'hef,0);
        select_dac(255);
        bus(0,DAC+'hc000,'h11,0); bus(0,DAC+'hc000,'h22,0); bus(0,DAC+'hc000,'h33,0);
        $display("PASS SPX slot, framebuffer, direct FIFO, accelerator, Bt459 palette and cursor");
        $finish;
    end
endmodule
