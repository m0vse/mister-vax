module tu58_swap_tb;
    reg clk=0,reset=1,mounted=0,ack=0,buffer_write=0,blocked=0;
    reg [63:0] size=525312;
    reg [13:0] buffer_address;
    reg [7:0] buffer_data;
    wire [7:0] data;
    wire [31:0] lba;
    wire rd,busy,valid,changed,bad;
    wire [17:0] address;
    integer changes=0,bytes=0;
    reg bank=0;
    always #1 clk=~clk;
    mister_tu58_mount #(.POLL_CYCLES(8)) dut(.*);
    always @(posedge clk) begin
        if(changed) changes=changes+1;
        if(valid) begin
            if(address!==bytes[17:0] || data!==(bytes[7:0]^{8{bank}}))
                $fatal(1,"Bad cartridge byte %d",bytes);
            bytes=bytes+1;
        end
        if(bad) $fatal(1,"Bad transfer");
    end
    // Main reads a 16 KiB window on a miss. Host writes do not
    // invalidate an already cached selector.
    integer cache_base=-1;
    reg [7:0] cached_selector;
    task send_block(input integer block,input [7:0] select_char);
        begin
            wait(rd);@(negedge clk);
            if(cache_base<0 || lba<cache_base || lba>=cache_base+32) begin
                cache_base=lba;
                cached_selector=select_char;
            end
            if((block==-1 ? (lba>=1024 || busy) : (lba!==block || busy!==(block<1024)))) $fatal(1,"Unexpected LBA %d",lba);
            ack=1;buffer_write=1;
            for(integer n=0;n<512;n=n+1)begin
                buffer_address=n;
                buffer_data=n[7:0]^{8{bank}};
                if(block==1024) case(n)
                    0:buffer_data="7"; 1:buffer_data="5"; 2:buffer_data="0"; 3:buffer_data=cached_selector;
                endcase
                @(negedge clk);
            end
            ack=0;buffer_write=0;
            repeat(2) @(negedge clk);
        end
    endtask
    initial begin #8000000;$fatal(1,"Swap timeout");end
    initial begin
        repeat(3)@(negedge clk);reset=0;mounted=1;
        repeat(2)@(negedge clk);mounted=0;
        send_block(1024,"A");
        for(integer n=0;n<512;n=n+1) send_block(n,0);
        send_block(-1,0);send_block(1024,"A");
        if(bytes!=262144 || changes!=2)$fatal(1,"Unchanged selector remounted");
        send_block(-1,0);send_block(1024,"B");
        bank=1;bytes=0;
        for(integer n=512;n<1024;n=n+1) send_block(n,0);
        send_block(-1,0);send_block(1024,"-");
        if(bytes!=262144 || changes!=4 || busy)$fatal(1,"Eject failed");
        $display("PASS live TU58 swap, idle polling and eject");$finish;
    end
endmodule
