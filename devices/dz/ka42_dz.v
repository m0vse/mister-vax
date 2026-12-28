// KA42 serial controller CSR subset. CLR is a command, never stored.
// With the receive silo empty and no lines enabled the status bits are zero.
module ka42_dz (
    input wire clk, reset, valid, write,
    input wire [31:0] address,
    input wire [15:0] wdata,
    input wire [1:0] size,
    output wire ready, clear,
    output wire [31:0] rdata,
    output reg [63:0] lines
);
    reg [15:0] control;
    wire csr = address == 32'h200a0000;
    wire lpr = address == 32'h200a0004;
    assign ready = (csr && size != 3) || (lpr && write && size == 1);
    assign clear = valid && ready && csr && write && wdata[4];
    assign rdata = {16'b0,control};
    always @(posedge clk) begin
        if (reset || clear) lines <= 0;
        else if (valid && ready && lpr) lines[{wdata[1:0],4'b0} +: 16] <= wdata[15:0];
        if (reset) control <= 0;
        else if (valid && ready && csr && write)
            control <= (wdata[15:0] & 16'h1028) |
                       (size == 0 && !clear ? control & 16'h1000 : 16'b0);
    end
endmodule
