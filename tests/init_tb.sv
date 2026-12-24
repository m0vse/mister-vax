module init_tb;
    reg clk=0, reset=1, advance=0, external_enable=0;
    reg [13:0] external_address=0;
    wire [13:0] address;
    wire [79:0] word;
    wire present, parity_error, driven;
    wire [31:0] long_literal, wbus;
    wire [4:0] ipl, software_level;
    wire [2:0] ast_level;
    wire interrupt_stack;
    wire [3:0] depth;
    wire commit, flag1, clear_tb, clear_cache;
    wire [31:0] va, d, tb_address;
    wire [4:0] step_count;
    ka750_engine #(.IMAGE("build/init.hex")) engine(
        .ird_address(11'b0), .ird_count(3'b0), .*);

    reg seed=0, probe=0;
    reg [31:0] test_address=0;
    wire [1:0] hits, tag_fault;
    wire [2:0] data_fault;
    wire hit, cache_fault, tb_ready, cache_ready;
    wire [3:0] byte_fault;
    wire [31:0] cache_data;
    ka750_tb_store translations(.clk(clk), .lookup(probe),
        .address(clear_tb ? tb_address : test_address),
        .update({2{seed || clear_tb}}), .rotated_pte(seed ? 24'h100 : 24'b0),
        .ready(tb_ready), .hits(hits), .tag_fault(tag_fault), .data_fault(data_fault));
    ka750_cache cache(.clk(clk), .lookup(probe), .fill(seed), .invalidate(clear_cache),
        .address(clear_cache ? va[23:0] : test_address[23:0]), .data_in(test_address),
        .ready(cache_ready), .hit(hit), .tag_fault(cache_fault),
        .data_fault(byte_fault), .data_out(cache_data));
    task tick;
        begin #5 clk=1; #5 clk=0; end
    endtask
    task enter(input [13:0] entry);
        begin
            external_enable=1; external_address=entry; tick(); external_enable=0; #1;
        end
    endtask
    task execute(input [13:0] expected, input [3:0] sp, input valid, input [31:0] data);
        begin
            if (address !== expected || depth !== sp || commit !== 1 ||
                driven !== valid || wbus !== data)
                $fatal(1,"expected %h, at %h depth %h word %h drove %b %h",
                       expected,address,depth,word,driven,wbus);
            tick();
        end
    endtask
    integer i, cycles, tb_writes, cache_writes;
    reg [255:0] tb_seen=0;
    reg [1023:0] cache_seen=0;
    wire [7:0] row = {tb_address[31],tb_address[15:9]};
    task verify_memory(input valid);
        begin
            probe=1;
            for(i=0;i<1024;i=i+1) begin
                test_address=i*4; tick();
                if (cache_ready !== 1 || hit !== valid || cache_fault !== 0 ||
                    byte_fault !== 0 || (valid && cache_data !== test_address))
                    $fatal(1,"cache line %d",i);
            end
            for(i=0;i<256;i=i+1) begin
                test_address={i[7],15'b0,i[6:0],9'b0}; tick();
                if (tb_ready !== 1 || hits !== {2{valid}} || tag_fault !== 0 || data_fault !== 0)
                    $fatal(1,"TB row %d",i);
            end
            probe=0;
        end
    endtask
    initial begin
        tick(); reset=0; seed=1;
        // Seed both TB halves first, then every physical cache index.
        for(i=0;i<256;i=i+1) begin
            test_address={i[7],15'b0,i[6:0],9'b0}; tick();
        end
        for(i=0;i<1024;i=i+1) begin test_address=i*4; tick(); end
        seed=0; verify_memory(1); advance=1;
        enter('h879);
        advance=0; tick();
        if (long_literal !== 0) $fatal(1,"stalled literal loaded");
        advance=1; #1;
        execute('h879,0,0,0);
        execute('h87c,0,1,'h041f0000);
        if ({interrupt_stack,ipl} !== 6'h3f) $fatal(1,"PSL write");
        execute('h868,0,1,'h00800000);
        execute('h87a,1,1,0);
        execute('h869,0,1,0);
        execute('hbee,0,1,0);
        if (address !== 'h848) $fatal(1,"cache clear entry");
        tb_writes=0; cache_writes=0; cycles=0;
        while(address !== 'h86a && cycles<3000) begin
            if (present !== 1 || parity_error !== 0 || ^address === 1'bx)
                $fatal(1,"invalid fetch %h",address);
            if (clear_tb) begin
                if (tb_seen[row] !== 0 || row !== tb_writes[7:0])
                    $fatal(1,"TB sequence at %h row %h expected %d",address,row,tb_writes);
                tb_seen[row]=1; tb_writes=tb_writes+1;
            end
            if (clear_cache) begin
                if (cache_seen[va[11:2]] !== 0 || va !== cache_writes*4)
                    $fatal(1,"cache sequence %h",va);
                cache_seen[va[11:2]]=1; cache_writes=cache_writes+1;
            end
            tick(); cycles=cycles+1;
            if (tb_writes==1 && cycles<10) begin
                advance=0; tick();
                if (clear_tb || commit) $fatal(1,"paused clear");
                advance=1; #1;
            end
        end
        if (!(&tb_seen) || !(&cache_seen) || d !== 0 || step_count !== 0)
            $fatal(1,"loop exit %h tb %d cache %d d %h step %h",address,tb_writes,cache_writes,d,step_count);
        execute('h86a,0,1,'h04000000);
        execute('h87a,1,1,0);
        if (ast_level !== 4 || word[24:20] !== 5'h1 || word[13:0] !== 'h7df ||
            address !== 'h86b || parity_error !== 0 || depth !== 0)
            $fatal(1,"PROCESS INIT entry");
        advance=0; verify_memory(0);
        $display("PASS INIT 0879 to 086B, PSL, 512 TB slots, 1024 cache lines, ASTLVL");
        $finish;
    end
endmodule
