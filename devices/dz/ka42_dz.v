// KA42 serial controller CSR subset. CLR is a command, never stored.
// With the receive silo empty and no lines enabled the status bits are zero.
module ka42_dz (
    input wire clk, reset, valid, write,
    input wire [31:0] address,
    input wire [15:0] wdata,
    input wire [1:0] size,
    output wire ready, clear,
    output wire [31:0] rdata,
    output reg [63:0] lines,
    output wire tx_ready, rx_ready,
    input wire rx_valid,
    input wire [1:0] rx_channel,
    input wire [7:0] rx_data,
    output wire rx_accept, tx_valid,
    output wire [1:0] tx_channel,
    output wire [7:0] tx_data
);
    reg [15:0] control, tx_control;
    // Select an enabled line when the scanner is running. TDR consumes
    // ready until the next service opportunity.
    reg [3:0] busy;
    reg [15:0] silo;
    assign rx_ready = control[5] && silo[15];
    wire [1:0] tx_line = tx_control[0] ? 0 : tx_control[1] ? 1 : tx_control[2] ? 2 : 3;
    wire [15:0] status = control | {tx_ready,5'b0,tx_ready ? tx_line : 2'b0,rx_ready,7'b0};
    wire tdr = address == 32'h200a000c && write && size <= 1;
    // TDR high byte controls break independently of character transmission.
    // No external line modem is attached, so MSR reads return zero.
    wire tdr_hi = address == 32'h200a000d && size == 0;
    wire msr = !write && ((address == 32'h200a000c && size <= 1) || tdr_hi);
    wire csr = address == 32'h200a0000;
    wire high = size == 0 && address[0];
    wire lpr = address == 32'h200a0004 || (high && address == 32'h200a0005);
    wire tcr = address == 32'h200a0008;
    wire csr_hi = high && address == 32'h200a0001;
    wire tcr_hi = high && address == 32'h200a0009;
    // Writing TCR updates TRDY even with the scanner stopped (KA42
    // console line probe). Clearing MSE drops the previous indication.
    reg tcr_updated;
    always @(posedge clk) begin
        if (reset || clear || (valid && write && (csr || csr_hi))) tcr_updated <= 0;
        else if (valid && write && ready && (tcr || tcr_hi)) tcr_updated <= 1;
    end
    assign tx_ready = (control[5] || tcr_updated) && |tx_control[3:0] && busy == 0;
    wire [15:0] current = (csr || csr_hi) ? control : tx_control;
    wire [15:0] merged = size != 0 ? wdata :
                         high ? {wdata[7:0],current[7:0]} : {current[15:8],wdata[7:0]};
    wire [15:0] read_data = (csr || csr_hi) ? status : lpr ? silo : tx_control;
    assign ready = msr || tdr_hi || tdr || ((csr || tcr) && size != 3) || csr_hi || tcr_hi || (lpr && (size == 1 || (!write && size == 0)));
    assign clear = valid && ready && csr && write && wdata[4];
    assign rdata = msr ? 0 : size != 0 ? {16'b0,read_data} : {24'b0,high ? read_data[15:8] : read_data[7:0]};
    // Host-side byte interface. A producer holds its byte until accepted.
    assign rx_accept = !reset && !clear && control[5] && !control[3] &&
                       lines[{rx_channel,4'hc}] && !silo[15] && !(valid && lpr && !write);
    assign tx_valid = valid && tdr && tx_ready && control[5] && !control[3];
    assign tx_channel = tx_line;
    assign tx_data = wdata[7:0];
    always @(posedge clk) begin
        if (reset || clear || (valid && ready && lpr && !write)) silo <= 0;
        else if (rx_valid && rx_accept) silo <= {6'b100000,rx_channel,rx_data};
        else if (valid && tdr && tx_ready && control[3] && lines[{tx_line,4'hc}])
            silo <= {6'b100000,tx_line,wdata[7:0]};
        if (reset || clear) busy <= 0;
        else if (valid && tdr) busy <= 15;
        else if (busy != 0) busy <= busy - 1'b1;
        if (reset || clear) begin
            lines <= 0;
            control <= 0;
            tx_control <= 0;
        end else if (valid && ready && write) begin
            if (lpr) lines[{wdata[1:0],4'b0} +: 16] <= wdata;
            // TIE and RIE are readable enables. Interrupt delivery is separate.
            if (csr || csr_hi) control <= merged & 16'h5068;
            if (tcr || tcr_hi) tx_control <= merged & 16'h0f0f;
        end
    end
endmodule
