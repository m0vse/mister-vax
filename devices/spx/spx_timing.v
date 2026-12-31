// Internal raster for the KA42 simulation clock. The visible area and
// nominal refresh are 1280 x 1024 at 66 Hz. Blanking lengths are provisional.
module spx_timing #(parameter integer CLOCKS_PER_US=10, PIXEL_KHZ=141244)(
    input wire clk,reset,access,write,
    input wire [6:0] offset,
    input wire [31:0] data,mask,
    output reg [31:0] q,
    output wire frame,finish,
    output reg [10:0] line
);
    localparam integer TOTAL=1066;
    localparam integer RATE=CLOCKS_PER_US*1000000;
    localparam integer STEP=66*TOTAL;
    reg [31:0] phase;
    reg [31:0] settings[0:7];
    reg [2:0] table_row;
    wire newline=phase>=RATE-STEP;
    wire programmed=settings[5][26:16]>settings[5][10:0];
    wire [10:0] start_line=programmed ? settings[5][10:0] : 11'd1024;
    wire [10:0] total_lines=programmed ? settings[5][26:16] : 11'(TOTAL);
    assign finish=newline && line>=total_lines-1'b1;
    assign frame=newline && (start_line==0 ? finish : line==start_line-1'b1);
    wire [31:0] blank={15'd0,line>=start_line,1'b0,phase>=RATE*4/5,14'd0};
    // In measurement mode the vertical comparator samples horizontal
    // outputs. The pixel/reference clock ratio and pipeline delay are
    // inferred from SPGFX V1.3's comparator sweeps.
    wire measuring=settings[0][6:5]==2'b11;
    function automatic reached(input [10:0] sample, input [8:0] edge_count);
        reached=(32'(sample)+2)*200000 >= (32'(edge_count)-2)*PIXEL_KHZ;
    endfunction
    wire early=reached(settings[5][10:0],settings[3][8:0]) && !reached(settings[5][10:0],settings[3][24:16]);
    wire sync=reached(settings[5][10:0],settings[1][8:0]) && !reached(settings[5][10:0],settings[1][24:16]);
    wire gate=reached(settings[5][10:0],settings[1][8:0]) || !reached(settings[5][10:0],settings[2][8:0]);
    wire vsync=line>=settings[4][10:0] && line<settings[4][26:16];
    wire [31:0] sense={10'd0,measuring && gate,measuring && sync,
                       measuring && early,vsync,line[0],17'd0};
    always @* case(offset)
        0: q=(settings[0] & ~32'h3f4000) | blank | sense;
        'h20: q={29'd0,table_row};
        default: q=offset<32 ? settings[offset[4:2]] : 0;
    endcase
    integer i;
    always @(posedge clk) begin
        if(reset) begin
            phase<=0; line<=0; table_row<=0;
            for(i=0;i<8;i=i+1) settings[i]<=0;
        end else begin
            phase<=newline ? phase+STEP-RATE : phase+STEP;
            if(newline) line<=finish ? 0 : line+1'b1;
            // Pending table loads are consumed at the end of blank
            // only with automatic reload enabled. A CSR write wins.
            if(finish && settings[0][3]) settings[0][2:0]<=0;
            if(access && write && offset<32) settings[offset[4:2]]<=(settings[offset[4:2]] & ~mask) | (data & mask);
            if(access && !write && offset=='h20)
                table_row<=table_row==4 ? 0 : table_row+1'b1;
        end
    end
endmodule
