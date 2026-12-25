// The DD ROM sends '@' before the preceding console LF clears the line.
module tx_holding_tb;
    reg clk=0,reset=1,put=0;
    reg [7:0] ch;
    wire tx,ready,valid,bad,overrun;
    wire [7:0] received;
    integer count=0;
    always #1 clk=~clk;
    ka750_console #(.BIT_CLOCKS(174)) console(.clk(clk),.reset(reset),.crar(2'd0),
        .write_enable(put),.write_data({8'b0,ch,16'b0}),.read_enable(1'b0),
        .rx_data(8'b0),.rx_valid(1'b0),.tx(tx),.tx_ready(ready));
    ka750_receiver #(.BIT_CLOCKS(174)) monitor(.clk(clk),.reset(reset),.rx(tx),
        .valid(valid),.data(received),.take(valid),.framing(bad),.overrun(overrun));
    always @(posedge clk) if(!reset) begin
        if(bad || overrun) $fatal(1,"serial framing");
        if(valid) begin
            if(received!==(count==0 ? 8'd10 : 8'h40)) $fatal(1,"byte %h",received);
            count<=count+1;
        end
    end
    initial begin
        repeat(3) @(negedge clk);
        reset=0; put=1;ch=10;
        @(negedge clk);put=0;
        repeat(137) @(negedge clk);
        if(ready) $fatal(1,"expected busy UART");
        put=1;ch="@";
        @(negedge clk);put=0;
        repeat(3400) @(negedge clk);
        if(count!=2 || !ready) $fatal(1,"missing TXDB holding byte");
        $display("PASS overlapped DD bootstrap and console TXDB writes");
        $finish;
    end
endmodule
