// The HPS can write a complete line at 115200 while the guest polls one
// DZ character at a time. Keep that burst on the ungated system clock.
module ka42_uart_rx #(parameter integer BIT_CLOCKS=87)(
    input wire clk,reset,rx,take,
    output wire valid,
    output wire [7:0] data
);
    reg [7:0] bytes[0:127];
    reg [7:0] head,tail;
    wire waiting;
    wire [7:0] next_byte;
    wire full=tail=={~head[7],head[6:0]};
    wire push=waiting && !full;
    assign valid=head!=tail;
    assign data=bytes[head[6:0]];
    ka750_receiver #(.BIT_CLOCKS(BIT_CLOCKS)) receiver(
        .clk(clk),.reset(reset),.rx(rx),.valid(waiting),.data(next_byte),.take(push));
    always @(posedge clk) begin
        if (reset) begin head<=0; tail<=0; end
        else begin
            if (push) begin
                bytes[tail[6:0]]<=next_byte;
                tail<=tail+1'b1;
            end
            if (valid && take) head<=head+1'b1;
        end
    end
endmodule
