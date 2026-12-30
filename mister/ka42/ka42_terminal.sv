// 1024x768 serial monitor at 60 MHz. 80 columns, 30 visible rows.
module ka42_terminal(input wire clk,reset,tx,loaded,fault,
    input wire hide_leds,input wire [7:0] leds,
    output reg [23:0] rgb,output reg hs,vs,de);
    wire valid;
    wire [7:0] data;
    ka750_receiver #(.BIT_CLOCKS(522)) receiver(.clk(clk),.reset(reset),
        .rx(tx),.valid(valid),.take(valid),.data(data));
    reg [6:0] text_ram[0:4095];
    reg [7:0] glyph[0:1023];
    initial $readmemh("glyph.hex",glyph);
    reg [6:0] col;
    reg [4:0] row,top;
    reg [12:0] clear;
    reg initializing;
    wire wrap=col==80 && data>=32;
    wire [4:0] following=row+1'b1;
    wire [4:0] bottom=top+5'd29;
    always @(posedge clk) begin
        if (reset) begin row<=0; col<=0; top<=0; clear<=0; initializing<=1; end
        else if (!clear[12]) begin
            text_ram[clear[11:0]]<=32;
            clear<=clear[6:0]==127 && !initializing ? 4096 : clear+1'b1;
            if (&clear[11:0]) initializing<=0;
        end else if (valid) begin
            if (data==13) col<=0;
            if (data==8 && col!=0) col<=col-1'b1;
            if (data>=32) begin
                text_ram[wrap ? {following,7'd0} : {row,col}]<=data[6:0];
                col<=wrap ? 1 : col+1'b1;
            end
            if (data==10 || wrap) begin
                row<=following;
                if (row==bottom) begin
                    top<=top+1'b1;
                    clear<={1'b0,following,6'b0,wrap};
                end
            end
        end
    end
    reg [10:0] x;
    reg [9:0] y;
    reg [6:0] column,ch;
    reg [4:0] scanline;
    reg [1:0] line_repeat;
    reg [3:0] subx;
    reg [2:0] dot,delayed_dot,gy;
    reg [4:0] dots;
    reg [1:0] h,v,visible,inside_text,cursor;
    // Two groups in the top border. From left to right, state 7..4
    // and substate 3..0. Pipeline the indicators with the text raster.
    wire state_group=x>=832 && x<896;
    wire sub_group=x>=912 && x<976;
    wire [2:0] lamp_index=state_group ? {1'b1,~x[5:4]} : {1'b0,2'd0-x[5:4]};
    reg [1:0] panel,lit;
    wire [4:0] line_no=top+scanline;
    wire ink=cursor[1] || (delayed_dot<5 && dots[4-delayed_dot]);
    always @(posedge clk) begin
        if(reset) begin x<=0;y<=0; end
        else if(x==1247) begin x<=0;y<=y==801 ? 0 : y+1'b1; end
        else x<=x+1'b1;
        if (x<32 || x>=992) begin column<=0; subx<=0; end
        else if(subx==11) begin column<=column+1'b1;subx<=0;end
        else subx<=subx+1'b1;
        // Eight glyph rows, each held for three raster lines. Advance
        // during blanking so no divider sits in the pixel path.
        if (reset || (x==1247 && y==23)) begin
            scanline<=0; gy<=0; line_repeat<=0;
        end else if (x==1247 && y>=24 && y<744) begin
            if (line_repeat==2) begin
                line_repeat<=0;
                gy<=gy+1'b1;
                if (&gy) scanline<=scanline+1'b1;
            end else line_repeat<=line_repeat+1'b1;
        end
        ch<=text_ram[{line_no,column}];
        dots<=glyph[{ch,gy}][4:0];
        dot<=subx[3:1]; delayed_dot<=dot;
        cursor<={cursor[0],line_no==row && column==col && gy==7};
        inside_text<={inside_text[0],x>=32 && x<992 && y>=24 && y<744};
        h<={h[0],x>=1048 && x<1152};
        v<={v[0],y>=771 && y<777};
        panel<={panel[0],!hide_leds && (state_group || sub_group) &&
            x[3:0]>=3 && x[3:0]<13 && y>=7 && y<17};
        lit<={lit[0],leds[lamp_index]};
        visible<={visible[0],x<1024 && y<768};
        hs<=h[1]; vs<=v[1]; de<=visible[1];
        rgb<=!visible[1] ? 0 : panel[1] ? (lit[1] ? 24'hff552b : 24'h311a19) :
            !inside_text[1] ?
            (fault ? 24'h981610 : loaded ? 24'h124034 : 24'h624410) :
            ink ? 24'hb2ffce : 24'h04100e;
    end
endmodule
