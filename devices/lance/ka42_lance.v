// KA42 LANCE register interface while stopped. Leave requests that
// require the descriptor DMA engine pending until it is connected.
module ka42_lance (
    input wire clk, reset, valid, write,
    input wire [31:0] address,
    input wire [15:0] wdata,
    input wire [1:0] size,
    output wire ready,
    output wire [15:0] rdata
);
    reg [1:0] rap;
    reg [15:0] csr1, csr2, csr3;
    reg ie;
    wire pointer = address == 32'h200e0004;
    wire command = write && rap == 0 && !wdata[2] && |(wdata & 16'h000b);
    assign ready = size == 1 && (pointer || (address == 32'h200e0000 && !command));
    assign rdata = pointer ? {14'b0,rap} :
                   rap == 1 ? csr1 : rap == 2 ? csr2 : rap == 3 ? csr3 :
                   {9'b0,ie,6'h04};
    always @(posedge clk) begin
        if (reset) begin
            rap <= 0;
            csr1 <= 0;
            csr2 <= 0;
            csr3 <= 0;
            ie <= 0;
        end else if (valid && ready && write) begin
            if (pointer) rap <= wdata[1:0];
            else case (rap)
                0: ie <= wdata[6];
                1: csr1 <= wdata;
                2: csr2 <= wdata;
                3: csr3 <= wdata;
            endcase
        end
    end
endmodule
