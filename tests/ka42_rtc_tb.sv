module ka42_rtc_tb;
    bit clk,startup=1;
    bit [64:0] rtc;
    bit [1:0] mode;
    wire load,epoch_1970;
    wire [55:0] seed;
    ka42_rtc dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; end
    endtask
    task check(input [1:0] convention,input [63:0] fields,input [55:0] expected);
        begin
            mode=convention; rtc={~rtc[64],fields}; #1;
            if (!load || seed!==expected) $fatal(1,"RTC %h -> %h, expected %h",fields,seed,expected);
            tick();
            if (load || epoch_1970!==(mode==2)) $fatal(1,"one-shot");
        end
    endtask
    initial begin
        rtc={1'b1,64'h4002261229163555}; #1;
        if (load) $fatal(1,"partial transfer");
        tick();
        check(0,64'h4002261229163555,{8'd26,8'd12,8'd29,8'd3,8'd16,8'd35,8'd55});
        check(2,64'h4002261229163555,{8'd56,8'd12,8'd29,8'd2,8'd16,8'd35,8'd55});
        check(1,64'h4004240229235959,{8'd82,8'd3,8'd1,8'd5,8'd23,8'd59,8'd59});
        check(0,64'h4004240229235959,{8'd24,8'd2,8'd29,8'd5,8'd23,8'd59,8'd59});
        check(1,64'h4002241231000000,{8'd83,8'd1,8'd1,8'd3,24'd0});
        mode=3; tick();
        if (load) $fatal(1,"guest");
        mode=0; rtc[47:0]=48'h230229125959; tick();
        if (load) $fatal(1,"invalid leap day");
        rtc[47:0]=48'h2602291c5959; tick();
        if (load) $fatal(1,"invalid BCD");
        startup=0; rtc[47:0]=48'h261229125959; tick();
        if (load) $fatal(1,"running guest");
        $display("PASS KA42 host calendar, DEC ordinal day, 1970 epoch and invalid RTC");
        $finish;
    end
endmodule
