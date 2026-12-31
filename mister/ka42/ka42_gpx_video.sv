// Shared DDR port. Finish stalled commands and drain all responses before
// switching clients. A scanline needs eight 16-beat bursts.
module ka42_gpx_video (
    input wire clk,pixel,reset,enable,
    input wire [10:0] origin,
    input wire [15:0] command,cx,cy,
    input wire [511:0] sprite,
    input wire cpu_rd,cpu_wr,
    input wire [28:0] cpu_addr,
    input wire [7:0] cpu_be,
    input wire [63:0] cpu_out,g_dout,data,
    input wire g_rd,g_wr,busy,valid,
    input wire [17:0] g_addr,
    output wire cpu_busy,cpu_valid,g_busy,g_valid,rd,wr,
    output wire [28:0] addr,
    output wire [7:0] be,burstcount,
    output wire [63:0] dout,
    output wire [8:0] g_index,
    input wire [23:0] g_colour,
    output reg hs,vs,de,
    output wire [23:0] rgb,
    output reg frame_toggle=0,underrun=0
);
    reg [10:0] x=0;
    reg [9:0] y=892;
    wire [9:0] next_y=y==892 ? 0 : y+1'b1;
    reg [10:0] requested;
    reg request=0,serviced=0;
    reg [10:0] base=0;
    reg [1:0] request_sync=0,done_sync=0;
    wire fetching,done,fetch_rd;
    wire [28:0] fetch_addr;
    wire [7:0] colour,fetch_count;
    localparam CPU=0,GPU=1,VIDEO=2;
    reg [1:0] owner=CPU;
    reg locked=0;
    reg [1:0] left=0;
    // Offer one pending transaction between bursts. The pulse expires
    // even on a stall. The lock holds the chosen client until completion.
    wire burst_done;
    // Bound time given away per row under heavy DDR backpressure.
    // Finish any transaction already started, even across the limit.
    // Count non-payload cycles, including video memory latency itself.
    reg [6:0] overhead=0;
    reg [3:0] delay_count=0;
    wire room=overhead<7'd96 && delay_count<12;
    wire interleave=burst_done && room && (cpu_rd || cpu_wr || g_rd || g_wr);
    wire [1:0] client=locked ? owner : fetching && !interleave ? VIDEO :
                      g_rd || g_wr ? GPU : CPU;
    wire scan=client==VIDEO;
    wire gpu=client==GPU;
    assign cpu_busy=busy || client!=CPU || left!=0;
    assign g_busy=busy || !gpu || left!=0;
    assign cpu_valid=valid && client==CPU;
    assign g_valid=valid && gpu;
    assign rd=scan ? fetch_rd : left==0 && (gpu ? g_rd : cpu_rd);
    assign wr=!scan && left==0 && (gpu ? g_wr : cpu_wr);
    assign addr=scan ? fetch_addr : gpu ? {11'h18a,g_addr} : cpu_addr;
    assign be=client==CPU ? cpu_be : 8'hff;
    assign burstcount=scan ? fetch_count : gpu && g_rd ? 2 : 1;
    assign dout=gpu ? g_dout : cpu_out;
    always @(posedge clk) begin
        // After a slow burst keep the port for the rest of the line.
        if(!fetching) delay_count<=0;
        else if(room && burst_done) delay_count<=0;
        else if(room && scan && !valid) delay_count<=delay_count+1'b1;
        if(!fetching) overhead<=0;
        else if((!scan || !valid) && room) overhead<=overhead+1'b1;
        request_sync<={request_sync[0],request};
        if(done) serviced<=~serviced;
        if(left!=0) begin
            if(valid) begin left<=left-1'b1; locked<=left!=1; end
        end else if(!scan && (rd || wr)) begin
            owner<=client;
            locked<=busy || (rd && (gpu || !valid));
            if(rd && !busy) left<=(gpu ? 2'd2 : 2'd1)-{1'b0,valid};
        end else locked<=0;
    end
    // The raster survives guest reset so a pending burst is never orphaned.
    ka42_gpx_fetch fetch(.clk(clk),.reset(1'b0),
        .start(request_sync[1]!=serviced && !done),.bank(requested[0]),
        .line_base({11'h18a,requested}),.request(fetching),.grant(scan),
        .busy(busy),.valid(valid && scan),.rd(fetch_rd),.addr(fetch_addr),
        .burstcount(fetch_count),.data(data),.done(done),.burst_done(burst_done),.pixel(pixel),
        .display_bank(y[0]^base[0]),.column(x[9:0]),.colour(colour));

    reg [15:0] a,b;
    reg [3:0] dx,mode;
    reg in_cursor,h,v,show,good,x_visible,visible;
    wire [15:0] dy={6'b0,y}+16'd38-cy;
    wire [15:0] col={5'b0,x}+16'd216-cx;
    wire [1:0] overlay={mode[3] || (mode[2] && in_cursor && b[dx]),
                        mode[1] || (mode[0] && in_cursor && a[dx])};
    assign g_index=overlay!=0 ? {7'd64,overlay} : {1'b0,colour};
    assign rgb=visible ? g_colour : 24'd0;
    always @(posedge pixel) begin
        done_sync<={done_sync[0],serviced};
        if(x==1119) begin x<=0; y<=next_y; end
        else x<=x+1'b1;
        if (y==864 && x==0) begin
            frame_toggle<=~frame_toggle;
            base<=origin;
        end
        if(reset || !enable) begin
            good<=0;
            underrun<=0;
        end else if(x==1119) begin
            good<=done_sync[1]==request;
            if(next_y<864 && done_sync[1]!=request) underrun<=1;
        end
        if(!reset && enable && x==0 && next_y<864 && done_sync[1]==request) begin
            requested<=base+{1'b0,next_y};
            request<=~request;
        end
        a<=sprite[{1'b0,dy[3:0],4'b0}+:16];
        b<=sprite[{1'b1,dy[3:0],4'b0}+:16];
        dx<=col[3:0];
        mode<=command[3:0];
        in_cursor<=!command[12] && dy<16 && col<16;
        h<=x>=1040 && x<1072;
        v<=y>=867 && y<871;
        show<=x<1024 && y<864 && good;
        hs<=h; vs<=v;
        de<=x_visible;
        visible<=show;
    end
    always @(posedge pixel) x_visible<=x<1024 && y<864;
endmodule
