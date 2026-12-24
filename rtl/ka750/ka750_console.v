// Console register selection from CMT098 CONSOL.MIC CN.TYPE.CHAR and
// CN.GET.CHAR. The serial pin uses 8N1 with a caller-selected divisor.
// TXRDY is conservative: wait until the stop bit has finished.
module ka750_console #(parameter integer BIT_CLOCKS=434) (
    input wire clk, reset,
    input wire [1:0] crar,
    input wire read_enable, write_enable,
    input wire [31:0] write_data,
    output reg [31:0] read_data,
    input wire rx_valid,
    input wire [7:0] rx_data,
    output wire rx_take,
    output wire tx, tx_ready
);
    localparam WIDTH = BIT_CLOCKS > 1 ? $clog2(BIT_CLOCKS) : 1;
    reg [WIDTH-1:0] timer;
    reg [3:0] remaining;
    reg [9:0] frame;
    assign tx = frame[0];
    assign tx_ready = remaining == 0;
    assign rx_take = read_enable && crar == 0 && rx_valid;

    always @* begin
        read_data = 0;
        case (crar)
            0: read_data[23:16] = rx_data;
            1: read_data[23] = tx_ready;
            2: read_data[23] = rx_valid;
            default: ;
        endcase
    end

    always @(posedge clk) begin
        if (reset) begin
            timer <= 0;
            remaining <= 0;
            frame <= 10'h3ff;
        end else if (tx_ready) begin
            if (write_enable && crar == 0) begin
                frame <= {1'b1,write_data[23:16],1'b0};
                timer <= WIDTH'(BIT_CLOCKS-1);
                remaining <= 10;
            end
        end else if (timer == 0) begin
            frame <= {1'b1,frame[9:1]};
            timer <= WIDTH'(BIT_CLOCKS-1);
            remaining <= remaining-1'b1;
        end else timer <= timer-1'b1;
    end
endmodule
