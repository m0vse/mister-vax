// Host DDR window starts at byte address 0x30000000. All transfers are
// single beats. A crossing word is completed before releasing the CPU.
module ka42_ddr(
    input wire clk,reset,
    input wire download,loader_wr,
    input wire [26:0] loader_addr,
    input wire [7:0] loader_data,
    output wire loader_wait,
    output reg loaded,
    input wire [24:0] fetch_address,
    output wire [47:0] instruction,
    input wire access,writing,
    input wire [24:0] address,
    input wire [31:0] wdata,
    input wire [1:0] size,
    output wire [31:0] rdata,
    output wire complete,
    input wire advance,
    input wire busy,valid,
    input wire [63:0] dout,
    output wire rd,we,
    output wire [28:0] addr,
    output wire [63:0] din,
    output wire [7:0] be
);
    localparam [3:0] START=0, ZERO=1, FETCH=2, ISSUE=3, WAIT_READ=4,
                     DATA=5, DONE=6, LOAD=7;
    reg [3:0] state;
    reg [21:0] location, tag0,tag1;
    reg [63:0] word0,word1,first,second;
    reg hit0,hit1,fetching,high,store;
    reg [7:0] lanes;
    reg [63:0] payload;
    reg [18:0] supplied;
    reg old_download,invalid_image;
    wire [21:0] base=fetch_address[24:3];
    wire [21:0] next_word=base+1'b1;
    wire first_hit=base[0] ? hit1 && tag1==base : hit0 && tag0==base;
    wire next_hit=base[0] ? hit0 && tag0==next_word : hit1 && tag1==next_word;
    wire [127:0] line=base[0] ? {word0,word1} : {word1,word0};
    assign instruction=48'(line >> {fetch_address[2:0],3'b0});
    wire [2:0] offset=address[2:0];
    wire [15:0] mask=(size==2 ? 16'hf : size==1 ? 16'h3 : 16'h1)<<offset;
    wire [127:0] aligned={96'b0,wdata}<<{offset,3'b0};
    wire [31:0] result=32'({second,first}>>{offset,3'b0});
    assign rdata=result & (size==2 ? 32'hffffffff : size==1 ? 32'hffff : 32'hff);
    assign complete=state==DONE;
    assign addr={7'h30,location};
    assign din=state==ZERO ? 0 : payload;
    assign be=state==ZERO || rd ? 8'hff : lanes;
    assign rd=state==ISSUE && !store;
    assign we=state==ZERO || state==LOAD || (state==ISSUE && store);
    assign loader_wait=state!=START;
    task automatic finish_beat;
        begin
            if (fetching) begin
                if (location[0]) begin tag1<=location; hit1<=1; word1<=dout; end
                else begin tag0<=location; hit0<=1; word0<=dout; end
                state<=FETCH;
            end else begin
                if (store) begin
                    if (location==tag0) hit0<=0;
                    if (location==tag1) hit1<=0;
                end else if (high) second<=dout;
                else first<=dout;
                if (!high && |mask[15:8]) begin
                    high<=1;
                    location<=location+1'b1;
                    payload<=aligned[127:64];
                    lanes<=mask[15:8];
                    state<=ISSUE;
                end else state<=DONE;
            end
        end
    endtask
    initial begin
        state=START; loaded=0; old_download=0; supplied=0; invalid_image=0;
    end
    always @(posedge clk) begin
        old_download<=download;
        if (download && !old_download) begin
            loaded<=0; supplied<=0; invalid_image<=0;
        end
        if (!download && old_download) loaded<=supplied==19'h60000 && !invalid_image;
        case(state)
            START: begin
                hit0<=0; hit1<=0;
                if (download && loader_wr) begin
                    if (loader_addr!={8'd0,supplied} || loader_addr>=27'h60000)
                        invalid_image<=1;
                    else begin
                        location<=22'h220000+{6'd0,loader_addr[18:3]};
                        lanes<=8'd1<<loader_addr[2:0];
                        payload<={8{loader_data}};
                        supplied<=loader_addr[18:0]+1'b1;
                        state<=LOAD;
                    end
                end else if (!reset && loaded && !download) begin
                    location<=0;
                    state<=ZERO;
                end
            end
            LOAD: if (!busy) state<=START;
            ZERO: if (!busy) begin
                location<=location+1'b1;
                if (location==22'h207fff) state<=FETCH;
            end
            FETCH: begin
                if (!first_hit || (!next_hit && fetch_address[2:0]>2)) begin
                    fetching<=1;
                    store<=0;
                    location<=first_hit ? next_word : base;
                    state<=ISSUE;
                end else state<=DATA;
            end
            DATA: begin
                if (access) begin
                    store<=writing;
                    fetching<=0;
                    location<=address[24:3];
                    high<=0;
                    payload<=aligned[63:0];
                    lanes<=mask[7:0];
                    state<=ISSUE;
                end else state<=DONE;
            end
            ISSUE: if (!busy) begin
                if (store || valid) finish_beat();
                else state<=WAIT_READ;
            end
            WAIT_READ: if (valid) finish_beat();
            DONE: if (advance) state<=FETCH;
            default: state<=START;
        endcase
        // Drain an outstanding DDR read before starting another boot.
        if ((reset || download) && state!=START && state!=LOAD &&
            !(state==WAIT_READ && !valid) &&
            !(state==ISSUE && !store && !busy && !valid)) state<=START;
    end
endmodule
