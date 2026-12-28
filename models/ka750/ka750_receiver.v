// 8N1 input with a single pending character. BIT_CLOCKS must be >= 4.
// A framing error discards the byte and waits for the line to idle.
module ka750_receiver #(parameter integer BIT_CLOCKS=434) (
    input wire clk, reset, rx, take,
    output reg valid,
    output reg [7:0] data,
    output reg overrun, framing
);
    localparam WIDTH = $clog2(BIT_CLOCKS);
    reg sync1, sync2;
    reg [WIDTH-1:0] timer;
    reg [3:0] phase;
    reg [7:0] shift;
    always @(posedge clk) begin
        if (reset) begin
            sync1 <= 1;
            sync2 <= 1;
            valid <= 0;
            overrun <= 0;
            framing <= 0;
            phase <= 0;
            timer <= 0;
            data <= 0;
        end else begin
            sync1 <= rx;
            sync2 <= sync1;
            if (take) begin
                valid <= 0;
                overrun <= 0;
            end
            if (phase == 0) begin
                if (!sync2) begin
                    timer <= WIDTH'(BIT_CLOCKS/2-1);
                    phase <= 1;
                end
            end else if (phase == 11) begin
                if (sync2) phase <= 0;
            end else if (timer != 0) timer <= timer-1'b1;
            else begin
                timer <= WIDTH'(BIT_CLOCKS-1);
                if (phase == 1) phase <= sync2 ? 0 : 2;
                else if (phase == 10) begin
                    framing <= !sync2;
                    phase <= sync2 ? 0 : 11;
                    if (sync2) begin
                        if (valid && !take) overrun <= 1;
                        else begin
                            valid <= 1;
                            data <= shift;
                        end
                    end
                end else begin
                    shift <= {sync2,shift[7:1]};
                    phase <= phase + 1'b1;
                end
            end
        end
    end
endmodule
