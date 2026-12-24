module cache_tb;
    reg force_parity=0, clk=0, lookup=0, fill=0, invalidate=0;
    reg [23:0] address=24'h123ab4;
    reg [31:0] data_in=32'h12345678;
    wire ready, hit, tag_fault;
    wire [3:0] data_fault;
    wire [31:0] data_out;
    ka750_cache cache(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; end
    endtask
    integer i;
    initial begin
        lookup=1; fill=1; tick();
        if (ready !== 0) $fatal(1,"fill collision");
        fill=0; address[1:0]=3; tick();
        if (hit !== 1 || data_out !== data_in || tag_fault !== 0 || data_fault !== 0)
            $fatal(1,"aligned read");
        address[23]=1; tick();
        if (hit !== 0) $fatal(1,"alias");
        fill=1; data_in=~data_in; tick(); fill=0;
        address[23]=0; tick();
        if (hit !== 0) $fatal(1,"stale alias");
        address[23]=1; tick();
        if (hit !== 1 || data_out !== data_in) $fatal(1,"replacement");
        for (i=0;i<36;i=i+1) begin
            cache.lines['h2ad][i]=~cache.lines['h2ad][i]; tick();
            if (data_fault !== (4'b1 << (i<32 ? i/8 : i-32)))
                $fatal(1,"data parity bit %d",i);
            cache.lines['h2ad][i]=~cache.lines['h2ad][i];
        end
        for (i=0;i<13;i=i+1) begin
            cache.tags['h2ad][i]=~cache.tags['h2ad][i]; tick();
            if (tag_fault !== 1) $fatal(1,"tag parity bit %d",i);
            cache.tags['h2ad][i]=~cache.tags['h2ad][i];
        end
        force_parity=1; fill=1; tick(); fill=0; force_parity=0; tick();
        if ({hit,tag_fault,data_fault} !== 6'h3f || data_out !== data_in)
            $fatal(1,"forced parity damaged address or payload");
        fill=1; tick(); fill=0; tick();
        if ({hit,tag_fault,data_fault} !== 6'h20) $fatal(1,"parity repair");
        invalidate=1; fill=1; tick(); fill=0; invalidate=0; tick();
        if (hit !== 0 || tag_fault !== 0 || data_fault !== 0) $fatal(1,"clear");
        $display("PASS cache aliases, replacement, tag and byte parity, invalidation");
        $finish;
    end
endmodule
