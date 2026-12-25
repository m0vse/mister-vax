// Aligned physical longwords to MiSTer's 64-bit DDR3 port. The board
// wrapper supplies an independently reserved 16 MiB-aligned base window.
// reset resets both sides of the bus. cpu_reset drains accepted reads.
// Hold the CPU request until ready or fault, then drop it or advance.
module ka750_ddram(
    input wire clk, reset, cpu_reset,
    input wire [7:0] base_page,
    input wire [24:0] installed_bytes,
    input wire request, writing,
    input wire [3:0] lanes,
    input wire [31:0] address, write_data,
    output wire ready, fault,
    output wire [31:0] read_data,
    output wire DDRAM_CLK,
    input wire DDRAM_BUSY,
    output wire [7:0] DDRAM_BURSTCNT,
    output wire [28:0] DDRAM_ADDR,
    input wire [63:0] DDRAM_DOUT,
    input wire DDRAM_DOUT_READY,
    output wire DDRAM_RD,
    output wire [63:0] DDRAM_DIN,
    output wire [7:0] DDRAM_BE,
    output wire DDRAM_WE
);
    localparam IDLE=2'd0, ISSUE=2'd1, WAIT_DATA=2'd2;
    reg [1:0] state;
    reg discard, upper, write_cmd;
    reg [3:0] enables;
    reg [28:0] location;
    reg [31:0] payload;
    wire invalid = |address[31:24] || |address[1:0] ||
                   {1'b0,address[23:2],2'b11} >= installed_bytes;
    assign fault = !reset && !cpu_reset && state==IDLE && request && invalid;
    assign DDRAM_CLK = clk;
    assign DDRAM_BURSTCNT = 8'd1;
    assign DDRAM_ADDR = location;
    assign DDRAM_DIN = {payload,payload};
    assign DDRAM_BE = !write_cmd ? 8'hff : upper ? {enables,4'b0} : {4'b0,enables};
    assign DDRAM_RD = !reset && state==ISSUE && !write_cmd;
    assign DDRAM_WE = !reset && state==ISSUE && write_cmd;
    wire accepted = state==ISSUE && !DDRAM_BUSY;
    wire response = DDRAM_DOUT_READY && (state==WAIT_DATA || (accepted && !write_cmd));
    assign ready = !reset && !cpu_reset && !discard && (response || (accepted && write_cmd));
    assign read_data = upper ? DDRAM_DOUT[63:32] : DDRAM_DOUT[31:0];

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            discard <= 0;
        end else if (state==IDLE) begin
            discard <= 0;
            if (request && !invalid && !cpu_reset) begin
                location <= {base_page,address[23:3]};
                upper <= address[2];
                payload <= write_data;
                enables <= lanes;
                write_cmd <= writing;
                state <= ISSUE;
            end
        end else begin
            if (cpu_reset) discard <= 1;
            if (accepted) state <= write_cmd ? IDLE : WAIT_DATA;
            if (response) state <= IDLE;
        end
    end
endmodule
