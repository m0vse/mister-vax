// 8251A register/character interface. Character endpoints represent the
// external serial link; bit-level baud clocks and synchronous data are absent.
// Intel 1979 Peripheral Design Handbook, 8251A mode/command/status definitions.
module ka750_rdm_uart8251 (
    input wire clk, reset,
    input wire rd, wr, control,
    input wire [7:0] data_in,
    output wire [7:0] data_out,
    input wire cts, dsr,
    input wire rx_valid,
    input wire [7:0] rx_data,
    input wire rx_parity_error, rx_framing_error, rx_break,
    output wire rx_enabled,
    output wire tx_valid,
    output wire [7:0] tx_data,
    input wire tx_ready,
    output wire tx_irq, rx_irq, dtr, rts,
    output reg [7:0] mode, command
);
    reg [1:0] phase;
    reg [7:0] receive_data, holding_data, shift_data;
    reg receive_full, holding_full, shift_full;
    reg parity_error, framing_error, overrun, break_seen;
    wire receive_read = rd && !control;
    wire transmit_accept = tx_valid && tx_ready;
    wire holding_to_shift = holding_full && (!shift_full || transmit_accept) && cts && command[0];
    assign rx_enabled = phase == 3 && command[2];
    // 8251A TxEN and CTS gate transfer from holding to shift.
    // A command change cannot retract a character already in flight.
    assign tx_valid = shift_full && !command[3];
    assign tx_data = shift_data;
    assign tx_irq = !holding_full && cts && command[0] && phase == 3;
    assign rx_irq = receive_full;
    assign dtr = command[1];
    assign rts = command[5];
    assign data_out = control ? {dsr, break_seen, framing_error, overrun,
                                 parity_error, !holding_full && !shift_full,
                                 receive_full, !holding_full} : receive_data;
    always @(posedge clk) begin
        if (reset || (wr && control && phase == 3 && data_in[6])) begin
            phase <= 0;
            mode <= 0;
            command <= 0;
            receive_data <= 0;
            holding_data <= 0;
            shift_data <= 0;
            receive_full <= 0;
            holding_full <= 0;
            shift_full <= 0;
            parity_error <= 0;
            framing_error <= 0;
            overrun <= 0;
            break_seen <= 0;
        end else begin
            if (wr && control) begin
                case (phase)
                    0: begin
                        mode <= data_in;
                        phase <= data_in[1:0] == 0 ? 1 : 3;
                    end
                    1: phase <= mode[7] ? 3 : 2;
                    2: phase <= 3;
                    3: begin
                        command <= data_in;
                        if (data_in[4]) begin
                            parity_error <= 0;
                            framing_error <= 0;
                            overrun <= 0;
                        end
                    end
                endcase
            end
            if (receive_read) receive_full <= 0;
            if (rx_valid && rx_enabled) begin
                if (receive_full && !receive_read) overrun <= 1;
                receive_data <= rx_data;
                receive_full <= 1;
                if (rx_parity_error) parity_error <= 1;
                if (rx_framing_error) framing_error <= 1;
                break_seen <= rx_break;
            end
            if (transmit_accept) shift_full <= 0;
            if (holding_to_shift) begin
                shift_data <= holding_data;
                shift_full <= 1;
                holding_full <= 0;
            end
            if (wr && !control) begin
                holding_data <= data_in;
                holding_full <= 1;
            end
        end
    end
endmodule
