module ka42_media_tb;
    bit clk,reset,advance,read_request,write_strobe,ack,buff_wr;
    reg [31:0] sector;
    reg [8:0] offset;
    reg [11:0] addr;
    bit [2:0] block_index,blocks_after;
    wire [2:0] block_count;
    reg [7:0] byte_in,dout;
    wire [7:0] byte_out,din;
    wire [31:0] lba;
    bit secondary;
    bit [1:0] changed;
    wire target,stall,rd,wr;
    ka42_media #(.MULTI(1)) dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; end
    endtask
    // An unaligned command crosses both LBA and buffer boundaries.
    task automatic grouped_io(input integer blocks,input bit writing);
        integer start,len,i;
        begin
            reset=1; tick(); reset=0; secondary=1;
            for(start=0;start<blocks;start=start+8) begin
                len=blocks-start>8 ? 8 : blocks-start;
                sector=7+start; offset=0; block_index=0; blocks_after=len-1;
                if(writing) begin
                    write_strobe=1; advance=1;
                    for(i=0;i<len*512;i++) begin
                        sector=7+start+(i>>9); offset=i; block_index=i>>9;
                        blocks_after=blocks-start-(i>>9)>8 ? 7 : len-1-(i>>9);
                        byte_in=i^(sector*17);
                        if(stall || wr || rd) $fatal(1,"premature write at %d",i);
                        tick();
                    end
                    write_strobe=0; advance=0;
                end else begin
                    read_request=1; tick();
                end
                repeat(3) tick();
                if(!target || !stall || wr!==writing || rd===writing ||
                   lba!==7+start || block_count!==len-1) $fatal(1,"group length or address");
                ack=1; buff_wr=!writing;
                for(i=0;i<len*512;i++) begin
                    addr=i; dout=i^((7+start+(i>>9))*17); tick();
                    if(!stall || rd || wr || (writing && din!==dout)) $fatal(1,"host byte %d",i);
                end
                ack=0; buff_wr=0; tick();
                read_request=1;
                for(i=0;i<len*512;i++) begin
                    sector=7+start+(i>>9); offset=i; byte_in=i^(sector*17);
                    #1;
                    if(!stall && byte_out!==byte_in) $fatal(1,"stale data before stall");
                    tick();
                    if(stall || rd || byte_out!==byte_in) $fatal(1,"guest byte %d",i);
                end
                read_request=0;
            end
        end
    endtask
    initial begin
        reset=1; tick(); reset=0;
        sector=19; write_strobe=1; advance=1;
        for (integer i=0;i<512;i++) begin
            if (stall || wr || rd) $fatal(1,"early request");
            offset=i; byte_in=i^8'ha5; tick();
        end
        advance=0; write_strobe=0; tick();
        if (!stall || !wr || rd || lba!=19) $fatal(1,"write not held");
        ack=1;
        for (integer i=0;i<512;i++) begin
            addr=i; tick();
            if (!stall || wr || din!==(i[7:0]^8'ha5)) $fatal(1,"write byte %d",i);
        end
        ack=0; tick();
        read_request=1; offset=9; tick();
        if (stall || byte_out!==8'hac) $fatal(1,"read after write");
        sector=20; tick();
        if (!stall || !rd || wr || lba!=20) $fatal(1,"cache miss");
        ack=1; buff_wr=1;
        for (integer i=0;i<512;i++) begin
            addr=i; dout=i+1; tick();
            if (!stall || rd) $fatal(1,"early resume");
        end
        buff_wr=0; ack=0; tick();
        if (stall || byte_out!==10) $fatal(1,"refill");
        offset=511; tick();
        if (byte_out!==0) $fatal(1,"last byte");
        secondary=1; tick();
        if (!stall || !rd || !target || lba!=20) $fatal(1,"same LBA on DKA100 must miss");
        ack=1; buff_wr=1;
        for (integer i=0;i<512;i++) begin
            addr=i; dout=i^8'h55; tick();
            if (!target || !stall) $fatal(1,"lost DKA100 read target");
        end
        buff_wr=0; ack=0; tick();
        if (stall || byte_out!==8'haa) $fatal(1,"DKA100 refill");
        read_request=0; write_strobe=1; advance=1;
        for (integer i=0;i<512;i++) begin
            offset=i; byte_in=i; tick();
        end
        secondary=0; write_strobe=0; advance=0; tick();
        if (!target || !wr || !stall) $fatal(1,"write redirected after phase change");
        changed=1; tick(); changed=0;
        if (!target || !wr || !stall || lba!=20) $fatal(1,"DKA0 mount interrupted DKA100");
        ack=1; tick(); ack=0; tick();
        secondary=1; read_request=1; tick();
        if(stall) $fatal(1,"unrelated mount invalidated DKA100");
        secondary=0;
        read_request=1; tick();
        if (target || !rd || !stall) $fatal(1,"DKA0 cache aliased DKA100");
        read_request=0; ack=1; tick(); ack=0; tick();
        changed=1; tick(); changed=0; read_request=1; tick();
        if (!rd || !stall || target) $fatal(1,"stale DKA0 sector after mount");
        reset=1; tick(); reset=0; tick();
        if (!rd || !stall) $fatal(1,"reset must invalidate cache");
        read_request=0;
        for(integer n=1;n<=10;n++) begin
            grouped_io(n,0);
            grouped_io(n,1);
        end
        grouped_io(32,0);
        grouped_io(32,1);
        $display("PASS KA42 MiSTer sector handshakes, grouped DKA100 transfers and cache");
        $finish;
    end
endmodule
