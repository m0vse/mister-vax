// Queued ScanProc entries used by the VAX DECwindows server. Keep the
// parameter banks distinct until the final write launches each primitive.
// These are native operations, not an interpreter for uploaded scan code.
module spx_draw(
    input wire clk,reset,push,
    input wire [15:0] bank,
    input wire [31:0] data,
    input wire grant,
    input wire [7:0] sample,
    output wire busy,request,store,wide,
    output wire [21:0] ptr,
    output wire [7:0] value
);
    localparam IDLE=0, SETUP=1, START=2, SOURCE=3, OLD=4, PUT=5, LIST=6, INTERSECT=7;
    reg [2:0] state;
    reg [15:0] entry,subentry;
    reg [21:0] base,src,text_base;
    reg [2:0] plane;
    reg [15:0] stride,pitch,ox,oy,x0,y0,gx,gy,bottom;
    reg signed [15:0] xmin,xmax,ymin,ymax;
    reg [7:0] fg,bg,mask;
    reg [3:0] rop;
    reg transparent;
    reg [15:0] width,height,col,row,left,top;
    reg [21:0] yoffset,drow,srow,dst,sp;
    reg glyph,expand;
    reg [2:0] bitno;
    reg [7:0] ink,old;
    wire [15:0] dx=data[15:0],dy=data[31:16];
    wire [15:0] xdiff=dx-x0,ydiff=dy-y0;
    // A complex clip region is a list of 16-byte records in VRAM.
    // The first two longwords are absolute, exclusive rectangles.
    reg [21:0] region,list_ptr;
    reg [63:0] bounds;
    reg [2:0] lane;
    reg [9:0] records;
    reg listed,complex_text;
    reg [21:0] glyph_base,glyph_src;
    reg signed [15:0] bx,by,ex,ey;
    wire signed [15:0] lx=bounds[15:0],ly=bounds[31:16];
    wire signed [15:0] rx=bounds[47:32],ry=bounds[63:48];
    wire signed [15:0] ax=lx>bx ? lx : bx,ay=ly>by ? ly : by;
    wire signed [15:0] zx=rx<ex ? rx : ex,zy=ry<ey ? ry : ey;
    reg [1:0] direction;
    reg reverse_x,reverse_y,copy_pixels;
    reg invert;
    // 2147 loads a 16 by 16 colour tile for subsequent 03B2 fills.
    reg [21:0] tile_base;
    reg [7:0] tile[0:255];
    reg [7:0] tile_index;
    reg loading,tiled;
    reg [3:0] phase_x,phase_y;
    reg text_run,vector;
    reg [15:0] vx,vy;
    wire [15:0] adx=dx<x0 ? x0-dx : dx-x0;
    wire [15:0] ady=dy<y0 ? y0-dy : dy-y0;
    wire coords=bank==16'he310;
    wire [15:0] w=data[15:0]-(coords && entry!=16'h6010 ? x0 : 16'd0);
    wire [15:0] h=data[31:16]-(coords && entry!=16'h6010 ? y0 : 16'd0);
    wire [15:0] x=reverse_x ? left-col : left+col;
    wire [15:0] y=reverse_y ? top-row : top+row;
    wire outside_clip=$signed(x)<xmin || $signed(x)>=xmax ||
                      $signed(y)<ymin || $signed(y)>=ymax;
    wire [21:0] ds=reverse_y ? -{6'd0,stride} : {6'd0,stride};
    wire [21:0] ss=reverse_y ? -{6'd0,pitch} : {6'd0,pitch};
    wire [3:0] tx=phase_x+col[3:0],ty=phase_y+row[3:0];
    wire [7:0] paint=tiled ? tile[{ty,tx}] : ink;
    wire merge=invert || mask!=8'hff || (!glyph && rop==6);
    wire [2:0] output_state=merge ? OLD : PUT;
    wire lit=sample[glyph ? bitno : plane];
    wire skip=!copy_pixels && state==SOURCE && !lit && (glyph || transparent);
    assign busy=loading || state!=IDLE;
    assign request=loading || state==LIST || (state>=SOURCE && state<=PUT && !outside_clip);
    assign store=state==PUT;
    assign ptr=loading ? tile_base+{14'd0,tile_index} : state==LIST ? list_ptr+{19'b0,lane} : state==SOURCE ? sp : dst;
    assign value=(old & ~mask) | (mask & (invert ? ~old : (!glyph && rop==6) ? paint^old : paint));
`ifdef KA42_SPX_DDR
    assign wide=store && !tiled && !expand && !merge && dst[2:0]==0 &&
                width-col>=8 && $signed(x)+17'sd8<=$signed({xmax[15],xmax});
`else
    assign wide=0;
`endif
    wire [15:0] step=wide ? 16'd8 : 16'd1;
    wire [2:0] first_state=expand ? SOURCE : output_state;
    always @(posedge clk) begin
        if(reset) begin
            tile_base<=0; tile_index<=0; loading<=0; invert<=0; phase_x<=0; phase_y<=0;
            complex_text<=0; region<=0; vector<=0; vx<=0; vy<=0; listed<=0; direction<=0; reverse_x<=0; reverse_y<=0; copy_pixels<=0; tiled<=0; text_run<=0;
            state<=IDLE; entry<=0; subentry<=0;
            base<=0; text_base<=0; src<=0; plane<=0; stride<=0; pitch<=0;
            ox<=0; oy<=0; x0<=0; y0<=0; gx<=0; gy<=0; bottom<=0;
            xmin<=-32768; xmax<=32767; ymin<=-32768; ymax<=32767;
            fg<=0; bg<=0; mask<='1; rop<=3; transparent<=0;
            glyph<=0; expand<=0; old<=0;
        end else if(loading) begin
            if(grant) begin
                tile[tile_index]<=sample;
                tile_index<=tile_index+1'b1;
                if(&tile_index) loading<=0;
            end
        end else case(state)
            IDLE: begin
                vector<=0;
                if(push) case(bank)
                16'h11fc,16'h21fc,16'h01fc: begin
                    if(data==32'h2147) begin loading<=1; tile_index<=0; end
                    entry<=data[15:0]; subentry<=0;
                    reverse_x<=0; reverse_y<=0; copy_pixels<=0; tiled<=0; listed<=0;
                    // Text can resume after a flush with no new 21B0.
                    if(data==32'h21b0) text_run<=1;
                    else if(data!=32'h3b7 && data!=32'h3c7 && data!=0 && data!=32'h50)
                        text_run<=0;
                end
                16'he7c0: tile_base<=data[21:0];
                16'h226c: phase_y<=data[3:0];
                16'h2274: complex_text<=data==32'h005f21cb;
                16'h400c: region<={data[19:0],2'b00};
                16'h11ec,16'h21ec: direction<=data[1:0];
                16'hceb0: if(text_run) begin
                    gx<=gx+data[15:0]; text_base<=text_base+data[21:0];
                end
                16'he7a4,16'hd7a4: subentry<=data[15:0];
                16'he7b8: begin base<=data[21:0]; text_base<=data[21:0]; end
                16'hd7b8: base<=data[21:0];
                16'hd7c0: begin src<=data[21:0]; plane<=data[26:24]; end
                16'h23e8,16'h13e8: {pitch,stride}<=data;
                16'h1208,16'h2208: {oy,ox}<=data;
                16'h23c0,16'h13c0: {ymin,xmin}<=data;
                16'h23c4,16'h13c4: {ymax,xmax}<=data;
                16'h1260,16'h2260: fg<=data[7:0];
                16'h1264,16'h2264: bg<=data[7:0];
                16'h11f0,16'h21f0: mask<=data[7:0];
                16'h1270,16'h2270: begin
                    rop<=data[3:0];
                    invert<=data==32'h601023dc || data==32'h0027200a;
                end
                16'h1268,16'h2268: begin transparent<=data[0]; phase_x<=data[3:0]; end
                16'hd300,16'hd330,16'he330: {y0,x0}<=data;
                16'h23d8: gx<=data[31:16];
                16'h23d4: gy<=data[31:16];
                16'h23d0: bottom<=data[31:16];
                // CE70 encodes the advance and a source displacement
                // in 16-byte units. Glyph scanlines are 32 bits, LSB first.
                16'hce70: if(text_run && data[31:16]!=0) begin
                    glyph<=1; expand<=1; width<=data[31:16]; height<=bottom-gy;
                    left<=gx; top<=gy; gx<=gx+data[31:16];
                    glyph_base<=text_base;
                    text_base<=text_base+{6'd0,data[31:16]};
                    glyph_src<=src+{2'd0,data[15:0],4'b0};
                    srow<=src+{2'd0,data[15:0],4'b0};
                    // Only advance once even when several disjoint
                    // clip rectangles expose parts of the same glyph.
                    if(complex_text) begin
                        bx<=gx; by<=gy; ex<=gx+data[31:16]; ey<=bottom;
                        list_ptr<=region; records<=0; lane<=0; listed<=1;
                        state<=LIST;
                    end else state<=SETUP;
                end
                // D308 supplies absolute vertices in local coordinates.
                // The scrollbar outlines use axial and 45-degree edges.
                16'hd308: if(entry==16'h639c && subentry==16'h03b3) begin
                    x0<=dx; y0<=dy;
                    if(dx==x0 || dy==y0 || adx==ady) begin
                        glyph<=0; expand<=0; vector<=1;
                        left<=ox+x0; top<=oy+y0;
                        vx<=dx==x0 ? 0 : dx<x0 ? 16'hffff : 16'd1;
                        vy<=dy==y0 ? 0 : dy<y0 ? 16'hffff : 16'd1;
                        height<=adx>ady ? adx : ady;
                        width<=1; state<=SETUP;
                    end
                end
                // Orthogonal polylines have relative vectors at D31C
                // and absolute endpoints at E310. Exclude the last pixel.
                16'hd31c: if(entry==16'h639c && (subentry==16'h03b3 || subentry==16'h0050)) begin
                    x0<=x0+dx; y0<=y0+dy;
                    if(dx==0 || dy==0) begin
                        glyph<=0; expand<=0;
                        left<=ox+x0+(dx[15] ? dx+16'd1 : 16'd0);
                        top<=oy+y0+(dy[15] ? dy+16'd1 : 16'd0);
                        width<=dx==0 ? 16'd1 : dx[15] ? -dx : dx;
                        height<=dy==0 ? 16'd1 : dy[15] ? -dy : dy;
                        state<=SETUP;
                    end
                end
                16'he310,16'he324: if(entry==16'h608f && subentry==16'h50) begin
                    bx<=ox+x0; by<=oy+y0;
                    ex<=ox+x0+w; ey<=oy+y0+h;
                    list_ptr<=region; records<=0; lane<=0; listed<=1;
                    glyph<=0; expand<=0; state<=LIST;
                end else if(entry==16'h6010 && coords) begin
                    // Endpoints are exclusive. Axes reverse separately
                    // so an overlapping move preserves the source.
                    left<=ox+x0-{15'd0,direction[0]};
                    top<=oy+y0-{15'd0,direction[1]};
                    width<=direction[0] ? x0-dx : xdiff;
                    height<=direction[1] ? y0-dy : ydiff;
                    srow<=src-(direction[1] ? {6'd0,pitch} : 0)-{21'd0,direction[0]};
                    reverse_x<=direction[0]; reverse_y<=direction[1];
                    copy_pixels<=transparent;
                    glyph<=0; expand<=1; state<=SETUP;
                end else if(entry==16'h639c && coords &&
                    (subentry==16'h03b3 || subentry==16'h0050 || subentry==16'h239d) &&
                    (xdiff==0 || ydiff==0)) begin
                    glyph<=0; expand<=0;
                    left<=ox+(dx<x0 ? dx+16'd1 : x0);
                    top<=oy+(dy<y0 ? dy+16'd1 : y0);
                    width<=adx==0 ? 16'd1 : adx;
                    height<=ady==0 ? 16'd1 : ady;
                    state<=SETUP;
                end else if(entry==16'h608f || entry==16'h6010 ||
                    (entry==16'h639c && (subentry==16'h03a0 || subentry==16'h03b2))) begin
                    tiled<=entry==16'h639c && subentry==16'h03b2 && coords;
                    glyph<=0; expand<=entry==16'h6010;
                    left<=ox+x0; top<=oy+y0; width<=w; height<=h;
                    srow<=src; state<=SETUP;
                end
                default: ;
                endcase
            end
            LIST: if(grant) begin
                bounds[{lane,3'b0}+:8]<=sample;
                lane<=lane+1'b1;
                if(lane==7) begin
                    list_ptr<=list_ptr+22'd16;
                    state<=INTERSECT;
                end
            end
            INTERSECT: begin
                records<=records+1'b1;
                if(bounds==64'h7fff7fff7fff7fff || &records) begin
                    listed<=0; state<=IDLE;
                    if(glyph) begin
                        xmin<=-32768; xmax<=32767; ymin<=-32768; ymax<=32767;
                    end
                end else if(ax<zx && ay<zy) begin
                    if(glyph) begin
                        xmin<=ax; ymin<=ay; xmax<=zx; ymax<=zy;
                        srow<=glyph_src;
                    end else begin
                        left<=ax; top<=ay; width<=zx-ax; height<=zy-ay;
                    end
                    state<=SETUP;
                end else state<=LIST;
            end
            SETUP: begin
                // Signed coordinates may start before the clipping region.
                // Stride is an unsigned byte count.
                yoffset<=$signed(top)*$signed({1'b0,stride});
                state<=width==0 || height==0 || width>4096 || height>4096 ? IDLE : START;
            end
            START: begin
                if(glyph) begin
                    drow<=glyph_base+yoffset; dst<=glyph_base+yoffset;
                end else begin
                    drow<=base+yoffset+{{6{left[15]}},left};
                    dst<=base+yoffset+{{6{left[15]}},left};
                end
                sp<=srow; bitno<=0; col<=0; row<=0; ink<=fg;
                state<=first_state;
            end
            default: if(grant) begin
                if(vector) begin
                    left<=left+vx; top<=top+vy;
                    height<=height-1'b1;
                    state<=height==1 ? IDLE : SETUP;
                end else if(outside_clip || skip || store) begin
                    if(col+step==width) begin
                        row<=row+1'b1; col<=0; bitno<=0;
                        drow<=drow+ds; dst<=drow+ds;
                        srow<=srow+(glyph ? 22'd4 : ss);
                        sp<=srow+(glyph ? 22'd4 : ss);
                        state<=row+1'b1==height ? (listed ? LIST : IDLE) : first_state;
                    end else begin
                        col<=col+step; dst<=reverse_x ? dst-1'b1 : dst+{6'd0,step};
                        bitno<=bitno+1'b1;
                        if(!glyph || bitno==7) sp<=reverse_x ? sp-1'b1 : sp+1'b1;
                        state<=first_state;
                    end
                end else if(state==SOURCE) begin
                    ink<=copy_pixels ? sample : lit ? fg : bg; state<=output_state;
                end else begin old<=sample; state<=PUT; end
            end
        endcase
    end
endmodule
