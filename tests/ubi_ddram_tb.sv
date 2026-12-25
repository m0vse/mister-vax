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
    reg stall=1, ret=0;

    ka750_ubi_map map(.request(program_map), .writing(program_map), .address(32'hf30800),
        .lanes(4'hf), .write_data(entry), .selected(), .ready(), .fault(), .read_data(), .*);
    ka750_ubi_dma dma(.cpu_busy(1'b0), .write_data(16'hcafe), .read_data(data), .*);
    ka750_main_memory mem(.cpu_reset(1'b0), .base_page(8'h30), .installed_bytes(25'he00000),
        .request(owner), .writing(write), .write_data(payload), .read_data(ram_data),
        .ready(ram_ready), .fault(ram_fault), .nxm(), .clear_cache(1'b0), .clear_address(24'b0),
        .cache_disabled(1'b1), .cache_write_only(1'b0), .force_parity(1'b0),
        .caer(), .caer_write(1'b0), .caer_in(4'b0), .DDRAM_CLK(), .DDRAM_BUSY(stall),
        .DDRAM_BURSTCNT(), .DDRAM_ADDR(loc), .DDRAM_DOUT(64'hbeefabcd_12345678),
        .DDRAM_DOUT_READY(ret), .DDRAM_RD(rd), .DDRAM_DIN(outgoing), .DDRAM_BE(mask),
        .DDRAM_WE(wr), .*);

    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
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
        $finish;
    end
    initial #500 $fatal(1,"DMA timeout");
endmodule
