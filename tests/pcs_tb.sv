// CMI programming order from MP01390. Use no disk, ROM or DEC data.
module pcs_tb;
    reg clk=0, reset=1, request=0, writing=0;
    reg [31:0] address=0, data=0;
    reg [3:0] lanes=15;
    reg [12:0] lookup=0;
    wire ready, selected, patched;
    wire [31:0] reply;
    wire [79:0] slices;
    ka750_pcs dut(.clk(clk),.reset(reset),.request(request),.writing(writing),
        .address(address),.write_data(data),.lanes(lanes),.selected(selected),
        .ready(ready),.read_data(reply),.lookup(lookup),.slices(slices),.patched(patched));
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task access(input bit store, input [31:0] addr, value);
        begin
            address=addr; data=value; writing=store; request=1; #1;
            if(selected!==1 || ready!==0) $fatal(1,"decode %h",addr);
            tick();
            if(ready!==1 || (!store && reply!==value))
                $fatal(1,"PCS address %h reply %h expected %h",addr,reply,value);
            request=0; tick();
            if(ready!==0) $fatal(1,"stale response");
        end
    endtask
    function automatic [19:0] pattern(input integer n);
        pattern=(n*1237)^'habcde;
    endfunction
    integer i;
    reg [79:0] row_value;
    initial begin
        tick(); reset=0;
        address='hf00000; writing=1; #1;
        if(selected || patched) $fatal(1,"reset");
        access(1,'hf0c000,1);
        address='hf08000; #1;
        if(selected) $fatal(1,"slice write in flag mode");
        for(i=0;i<8192;i=i+1) access(1,'hf00000+4*i,^(i&'h1fff));
        access(1,'hf0c000,0);
        for(i=4095;i>=0;i=i-1) access(1,'hf08000+4*i,pattern(i));
        for(i=0;i<4096;i=i+1) access(0,'hf08000+4*i,pattern(i));
        if(patched!==0) $fatal(1,"early enable");
        access(1,'hf08000,'h100000|pattern(0));
        for(i=0;i<8192;i=i+1) begin
            lookup=i; tick();
            row_value={pattern((i%1024)*4+3),pattern((i%1024)*4+2),
                       pattern((i%1024)*4+1),pattern((i%1024)*4)};
            if(slices!==row_value || patched!==^(i&'h1fff))
                $fatal(1,"lookup %h data %h flag %b",lookup,slices,patched);
        end
        reset=1; tick(); reset=0;
        if(patched!==0) $fatal(1,"reset did not disable patches");
        access(0,'hf08000,pattern(0));
        lanes=3; #1;
        if(selected) $fatal(1,"partial lane accepted");
        lanes=15; address='h1f08000; #1;
        if(selected) $fatal(1,"upper address alias");
        $display("PASS PCS flag and slice programming, readback, lookup and disable");
        $finish;
    end
endmodule
