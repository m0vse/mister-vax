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
    output wire tx, tx_ready, interrupt_req
);
    localparam WIDTH = BIT_CLOCKS > 1 ? $clog2(BIT_CLOCKS) : 1;
    reg [WIDTH-1:0] timer;
    reg [3:0] remaining;
    reg [9:0] frame;
    // MPRCHM.MIC pp.861,869 and IANDE.MIC pp.939-940.
    // RX stays pending until the character is taken. TX has a
    // separate latch cleared by CONREGS bit 5 with CRAR=3.
    reg rx_ie, tx_ie, tx_pending;
    assign interrupt_req = (rx_ie && rx_valid) || (tx_ie && tx_pending);
    always @(posedge clk) begin
        if (reset) begin
            rx_ie <= 0;
            tx_ie <= 0;
            tx_pending <= 0;
        end else begin
            if (remaining==1 && timer==0) tx_pending <= 1;
            if (write_enable) case (crar)
                0: if (tx_ready) tx_pending <= 0;
                1: begin
                    tx_ie <= write_data[22];
                    if (!tx_ie && write_data[22] && tx_ready) tx_pending <= 1;
                end
                2: rx_ie <= write_data[22];
                3: if (write_data[21]) tx_pending <= 0;
            endcase
        end
    end
    assign tx = frame[0];
    assign tx_ready = remaining == 0;
    assign rx_take = read_enable && crar == 0 && rx_valid;

    always @* begin
        read_data = 0;
        case (crar)
            0: read_data[23:16] = rx_data;
            1: read_data[23:22] = {tx_ready,tx_ie};
            2: read_data[23:22] = {rx_valid,rx_ie};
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
