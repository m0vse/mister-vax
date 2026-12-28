// Check the complete direct DMA path at the top of a 14 MiB installation.
module ubi_ddram_tb;
    reg clk=0, reset=1, request=0, writing=0, program_map=0;
    reg [31:0] entry;
    reg [17:0] ub_address;
    wire lookup, lookup_ready, response, valid, owner, write, ram_ready, ram_fault, done, fault;
    wire [1:0] path;
    wire [23:0] physical;
    wire [31:0] address, payload, ram_data;
    wire [15:0] data;
    wire [3:0] lanes;
    wire [28:0] loc;
    wire [7:0] mask;
    wire [63:0] outgoing;
    wire rd, wr;
    reg stall=1, ret=0, csr_write=0, io_init=0;
    reg [2:0] csr_index=0;
    reg [3:0] csr_lanes=0;
    reg [31:0] csr_data=0;
    wire [31:0] csr_status;
    wire ram_nxm;

    ka750_ubi_map map(.request(program_map), .writing(program_map), .address(32'hf30800),
        .lanes(4'hf), .write_data(entry), .selected(), .ready(), .fault(), .read_data(), .*);
    ka750_ubi_dma dma(.byte_write(1'b0), .cpu_busy(1'b0), .write_data(16'hcafe), .read_data(data), .*);
    ka750_main_memory mem(.prefetch(1'b0), .external_master(1'b0), .array_read(), .array_write(), .array_merge(), .array_address(),
        .array_data(), .array_checks(), .checked_data(32'b0), .rds_status(1'b0), .cpu_reset(1'b0), .base_page(8'h30), .installed_bytes(25'he00000),
        .request(owner), .writing(write), .write_data(payload), .read_data(ram_data),
        .ready(ram_ready), .fault(ram_fault), .nxm(ram_nxm), .clear_cache(1'b0), .clear_address(24'b0),
        .cache_disabled(1'b1), .cache_write_only(1'b0), .force_parity(1'b0),
        .caer(), .caer_write(1'b0), .caer_in(4'b0), .DDRAM_CLK(), .DDRAM_BUSY(stall),
        .DDRAM_BURSTCNT(), .DDRAM_ADDR(loc), .DDRAM_DOUT(64'hbeefabcd_12345678),
        .DDRAM_DOUT_READY(ret), .DDRAM_RD(rd), .DDRAM_DIN(outgoing), .DDRAM_BE(mask),
        .DDRAM_WE(wr), .*);

    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task map_path(input [1:0] dp,input [14:0] page);
        begin
            request=0; tick();
            entry={1'b1,8'b0,dp,6'b0,page};
            program_map=1; tick(); program_map=0;
            csr_index={1'b0,dp};
        end
    endtask
    task put_csr(input [31:0] value,input [3:0] be);
        begin
            csr_write=1; csr_data=value; csr_lanes=be; tick(); csr_write=0;
        end
    endtask
    integer i;
    initial begin
        tick(); reset=0;
        entry='h80006fff; program_map=1; tick(); program_map=0;
        ub_address=510; request=1; writing=1;
        repeat(12) tick();
        if(!wr || loc!==29'h61bffff || mask!==8'hc0 || outgoing[63:48]!==16'hcafe || done || fault)
            $fatal(1,"last write %h %h data %h",loc,mask,outgoing);
        stall=0; #1;
        if(!done) $fatal(1,"missing write completion");
        tick(); writing=0;
        while(!rd) tick();
        if(loc!==29'h61bffff) $fatal(1,"last read %h",loc);
        tick(); repeat(6) tick(); ret=1; #1;
        if(!done || data!==16'hbeef || fault) $fatal(1,"last read data %h",data);
        tick(); ret=0; request=0;
        // The translation is valid, but the installed RAM ends at DFFFFF.
        entry='h80007000; program_map=1; tick(); program_map=0;
        ub_address=0; request=1;
        while(fault!==1) begin
            if(rd || wr || done) $fatal(1,"out-of-range DMA");
            tick();
        end
        if(rd || wr || done || address!==32'he00000) $fatal(1,"bad NXM %h",address);
        $display("PASS UI750 DMA through DDR3 at DFFFFE and rejection at E00000");
        tick();
        if(csr_status!==0) $fatal(1,"direct path exposed error flags");
        for(i=1;i<=3;i=i+1) begin
            map_path(i[1:0],15'h7000);
            request=1;
            while(!fault) tick();
            tick(); request=0;
            if(csr_status!==32'hc0000000) $fatal(1,"CSR %d missing NXM",i);
            csr_index=0; #1;
            if(csr_status!==0) $fatal(1,"CSR0 alias");
            map_path(i[1:0],15'h6fff);
            put_csr('h40000000,1);
            put_csr('h80000000,8);
            request=1;
            while(!fault) begin
                if(owner || done) $fatal(1,"ignored sticky NXM");
                tick();
            end
            tick(); request=0;
            put_csr('h40000000,8);
            if(csr_status!==0) $fatal(1,"failed to acknowledge NXM");
            writing=1; request=1; stall=1;
            while(!wr) tick();
            put_csr(1,1); repeat(3) tick();
            if(csr_status!==1 || done || mask!==3 || outgoing[15:0]!=='hcafe)
                $fatal(1,"purge failed to wait for DMA");
            stall=0; #1;
            if(!done) $fatal(1,"missing completion");
            tick(); request=0;
            if(csr_status!==0) $fatal(1,"purge did not clear");
        end
        $display("PASS UI750 CSR1–3 NXM, byte masks, DMA inhibition, purge and drain");
        $finish;
    end
    initial #1500 $fatal(1,"DMA timeout");
endmodule
