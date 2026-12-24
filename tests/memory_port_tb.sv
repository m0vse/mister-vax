module memory_port_tb;
    wire [3:0] lanes;
    reg cache_write_only=0;
    reg [31:0] read_data;
    reg clk=0, reset=1, execute=0, ready=0, driven=1;
    reg [4:0] bus_op=5'h18;
    reg [5:0] wctrl=6'h2e;
    reg [1:0] size=2;
    reg [31:0] va=32'h1004, wbus=32'h01234567;
    wire retire, unsupported, request, writing;
    wire [31:0] location, write_data;
    ka750_memory_port port(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task blocked;
        begin
            tick();
            if (unsupported !== 1 || request !== 0 || retire !== 0)
                $fatal(1,"unsupported reference escaped");
        end
    endtask
    initial begin
        tick(); reset=0; execute=1;
        va[0]=1; blocked(); va[0]=0;
        size=0; blocked(); size=1; blocked(); size=2;
        driven=0; blocked(); driven=1;
        wctrl=2; blocked(); wctrl=6'h2e;
        tick(); execute=0;
        repeat(5) begin
            tick();
            if (request !== 1 || writing !== 1 || location !== 'h1004 ||
                write_data !== 'h01234567 || retire !== 0) $fatal(1,"paused transfer");
        end
        ready=1; tick(); ready=0;
        repeat(3) begin
            tick();
            if (request !== 0 || retire !== 0) $fatal(1,"duplicate transfer");
        end
        execute=1; #1;
        if (retire !== 1) $fatal(1,"lost completion");
        tick(); bus_op=5'h10; tick();
        if (writing !== 0 || request !== 1 || retire !== 0) $fatal(1,"read request");
        execute=0; ready=1; read_data='hab123456; tick();
        ready=0; read_data='hx; repeat(3) tick();
        if (write_data !== 'hab123456 || request !== 0 || retire !== 0)
            $fatal(1,"lost read payload");
        execute=1; #1;
        if (retire !== 1 || write_data !== 'hab123456) $fatal(1,"read retirement");
        tick(); tick();
        if (request !== 1) $fatal(1,"next request");
        reset=1; tick();
        if (request !== 0 || retire !== 0) $fatal(1,"reset during read");
        $display("PASS paused memory transfer, unsupported references, reset and resume");
        $finish;
    end
endmodule
