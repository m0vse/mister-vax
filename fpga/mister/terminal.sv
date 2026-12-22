// Local PS/2 keyboard and 40x20 terminal. Every displayed body character
// originates at the CPU console's transmit register; there is no command parser.
module mister_terminal(
    input clk,reset,active,starting,failed,
    input [10:0] ps2_key,
    input [7:0] tx_data,
    input tx_toggle,rx_toggle,
    output tx_ready,rx_valid,
    output [7:0] rx_data,
    output reg input_overrun=0,
    input [9:0] x,y,
    output [23:0] rgb
);
    (* ramstyle="M10K" *) reg [6:0] cells[0:799];
    (* ramstyle="M10K" *) reg [7:0] font[0:1023];
    initial $readmemh("diagnostics/font.hex",font);
    reg [7:0] fifo[0:63];
    reg [6:0] rp=0,wp=0;
    reg key_seen=0,control=0,shift=0;
    reg rx_seen=0,tx_seen=0;
    reg [5:0] cx=0;
    reg [4:0] cy=0,top=0;
    reg [9:0] clear_address=0;
    reg [5:0] clear_left=0;
    reg [1:0] state=0; // 0 full clear, 1 ready, 2 clear new bottom row
    function [4:0] physical_row(input [4:0] row,input [4:0] origin);
        reg [5:0] sum;
        begin sum={1'b0,row}+origin;physical_row=sum>=20 ? sum-20 : sum;end
    endfunction
    wire [9:0] cursor_address=physical_row(cy,top)*10'd40+cx;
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
    assign tx_ready=active && state==1;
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
        end else if(state==0) begin
            cells[clear_address]<=7'd32;
            if(clear_address==799) state<=1;else clear_address<=clear_address+1'b1;
        end else if(state==2) begin
            cells[clear_address]<=7'd32;
            clear_address<=clear_address+1'b1;
            if(clear_left==1) state<=1;else clear_left<=clear_left-1'b1;
        end else if(tx_seen!=tx_toggle) begin
            tx_seen<=tx_toggle;
            if(tx_data==13) cx<=0;
            else if(tx_data==10) begin
                if(cy<19) cy<=cy+1'b1;
                else begin
                    clear_address<=top*10'd40;clear_left<=40;state<=2;
                    top<=top==19 ? 0 : top+1'b1;
                end
            end else if(tx_data==8) begin if(cx!=0) cx<=cx-1'b1;end
            else if(tx_data>=32 && tx_data<127) begin
                cells[cursor_address]<=tx_data[6:0];
                if(cx<39) cx<=cx+1'b1;
                else begin
                    cx<=0;
                    if(cy<19) cy<=cy+1'b1;
                    else begin
                        clear_address<=top*10'd40;clear_left<=40;state<=2;
                        top<=top==19 ? 0 : top+1'b1;
                    end
                end
            end
        end
    end
    wire [9:0] yy=y-128;
    wire [4:0] row=yy[8:4];
    wire [5:0] column=x[9:4];
    wire [9:0] video_address=physical_row(row-1'b1,top)*10'd40+column;
    reg [319:0] banner;
    always @* begin
        if(row==0) banner="VAX ROM CONSOLE - F12: CPU SMOKE TESTS  ";
        else if(failed) banner="CONSOLE START FAILED - CORE RESET       ";
        else if(starting) banner="STARTING ORIGINAL CONSOLE MICROCODE     ";
        else if(input_overrun) banner="KEYBOARD FULL - RETYPE COMMAND          ";
        else banner="TRY E/G 0 OR D/G 0 12345678             ";
    end
    reg [6:0] character;
    reg [2:0] fx1,fy1,fx2,fy2;
    reg visible1,visible2,cursor1,cursor2,banner1,banner2;
    reg [7:0] glyph;
    reg [24:0] blink=0;
    always @(posedge clk) begin
        blink<=blink+1'b1;
        if(row==0 || row==21) character<=banner[319-column*8 -:8];
        else if(row>=1 && row<=20 && column<40) character<=cells[video_address];
        else character<=32;
        fx1<=x[3:1];fy1<=yy[3:1];fx2<=fx1;fy2<=fy1;
        visible1<=x<640 && y>=128 && y<480;visible2<=visible1;
        cursor1<=row==cy+1'b1 && column==cx && blink[24] && state==1;
        cursor2<=cursor1;banner1<=row==0 || row==21;banner2<=banner1;
        glyph<=font[{character,fy1}];
    end
    wire ink=(fx2<5 && fy2<7 && glyph[4-fx2]) || (cursor2 && fy2==7 && fx2<6);
    assign rgb=visible2 && ink ? (banner2 ? 24'h72cff5 : 24'hdce4e8) : 24'h10161c;
endmodule
