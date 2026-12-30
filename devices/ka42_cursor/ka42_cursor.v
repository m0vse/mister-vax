// Monochrome cursor and region registers. Configuration bit 4 reports
// whether the comparator saw any cursor or region output in the frame.
module ka42_cursor (
    input wire clk, reset, valid, write,
    input wire [31:0] address,
    input wire [15:0] data,
    input wire [1:0] size,
    output wire ready,
    output reg [15:0] command,
    input wire eof,
    output reg test_n,
    output wire [15:0] cursor_x,cursor_y,
    output wire [511:0] image
);
    wire [3:0] index_reg = address[5:2];
    assign ready = write && address[31:6] == 26'h803c00 && address[1:0]==0 &&
                   size==1 && (index_reg<=6 || index_reg>=11);
    reg [15:0] x,y,xmin1,xmax1,ymin1,ymax1,xmin2,xmax2,ymin2,ymax2;
    reg [4:0] ptr;
    reg [15:0] sprite[0:31];
    reg [31:0] loaded;
    assign cursor_x=x;
    assign cursor_y=y;
    genvar j;
    generate for (j=0;j<32;j=j+1) begin : planes
        assign image[16*j+:16]=loaded[j] ? sprite[j] : 16'd0;
    end endgenerate
    // Reduce the two planes one row per clock. Off-screen bits cannot
    // assert the test pin. X and Y include the raster offsets 216 and 33.
    reg [4:0] row;
    reg [31:0] ink;
    wire [16:0] scan_y = {1'b0,y} + {13'd0,row[3:0]};
    wire [15:0] visible;
    genvar i;
    generate for (i=0;i<16;i=i+1) begin : columns
        assign visible[i] = x>=216-i && x<1240-i;
    end endgenerate
    wire region1 = xmin1<xmax1 && ymin1<ymax1 && xmin1<1240 && xmax1>216 &&
                   ymin1<897 && ymax1>33;
    wire region2 = xmin2<xmax2 && ymin2<ymax2 && xmin2<1240 && xmax2>216 &&
                   ymin2<897 && ymax2>33;
    wire active = command[11] || command[9] || command[3] || command[1] ||
                  (command[10] && region2) || (command[8] && region1) ||
                  (!command[12] && ((command[2] && |ink[31:16]) ||
                                               (command[0] && |ink[15:0])));
    always @(posedge clk) begin
        if (reset) begin
            command<=0;
            x<=0; y<=0;
            xmin1<=0; xmax1<=0; ymin1<=0; ymax1<=0;
            xmin2<=0; xmax2<=0; ymin2<=0; ymax2<=0;
            ptr<=0; loaded<=0; row<=0; ink<=0;
            test_n<=1;
        end else begin
            row<=row+1'b1;
            ink[row]<=loaded[row] && scan_y>=33 && scan_y<897 && |(sprite[row] & visible);
            // DC503 test flip-flop is cleared by every command write.
            if (valid && ready && index_reg==0) test_n<=1;
            else if (eof && !command[15] && active) test_n<=0;
            if (valid && ready) case (index_reg)
                0: begin
                    command<=data;
                    if (!data[12]) ptr<=0;
                end
                1: x<=data;
                2: y<=data;
                3: xmin1<={data[15:2],2'b0};
                4: xmax1<={data[15:2],2'b0};
                5: ymin1<=data;
                6: ymax1<=data;
                11: xmin2<={data[15:2],2'b0};
                12: xmax2<={data[15:2],2'b0};
                13: ymin2<=data;
                14: ymax2<=data;
                15: if (command[12]) begin
                    sprite[ptr]<=data;
                    loaded[ptr]<=1;
                    ptr<=ptr+1'b1;
                end
                default: ;
            endcase
        end
    end
endmodule
