module serial_byte_tb #(parameter integer FRAME=3);
    reg clk=0, reset=1, in_valid=0, out_ready=0;
    reg [7:0] in_data=8'ha5;
    wire in_ready, out_valid;
    wire [7:0] out_data;
    ka750_serial_byte #(.FRAME_CLOCKS(FRAME)) dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task wait_frame(input [7:0] expected);
        begin
            repeat (FRAME-1) begin
                if ({out_valid,in_ready}!==0) $fatal(1,"short frame");
                tick();
            end
            if ({out_valid,out_data}!=={1'b1,expected}) $fatal(1,"frame");
        end
    endtask
    initial begin
        tick(); reset=0; in_valid=1; #1;
        if (!in_ready) $fatal(1,"idle");
        tick(); in_data=8'h39;
        wait_frame(8'ha5);
        repeat(5) begin
            tick();
            if ({in_ready,out_valid,out_data}!==10'h1a5) $fatal(1,"stalled");
        end
        out_ready=1; #1;
        if (!in_ready) $fatal(1,"turnaround");
        tick(); in_valid=0;
        wait_frame(8'h39);
        tick();
        if (out_valid || !in_ready) $fatal(1,"duplicate");
        in_valid=1; tick(); in_valid=0;
        reset=1; tick(); reset=0;
        repeat(FRAME+1) begin
            tick();
            if (out_valid || !in_ready) $fatal(1,"interrupted frame");
        end
        $display("PASS serial link at %d clocks per frame",FRAME);
        $finish;
    end
endmodule
