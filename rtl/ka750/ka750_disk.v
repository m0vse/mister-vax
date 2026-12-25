// One raw image, 512-byte sectors, byte-wide MiSTer image port.
// Buffer a whole sector before releasing any of its words to DMA.
module ka750_disk(
    input wire clk, reset, mount,
    input wire [63:0] size,
    output reg [31:0] blocks,
    output wire present,
    input wire fetch,
    input wire [31:0] lba,
    input wire [7:0] index,
    output reg [15:0] word_data,
    output wire ready, failed,
    output wire rd,
    output reg [31:0] sector,
    input wire ack, wr,
    input wire [13:0] addr,
    input wire [7:0] data
);
    localparam DRAIN=0, IDLE=1, ISSUE=2, RECEIVE=3, VALID=4, ERROR=5;
    reg [2:0] state;
    reg [15:0] buffer [0:255];
    reg [7:0] low;
    reg [9:0] count;
    reg malformed;
    assign present = blocks!=0 && !reset && !mount;
    assign rd = present && state==ISSUE;
    assign ready = present && state==VALID;
    assign failed = state==ERROR || !present;
    always @(posedge clk) begin
        word_data<=buffer[index];
        if((state==ISSUE || state==RECEIVE) && ack && wr) begin
            if(addr[0]) buffer[addr[8:1]]<={data,low};
            else low<=data;
        end
    end
    always @(posedge clk) begin
        if(reset || mount) begin
            blocks<=reset || |size[63:41] || |size[8:0] ? 0 : size[40:9];
            state<=DRAIN;
        end else case(state)
            DRAIN: if(!ack) state<=IDLE;
            IDLE: if(fetch && !ack && present) begin
                sector<=lba;
                count<=0;
                malformed<=0;
                state<=lba<blocks ? ISSUE : ERROR;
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
            VALID,ERROR: if(!fetch) state<=IDLE;
            default: state<=DRAIN;
        endcase
    end
endmodule
