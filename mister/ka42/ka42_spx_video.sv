// 1280 x 1024 indexed pixels, 100 MHz / 1440 / 1052 = 66.01 Hz.
// Fetch one packed row into the unused line buffer. Keep the transaction
// owner stable during backpressure and until every read beat arrives.
module ka42_spx_video(
    input wire clk,pixel,reset,enable,
    input wire [7:0] origin,
    input wire cpu_rd,cpu_wr,
    input wire [28:0] cpu_addr,
    input wire [7:0] cpu_be,s_be,
    input wire [63:0] cpu_out,s_dout,data,
    input wire s_rd,s_wr,busy,valid,
    input wire [18:0] s_addr,
    output wire cpu_busy,cpu_valid,s_busy,s_valid,rd,wr,
    output wire [28:0] addr,
    output wire [7:0] be,burstcount,
    output wire [63:0] dout,
    output wire [7:0] s_index,
    output reg [10:0] sx,sy,
    input wire [23:0] colour,
    output wire hs,vs,de,
    output wire [23:0] rgb,
    output reg frame_toggle=0,underrun=0
);
    localparam [28:0] BASE=29'h6280000;
    reg [10:0] x=0,y=1051;
    wire [10:0] next_y=y==1051 ? 0 : y+1'b1;
    reg [10:0] row;
    reg [7:0] scroll;
    reg request=0,done=0,good=0;
    reg [1:0] req_sync=0,done_sync=0;
    reg [63:0] lines[0:511];
    reg [63:0] pixels;
    reg [3:0] active=0,horizontal=0,vertical=0,visible=0;
    always @(posedge pixel) begin
        done_sync<={done_sync[0],done};
        if(x==1439) begin
            x<=0; y<=next_y;
            good<=done_sync[1]==request;
            if(next_y<1024 && request!=done_sync[1]) underrun<=1;
        end else x<=x+1'b1;
        if(x==0 && y==1024) begin scroll<=origin; frame_toggle<=~frame_toggle; end
        if(reset || !enable) begin
            scroll<=origin; good<=0; underrun<=0;
        end else if(x==0 && next_y<1024 && request==done_sync[1]) begin
            row<=next_y+{scroll,3'b000};
            request<=~request;
        end
        pixels<=lines[{y[0],x[10:3]}];
        sx<=x; sy<=y;
        horizontal<={horizontal[2:0],x>=1328 && x<1360};
        vertical<={vertical[2:0],y>=1027 && y<1031};
        active<={active[2:0],x<1280 && y<1024};
        visible<={visible[2:0],good};
    end
    assign s_index=pixels[{sx[2:0],3'b0}+:8];
    assign hs=horizontal[3];
    assign vs=vertical[3];
    assign de=active[3];
    assign rgb=active[3] && visible[3] ? colour : 24'd0;

    localparam CPU=0,SPX=1,VIDEO=2;
    reg [1:0] owner=CPU;
    reg locked=0,pending=0,fetch=0;
    reg [7:0] beat;
    reg [18:0] line_addr;
    // At 20 MHz each line has 288 clocks for 160 payload beats.
    // Give one waiting client a turn between bursts until 88 clocks
    // of overhead have been spent. Leave 40 clocks of headroom.
    reg boundary=0;
    reg [6:0] overhead=0;
    wire interleave=boundary && overhead<88 && (s_rd || s_wr || cpu_rd || cpu_wr);
    wire [1:0] client=locked ? owner : fetch && !interleave ? VIDEO :
                      s_rd || s_wr ? SPX : CPU;
    wire scan=client==VIDEO;
    wire gpu=client==SPX;
    assign cpu_busy=busy || client!=CPU || pending;
    assign s_busy=busy || !gpu || pending;
    assign cpu_valid=valid && client==CPU;
    assign s_valid=valid && gpu;
    assign rd=!pending && (scan || (gpu ? s_rd : cpu_rd));
    assign wr=!pending && !scan && (gpu ? s_wr : cpu_wr);
    assign addr=scan ? BASE+{10'd0,line_addr} : gpu ? BASE+{10'd0,s_addr} : cpu_addr;
    assign be=scan ? 8'hff : gpu ? s_be : cpu_be;
    assign dout=gpu ? s_dout : cpu_out;
    assign burstcount=scan ? 32 : 1;
    always @(posedge clk) begin
        boundary<=0;
        if(!fetch) overhead<=0;
        else if((!scan || !valid) && overhead<88) overhead<=overhead+1'b1;
        req_sync<={req_sync[0],request};
        if(!fetch && req_sync[1]!=done) begin
            fetch<=1;
            line_addr<={1'd0,row,7'b0}+{3'd0,row,5'b0};
            beat<=0;
        end
        if(!locked) owner<=client;
        if(scan) begin
            locked<=1;
            if(rd && !busy) pending<=1;
            if(valid && (pending || (rd && !busy))) begin
                lines[{row[0],beat}]<=data;
                beat<=beat+1'b1;
                if(&beat[4:0]) begin
                    pending<=0;
                    line_addr<=line_addr+19'd32;
                    locked<=0;
                    boundary<=beat!=159;
                    if(beat==159) begin
                        fetch<=0;
                        done<=~done;
                    end
                end
            end
        end else if(pending) begin
            if(valid) begin pending<=0; locked<=0; end
        end else if(rd || wr) begin
            locked<=busy || (rd && !valid);
            pending<=rd && !busy && !valid;
        end
    end
endmodule
