module ka42_autoboot_tb;
    bit clk,reset,enable=1,manual,tx_valid,take;
    bit [7:0] tx_data;
    wire valid;
    wire [7:0] data;
    ka42_autoboot #(.GAP(4)) dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; end
    endtask
    task send(input [23:0] bytes);
        begin
            tx_valid=1;
            tx_data=bytes[23:16]; tick();
            tx_data=bytes[15:8]; tick();
            tx_data=bytes[7:0]; tick();
            tx_valid=0; repeat(6) tick();
        end
    endtask
    task restart;
        begin reset=1; tick(); reset=0; end
    endtask
    initial begin
        restart(); send(">>>");
        if (!valid || data!="B") $fatal(1,"boot");
        repeat(5) tick();
        if (!valid || data!="B") $fatal(1,"backpressure");
        take=1; tick(); take=0; repeat(4) tick();
        if (!valid || data!=13) $fatal(1,"return");
        take=1; tick(); take=0; send(">>>");
        if (valid) $fatal(1,"booted twice");
        restart(); manual=1; tick(); manual=0; send(">>>");
        if (valid) $fatal(1,"key did not cancel");
        restart(); send("  ?"); send(">>>");
        if (valid) $fatal(1,"boot command at device selection");
        restart(); send("83 "); send(">>>");
        if (valid) $fatal(1,"ROM already booted");
        restart(); send("?06"); send(">>>");
        if (valid) $fatal(1,"HALT");
        enable=0; restart(); send(">>>");
        if (valid) $fatal(1,"disabled");
        $display("PASS KA42 initial prompt, guest HALT, manual override and backpressure");
        $finish;
    end
endmodule
