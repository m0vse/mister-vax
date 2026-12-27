module toy_tb;
    reg clk=0, usec=0, commit=0;
    reg [5:0] wctrl=0;
    reg [31:0] wbus=0;
    wire drive;
    wire [31:0] data;
    ka750_toy dut(.seed(1'b0),.base(32'b0),.*);
    task tick;
        begin #1; clk=1; #1; clk=0; end
    endtask
    task latch(input [6:0] value);
        begin
            wctrl=13; wbus={9'b0,value,16'b0}; commit=1; tick();
            if(drive) $fatal(1,"TOY driving WCTRL/D");
            commit=0; wctrl=9; #1;
            if(!drive) $fatal(1,"TOY missing WCTRL/9");
        end
    endtask
    integer i;
    initial begin
        for(i=0;i<16;i=i+1) begin
            latch(16+i);
            latch(32+(15-i));
        end
        for(i=0;i<16;i=i+1) begin
            latch(16+i);
            latch(48);
            if(data[27:24]!==i[3:0]) $fatal(1,"scratch %d %h",i,data);
        end
        latch(7'h73);
        usec=1;
        repeat(10000) tick();
        if(data[23:16]!==0) $fatal(1,"held clear");
        usec=0; latch(7'h33);
        repeat(20) tick();
        usec=1; repeat(9999) tick();
        if(data[23:16]!==0) $fatal(1,"early tick");
        tick();
        if(data[23:16]!==1) $fatal(1,"missing tick");
        usec=0;
        dut.elapsed=32'h12345678;
        for(i=0;i<4;i=i+1) begin
            latch(48+i);
            case(i)
                0: if(data[23:16]!==8'h12) $fatal(1,"mux 0");
                1: if(data[23:16]!==8'h56) $fatal(1,"mux 1");
                2: if(data[23:16]!==8'h34) $fatal(1,"mux 2");
                3: if(data[23:16]!==8'h78) $fatal(1,"mux 3");
            endcase
        end
        dut.elapsed=32'hffffffff;
        usec=1; repeat(10000) tick();
        if(dut.elapsed!==0) $fatal(1,"elapsed wrap");
        $display("PASS UBI time-of-year RAM, counter mux, clear, 100 Hz and wrap");
        $finish;
    end
endmodule
