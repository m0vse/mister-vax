module ka42_uart_rx_tb;
    bit clk, reset=1, rx=1, take;
    wire valid;
    wire [7:0] data;
    ka42_uart_rx #(.BIT_CLOCKS(174)) dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; end
    endtask
    task send_byte(input [7:0] value);
        begin
            rx=0; repeat(174) tick();
            for(integer i=0;i<8;i=i+1) begin rx=value[i]; repeat(174) tick(); end
            rx=1; repeat(174) tick();
        end
    endtask
    task read_byte(input [7:0] expected);
        begin
            repeat(5) tick();
            if (!valid || data!==expected) $fatal(1,"expected %h, got %h",expected,data);
            take=1; tick(); take=0;
        end
    endtask
    localparam [55:0] command={8'h0d,"0AKD B"};
    initial begin
        repeat(4) tick();
        reset=0;
        for(integer i=0;i<7;i=i+1) send_byte(command[i*8+:8]);
        repeat(20000) tick();
        for(integer i=0;i<7;i=i+1) read_byte(command[i*8+:8]);
        for(integer pass=0;pass<3;pass=pass+1) begin
            for(integer i=0;i<128;i=i+1) send_byte(i[7:0]);
            for(integer i=0;i<128;i=i+1) read_byte(i[7:0]);
            if (valid) $fatal(1,"queue did not empty");
        end
        send_byte(8'hff); reset=1; tick();
        if (valid) $fatal(1,"stale input after reset");
        $display("PASS KA42 UART boot command, stalled receiver, full queue, wrap and reset");
        $finish;
    end
endmodule
