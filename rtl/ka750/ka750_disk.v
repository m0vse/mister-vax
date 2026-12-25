// One raw image, 512-byte sectors, byte-wide MiSTer image port.
// HPS writes bytes into the buffer on READ. On WRITE the host DMA
// fills the same RAM and HPS clocks bytes out with sd_buff_addr.
module ka750_disk(
    input wire clk, reset, mount, readonly,
    input wire [63:0] size,
    output reg [31:0] blocks,
    output wire present,
    output reg protected_media,
    input wire fetch, flush, stage,
    input wire [15:0] stage_data,
    input wire [31:0] lba,
    input wire [7:0] index,
    output reg [15:0] word_data,
    output wire ready, failed, stage_ready,
    output wire rd, send,
    output reg [7:0] out_byte,
    output reg [31:0] sector,
    input wire ack, wr,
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
    assign present = blocks!=0 && !reset && !mount;
    assign rd = present && fetch && state==ISSUE;
    assign send = present && flush && !protected_media && state==OFFER;
    assign stage_ready = present && !protected_media && state==IDLE && !ack;
    assign ready = present && state==VALID;
    assign failed = state==ERROR || !present;
    wire sending = state==OFFER || state==TRANSMIT;
    wire [7:0] read_index = sending ? addr[8:1] : index;
    wire receive_byte = (state==ISSUE || state==RECEIVE) && ack && wr;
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
        if(reset || mount) begin
            blocks<=reset || |size[63:41] || |size[8:0] ? 0 : size[40:9];
            protected_media<=reset || readonly;
            state<=DRAIN;
        end else case(state)
            DRAIN: if(!ack) state<=IDLE;
            IDLE: if((fetch || flush) && !ack && present) begin
                sector<=lba;
                count<=0;
                malformed<=0;
                state<=lba>=blocks || (flush && protected_media) ? ERROR : flush ? OFFER : ISSUE;
            end
            ISSUE,RECEIVE: if(ack) begin
                state<=RECEIVE;
                if(wr) begin
                    if(addr!={4'b0,count} || count>=512) malformed<=1;
                    count<=count+1'b1;
                end
            end else if(state==RECEIVE) state<=!fetch ? IDLE :
                malformed || count!=512 ? ERROR : VALID;
            else if(!fetch) state<=DRAIN;
            // hps_io command 18 has no per-byte read strobe. Count
            // distinct consecutive addresses, allowing idle clocks.
            OFFER,TRANSMIT: if(ack) begin
                state<=TRANSMIT;
                if(wr) malformed<=1;
                if(addr=={4'b0,count} && count<512) count<=count+1'b1;
                else if(!(count==512 && addr==512) &&
                        (count==0 || addr!={4'b0,count-10'd1})) malformed<=1;
            end else if(state==TRANSMIT) state<=!flush ? IDLE :
                malformed || count!=512 ? ERROR : VALID;
            else if(!flush) state<=DRAIN;
            VALID,ERROR: if(!fetch && !flush) state<=IDLE;
            default: state<=DRAIN;
        endcase
    end
endmodule
