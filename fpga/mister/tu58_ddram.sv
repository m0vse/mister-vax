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
    // Guest memory and check bits end at byte 0x31bfffff.
    localparam [28:0] BASE=29'h6380000;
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

// MiSTer S0. Capture one sector at HPS speed, then drain it to the
// existing TU58 cache at DDR speed. Only expose complete 256 KiB media.
// Raw S0 files are unchanged. An optional SSH-managed S0 container has
// two complete cartridge banks, a selector sector and a padding sector.
// Read the selector through the normal HPS block interface. Never HPS-write.
module mister_tu58_mount #(parameter integer POLL_CYCLES=12500000)(
    input clk,reset,mounted,input [63:0] size,
    output [31:0] lba,output rd,input ack,
    input [13:0] buffer_address,input [7:0] buffer_data,input buffer_write,
    input blocked,output busy,output valid,output [17:0] address,
    output reg [7:0] data,output changed,output reg bad=0
);
    localparam IDLE=0, REQUEST=1, RECEIVE=2, FETCH=3, SEND=4, DRAIN=5,
               POLL=6, SELECTOR=7, NOTIFY=8;
    reg [3:0] state=IDLE;
    reg live=0,bank=0,evict=0;
    reg [31:0] selection=0,header=0;
    reg [$clog2(POLL_CYCLES+1)-1:0] delay_count=0;
    wire polling=state==POLL || state==SELECTOR;
    wire inserted=selection[31:24]=="A" || selection[31:24]=="B";
    reg [8:0] sector=0,offset=0;
    reg [9:0] count=0;
    reg [7:0] buffer_mem[0:511];
    reg previous=0;
    wire mount_edge=mounted && !previous;
    assign changed=mount_edge || state==NOTIFY;
    assign lba=polling ? (evict ? 32'd0 : 32'd1024) : {22'b0,bank,sector};
    assign rd=(state==REQUEST || state==POLL) && !changed;
    assign busy=(state==REQUEST || state==RECEIVE || state==FETCH || state==SEND) && !changed;
    assign valid=state==SEND && !blocked && !changed;
    assign address={sector,offset};
    always @(posedge clk) begin
        if(ack && buffer_write) buffer_mem[buffer_address[8:0]]<=buffer_data;
        data<=buffer_mem[offset];
        previous<=mounted;
        if(reset) begin
            previous<=0;state<=IDLE;bad<=0;live<=0;bank<=0;
        end else if(mount_edge) begin
            live<=size==525312;bank<=0;selection<=0;evict<=0;delay_count<=0;
            bad<=size!=0 && size!=262144 && size!=525312;
            state<=(size==262144 || size==525312) ? DRAIN : IDLE;
            sector<=0;offset<=0;count<=0;
        end else case(state)
            IDLE: if(live) begin
                if(delay_count==0) begin state<=POLL;count<=0;header<=0;end
                else delay_count<=delay_count-1'b1;
            end
            DRAIN: if(!ack && !mounted) state<=live ? POLL : REQUEST;
            POLL,SELECTOR: if(ack) begin
                state<=SELECTOR;
                if(buffer_write) begin
                    if(buffer_address!={4'b0,count} || count>=512) count<=513;
                    else begin
                        count<=count+1'b1;
                        if(count<4) header<={buffer_data,header[31:8]};
                    end
                end
            end else if(state==SELECTOR) begin
                count<=0;state<=IDLE;delay_count<=POLL_CYCLES;
                // Main caches 16 KiB per slot. Read LBN 0 between selector
                // reads so that a host update cannot hit the old cache line.
                evict<=!evict;
                if(!evict && count==512 && header[23:0]==24'h303537 &&
                   (header[31:24]=="A" || header[31:24]=="B" || header[31:24]=="-") &&
                   header!=selection) begin
                    selection<=header;state<=NOTIFY;
                end
            end
            NOTIFY: begin
                sector<=0;offset<=0;count<=0;bad<=0;
                bank<=selection[31:24]=="B";
                state<=inserted ? REQUEST : IDLE;
            end
            REQUEST,RECEIVE: if(ack) begin
                state<=RECEIVE;
                if(buffer_write) begin
                    if(buffer_address!={4'b0,count} || count==512) begin
                        bad<=1;state<=IDLE;
                    end else count<=count+1'b1;
                end
            end else if(state==RECEIVE) begin
                if(count==512) state<=FETCH;
                else begin bad<=1;state<=IDLE;end
            end
            FETCH: state<=SEND;
            SEND: if(!blocked) begin
                offset<=offset+1'b1;
                if(&offset) begin
                    sector<=sector+1'b1;count<=0;
                    state<=(&sector) ? IDLE : REQUEST;
                end else state<=FETCH;
            end
            default: state<=IDLE;
        endcase
    end
endmodule
