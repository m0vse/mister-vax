// Four memory-mapped RDM serial channels, F808-F80F. The owner supplies
// decoded select and byte strobes. Channel 0 CPU, 1 local, 2 tape, 3 remote.
module ka750_rdm_uart_bank (
    input wire clk, reset, select, rd, wr,
    input wire [2:0] address,
    input wire [7:0] data_in,
    output wire [7:0] data_out,
    input wire [3:0] cts, dsr, rx_valid, tx_ready,
    input wire [31:0] rx_data,
    input wire [3:0] rx_parity_error, rx_framing_error, rx_break,
    output wire [3:0] rx_enabled, tx_valid, tx_irq, rx_irq, dtr, rts,
    output wire [31:0] tx_data, modes, commands
);
    wire [7:0] read_data[0:3];
    assign data_out = read_data[address[2:1]];
    genvar channel;
    generate for (channel=0; channel<4; channel=channel+1) begin: uart
        ka750_rdm_uart8251 chip (
            .clk(clk), .reset(reset),
            .rd(select && rd && address[2:1] == channel),
            .wr(select && wr && address[2:1] == channel),
            .control(address[0]), .data_in(data_in), .data_out(read_data[channel]),
            .cts(cts[channel]), .dsr(dsr[channel]),
            .rx_valid(rx_valid[channel]), .rx_data(rx_data[channel*8+:8]),
            .rx_parity_error(rx_parity_error[channel]),
            .rx_framing_error(rx_framing_error[channel]), .rx_break(rx_break[channel]),
            .rx_enabled(rx_enabled[channel]), .tx_valid(tx_valid[channel]),
            .tx_data(tx_data[channel*8+:8]), .tx_ready(tx_ready[channel]),
            .tx_irq(tx_irq[channel]), .rx_irq(rx_irq[channel]),
            .dtr(dtr[channel]), .rts(rts[channel]),
            .mode(modes[channel*8+:8]), .command(commands[channel*8+:8])
        );
    end endgenerate
endmodule
