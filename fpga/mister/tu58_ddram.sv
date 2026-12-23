// Read-only TU58 media after HPS download. One cached 64-bit DDR word.
// Byte writes from HPS are held until the shared port accepts them.
module mister_tu58_ddram(
    input clk,power_reset,invalidate,
    input download_write,input [17:0] download_address,input [7:0] download_data,
    output download_wait,
    input media_request,input [17:0] media_address,
    output media_ready,output [7:0] media_data,
    input busy,input [63:0] dout,input dout_ready,
    output reg [28:0] address=0,output reg [63:0] din=0,
    output reg [7:0] be=0,output reg rd=0,we=0
);
    // Guest memory ends at byte 0x30dfffff, so this is disjoint.
    localparam [28:0] BASE=29'h61c0000;
    localparam IDLE=0,WRITE=1,READ_CMD=2,READ_WAIT=3;
    reg [1:0] state=IDLE;
    reg [14:0] cache_tag=0;
    reg [63:0] cache_data=0;
    reg cache_valid=0;
    assign download_wait=state!=IDLE;
    assign media_ready=cache_valid && cache_tag==media_address[17:3] && !invalidate;
    assign media_data=cache_data[media_address[2:0]*8 +:8];
    always @(posedge clk) begin
        if(power_reset) begin
            state<=IDLE;rd<=0;we<=0;cache_valid<=0;
        end else begin
            if(invalidate) cache_valid<=0;
            case(state)
                IDLE: if(download_write) begin
                    address<=BASE+{14'b0,download_address[17:3]};
                    din<={8{download_data}};
                    be<=8'b1<<download_address[2:0];
                    we<=1;cache_valid<=0;state<=WRITE;
                end else if(media_request && !media_ready && !invalidate) begin
                    address<=BASE+{14'b0,media_address[17:3]};
                    be<=8'hff;rd<=1;cache_tag<=media_address[17:3];
                    cache_valid<=0;state<=READ_CMD;
                end
                WRITE: if(!busy) begin
                    we<=0;state<=IDLE;
                end
                READ_CMD: if(!busy) begin
                    rd<=0;
                    if(dout_ready) begin
                        cache_data<=dout;cache_valid<=!invalidate;state<=IDLE;
                    end else state<=READ_WAIT;
                end
                READ_WAIT: if(dout_ready) begin
                    cache_data<=dout;cache_valid<=!invalidate;state<=IDLE;
                end
            endcase
        end
    end
endmodule
