// Aligned physical longwords to MiSTer's 64-bit DDR3 port. The board
// wrapper supplies an even 16 MiB base page. ECC uses the adjacent page too.
// reset resets both sides of the bus. cpu_reset drains accepted reads.
// Hold the CPU request until ready or fault, then drop it or advance.
module ka750_ddram #(parameter WITH_ECC=0) (
    output wire array_read, array_write, array_merge,
    output wire [23:0] array_address,
    output wire [31:0] array_data,
    output wire [6:0] array_checks,
    input wire [31:0] checked_data,
    input wire rds_status,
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
    localparam IDLE=2'd0, ISSUE=2'd1, WAIT_DATA=2'd2, CHECK=2'd3;
    reg [63:0] row;
    reg merge;
    wire [6:0] generated;
    reg [1:0] state;
    reg discard, upper, write_cmd;
    reg [3:0] enables;
    reg [28:0] location;
    reg [31:0] payload;
    wire [31:0] byte_mask={{8{enables[3]}},{8{enables[2]}},{8{enables[1]}},{8{enables[0]}}};
    // Store one longword and its seven check bits per physical beat.
    // A2 selects the DDR page, leaving the DEUNA mailbox above 14 MiB
    // untouched. Zero-filled DDR represents a good all-zero longword.
    assign array_address={location[20:0],upper,2'b00};
    assign array_data=row[31:0];
    assign array_checks=write_cmd ? generated : row[38:32]^7'h3c;
    assign array_merge=merge;
    generate if(WITH_ECC) begin: encode
        ka750_ms750_ecc encoder(.data(payload),.checks(7'b0),.generated(generated),
            .syndrome(),.single_error(),.double_error(),.corrected());
    end else begin: packed_ddr
        assign generated=0;
    end endgenerate
    wire invalid = |address[31:24] || |address[1:0] ||
                   {1'b0,address[23:2],2'b11} >= installed_bytes;
    assign fault = !reset && !cpu_reset && state==IDLE && request && invalid;
    assign DDRAM_CLK = clk;
    assign DDRAM_BURSTCNT = 8'd1;
    assign DDRAM_ADDR = location;
    assign DDRAM_DIN = WITH_ECC ? {25'b0,generated^7'h3c,payload} : {payload,payload};
    assign DDRAM_BE = WITH_ECC ? 8'hff : !write_cmd ? 8'hff : upper ? {enables,4'b0} : {4'b0,enables};
    assign DDRAM_RD = !reset && state==ISSUE && !write_cmd;
    assign DDRAM_WE = !reset && state==ISSUE && write_cmd;
    wire accepted = state==ISSUE && !DDRAM_BUSY;
    wire response = DDRAM_DOUT_READY && (state==WAIT_DATA || (accepted && !write_cmd));
    wire valid = !reset && !cpu_reset && !discard;
    assign array_read = WITH_ECC && valid && state==CHECK;
    assign array_write = WITH_ECC && valid && accepted && write_cmd;
    assign ready = valid && ((WITH_ECC ? (state==CHECK && (!merge || rds_status)) : response) ||
                             (accepted && write_cmd));
    assign read_data = WITH_ECC ? checked_data : upper ? DDRAM_DOUT[63:32] : DDRAM_DOUT[31:0];

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            discard <= 0;
        end else if (state==IDLE) begin
            discard <= 0;
            if (request && !invalid && !cpu_reset) begin
                location <= {base_page[7:1],WITH_ECC ? address[2] : base_page[0],address[23:3]};
                merge <= WITH_ECC && writing && !(&lanes);
                upper <= address[2];
                payload <= write_data;
                enables <= lanes;
                write_cmd <= writing && (!WITH_ECC || &lanes);
                state <= ISSUE;
            end
        end else begin
            if (cpu_reset) discard <= 1;
            if (accepted) state <= write_cmd ? IDLE : WAIT_DATA;
            if (response) begin
                row <= DDRAM_DOUT;
                state <= WITH_ECC ? CHECK : IDLE;
            end
            if (state==CHECK) begin
                if(valid && merge && !rds_status) begin
                    payload <= (payload & byte_mask) | (checked_data & ~byte_mask);
                    write_cmd <= 1;
                    state <= ISSUE;
                end else state <= IDLE;
            end
        end
    end
endmodule
