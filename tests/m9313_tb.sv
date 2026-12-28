// MP01024 UET01-05, including the ECKAL test 13 NPR sequence.
module m9313_tb;
    reg clk=0, reset=1, access=1, writing=0, done=0, fault=0;
    reg [31:0] address='hfff460, data=0;
    reg [3:0] lanes=3, grant=0;
    reg [15:0] data_in=16'habcd;
    wire selected, request, bus_write, byte_write;
    wire [31:0] read_data;
    wire [17:0] bus_address;
    wire [15:0] payload;
    wire [3:0] br;
    ka750_m9313 dut(.*);
    task tick;
        begin #1; clk=1; #1; clk=0; #1; end
    endtask
    task store(input [2:0] offset, input [3:0] mask, input [31:0] value);
        begin
            address=32'hfff460+offset; lanes=mask; data=value; writing=1;
            tick(); writing=0;
            if(!selected) $fatal(1,"missing register %h",address);
        end
    endtask
    initial begin
        tick(); reset=0;
        address='hfff468; #1;
        if(selected) $fatal(1,"alias into UDA");
        store(0,3,'ha8);
        store(0,4,'h00340000);
        store(0,8,'h12000000);
        if(read_data!==32'h123400a8) $fatal(1,"UET01/02 byte loads");
        store(4,3,5);
        repeat(4) begin
            tick();
            if({request,bus_write,byte_write,bus_address,payload}!=={3'b110,18'ha8,16'h1234})
                $fatal(1,"NPR write lost while waiting for NPG");
        end
        fault=1; tick(); fault=0;
        if(request || !read_data[6]) $fatal(1,"timeout");
        store(4,1,'h19);
        if(bus_address!==18'h300a8 || bus_write || !request) $fatal(1,"DATI");
        done=1; tick(); done=0;
        if(request || read_data[6] || payload!==data_in) $fatal(1,"read completion");
        store(4,3,'hf07);
        if(!byte_write || br!==15) $fatal(1,"DATOB/BR");
        grant=8; tick(); grant=0;
        if(br!==7) $fatal(1,"grant cleared wrong level");
        store(4,2,'h8000);
        if(request || br!=0) $fatal(1,"INIT");
        $display("PASS M9313 register lanes, NPR, DATI, DATO, DATOB, timeout, BR and INIT");
        $finish;
    end
endmodule
