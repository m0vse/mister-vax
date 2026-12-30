// Optional operator convenience. Never alter diagnostic results or
// firmware memory. A real key cancels the one cold-start BOOT command.
module ka42_autoboot #(parameter integer GAP=2000000)(
    input wire clk,reset,enable,manual,tx_valid,take,
    input wire [7:0] tx_data,
    output wire valid,
    output wire [7:0] data
);
    localparam WAITING=0, LETTER=1, RETURN_KEY=2, DONE=3;
    reg [1:0] state;
    reg [23:0] history;
    localparam WIDTH=$clog2(GAP+1);
    reg [WIDTH-1:0] delay_count;
    assign valid=enable && !manual && delay_count==0 && (state==LETTER || state==RETURN_KEY);
    assign data=state==LETTER ? "B" : 8'h0d;
    always @(posedge clk) begin
        if (reset) begin
            state<=WAITING; history<=0; delay_count<=0;
        end else if (manual || !enable) state<=DONE;
        else if (state==WAITING && tx_valid) begin
            history<={history[15:0],tx_data};
            // The boot-device question expects a name, not a command.
            if ({history,tx_data}=="?>>>" || {history[15:0],tx_data}=="83 " ||
                {history[15:0],tx_data}=="?06") state<=DONE;
            else if ({history[15:0],tx_data}==">>>") begin
                state<=LETTER; delay_count<=WIDTH'(GAP);
            end
        end else if (delay_count!=0) delay_count<=delay_count-1'b1;
        else if (valid && take) begin
            state<=state==LETTER ? RETURN_KEY : DONE;
            delay_count<=WIDTH'(GAP);
        end
    end
endmodule
