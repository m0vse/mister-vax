module tu58_tb;
    reg clk=0, reset=1, io_init=0, read_reg=0, write_reg=0;
    reg [1:0] trar=3;
    reg [31:0] wbus;
    reg rx_valid=0, tx_ready=0;
    reg [7:0] rx_data;
    wire [7:0] tx_data;
    wire [31:0] read_data;
    wire irq, rx_ready, tx_valid, start_break;
    ka750_tu58 dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task put(input [1:0] regnum, input [7:0] value);
        begin
            trar=regnum; write_reg=1; wbus={8'hff,value,16'hffff};
            tick(); write_reg=0;
        end
    endtask
    task get(input [1:0] regnum, input [7:0] value);
        begin
            trar=regnum; read_reg=1; #1;
            if (read_data !== {8'b0,value,16'b0})
                $fatal(1,"TRAR %d expected %h got %h",trar,value,read_data);
            tick(); read_reg=0; #1;
        end
    endtask
    initial begin
        tick(); reset=0; get(3,'h80); put(3,'h10);
        if (!start_break) $fatal(1,"break");
        put(3,'h40); get(3,0);
        if (start_break) $fatal(1,"break clear");
        get(1,'h80); put(1,'h40); get(1,'hc0); get(3,'h20);
        if (!irq) $fatal(1,"ready interrupt");
        put(3,'h20); get(3,0);
        if (irq) $fatal(1,"transmit ack");
        put(0,'h5a); get(1,'h40);
        repeat(4) begin
            tick();
            if ({tx_valid,tx_data,irq} !== {1'b1,8'h5a,1'b0}) $fatal(1,"tx stall");
        end
        tx_ready=1; tick(); tx_ready=0; get(1,'hc0); get(3,'h20);
        if (tx_valid || !irq) $fatal(1,"tx complete");
        put(3,'h20);
        rx_valid=1; rx_data='ha5; tick(); rx_data='h3c;
        get(2,'h80);
        if (irq || rx_ready) $fatal(1,"rx held");
        put(2,'h40); get(2,'hc0);
        if (!irq) $fatal(1,"enable pending receive");
        get(0,'ha5); rx_valid=0; get(2,'hc0); get(0,'h3c);
        get(2,'h40);
        if (irq || !rx_ready) $fatal(1,"rx ack");
        put(0,'h55); put(3,'h10); io_init=1; tick(); io_init=0;
        get(3,0); get(1,'h80); get(2,0);
        if (irq || tx_valid || start_break) $fatal(1,"IOINIT");
        $display("PASS TU58 TRAR register map, break, interrupt requests, simultaneous receive and IOINIT");
        $finish;
    end
endmodule
