// CMT098 table 3 (scan p.64), INIT.MIC 7E1-7E4 and TU58 interrupt
// flow (scan p.936). Byte handshakes on the transport side. The drive
// holds rx_valid until rx_ready and consumes tx_data on tx_valid && tx_ready.
module ka750_tu58(
    input wire clk, reset, io_init,
    input wire [1:0] trar,
    input wire read_reg, write_reg,
    input wire [31:0] wbus,
    output wire [31:0] read_data,
    output wire irq,
    input wire [7:0] rx_data,
    input wire rx_valid,
    output wire rx_ready,
    output reg [7:0] tx_data,
    output reg tx_valid, start_break,
    input wire tx_ready
);
    reg [7:0] buffer_in;
    reg done, rx_ie, tx_ie, tx_irq, cold;
    wire consume = read_reg && trar==0;
    wire send = write_reg && trar==0;
    wire csr = write_reg && trar==3;
    wire ready = !tx_valid;
    assign rx_ready = !reset && !io_init && (!done || consume);
    assign irq = (done && rx_ie) || (tx_ie && tx_irq);
    wire [7:0] selected = trar==0 ? buffer_in :
                          trar==1 ? {ready,tx_ie,6'b0} :
                          trar==2 ? {done,rx_ie,6'b0} :
                                    {cold,1'b0,tx_irq,5'b0};
    assign read_data = {8'b0,selected,16'b0};

    // IOINIT is asserted during the power-up delay and again after MV.
    // It must not undo BO.COLD_START_FLAG's read/modify/write.
    always @(posedge clk) begin
        if (reset) cold <= 1;
        else if (csr) cold <= wbus[23];
        if (reset || io_init) begin
            done <= 0;
            rx_ie <= 0;
            tx_ie <= 0;
            tx_irq <= 0;
            tx_valid <= 0;
            start_break <= 0;
            tx_data <= 0;
            buffer_in <= 0;
        end else begin
            if (rx_valid && rx_ready) begin
                buffer_in <= rx_data;
                done <= 1;
            end else if (consume) done <= 0;
            if (write_reg && trar==2) rx_ie <= wbus[22];
            if (write_reg && trar==1) tx_ie <= wbus[22];
            if (send && (ready || tx_ready)) begin
                tx_data <= wbus[23:16];
                tx_valid <= 1;
            end else if (tx_ready) tx_valid <= 0;
            // Acknowledge the latched transmitter request separately
            // from reading status. Re-enabling a ready port can request service.
            if ((csr && wbus[21]) || send || (write_reg && trar==1 && !wbus[22]))
                tx_irq <= 0;
            else if (write_reg && trar==1 && wbus[22] && !tx_ie && (ready || tx_ready))
                tx_irq <= 1;
            else if (tx_valid && tx_ready && tx_ie) tx_irq <= 1;
            if (csr && wbus[22]) start_break <= 0;
            else if (csr && wbus[20]) start_break <= 1;
        end
    end
endmodule
