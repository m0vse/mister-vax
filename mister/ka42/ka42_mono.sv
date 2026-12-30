// Two 128-byte scan lines share the existing DDR port. Only take the
// bus between completed transactions, then drain every read before handing it back.
module ka42_mono (
    input wire clk,pixel,reset,enable,
    input wire [7:0] origin,
    input wire [15:0] command,cx,cy,
    input wire [511:0] sprite,
    input wire cpu_rd,cpu_wr,
    input wire [28:0] cpu_addr,
    input wire [7:0] cpu_be,
    output wire cpu_busy,cpu_valid,
    input wire busy,valid,
    input wire [63:0] data,
    output wire rd,wr,
    output wire [28:0] addr,
    output wire [7:0] be,
    output reg hs,vs,de,
    output reg [23:0] rgb,
    output reg frame_toggle=0,
    output reg underrun=0
);
    // 60 MHz / (1120 * 893) = 59.99 Hz. Reduced blanking keeps
    // both display modes on the same PLL and preserves all 1024 dots.
    reg [10:0] x=0;
    reg [9:0] y=892;
    wire [9:0] next_y=y==892 ? 0 : y+1'b1;
    reg [10:0] requested;
    reg request=0;
    reg [7:0] base=0;
    reg [1:0] request_sync=0,done_sync=0;
    reg serviced=0;
    reg reading=0,outstanding=0,waiting=0;
    reg [10:0] row;
    reg [3:0] word_index;
    reg [63:0] lines[0:31];
    assign cpu_busy=busy || reading;
    assign cpu_valid=valid && !reading;
    assign rd=reading ? !waiting : cpu_rd;
    assign wr=!reading && cpu_wr;
    assign addr=reading ? {7'h18,7'h40,row,word_index} : cpu_addr;
    assign be=reading ? 8'hff : cpu_be;
    always @(posedge clk) begin
        request_sync<={request_sync[0],request};
        if (!reading) begin
            if(valid) outstanding<=0;
            else if(cpu_rd && !busy) outstanding<=1;
            if(!reset && enable && request_sync[1]!=serviced &&
               !outstanding && !cpu_rd && !(cpu_wr && busy)) begin
                reading<=1;
                row<=requested;
                word_index<=0;
            end
        end else begin
            if(rd && !busy) waiting<=1;
            if(valid && (waiting || (rd && !busy))) begin
                lines[{row[0],word_index}]<=data;
                waiting<=0;
                word_index<=word_index+1'b1;
                if (&word_index) begin
                    serviced<=~serviced;
                    reading<=0;
                end
            end
        end
    end

    reg [63:0] dots;
    reg [5:0] bitno;
    reg [15:0] a,b;
    reg [3:0] dx;
    reg [3:0] mode;
    wire _unused=&{1'b0,command[15:13],command[11:4]};
    reg in_cursor,h,v,show,good,x_visible;
    wire [15:0] dy={6'b0,y}+16'd33-cy;
    wire [15:0] col={5'b0,x}+16'd216-cx;
    wire plane_a=mode[1] || (mode[0] && a[dx[3:0]]);
    wire plane_b=mode[3] || (mode[2] && b[dx[3:0]]);
    wire dot=(dots[bitno] && !(in_cursor && plane_b)) ^ (in_cursor && plane_a);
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
            requested<={base,3'b0}+{1'b0,next_y};
            request<=~request;
        end
        dots<=lines[{y[0],x[9:6]}];
        bitno<=x[5:0];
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
        rgb<={24{show && dot}};
    end
    always @(posedge pixel) x_visible<=x<1024 && y<864;
endmodule
