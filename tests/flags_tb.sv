// EK-GA750-RM-001 scan p.261, status flag input priority.
module flags_tb;
    reg clk=0, reset=1, execute=1;
    reg [79:0] word=0;
    reg [5:0] but_code=0;
    ka750_flow dut(.resolved_wbus(32'b0),.fpa_present(1'b0),.clk(clk),.reset(reset),.execute(execute),.word(word),
        .but_code(but_code),.pc_after_stream(0),.mbus(0),.rbus(0),
        .console_data(0),.memscr(0),.status_data(0),.tu58_data(0));
    wire [5:0] flags={dut.stack_flag,dut.noint,dut.flag3,dut.flag2,dut.flag1,dut.flag0};
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    integer decode,i;
    initial begin
        tick(); reset=0;
        for(decode=4;decode<=5;decode=decode+1) begin
            but_code=0;
            for(i=0;i<6;i=i+1) begin
                word[75:71]=8+i;
                tick();
            end
            but_code=decode;
            execute=0; tick();
            if(flags!==6'h3f) $fatal(1,"stalled decode changed flags");
            execute=1; tick();
            if(flags!==0) $fatal(1,"BUT %d did not override MISC",decode);
        end
        $display("PASS status flags hold on stall and clear on both instruction decodes");
        $finish;
    end
endmodule
