// Bt459 indirect byte ports. RGB triplets advance the palette address
// only on blue. Cursor RAM holds four two-bit pixels per byte.
module spx_bt459(
`ifdef KA42_SPX_DDR
    input wire video,
`endif
    input wire clk,reset,access,write,
    input wire table_write,
    input wire [7:0] table_index,
    input wire [23:0] table_rgb,
    input wire [1:0] port_id,
    input wire [7:0] data,
    output reg [7:0] q,
    input wire [10:0] x,y,
    input wire [7:0] pixel,
    output wire [23:0] rgb
);
    reg [11:0] addr;
    reg [1:0] channel;
    reg [7:0] red[0:255],green[0:255],blue[0:255];
    always @(posedge clk)
        if(!reset && table_write) begin
            red[table_index]<=table_rgb[23:16];
            green[table_index]<=table_rgb[15:8];
            blue[table_index]<=table_rgb[7:0];
        end else if(!reset && access && write && port_id==3) begin
            if(channel==0) red[addr[7:0]]<=data;
            if(channel==1) green[addr[7:0]]<=data;
            if(channel==2) blue[addr[7:0]]<=data;
        end
    reg [7:0] overlay_palette[0:15][0:2];
    reg [7:0] overlay[0:3][0:2];
    reg [7:0] cursor[0:1023];
    reg [7:0] cmd[1:3];
    // Register storage only. Blink modulation and the window crosshair
    // are not yet mixed into the displayed pixel.
    reg [7:0] blink,overlay_mask,overlay_blink,interleave,test_control;
    // Signature seeds can be loaded and read. The video signature
    // accumulator is still outstanding.
    reg [7:0] seed[0:2];
    reg [7:0] window[5:12];
    reg [7:0] mask,control;
    reg [15:0] cx,cy;
    wire overlay_colour=addr[11:4]==8'h10;
    wire colour=addr>=12'h181 && addr<=12'h183;
    // KA42 SPX timing, measured at the VMS pointer limits. The
    // cursor coordinates include blanking before the active image.
    wire [15:0] col={5'd0,x}+16'd295-cx;
    wire [15:0] row={5'd0,y}+16'd31-cy;
`ifdef KA42_SPX_DDR
    // Three pixel clocks after the scanline RAM. Latch the address
    // before the dual-clock cursor and palette reads.
    reg [9:0] cursor_address;
    reg [1:0] shift0,shift1;
    reg inside0,inside1;
    reg [7:0] pen,cursor_byte;
    reg [23:0] base,result;
    wire [1:0] sprite_index=cursor_byte[{~shift1,1'b0}+:2] & control[7:6];
    always @(posedge video) begin
        cursor_address<={row[5:0],col[5:2]};
        shift0<=col[1:0]; shift1<=shift0;
        inside0<=row<64 && col<64; inside1<=inside0;
        pen<=pixel & mask;
        cursor_byte<=cursor[cursor_address];
        base<={red[pen],green[pen],blue[pen]};
        result<=inside1 && sprite_index!=0 ?
            {overlay[sprite_index][0],overlay[sprite_index][1],overlay[sprite_index][2]} : base;
    end
    reg [7:0] r,g,b;
    always @(posedge clk) begin
        r<=red[addr[7:0]];
        g<=green[addr[7:0]];
        b<=blue[addr[7:0]];
    end
    assign rgb=result;
`else
    wire [7:0] r=red[addr[7:0]],g=green[addr[7:0]],b=blue[addr[7:0]];
    wire [7:0] packed_row=cursor[{row[5:0],col[5:2]}];
    wire [1:0] index=packed_row[{~col[1:0],1'b0}+:2] & control[7:6];
    wire sprite=row<64 && col<64 && index!=0;
    wire [7:0] pen=pixel & mask;
    assign rgb=sprite ? {overlay[index][0],overlay[index][1],overlay[index][2]} :
                        {red[pen],green[pen],blue[pen]};
`endif
    always @* begin
        case (port_id)
            0: q=addr[7:0];
            1: q={4'b0,addr[11:8]};
            3: q=channel==0 ? r : channel==1 ? g : b;
            default: case (addr)
                'h200: q=8'h4a;
                'h201,'h202,'h203: q=cmd[addr[1:0]];
                'h204: q=mask;
                'h206: q=blink;
                'h208: q=overlay_mask;
                'h209: q=overlay_blink;
                'h20c,'h20d,'h20e: q=seed[addr[1:0]];
                'h20b: q=test_control;
                'h20a: q=interleave;
                'h305,'h306,'h307,'h308,'h309,'h30a,'h30b,'h30c: q=window[addr[3:0]];
                'h300: q=control;
                'h301: q=cx[7:0];
                'h302: q=cx[15:8];
                'h303: q=cy[7:0];
                'h304: q=cy[15:8];
                default: q=overlay_colour ? overlay_palette[addr[3:0]][channel] :
                           colour ? overlay[addr[1:0]][channel] :
                           addr[11:10]==1 ? cursor[addr[9:0]] : 0;
            endcase
        endcase
    end
    always @(posedge clk) begin
        if (reset) begin
            addr<=0; channel<=0; control<=0; mask<=255;
            blink<=0; overlay_mask<=0; overlay_blink<=0; interleave<=0; test_control<=0;
            for(integer k=5;k<=12;k=k+1) window[k]<=0;
            seed[0]<=0; seed[1]<=0; seed[2]<=0;
            cx<=0; cy<=0; cmd[1]<=0; cmd[2]<=0; cmd[3]<=0;
        end else if (access) begin
            if (!port_id[1]) begin
                if (write) begin
                    if (port_id[0]) addr[11:8]<=data[3:0];
                    else addr[7:0]<=data;
                    channel<=0;
                end
            end else begin
                if ((port_id==3 || colour || overlay_colour) && channel!=2) channel<=channel+1'b1;
                else begin channel<=0; addr<=addr+1'b1; end
                if (write && port_id!=3) begin
                    if (overlay_colour) overlay_palette[addr[3:0]][channel]<=data;
                    else if (colour) overlay[addr[1:0]][channel]<=data;
                    else if (addr[11:10]==1) cursor[addr[9:0]]<=data;
                    else case (addr)
                        'h201,'h202,'h203: cmd[addr[1:0]]<=data;
                        'h204: mask<=data;
                        'h206: blink<=data;
                        'h208: overlay_mask<=data;
                        'h209: overlay_blink<=data;
                        'h20c,'h20d,'h20e: seed[addr[1:0]]<=data;
                        'h20b: test_control<=data;
                        'h20a: interleave<=data;
                        'h305,'h306,'h307,'h308,'h309,'h30a,'h30b,'h30c: window[addr[3:0]]<=data;
                        'h300: control<=data;
                        'h301: cx[7:0]<=data;
                        'h302: cx[15:8]<=data;
                        'h303: cy[7:0]<=data;
                        'h304: cy[15:8]<=data;
                        default: ;
                    endcase
                end
            end
        end
    end
endmodule
