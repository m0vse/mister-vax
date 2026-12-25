// Serial monitor, 80 columns by 25 rows. One spare row is cleared
// before scrolling so that the visible sheet never needs a RAM copy.
module paper_console #(parameter BIT_CLOCKS=174) (
    input wire clk,reset,tx,
    input wire mounted,active,running,fault,cpu_reset,boot,secure,
    input wire [1:0] device,
    output reg [23:0] rgb,
    output reg hs,vs,de
);
    wire valid;
    wire [7:0] raw;
    wire [6:0] ch=raw[6:0];
    ka750_receiver #(.BIT_CLOCKS(BIT_CLOCKS)) monitor(
        .clk(clk),.reset(reset),.rx(tx),.valid(valid),.take(valid),
        .data(raw),.framing(),.overrun());
    reg [6:0] paper[0:2559];
    reg [6:0] column;
    reg [4:0] top,row;
    reg [11:0] clear_at;
    reg [6:0] remaining;
    reg initializing;
    function automatic [11:0] line_start(input [4:0] line_no);
        line_start={1'b0,line_no,6'b0}+{3'b0,line_no,4'b0};
    endfunction
    wire [4:0] line_no=top+row;
    wire [4:0] next_line=line_no+5'd1;
    wire scroll=row==24;
    wire printing=ch>=32 && ch!=127;
    always @(posedge clk) begin
        if(reset) begin
            column<=0;row<=0;top<=0;initializing<=1;clear_at<=0;remaining<=0;
        end else if(initializing || remaining!=0) begin
            paper[clear_at]<=32;
            clear_at<=clear_at+1'd1;
            if(initializing) initializing<=clear_at!=2559;
            else remaining<=remaining-1'd1;
        end else if(valid) begin
            if(printing) begin
                paper[line_start(line_no)+{5'b0,column}]<=ch;
                column<=column==79 ? 7'd0 : column+1'd1;
            end
            if(ch==13) column<=0;
            if(ch==8 && column!=0) column<=column-1'd1;
            if(ch==9) column<=column>=72 ? 7'd79 : {column[6:3]+4'd1,3'b0};
            if(ch==10 || (printing && column==79)) begin
                if(scroll) begin
                    top<=top+1'd1;
                    clear_at<=line_start(next_line);
                    remaining<=80;
                end else row<=row+1'd1;
            end
        end
    end
    // 20 MHz / 800 / 417 = 59.95 Hz.
    reg [9:0] x;
    reg [8:0] y;
    reg [6:0] character;
    reg [7:0] glyph[0:1023];
    initial $readmemh("glyph.hex",glyph);
    reg [4:0] dots;
    reg [1:0] h,v,visible,cursor;
    reg [2:0] xpos,xdelay;
    // Retain 25 rows below the fascia. Each seven-dot glyph row
    // takes two lines. Advance a row counter instead of dividing by 14.
    reg [4:0] text_row;
    reg [3:0] raster;
    always @(posedge clk) begin
        if(reset || y<50) begin text_row<=0; raster<=0; end
        else if(x==799) begin
            raster<=raster==13 ? 0 : raster+1'b1;
            if(raster==13) text_row<=text_row+1'b1;
        end
    end
    wire [4:0] scan=top+text_row;
    reg [1:0] fascia;
    wire [23:0] panel_rgb;
    front_panel panel(.clk(clk),.reset(reset),.x(x),.y(y),.color(panel_rgb),
        .mounted(mounted),.active(active),.running(running),.fault(fault),.cpu_reset(cpu_reset),
        .device(device),.boot(boot),.secure(secure));
    wire ink=(xdelay>=1 && xdelay<=5 && dots[5-xdelay]) || cursor[1];
    always @(posedge clk) begin
        if(reset) begin x<=0;y<=0;end
        else if(x==799) begin x<=0;y<=y==416 ? 0 : y+1'd1;end
        else x<=x+1'd1;
        character<=paper[line_start(scan)+{5'b0,(x<640 ? x[9:3] : 7'd0)}];
        xpos<=x[2:0];
        xdelay<=xpos;
        h<={h[0],x>=656 && x<752};
        v<={v[0],y>=403 && y<406};
        visible<={visible[0],x<640 && y<400};
        fascia<={fascia[0],y<50};
        cursor<={cursor[0],x[9:3]==column && text_row==row && raster==13};
        hs<=h[1];vs<=v[1];de<=visible[1];
        rgb<=!visible[1] ? 0 : fascia[1] ? panel_rgb : ink ? 24'h292821 : 24'hf4f0dc;
    end
    reg [2:0] line_delay;
    always @(posedge clk) begin
        line_delay<=raster[3:1];
        dots<=glyph[{character,line_delay}][4:0];
    end
endmodule
