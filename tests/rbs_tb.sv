module rbs_tb;
    reg clk=0,reset=1,commit=0,fetch=0,clear_pointer=0;
    reg [4:0] ms=0;
    reg [3:0] rnum=0;
    reg [1:0] size=0;
    wire [3:0] value,restored_register;
    wire [1:0] status;
    ka750_rbs dut(.*);
    task tick;
        begin #1; clk=1; #1; clk=0; #1; end
    endtask
    integer i;
    initial begin
        tick(); reset=0;commit=1;
        for(i=0;i<8;i=i+1) begin
            ms=5'h1e; #1;
            if(value!==i[3:0] || status!==(i==0 ? 2'd1 : 2'd0)) $fatal(1,"pointer %d",i);
            ms=5'h14+i[0]; rnum=i+4; size=i[1:0]; tick();
        end
        ms=5'h1c;
        for(i=0;i<8;i=i+1) begin
            #1;
            if(restored_register!==(i<2 ? i+10 : i+4) ||
               value!==(4'd1 << (i<2 ? i+2 : i[1:0])) ||
               status!=={i[0],1'b0}) $fatal(1,"entry %d",i);
            tick();
        end
        ms=5'h14;tick();commit=0;tick();ms=5'h1e;#1;
        if(value!==1) $fatal(1,"stalled push");
        commit=1;fetch=1;tick();
        if(value!==0) $fatal(1,"fetch");
        $display("PASS DC616 backup stack count, size, status and word selects");
        $finish;
    end
endmodule
