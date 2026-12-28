// Two raw images, 512-byte sectors, byte-wide MiSTer image port.
// HPS writes bytes into the buffer on READ. On WRITE the host DMA
// fills the same RAM and HPS clocks bytes out with sd_buff_addr.
module ka750_disk(
    input wire clk, reset, drive, readonly,
    input wire [1:0] mount,
    input wire [63:0] size,
    output wire [31:0] blocks,
    output wire [1:0] media,
    output wire protected_media,
    input wire fetch, flush, stage,
    input wire [15:0] stage_data,
    input wire [31:0] lba,
    input wire [7:0] index,
    output reg [15:0] word_data,
    output wire ready, failed, stage_ready,
    output wire [1:0] rd, send,
    output reg [7:0] out_byte,
    output reg [31:0] sector,
    input wire [1:0] ack,
    input wire wr,
    input wire [13:0] addr,
    input wire [7:0] data
);
    localparam DRAIN=0, IDLE=1, ISSUE=2, RECEIVE=3, VALID=4, ERROR=5,
               OFFER=6, TRANSMIT=7;
    reg [2:0] state;
    reg [15:0] buffer [0:255];
    reg [7:0] low, last_index;
    reg [9:0] count;
    reg malformed;
    // img_size and img_readonly are shared and valid on img_mounted.
    // Only one MSCP command owns the sector buffer at a time.
    reg [31:0] capacity [0:1];
    reg [1:0] protection;
    genvar unit;
    generate for(unit=0;unit<2;unit=unit+1) begin : drives
        always @(posedge clk) begin
            if(reset || mount[unit]) begin
                capacity[unit]<=reset || |size[63:41] || |size[8:0] ? 0 : size[40:9];
                protection[unit]<=reset || readonly;
            end
        end
        assign media[unit]=capacity[unit]!=0 && !reset && !mount[unit];
    end endgenerate
    assign blocks=capacity[drive];
    assign protected_media=protection[drive];
    wire present=media[drive];
    wire [1:0] selected=drive ? 2'b10 : 2'b01;
    wire acknowledged=ack[drive];
    assign rd = present && fetch && state==ISSUE ? selected : 0;
    assign send = present && flush && !protected_media && state==OFFER ? selected : 0;
    assign stage_ready = present && !protected_media && state==IDLE && ack==0;
    assign ready = present && state==VALID;
    assign failed = state==ERROR || !present;
    wire sending = state==OFFER || state==TRANSMIT;
    wire [7:0] read_index = sending ? addr[8:1] : index;
    wire receive_byte = (state==ISSUE || state==RECEIVE) && acknowledged && wr;
    // One synchronous RAM read port. The host adapter holds each
    // buffer address for at least one clock before sampling its byte.
    reg high_byte, pad;
    always @* out_byte = pad ? 8'd0 : high_byte ? word_data[15:8] : word_data[7:0];
    always @(posedge clk) begin
        word_data<=buffer[read_index];
        high_byte<=addr[0];
        pad<=addr[8:1]>last_index;
        if(stage && stage_ready) begin
            buffer[index]<=stage_data;
            last_index<=index;
        end else if(receive_byte) begin
            if(addr[0]) buffer[addr[8:1]]<={data,low};
            else low<=data;
        end
    end
    always @(posedge clk) begin
        if(reset || mount[drive]) begin
            state<=DRAIN;
        end else case(state)
            DRAIN: if(ack==0) state<=IDLE;
            IDLE: if((fetch || flush) && ack==0 && present) begin
                sector<=lba;
                count<=0;
                malformed<=0;
                state<=lba>=blocks || (flush && protected_media) ? ERROR : flush ? OFFER : ISSUE;
            end
            ISSUE,RECEIVE: if(acknowledged) begin
                state<=RECEIVE;
                if(wr) begin
                    if(addr!={4'b0,count} || count>=512) malformed<=1;
                    count<=count+1'b1;
                end
            end else if(state==RECEIVE) state<=!fetch ? IDLE :
                malformed || count!=512 ? ERROR : VALID;
            else if(!fetch) state<=DRAIN;
            // hps_io command 18 has no per-byte read strobe. Count
            // consecutive addresses, allowing idle clocks. Address 0
            // precedes the first sample. Only the increment to 512
            // proves that the host clocked out byte 511.
            OFFER,TRANSMIT: if(acknowledged) begin
                state<=TRANSMIT;
                if(wr) malformed<=1;
                if(addr=={4'b0,count} && count<=512) count<=count+1'b1;
                else if(count==0 || addr!={4'b0,count-10'd1}) malformed<=1;
            end else if(state==TRANSMIT) state<=!flush ? IDLE :
                malformed || count!=513 ? ERROR : VALID;
            else if(!flush) state<=DRAIN;
            VALID,ERROR: if(!fetch && !flush) state<=IDLE;
            default: state<=DRAIN;
        endcase
    end
endmodule
