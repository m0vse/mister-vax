module ddram_tb #(parameter CACHED=0);
    reg clk=0, reset=1, cpu_reset=0, request=0, writing=0;
    reg [7:0] base_page=8'h30;
    reg [24:0] installed_bytes=25'h200000;
    reg [31:0] address, write_data;
    wire array_read,array_write,array_merge;
    wire [23:0] array_address;
    wire [31:0] array_data; wire [31:0] checked_data=0;
    wire [6:0] array_checks;
    wire rds_status=0;
    wire ready, fault;
    wire [31:0] read_data;
    wire DDRAM_CLK, DDRAM_RD, DDRAM_WE;
    reg DDRAM_BUSY=1, DDRAM_DOUT_READY=0;
    wire [7:0] DDRAM_BURSTCNT, DDRAM_BE;
    wire [28:0] DDRAM_ADDR;
    wire [63:0] DDRAM_DIN;
    reg [63:0] DDRAM_DOUT;
    reg [3:0] lanes=15;
    reg external_master=0;
    reg disabled=1, local_write=0;
    generate if (CACHED) begin : cached
        ka750_main_memory dut(.prefetch(1'b0), .external_master(external_master), .nxm(), .clear_cache(1'b0), .clear_address(24'b0),
            .cache_disabled(disabled), .cache_write_only(local_write), .force_parity(1'b0),
            .caer_write(1'b0), .caer_in(4'b0), .caer(), .*);
    end else begin : direct
        ka750_ddram dut(.*);
    end endgenerate

    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task reject(input [31:0] addr);
        begin
            request=1; address=addr; tick();
            if (fault !== 1 || DDRAM_RD || DDRAM_WE || ready) $fatal(1,"accepted %h",addr);
            request=0; tick();
        end
    endtask
    task write_long(input [31:0] addr, data, input [7:0] mask);
        begin
            request=1; writing=1; address=addr; write_data=data; DDRAM_BUSY=1; tick();
            if(CACHED && lanes!=15) repeat(2) tick();
            repeat(4) begin
                if ({DDRAM_RD,DDRAM_WE,ready,fault} !== 4'b0100 ||
                    DDRAM_ADDR !== {base_page,addr[23:3]} || DDRAM_BURSTCNT !== 1 ||
                    DDRAM_BE !== mask || DDRAM_DIN !== {data,data})
                    $fatal(1,"write under backpressure %h",addr);
                tick();
            end
            DDRAM_BUSY=0; #1;
            if (ready !== 1) $fatal(1,"write ack");
            tick(); request=0; writing=0; tick();
            if (DDRAM_WE !== 0 || ready !== 0) $fatal(1,"repeated write");
        end
    endtask
    initial begin
        tick(); reset=0;
        reject('h200000); reject(2); reject('h01000000);
        write_long(0,'hbeadface,'h0f);
        write_long('h1ffffc,'hc001d00d,'hf0);
        installed_bytes='he00000;
        write_long('hdffffc,'h55aa55aa,'hf0); reject('he00000);
        request=1; address=4; tick(); tick();
        cpu_reset=1; request=0; tick();
        cpu_reset=0; request=1; address=0; tick();
        DDRAM_DOUT=64'h1111222233334444; DDRAM_DOUT_READY=1; #1;
        if (ready !== 0 || DDRAM_RD !== 0) $fatal(1,"stale read returned after reset");
        tick(); DDRAM_DOUT_READY=0; tick();
        if (DDRAM_RD !== 1 || DDRAM_ADDR !== 29'h6000000 || DDRAM_BE !== 'hff)
            $fatal(1,"new read lost");
        DDRAM_DOUT_READY=1; #1;
        if (ready !== 1 || read_data !== 'h33334444) $fatal(1,"same-cycle read response");
        tick(); DDRAM_DOUT_READY=0;
        address=4; tick(); tick();
        repeat(3) begin
            if (DDRAM_RD !== 0 || ready !== 0) $fatal(1,"repeated read");
            tick();
        end
        DDRAM_DOUT_READY=1; #1;
        if (ready !== 1 || read_data !== 'h11112222) $fatal(1,"upper lane response");
        tick(); request=0; DDRAM_DOUT_READY=0;
        lanes=4'b1100; write_long(4,'habcd0000,'hc0);
        lanes=4'b0010; write_long(0,'h00005500,'h02);
        lanes=15;
        if (CACHED) begin
            disabled=0; address=4;
            request=1; tick();
            if (ready !== 1 || read_data !== 'habcd2222 || DDRAM_RD !== 0)
                $fatal(1,"cached upper lane");
            tick(); request=0; tick();
            address=0; request=1; tick();
            if (ready !== 1 || read_data !== 'h33335544 || DDRAM_RD !== 0)
                $fatal(1,"cached lower lane");
            tick(); request=0; tick();
            // Same low 24 bits as the cached address. Never expose its payload.
            reject('h01000004);
            // Resizing without INIT leaves the existing cache tag valid.
            // A processor write must still report NXM, and a matching
            // external write must invalidate it even on NXM (ECKAL 13).
            installed_bytes='h200000; address='hdffffc; request=1; tick();
            if(!ready || fault || read_data!=='h55aa55aa || DDRAM_RD)
                $fatal(1,"cache hit with absent backing RAM");
            tick(); request=0; tick();
            writing=1; write_data='hdeadbeef;
            reject('hdffffc);
            writing=0; request=1; tick();
            if(!ready || fault || read_data!=='hdeadbeef || DDRAM_RD)
                $fatal(1,"cache fill on unanswered write");
            tick(); request=0; tick();
            external_master=1; writing=1; request=1; lanes=3;
            tick();
            if(!fault || ready || DDRAM_WE) $fatal(1,"NPR write to hole");
            tick(); external_master=0; writing=0; request=0; lanes=15; tick();
            reject('hdffffc);
            // ECKAC 015. Vary just the tag, leaving the index unchanged.
            local_write=1; writing=1; address='haaa000; write_data='h1234abcd; request=1; #1;
            if(!ready || fault || DDRAM_WE) $fatal(1,"local cache write");
            tick(); request=0; writing=0; tick();
            address='h155000; request=1; tick();
            if(ready!==1 || fault!==0 || DDRAM_RD || DDRAM_WE)
                $fatal(1,"diagnostic miss reached CMI");
            tick(); request=0; tick();
            request=1; address='haaa000; tick();
            if(ready!==1 || fault!==0 || DDRAM_RD || read_data!=='h1234abcd)
                $fatal(1,"diagnostic cache hit after conflicting miss");
            tick();
        end
        $display("PASS DDR3 lanes, 2 and 14 MiB bounds, backpressure, reset drain, delayed reads");
        $finish;
    end
endmodule
