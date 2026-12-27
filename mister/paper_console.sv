// Serial paper monitor. Keep the same 32-line ring in both modes so
// changing pitch never clears the prompt or interrupts serial input.
module paper_console #(parameter BIT_CLOCKS=522) (
    input wire clk,reset,tx,wide,
    input wire [4:0] tape_id,
    input wire mounted,active,running,fault,cpu_reset,
    input wire [2:0] key,
    input wire [1:0] device,action,
    output reg [23:0] rgb,
    output reg hs,vs,de
);
    wire valid;
    wire [7:0] raw;
    wire [6:0] ch=raw[6:0];
    reg initializing;
    reg [7:0] column,remaining;
    wire busy=initializing || remaining!=0;
    ka750_receiver #(.BIT_CLOCKS(BIT_CLOCKS)) monitor(
        .clk(clk),.reset(reset),.rx(tx),.valid(valid),.take(valid && !busy),
        .data(raw),.framing(),.overrun());
    reg [6:0] paper[0:4223];
    reg [4:0] top,row;
    reg [12:0] clear_at;
    function automatic [12:0] line_start(input [4:0] line_no);
        line_start={1'b0,line_no,7'b0}+{6'b0,line_no,2'b0};
    endfunction
    wire [4:0] line_no=top+row;
    wire [4:0] next_line=line_no+5'd1;
    wire [7:0] last=wide ? 8'd131 : 8'd79;
    wire printing=ch>=32 && ch!=127;
    // Delay wrapping until another printable byte. CR LF following a
    // full line must advance only once.
    wire wrap=printing && column>last;
    wire [7:0] cursor_col=column>last ? last : column;
    always @(posedge clk) begin
        if(reset) begin
            column<=0;row<=0;top<=0;initializing<=1;clear_at<=0;remaining<=0;
        end else if(busy) begin
            paper[clear_at]<=32;
            clear_at<=clear_at+1'd1;
            if(initializing) initializing<=clear_at!=4223;
            else remaining<=remaining-1'd1;
        end else if(valid) begin
            if(printing) begin
                paper[wrap ? line_start(next_line) : line_start(line_no)+{5'b0,column}]<=ch;
                column<=wrap ? 8'd1 : column+1'd1;
            end
            if(ch==13) column<=0;
            if(ch==8 && column!=0) column<=column-1'd1;
            if(ch==9) column<=column>= (wide ? 128 : 72) ? last : {column[7:3]+5'd1,3'b0};
            if(ch==10 || wrap) begin
                if(ch==10) column<=cursor_col;
                if(row==24) begin
                    top<=top+1'd1;
                    clear_at<=line_start(next_line)+{12'b0,wrap};
                    remaining<=wrap ? 8'd131 : 8'd132;
                end else row<=row+1'd1;
            end
        end
    end

    // 1024x768 with reduced blanking, 60 MHz / 1248 / 802. Two synchronous ROM/RAM
    // reads for both the panel and the paper, then the RGB register.
    reg [10:0] x;
    reg [9:0] y;
    reg [6:0] character;
    reg [7:0] glyph[0:1023];
    initial $readmemh("glyph.hex",glyph);
    reg [4:0] dots;
    reg [1:0] h,v,visible,cursor,fascia,inside_text;
    reg [2:0] xpos,xdelay,line_delay;
    reg [4:0] text_row,raster;
    reg [2:0] dot_row;
    reg [1:0] repeat_row;
    reg [7:0] cell_no;
    reg [3:0] phase;
    wire [10:0] margin=wide ? 11'd50 : 11'd32;
    wire in_text=x>=margin && x<1024-margin && y>=118 && y<768;
    // 80 x 12 or 132 x 7 pixels. The same five dots are doubled
    // horizontally only in 80-column mode. Both pitches use 3x7 lines.
    always @(posedge clk) begin
        if(reset || !in_text) begin cell_no<=0;phase<=0;end
        else if(phase==(wide ? 6 : 11)) begin cell_no<=cell_no+1'b1;phase<=0;end
        else phase<=phase+1'b1;
        if(reset || y<118) begin text_row<=0;raster<=0;dot_row<=0;repeat_row<=0;end
        else if(x==1247) begin
            if(raster==25) begin
                raster<=0;text_row<=text_row+1'b1;dot_row<=0;repeat_row<=0;
            end else begin
                raster<=raster+1'b1;
                if(repeat_row==2) begin repeat_row<=0;dot_row<=dot_row+1'b1;end
                else repeat_row<=repeat_row+1'b1;
            end
        end
    end
    // Scale the 640-dot fascia to 960 pixels with a 3:2 phase counter.
    reg [9:0] panel_x;
    reg [1:0] panel_phase;
    always @(posedge clk) begin
        if(reset || x<32 || x>=992) begin panel_x<=0;panel_phase<=0;end
        else begin
            panel_phase<=panel_phase==2 ? 2'd0 : panel_phase+1'b1;
            if(panel_phase!=0) panel_x<=panel_x+1'b1;
        end
    end
    reg [8:0] panel_y;
    reg [1:0] row_phase;
    always @(posedge clk) begin
        if(reset || y<6) begin panel_y<=0;row_phase<=0;end
        else if(x==1247) begin
            row_phase<=row_phase==2 ? 2'd0 : row_phase+1'b1;
            if(row_phase!=0) panel_y<=panel_y+1'b1;
        end
    end
    // Tractor feed strips with punched holes and dashed tear lines.
    wire [9:0] edge_distance=x[9] ? ~x[9:0] : x[9:0];
    wire hole=edge_distance>=8 && edge_distance<17 && raster>=8 && raster<17 && !text_row[0];
    // Two-pixel dashes survive downscaling without touching the last cursor row.
    wire tear=(edge_distance[9:1]==9'd12 && y[3]) ||
              ((y[9:1]==9'd56 || y[9:1]==9'd383) && x[3]);
    reg [1:0] holes,perfs;
    wire [23:0] panel_rgb;
    front_panel panel(.clk(clk),.reset(reset),.x(panel_x),.y(panel_y),.color(panel_rgb),
        .tape_id(tape_id),.mounted(mounted),.active(active),.running(running),.fault(fault),.cpu_reset(cpu_reset),
        .device(device),.action(action),.key(key));
    wire ink=inside_text[1] && ((xdelay>=1 && xdelay<=5 && dots[5-xdelay]) || cursor[1]);
    wire [4:0] scan=top+text_row;
    always @(posedge clk) begin
        if(reset) begin x<=0;y<=0;end
        else if(x==1247) begin x<=0;y<=y==801 ? 0 : y+1'd1;end
        else x<=x+1'd1;
        character<=paper[line_start(scan)+{5'b0,(in_text ? cell_no : 8'd0)}];
        line_delay<=dot_row;
        dots<=glyph[{character,line_delay}][4:0];
        xpos<=wide ? phase[2:0] : phase[3:1];
        xdelay<=xpos;
        h<={h[0],x>=1048 && x<1152};
        v<={v[0],y>=771 && y<777};
        visible<={visible[0],x<1024 && y<768};
        fascia<={fascia[0],y<107};
        holes<={holes[0],hole};
        perfs<={perfs[0],tear};
        inside_text<={inside_text[0],in_text && raster<24};
        cursor<={cursor[0],cell_no==cursor_col && text_row==row && raster==23};
        hs<=h[1];vs<=v[1];de<=visible[1];
        rgb<=!visible[1] ? 24'b0 : fascia[1] ? panel_rgb :
             holes[1] ? 24'h22251f : perfs[1] ? 24'ha49e88 :
             ink ? 24'h292821 : 24'hf4f0dc;
    end
endmodule
