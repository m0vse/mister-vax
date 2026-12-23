// Local PS/2 keyboard and 80/132-column paper terminal (24/32 visible lines). Every displayed body character
// originates at the CPU console's transmit register; there is no command parser.
module mister_terminal(
    input clk,pixel_clk,reset,active,starting,failed,columns_132,
    input rdm_active,cartridge_present,tape_fault,
    input [10:0] ps2_key,
    input [7:0] tx_data,
    input tx_toggle,rx_toggle,
    output tx_ready,rx_valid,
    output [7:0] rx_data,
    output reg input_overrun=0,
    input [10:0] x,input [9:0] y,
    output [23:0] rgb
);
    (* ramstyle="M10K" *) reg [6:0] cells[0:4223];
    (* ramstyle="M10K" *) reg [7:0] font[0:2047];
    initial begin
        $readmemh("diagnostics/font-hd.hex",font);
    end
    reg [7:0] fifo[0:63];
    reg [6:0] rp=0,wp=0;
    reg key_seen=0,control=0,shift=0;
    reg rx_seen=0,tx_seen=0;
    reg [7:0] cx=0;
    reg [4:0] cy=0,top=0;
    reg [12:0] clear_address=0;
    reg [7:0] clear_left=0;
    reg [1:0] state=0; // 0 full clear, 1 ready, 2 clear new bottom row
    function [4:0] physical_row(input [4:0] row,input [4:0] origin);
        reg [5:0] sum;
        begin sum={1'b0,row}+origin;physical_row=sum>=32 ? sum-32 : sum;end
    endfunction
    wire [12:0] cursor_address=physical_row(cy,top)*13'd132+cx;
    function [7:0] key_ascii(input [7:0] scan,input shifted);
        begin
        case(scan)
            8'h1c:key_ascii="A";8'h32:key_ascii="B";8'h21:key_ascii="C";
            8'h23:key_ascii="D";8'h24:key_ascii="E";8'h2b:key_ascii="F";
            8'h34:key_ascii="G";8'h33:key_ascii="H";8'h43:key_ascii="I";
            8'h3b:key_ascii="J";8'h42:key_ascii="K";8'h4b:key_ascii="L";
            8'h3a:key_ascii="M";8'h31:key_ascii="N";8'h44:key_ascii="O";
            8'h4d:key_ascii="P";8'h15:key_ascii="Q";8'h2d:key_ascii="R";
            8'h1b:key_ascii="S";8'h2c:key_ascii="T";8'h3c:key_ascii="U";
            8'h2a:key_ascii="V";8'h1d:key_ascii="W";8'h22:key_ascii="X";
            8'h35:key_ascii="Y";8'h1a:key_ascii="Z";
            8'h45:key_ascii=shifted ? ")":"0";8'h16:key_ascii=shifted ? "!":"1";
            8'h1e:key_ascii=shifted ? "@":"2";8'h26:key_ascii=shifted ? "#":"3";
            8'h25:key_ascii=shifted ? "$":"4";8'h2e:key_ascii=shifted ? "%":"5";
            8'h36:key_ascii=shifted ? "^":"6";8'h3d:key_ascii=shifted ? "&":"7";
            8'h3e:key_ascii=shifted ? "*":"8";8'h46:key_ascii=shifted ? "(":"9";
            8'h4a:key_ascii=shifted ? "?":"/";8'h4e:key_ascii=shifted ? "_":"-";
            8'h55:key_ascii=shifted ? "+":"=";8'h41:key_ascii=shifted ? "<":",";
            8'h49:key_ascii=shifted ? ">":".";8'h4c:key_ascii=shifted ? ":":";";
            8'h54:key_ascii=shifted ? "{":"[";8'h5b:key_ascii=shifted ? "}":"]";
            8'h29:key_ascii=" ";8'h5a:key_ascii=13;8'h66:key_ascii=127;
            8'h76:key_ascii=27;8'h0d:key_ascii=9;
            default:key_ascii=0;
        endcase
        end
    endfunction
    wire [7:0] ascii_key=key_ascii(ps2_key[7:0],shift);
    assign rx_valid=active && rp!=wp;
    assign rx_data=fifo[rp[5:0]];
    assign tx_ready=active && state==1 && (columns_132 || cx<80);
    always @(posedge clk) begin
        key_seen<=ps2_key[10];
        if(reset || !active) begin
            rp<=0;wp<=0;control<=0;shift<=0;input_overrun<=0;
            rx_seen<=rx_toggle;
        end else begin
            if(rx_seen!=rx_toggle) begin
                rx_seen<=rx_toggle;
                if(rp!=wp) rp<=rp+1'b1;
            end
            if(key_seen!=ps2_key[10]) begin
                if(ps2_key[7:0]==8'h14) control<=ps2_key[9];
                else if(ps2_key[7:0]==8'h12 || ps2_key[7:0]==8'h59) shift<=ps2_key[9];
                else if(ps2_key[9] && !ps2_key[8] && ascii_key!=0) begin
                    if(wp=={~rp[6],rp[5:0]}) input_overrun<=1;
                    else begin
                        fifo[wp[5:0]]<=control ? (ascii_key & 8'h1f) : ascii_key;
                        wp<=wp+1'b1;
                    end
                end
            end
        end
    end
    always @(posedge clk) begin
        if(reset || !active) begin
            state<=0;clear_address<=0;cx<=0;cy<=0;top<=0;tx_seen<=tx_toggle;
        end else if(!columns_132 && cx>=80) begin
            // Width changes retain the paper; clamp an off-screen cursor.
            cx<=79;
        end else if(state==0) begin
            cells[clear_address]<=7'd32;
            if(clear_address==4223) state<=1;else clear_address<=clear_address+1'b1;
        end else if(state==2) begin
            cells[clear_address]<=7'd32;
            clear_address<=clear_address+1'b1;
            if(clear_left==1) state<=1;else clear_left<=clear_left-1'b1;
        end else if(tx_seen!=tx_toggle) begin
            tx_seen<=tx_toggle;
            if(tx_data==13) cx<=0;
            else if(tx_data==10) begin
                if(cy<31) cy<=cy+1'b1;
                else begin
                    clear_address<=top*13'd132;clear_left<=132;state<=2;
                    top<=top==31 ? 0 : top+1'b1;
                end
            end else if(tx_data==8) begin if(cx!=0) cx<=cx-1'b1;end
            else if(tx_data>=32 && tx_data<127) begin
                cells[cursor_address]<=tx_data[6:0];
                if(cx<(columns_132 ? 131 : 79)) cx<=cx+1'b1;
                else begin
                    cx<=0;
                    if(cy<31) cy<=cy+1'b1;
                    else begin
                        clear_address<=top*13'd132;clear_left<=132;state<=2;
                        top<=top==31 ? 0 : top+1'b1;
                    end
                end
            end
        end
    end
    wire [7:0] video_cx;
    wire [4:0] video_cy,video_top;
    wire [1:0] video_state;
    wire video_wide,video_rdm,video_tape_fault,video_failed,video_overrun;
    mister_video_snapshot #(.WIDTH(25)) metadata(.source_clk(clk),.pixel_clk(pixel_clk),
        .data({cx,cy,top,state,columns_132,rdm_active,tape_fault,failed,input_overrun}),
        .stable_data({video_cx,video_cy,video_top,video_state,video_wide,video_rdm,video_tape_fault,video_failed,video_overrun}));
    wire [9:0] yy=y-208;
    wire [5:0] row=video_wide ? yy[9:4] : yy/22;
    wire [4:0] view_skip=(!video_wide && video_cy>23) ? video_cy-23 : 0;
    wire [4:0] view_top=video_top+view_skip;
    wire [10:0] text_x=x-(video_wide ? 50 : 72);
    wire [7:0] column=video_wide ? text_x/7 : text_x/11;
    wire text_visible=video_wide ? (x>=50 && x<974) : (x>=72 && x<952);
    wire [12:0] video_address=physical_row(row-1'b1,view_top)*13'd132+column;
    reg [319:0] banner;
    always_comb begin
        banner="                                        ";
        if(video_tape_fault && video_rdm)banner="RDM / TU58 FAULT                        ";
        else if(video_failed)banner="CONSOLE START FAILED                    ";
        else if(video_overrun)banner="KEYBOARD BUFFER FULL                    ";
    end
    reg [6:0] character;
    reg [2:0] fx1,fx2;
    reg [3:0] fy1,fy2;
    reg visible1,visible2,cursor1,cursor2,banner1,banner2;
    reg [7:0] glyph;
    reg [25:0] blink=0;
    always @(posedge pixel_clk) begin
        blink<=blink+1'b1;
        if((row==0) && text_visible && column<40) character<=banner[319-column*8 -:8];
        else if(row>=1 && row<=(video_wide ? 32 : 24) && column<(video_wide ? 132 : 80) && text_visible) character<=cells[video_address];
        else character<=32;
        fx1<=video_wide ? text_x%7 : ((text_x%11)*2)/3;fy1<=video_wide ? yy[3:0] : ((yy%22)*2)/3;fx2<=fx1;fy2<=fy1;
        visible1<=x<1024 && y>=208 && y<768;visible2<=visible1;
        cursor1<=text_visible && row==({1'b0,video_cy-view_skip}+6'd1) && column==video_cx && blink[25] && video_state==1;
        cursor2<=cursor1;banner1<=row==0;banner2<=banner1;
        glyph<=font[{character,fy1}];
    end
    reg [10:0] paper_x1,paper_x2;
    reg [9:0] paper_y1,paper_y2;
    always @(posedge pixel_clk)begin
        paper_x1<=x;paper_x2<=paper_x1;paper_y1<=y;paper_y2<=paper_y1;
    end
    wire tractor_margin=(paper_x2>=25 && paper_x2<43) || (paper_x2>=981 && paper_x2<999);
    wire [4:0] hole_y=(paper_y2-208)%32;
    wire [10:0] hole_x=paper_x2<512?paper_x2-34:paper_x2-990;
    // Unsigned distance also covers the positive half of each tractor hole.
    wire hole=tractor_margin && (hole_x<=5 || hole_x>=2043) && hole_y>=10 && hole_y<=21;
    wire fold=(paper_x2==46 || paper_x2==977) && paper_y2[2:0]<3;
    wire perforation=paper_y2==764 && paper_x2[2:0]<4;
    wire ink=(fx2<6 && fy2<13 && glyph[5-fx2]) || (cursor2 && fy2==13 && fx2<6);
    wire [23:0] paper=(paper_x2<24 || paper_x2>=1000 || hole)?24'h252923:
                             fold || perforation?24'hc4bea8:24'hf5f0df;
    assign rgb=visible2 && ink ? (banner2 ? 24'h8b332a : 24'h292923) : paper;
endmodule
