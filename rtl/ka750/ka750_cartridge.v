// MiSTer hps_io WIDE=0, BLKSZ=2, one read-only virtual drive.
// img_mounted is a notification, not the persistent presence signal.
// An image change invalidates the old sector even for a same-size swap.
module ka750_cartridge(
    input wire clk, reset, img_mounted,
    input wire [63:0] img_size,
    output wire mounted,
    output reg media_error,
    output wire [31:0] sd_lba,
    output wire [5:0] sd_blk_cnt,
    output wire sd_rd,
    input wire sd_ack, sd_buff_wr,
    input wire [13:0] sd_buff_addr,
    input wire [7:0] sd_buff_dout,
    input wire request,
    input wire [17:0] address,
    output wire ready,
    output reg [7:0] data
);
    localparam IDLE=0, REQUEST=1, RECEIVE=2, DRAIN=3;
    reg [1:0] state;
    reg present, valid, selected;
    reg [8:0] sector, offset;
    reg [9:0] count;
    reg malformed;
    reg [7:0] buffer [0:511];
    assign mounted = present && !img_mounted && !reset;
    assign sd_blk_cnt = 0;
    assign sd_lba = {23'b0,sector};
    assign sd_rd = mounted && state==REQUEST;
    wire hit = mounted && request && valid && address[17:9]==sector;
    assign ready = hit && selected && address[8:0]==offset;
    wire filling = mounted && sd_ack && (state==REQUEST || state==RECEIVE);
    always @(posedge clk) begin
        if (filling && sd_buff_wr) buffer[sd_buff_addr[8:0]] <= sd_buff_dout;
        if (hit) data <= buffer[address[8:0]];
        offset <= address[8:0];
        selected <= hit;
    end

    always @(posedge clk) begin
        if (reset || img_mounted) begin
            present <= !reset && img_size==64'd262144;
            media_error <= !reset && img_size!=0 && img_size!=64'd262144;
            valid <= 0;
            state <= DRAIN;
        end else case (state)
            DRAIN: if (!sd_ack) state <= IDLE;
            IDLE: if (request && mounted && !hit && !sd_ack) begin
                sector <= address[17:9];
                valid <= 0;
                count <= 0;
                malformed <= 0;
                state <= REQUEST;
            end
            REQUEST, RECEIVE: if (sd_ack) begin
                state <= RECEIVE;
                if (sd_buff_wr) begin
                    if (sd_buff_addr!={4'b0,count} || count>=512) malformed <= 1;
                    count <= count+1'b1;
                end
            end else if (state==RECEIVE) begin
                if (malformed || count!=512) begin
                    media_error <= 1;
                    present <= 0;
                end else valid <= 1;
                state <= IDLE;
            end
        endcase
    end
endmodule
