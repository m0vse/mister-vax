// Walk one group at a time, back to front for a positive displacement.
// The scroll rectangle uses exclusive right and bottom coordinates.
module gpx_scroll(
    input wire clk,reset,start,step,
    input wire [10:0] origin,left,right,
    input wire [11:0] top,bottom,
    input wire [13:0] distance,
    input wire [47:0] modes,
    input wire [127:0] fill,pixels,neighbour,
    output reg active,
    output wire [16:0] dest,source,
    output wire [127:0] result
);
    reg [10:0] base;
    reg [5:0] column;
    reg [11:0] row;
    wire vertical=|distance[11:0];
    wire down=distance[12];
    wire positive=modes[4];
    wire [4:0] amount={1'b0,modes[3:0]}+{4'd0,positive};
    wire [11:0] last=bottom-1'b1;
    // The ROM programs 0x451 columns when scrolling console text.
    // Clip before converting to six-bit group numbers to avoid wrapping.
    wire [10:0] limit=right[10] ? 11'd1024 : right;
    wire [10:0] edge_x=limit-1'b1;
    wire [5:0] first_x=positive ? edge_x[9:4] : left[9:4];
    wire [5:0] last_x=positive ? left[9:4] : edge_x[9:4];
    wire [11:0] src_y=down ? row-distance[11:0] : row+distance[11:0];
    wire [5:0] other=positive ? column-1'b1 : column+1'b1;
    assign dest={base+row[10:0],column};
    assign source=vertical ? {base+src_y[10:0],column} : {base+row[10:0],other};
    always @(posedge clk)
        if (reset) active<=0;
        else if (start) begin
            base<=origin;
            active<=left<limit && top<bottom && (vertical || amount!=0 || distance[13]);
            column<=first_x;
            row<=down ? last : top;
        end else if (active && step) begin
            column<=positive ? column-1'b1 : column+1'b1;
            if (column==last_x) begin
                column<=first_x;
                if (row==(down ? top : last)) active<=0;
                else row<=down ? row-1'b1 : row+1'b1;
            end
        end
    wire [15:0] lanes,erase;
    genvar i;
    generate for (i=0;i<16;i=i+1) begin : boundary
        wire [10:0] x={1'b0,column,4'(i)};
        wire [10:0] from=positive ? x-{6'd0,amount} : x+{6'd0,amount};
        assign lanes[i]=x>=left && x<limit;
        assign erase[i]=distance[13] || (vertical ? src_y<top || src_y>=bottom :
                                                        from<left || from>=limit);
    end
    for (i=0;i<8;i=i+1) begin : plane
        wire [15:0] a=pixels[16*i+:16],b=neighbour[16*i+:16];
        wire [31:0] pair=positive ? {a,b} : {b,a};
        wire [15:0] shifted=16'(pair>>(positive ? 5'd16-amount : amount));
        wire [15:0] src=vertical ? b : shifted;
        wire [15:0] move=(src & ~erase) | (fill[16*i+:16] & erase);
        assign result[16*i+:16]=modes[6*i+5] ? (move & lanes) | (a & ~lanes) : a;
    end endgenerate
endmodule
