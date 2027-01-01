`timescale 1ns/1ps
// CPU-side SCSI register writes, no console ROM or disk image required.
module ka42_scsi_tb;
    reg clk=0,reset=1,valid=0,write=0;
    reg [31:0] address,wdata;
    reg [1:0] size;
    wire ready,buffer_wait,read_request;
    wire [31:0] rdata,sector;
    wire [8:0] byte_offset;
    reg media_ready=0, protected_disk=0;
    reg [31:0] secondary_sectors=0;
    wire secondary, write_request, write_strobe;
    wire [2:0] block_index,blocks_after;
    wire [7:0] write_data;
    reg [7:0] disk[0:8191];
    integer writes=0;
    reg second_ro=1;
    reg [7:0] disk1[0:511];
    always @(posedge clk) if (write_strobe) begin
        if ((secondary ? second_ro : protected_disk) || !write_request || !media_ready || sector>=16)
            $fatal(1,"invalid write");
        if (secondary && writes>=2560 &&
            (block_index!==sector-14 || blocks_after!==15-sector))
            $fatal(1,"wrong group position at %d:%d",sector,byte_offset);
        if (secondary) disk1[byte_offset]<=write_data;
        else disk[{sector[3:0],byte_offset}]<=write_data;
        writes<=writes+1;
    end
    wire [7:0] media_data = secondary ? disk1[byte_offset] : writes!=0 ? disk[{sector[3:0],byte_offset}] : sector[7:0] ^ byte_offset[7:0];
    reg [31:0] b_sectors=0;
    reg b_ro=1;
    wire b_strobe;
    wire [31:0] b_sector;
    wire [8:0] b_offset;
    wire [7:0] b_write_data;
    reg [7:0] disk_b[0:511];
    integer b_writes=0;
    always @(posedge clk) if (b_strobe) begin
        if (b_ro || b_sector!==15 || b_offset!==b_writes[8:0]) $fatal(1,"bad DKB0 write");
        disk_b[b_offset]<=b_write_data;
        b_writes<=b_writes+1;
    end
    ka42a_io board(.block_index(block_index),.blocks_after(blocks_after),.memory_code(3'd3),.serial_valid(1'b0),.serial_data(8'd0),
        .mouse(25'b0),.raster_active(1'b0),.frame_toggle(1'b0),.b_sectors(b_sectors),.b_protect(b_ro),.b_media_data(disk_b[b_offset]),
        .b_write_data(b_write_data),.b_strobe(b_strobe),.b_sector(b_sector),.b_offset(b_offset),
        .rtc_load(1'b0),.rtc_time(56'd0),.epoch_1970(1'b0),.nv_load(1'b0),.nv_index(8'd0),.nv_byte(8'd0),.nv_write(),.nv_slot(),.nv_value(),.mem_parity(),.ram_line(64'd0),
        .elapsed_us(1'b0),.link_up(1'b0),.in_valid(1'b0),.in_last(1'b0),.out_ready(1'b0),.in_data(8'd0),.clk(clk),.reset(reset),.valid(valid),.write(write),
        .address(address),.wdata(wdata),.size(size),.ready(ready),.rdata(rdata),
        .irq_ack(1'b0),.dma_ready(1'b0),.dma_rdata(16'b0),
        .rx_valid(1'b0),.rx_channel(2'b0),.rx_data(8'b0),
        .storage_present(1'b1),.storage_data(16'h1234),.buffer_wait(buffer_wait),
        .write_protect(protected_disk),.secondary_protect(second_ro),.secondary_sectors(secondary_sectors),
        .secondary(secondary),.write_request(write_request),.write_strobe(write_strobe),
        .write_data(write_data),.sectors(32'd16),.read_request(read_request),.sector(sector),
        .byte_offset(byte_offset),.media_data(media_data),.media_ready(media_ready));
    localparam A=32'h200c0080, SB=32'h200c0180, B=32'h202d0000;
    reg [31:0] S=A;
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
    task command(input [7:0] id, input integer len);
        begin
            put(S,id); put(S+4,5); tick(); check(S+16,'h40,'h40);
            put(S+4,0); transfer(2,0,len);
            repeat(2*len) tick();
            done();
        end
    endtask
    task finish_command(input [7:0] status);
        begin
            put(S+4,0);
            check(S+16,'h6c,'h7c);
            check(S,status,'hff);
            put(S+4,'h10); put(S+4,0);
            check(S+16,'h7c,'h7c);
            put(S+4,'h10); put(S+4,0);
            check(S+16,0,'h60);
        end
    endtask
    // The initiator may set ATN after putting both IDs on the bus.
    // Reproduce the VAX/VMS arbitration sequence, then use DMA for INQUIRY.
    task inquiry;
        begin
            put(S,'h40); put(S+8,1);
            put(S+8,'h21); put(S+4,'h0d); put(S+8,'h20);
            put(S,'h41); tick();
            if (board.busy0 || board.req) $fatal(1,"target accepted IDs during arbitration");
            put(S+4,'h0f); tick();
            if (board.busy0) $fatal(1,"target accepted SEL before BSY release");
            put(S+4,7); tick();
            check(S+16,'h42,'h62); // target BSY, SEL, no REQ
            put(S+4,2); check(S+16,'h78,'h7c); // MESSAGE OUT
            put(S,'h80); put(S+4,1); put(S+4,'h11); put(S+4,0);
            check(S+16,'h68,'h7c);
            put(B,'h12); put(B+4,36);
            transfer(2,0,6); repeat(12) tick(); done();
            check(S+16,'h64,'h7c);
            transfer(1,'h4000,36); repeat(36) tick(); done();
            check(S+32,'h4024,'h1ffff);
            check(B+'h4000,'h01010000,'1); // direct access, SCSI-1, CCS
            check(B+'h4004,31,'1);
            check(B+'h4008,'h5453494d,'1); // MIST
            check(B+'h4020,'h31303030,'1); // revision
            finish_command(0);
        end
    endtask
    // A target may end DATA IN before the requested DMA count. The
    // residual count and phase mismatch interrupt are visible to VMS.
    task mode_sense(input [7:0] page, input bit dbd, input [7:0] allocation,
                    input integer bytes, input [31:0] header);
        begin
            put(B,{8'b0,page,dbd ? 8'h08 : 8'h00,8'h1a});
            put(B+4,{24'b0,allocation});
            command('h41,6);
            transfer(1,'h4000,allocation);
            repeat(bytes+2) tick();
            check(S+20,bytes==allocation ? 'h90 : 'h10,'h90);
            check(S+64,(bytes-allocation)&'h1ffff,'h1ffff);
            check(S+32,'h4000+bytes,'h1ffff);
            check(S+28,0,'hff); put(S+8,0);
            check(B+'h4000,header,'1);
            if ((bytes>12 || dbd) && (page[5:0]==1 || page[5:0]==63))
                check(B+(dbd ? 'h4004 : 'h400c),page[7:6]==1 ? 'h0a01 : 'h08260a01,'1);
            finish_command(0);
        end
    endtask
    integer i;
    initial begin
        tick();reset=0;
        // RZ/RZ checks DMA mode both before and after driving BSY.
        put(S+8,2); check(S+8,0,2);
        put(S+4,8); put(S+8,2); check(S+8,2,2);
        check(S+16,'h40,'h40);
        put(S+8,0); put(S+4,0);
        put(S+'h108,2); check(S+'h108,0,2);
        put(S+'h104,8); put(S+'h108,2); check(S+'h108,2,2);
        put(S+'h108,0); put(S+'h104,0);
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
        inquiry();
        mode_sense('h3f,0,12,12,'h08000057);
        mode_sense('h3f,0,150,88,'h08000057);
        check(B+'h4018,'h0e02,'1);
        check(B+'h4028,'h01001603,'1);
        check(B+'h4030,'h20000000,'1);
        check(B+'h4034,'h01000002,'1);
        check(B+'h4040,'h1604,'hffff);
        check(B+'h4054,'h100e,'1);
        mode_sense('h7f,0,150,88,'h08000057);
        check(B+'h4028,'h1603,'1);
        check(B+'h4044,0,'1);
        mode_sense(4,1,32,28,'h0000001b);
        check(B+'h4004,'h1604,'hffff);
        check(B+'h4008,'h0800,'hff00);
        mode_sense(1,1,16,16,'h0000000f);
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
        finish_command(0);
        // WRITE(10), LBA 14, two blocks ending exactly at capacity.
        put(B,'h2a); put(B+4,'h0e00); put(B+8,2);
        for(i=0;i<256;i=i+1) put(B+'h400+4*i,32'hfe123400+i);
        command('h81,10);
        transfer(0,'h400,1024);
        repeat(1022) tick();
        media_ready=0;
        repeat(5) tick();
        if (sector!==14 || byte_offset!==511 || writes!=511) $fatal(1,"stalled write");
        media_ready=1;
        repeat(1026) tick();
        done(); finish_command(0);
        if (writes!=1024) $fatal(1,"write count");
        put(B,'h28);
        command('h41,10);
        transfer(1,'h800,1024);
        repeat(1024) tick();
        done(); finish_command(0);
        for(i=0;i<256;i=i+1) check(B+'h800+4*i,32'hfe123400+i,'1);
        put(B,'h0f00000a); put(B+4,2);
        command('h81,6); finish_command(2); // past end
        put(B+4,1); protected_disk=1;
        command('h81,6); finish_command(2);
        protected_disk=0;
        put(B,'h0f00000a);
        command('h81,6); transfer(0,'h400,512); repeat(1024) tick();
        done(); finish_command(0);
        if (writes!=1536 || disk[8188]!==127) $fatal(1,"WRITE(6)");
        // VMS reserves two bytes of DMA headroom. One extra byte is
        // fetched into the controller, but the target receives 512.
        command('h81,6); transfer(0,'h400,514); repeat(1030) tick();
        check(S+20,'h10,'h90);
        check(S+64,'h1ffff,'h1ffff);
        check(S+32,'h601,'h1ffff);
        check(S+28,0,'hff); put(S+8,0); finish_command(0);
        if (writes!=2048 || disk[8188]!==127) $fatal(1,"DATA OUT prefetch");
        // A zero length is a no-op in WRITE(10), but 256 blocks in
        // WRITE(6), which cannot fit on this 16-block target.
        put(B,'h2a); put(B+4,0); put(B+8,0);
        command('h81,10); finish_command(0);
        put(B,'h0a); command('h81,6); finish_command(2);
        put(B,'h35); command('h81,10); finish_command(0);
        put(B,'h1a); put(B+4,12); protected_disk=1;
        command('h81,6); transfer(1,'hc00,12); repeat(12) tick();
        done(); finish_command(0);
        check(B+'hc00,'h0880000b,'1);
        protected_disk=0;
        command('h81,6); transfer(1,'hc00,12); repeat(12) tick();
        done(); finish_command(0);
        check(B+'hc00,'h0800000b,'1);
        put(B,'h0f00000a); put(B+4,1);
        // NetBSD selects with ID 7. A selection for ID 1 is ignored.
        put(S,'h82); put(S+4,5); tick(); check(S+16,0,'h40);
        put(S+4,0);
        secondary_sectors=16;
        command('h82,6); finish_command(2); // installation media
        if (writes!=2048) $fatal(1,"write to DKA100");
        // Swap roles for Stand-alone BACKUP. Protect the install source.
        protected_disk=1; second_ro=0;
        command('h81,6); finish_command(2);
        put(B+'h400,'habcddcba);
        command('h82,6); transfer(0,'h400,512); repeat(1024) tick();
        done(); finish_command(0);
        if (writes!=2560) $fatal(1,"missing DKA100 write");
        put(B,'h0f000008);
        command('h82,6); transfer(1,'hc00,512); repeat(512) tick();
        done(); finish_command(0);
        check(B+'hc00,'habcddcba,'1);
        command('h81,6); transfer(1,'hc00,512); repeat(512) tick();
        done(); finish_command(0);
        check(B+'hc00,'hfe123400,'1);
        put(B,'h0e00000a); put(B+4,2);
        command('h82,6);
        if(block_index!==0 || blocks_after!==1) $fatal(1,"two sector CDB");
        transfer(0,'h400,1024);
        repeat(2048) tick();
        done(); finish_command(0);
        if(writes!=3584) $fatal(1,"two sector DKA100 write");
        put(S,'h81); put(S+4,7); tick(); check(S+16,'h40,'h40);
        put(S+4,0); check(S+16,'h78,'h7c);
        // Reset A, verify empty B, then attach DKB0 and check protection.
        put(S+4,'h80); put(S+4,0);
        S=SB;
        put(S,'h81); put(S+4,5); tick(); check(S+16,0,'h40); put(S+4,0);
        b_sectors=16;
        put(B,'h0f00000a); put(B+4,1);
        command('h81,6); finish_command(2);
        if (b_writes!=0) $fatal(1,"protected DKB0 changed");
        b_ro=0;
        for(i=0;i<128;i=i+1) put(B+'h800+4*i,32'ha5123400+i);
        command('h81,6);
        // Stall both targets and arm B for DATA OUT and A for DATA IN.
        S=A; put(B,'h0f000008); command('h81,6);
        media_ready=0;
        transfer(1,'h1000,512);
        S=SB; transfer(0,'h800,512);
        media_ready=1;
        repeat(1600) tick();
        done(); finish_command(0);
        if (b_writes!=512 || writes!=3584) $fatal(1,"target isolation");
        S=A; done(); finish_command(0);
        for(i=0;i<128;i=i+1) begin
            check(B+'h1000+4*i,32'hfe123400+i,'1);
            if ({disk_b[4*i+3],disk_b[4*i+2],disk_b[4*i+1],disk_b[4*i]}!==32'ha5123400+i)
                $fatal(1,"DKB0 byte ordering");
        end
        S=SB; command('h81,6); transfer(1,'h1400,512); repeat(512) tick();
        done(); finish_command(0);
        for(i=0;i<128;i=i+1) check(B+'h1400+4*i,32'ha5123400+i,'1);
        $display("PASS KA42 simultaneous SCSI-A/B DMA, DKB0 protection and readback");
        $display("PASS KA42 SCSI selection, DMA command, stalled reads and writes, two targets and protection");
        $finish;
    end
endmodule
