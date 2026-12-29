// Keep device time independent of CVAX throughput on the 20 MHz bridge.
module ka42_timebase(
    input wire clk,reset,advance,
    output wire tick_us
);
    reg [4:0] phase;
    reg [23:0] pending;
    wire elapsed=phase==19;
    // The machine clock is gated. Retain elapsed microseconds and deliver
    // at most one per accepted edge until the device clocks have caught up.
    assign tick_us=elapsed || |pending;
    always @(posedge clk) begin
        if (reset) begin
            phase<=0;
            pending<=0;
        end else begin
            phase<=elapsed ? 0 : phase+1'b1;
            if (elapsed && !advance && !(&pending)) pending<=pending+1'b1;
            if (!elapsed && advance && |pending) pending<=pending-1'b1;
        end
    end
endmodule
