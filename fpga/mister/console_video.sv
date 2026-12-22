// Readable status console, two pixel clocks to match panel art and sync.
module mister_console_video(
    input clk,input [9:0] x,y,
    input [121:0] status,
    input [31:0] wh,
    input [15:0] host_address,fail_address,
    input busy,passed,failed,power_on,loading,file_loaded,
    input [26:0] file_bytes,
    input [6:0] checks,
    input [7:0] expected,received,mask,
    output reg [23:0] rgb
);
    (* ramstyle="M10K" *) reg [7:0] font [0:1023];
    initial $readmemh("diagnostics/font.hex",font);
    wire [9:0] yy=y-10'd144;
    wire [5:0] column=x[9:4];
    wire [4:0] row=yy[8:4];
    reg [319:0] line;
    reg [7:0] character;
    function [7:0] hexchar(input [3:0] nibble);
        case(nibble)
            0,1,2,3,4,5,6,7,8,9: hexchar=8'd48+nibble;
            10,11,12,13,14,15: hexchar=8'd65+nibble-10;
            default: hexchar="X";
        endcase
    endfunction
    reg [23:0] foreground;
    always @* begin
        line="                                        ";
        foreground=24'hdce4e8;
        case(row)
            0: line="VAX 11/750 - HARDWARE DIAGNOSTICS       ";
            2: line="CHECKS 00 / 54                          ";
            4: line="CS: 0000   CPU: HALTED   POWER: ON      ";
            5: line="WH:   00000000   CAPTURED RESULT        ";
            6: line="WBUS: 00000000                          ";
            7: line="MBUS: 00000000                          ";
            8: line="CMI:  00000000                          ";
            9: line="HOST: 0000   READ: 00                   ";
            11: line="FAIL ADDR: 0000   MASK: 00              ";
            12: line="EXPECTED: 00    RECEIVED: 00            ";
            14: line="F12: RUN CPU SMOKE TESTS                ";
            15: line="F12: PANEL CONTROLS / CORE RESET        ";
            16: line="VAX CONSOLE FIRMWARE NOT RUNNING        ";
            17: line="FILE: NONE      BYTES HEX: 000000       ";
            19: line="6 LITERAL PATTERNS / NOT FULL SELF-TEST ";
            1: begin
                if(!power_on) line="POWER OFF - SELECT LOCAL IN F12         ";
                else if(loading) line="LOADING REGISTER PROGRAM                ";
                else if(busy) line="RUNNING CPU SMOKE TESTS                 ";
                else if(failed) line="FAIL - SEE STATUS AND COMPARISON BELOW  ";
                else if(passed) line="PASS - ALL 54 COMPARISONS               ";
                else line="READY - F12 / RUN CPU SMOKE TESTS       ";
                foreground=failed ? 24'hff7864 : (passed ? 24'h57e39a : 24'h72cff5);
            end
            default: begin end
        endcase
        if(row==4) begin
            if(!status[10]) line="CS: 0000   CPU: RUNNING  POWER: ON      ";
            if(!power_on) line="CS: 0000   CPU: RESET    POWER: OFF     ";
        end
        if(row==17) begin
            if(loading) line="FILE: LOADING    BYTES: 000000          ";
            else if(file_loaded) line="FILE: LOADED     BYTES: 000000          ";
        end
        if(row==18 && status[11]) begin
            line="PARITY ERROR - CORE RESET TO CLEAR      ";foreground=24'hff7864;
        end
        character=line[319-column*8 -:8];
        case(row)
            2: if(column==7) character=8'd48+checks/10;
               else if(column==8) character=8'd48+checks%10;
            4: if(column>=4 && column<8) character=hexchar({2'b0,status[121:108]} >> ((7-column)*4));
            5,6,7,8: if(column>=6 && column<14) begin
                case(row)
                    5: character=hexchar(wh >> ((13-column)*4));
                    6: character=hexchar(status[107:76] >> ((13-column)*4));
                    7: character=hexchar(status[75:44] >> ((13-column)*4));
                    8: character=hexchar(status[43:12] >> ((13-column)*4));
                endcase
            end
            9: if(column>=6 && column<10) character=hexchar(host_address >> ((9-column)*4));
               else if(column==19) character=hexchar(status[7:4]);
               else if(column==20) character=hexchar(status[3:0]);
            11: if(!failed) character=" "; else if(column>=11 && column<15) character=hexchar(fail_address >> ((14-column)*4));
                else if(column==24) character=hexchar(mask[7:4]);
                else if(column==25) character=hexchar(mask[3:0]);
            12: if(!failed) character=" "; else if(column==10) character=hexchar(expected[7:4]);
                else if(column==11) character=hexchar(expected[3:0]);
                else if(column==26) character=hexchar(received[7:4]);
                else if(column==27) character=hexchar(received[3:0]);
            17: if(column>=27 && column<33) character=hexchar(file_bytes >> ((32-column)*4));
        endcase
    end
    reg [7:0] glyph;
    reg [2:0] pixel_x;
    reg visible_pixel;
    reg [23:0] ink;
    always @(posedge clk) begin
        glyph<=font[{character[6:0],yy[3:1]}];
        pixel_x<=x[3:1];visible_pixel<=x<640 && y>=144 && y<464 && yy[3:1]<7;
        ink<=foreground;
        rgb<=visible_pixel && pixel_x<5 && glyph[4-pixel_x] ? ink : 24'h080a0b;
    end
endmodule
