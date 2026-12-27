// KC750 initializes TU58 with two INIT bytes then clears TxEN while
// the second byte is still shifting. It must finish exactly once.
module rdm_uart_tb;
    reg clk=0, reset=1, wr=0, control=0, tx_ready=0;
    reg [7:0] data_in;
    wire [7:0] tx_data, status;
    wire tx_valid, tx_irq;
    ka750_rdm_uart8251 uart(.clk(clk), .reset(reset), .wr(wr),
        .control(control), .data_in(data_in), .data_out(status), .rd(1'b0),
        .cts(1'b1), .dsr(1'b1), .rx_valid(1'b0), .rx_data(8'b0),
        .rx_framing_error(1'b0), .rx_parity_error(1'b0), .rx_break(1'b0),
        .tx_ready(tx_ready), .tx_valid(tx_valid), .tx_irq(tx_irq), .tx_data(tx_data));
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task send(input bit cmd, input [7:0] value);
        begin control=cmd; data_in=value; wr=1; tick(); wr=0; tick(); end
    endtask
    initial begin
        tick(); reset=0;
        send(1,'h6e); send(1,'h23);
        send(0,4); send(0,4);
        if(tx_valid!==1 || tx_data!==4 || tx_irq!==0) $fatal(1,"first INIT");
        tx_ready=1; tick(); tx_ready=0;
        send(1,'h36);
        if(tx_valid!==1 || tx_data!==4 || status[2]!==0) $fatal(1,"lost second INIT");
        tx_ready=1; tick(); tx_ready=0;
        if(status[2]!==1) $fatal(1,"TxEMPTY");
        send(1,'h33);
        if(tx_valid!==0 || tx_irq!==1) $fatal(1,"duplicate INIT");
        send(0,2);
        if(tx_data!==2 || tx_valid!==1) $fatal(1,"missing command");
        $display("PASS 8251 in-flight INIT across TxEN change");
        $finish;
    end
endmodule
