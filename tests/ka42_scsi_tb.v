`timescale 1ns/1ps
// CPU-side SCSI register writes, no console ROM or disk image required.
module ka42_scsi_tb;
    reg clk=0,reset=1,valid=0,write=0;
    reg [31:0] address,wdata;
    reg [1:0] size;
    wire ready,buffer_wait,read_request;
    wire [31:0] rdata,sector;
    wire [8:0] byte_offset;
    reg media_ready=0;
    wire [7:0] media_data = sector[7:0] ^ byte_offset[7:0];
    ka42a_io board(.clk(clk),.reset(reset),.valid(valid),.write(write),
        .address(address),.wdata(wdata),.size(size),.ready(ready),.rdata(rdata),
        .irq_ack(1'b0),.dma_ready(1'b0),.dma_rdata(16'b0),
        .rx_valid(1'b0),.rx_channel(2'b0),.rx_data(8'b0),
        .storage_present(1'b1),.storage_data(16'h1234),.buffer_wait(buffer_wait),
        .sectors(32'd16),.read_request(read_request),.sector(sector),
        .byte_offset(byte_offset),.media_data(media_data),.media_ready(media_ready));
    localparam S=32'h200c0080, B=32'h202d0000;
    task tick;
        begin #2 clk=1; #2 clk=0; end
    endtask
    task put(input [31:0] addr, value);
        begin
            valid=1; write=1; address=addr; wdata=value; size=2;
            #1;
            if (!ready) $fatal(1,"unmapped write %h",addr);
            tick(); valid=0; write=0;
        end
    endtask
    task check(input [31:0] addr, value,mask);
        begin
            valid=1; write=0; address=addr; size=2;
            #1;
            if (buffer_wait) tick();
            if (!ready || (rdata & mask) !== value)
                $fatal(1,"read %h got %h expected %h with mask %h",addr,rdata,value,mask);
            tick(); valid=0;
        end
    endtask
    task transfer(input [2:0] phase,input [16:0] base,input integer len);
        begin
            put(S+12,phase);
            put(S+8,'h02);
            put(S+4,!phase[0]);
            put(S+68,phase[0]);
            put(S+32,base);
            put(S+64,-len);
            put(S+(phase[0] ? 28 : 20),0);
        end
    endtask
    task done;
        begin
            check(S+20,'h90,'h90);
            check(S+64,0,'h1ffff);
            check(S+28,0,'hff);
            put(S+8,0);
        end
    endtask
    integer i;
    initial begin
        tick();reset=0;
        // Probe of the unused ST506 slot must not reach SCSI A.
        put('h200c0004,0);
        check('h200c0004,'hffffffff,'1);
        valid=1; write=1; address='h200a000d; size=0; wdata=0;
        #1;
        if (!ready || board.tx_valid) $fatal(1,"DZ break control");
        tick(); write=0;
        #1;
        if (!ready || rdata!==0) $fatal(1,"DZ modem status");
        tick(); valid=0;
        check('h20100000,'hffff1234,'1);
        check('h20140000,'hffffffff,'1);
        put(B+3,'h67452301);
        check(B+3,'h67452301,'1);
        put('h200c00e0,0);
        check('h200d4003,'h67452301,'1);
        put('h200c01e0,1);
        check('h200c00e0,1,'1);
        put(B,'h03000008); // READ(6) block 3, length 1
        put(B+4,1);
        put(S,'h40); put(S+8,1);
        check(S+4,'h40,'h60);
        put(S,'h41); put(S+4,5); put(S+8,0);
        check(S+16,'h40,'h40);
        put(S+4,0);
        check(S+16,'h68,'h7c);
        transfer(2,0,6);
        repeat(12) tick();
        done();
        if (!read_request || sector!==3) $fatal(1,"disk command");
        transfer(1,'h100,512);
        repeat(4) tick();
        check(S+64,'h1fe00,'h1ffff);
        media_ready=1;
        for(i=0;i<512;i=i+1) begin
            if (byte_offset!==i[8:0] || sector!==3) $fatal(1,"read position");
            tick();
        end
        done();
        check(B+'h100,'h00010203,'1);
        check(B+'h2fc,'hfcfdfeff,'1);
        check(S+16,'h6c,'h7c);
        check(S,0,'hff);
        put(S+4,'h10); put(S+4,0);
        check(S+16,'h7c,'h7c);
        put(S+4,'h10); put(S+4,0);
        check(S+16,0,'h60);
        // NetBSD selects with ID 7. A selection for ID 1 is ignored.
        put(S,'h82); put(S+4,5); tick(); check(S+16,0,'h40);
        put(S+4,0);
        put(S,'h81); put(S+4,7); tick(); check(S+16,'h40,'h40);
        put(S+4,0); check(S+16,'h78,'h7c);
        $display("PASS KA42 SCSI selection, DMA command, stalled READ(6), status and message");
        $finish;
    end
endmodule
