// MiSTer ps2_key is a toggle, make flag, E0 prefix and Set 2 scan code.
// A paper terminal sends ASCII and leaves echo and line editing to the host.
module keyboard(
    input wire clk,reset,osd,
    input wire [10:0] key,
    output wire valid,
    output wire [7:0] data,
    input wire take
);
    reg toggle, caps, caps_down;
    reg [1:0] shift, ctrl;
    wire pressed=key[9];
    wire [8:0] scan=key[8:0];
    wire changed=toggle!=key[10];
    wire shifted=|shift;
    reg [7:0] ascii;
    always @* begin
        case(scan)
            9'h01c: ascii="a";
            9'h032: ascii="b";
            9'h021: ascii="c";
            9'h023: ascii="d";
            9'h024: ascii="e";
            9'h02b: ascii="f";
            9'h034: ascii="g";
            9'h033: ascii="h";
            9'h043: ascii="i";
            9'h03b: ascii="j";
            9'h042: ascii="k";
            9'h04b: ascii="l";
            9'h03a: ascii="m";
            9'h031: ascii="n";
            9'h044: ascii="o";
            9'h04d: ascii="p";
            9'h015: ascii="q";
            9'h02d: ascii="r";
            9'h01b: ascii="s";
            9'h02c: ascii="t";
            9'h03c: ascii="u";
            9'h02a: ascii="v";
            9'h01d: ascii="w";
            9'h022: ascii="x";
            9'h035: ascii="y";
            9'h01a: ascii="z";
            9'h016: ascii=shifted ? "!" : "1";
            9'h01e: ascii=shifted ? "@" : "2";
            9'h026: ascii=shifted ? "#" : "3";
            9'h025: ascii=shifted ? "$" : "4";
            9'h02e: ascii=shifted ? "%" : "5";
            9'h036: ascii=shifted ? "^" : "6";
            9'h03d: ascii=shifted ? "&" : "7";
            9'h03e: ascii=shifted ? "*" : "8";
            9'h046: ascii=shifted ? "(" : "9";
            9'h045: ascii=shifted ? ")" : "0";
            9'h04e: ascii=shifted ? "_" : "-";
            9'h055: ascii=shifted ? "+" : "=";
            9'h054: ascii=shifted ? "{" : "[";
            9'h05b: ascii=shifted ? "}" : "]";
            9'h05d: ascii=shifted ? "|" : 8'h5c;
            9'h04c: ascii=shifted ? ":" : ";";
            9'h052: ascii=shifted ? 8'h22 : "'";
            9'h041: ascii=shifted ? "<" : ",";
            9'h049: ascii=shifted ? ">" : ".";
            9'h04a: ascii=shifted ? "?" : "/";
            9'h00e: ascii=shifted ? "~" : "`";
            9'h070: ascii="0";
            9'h069: ascii="1";
            9'h072: ascii="2";
            9'h07a: ascii="3";
            9'h06b: ascii="4";
            9'h073: ascii="5";
            9'h074: ascii="6";
            9'h06c: ascii="7";
            9'h075: ascii="8";
            9'h07d: ascii="9";
            9'h071: ascii=".";
            9'h079: ascii="+";
            9'h07b: ascii="-";
            9'h07c: ascii="*";
            9'h14a: ascii="/";
            9'h029: ascii=32;
            9'h05a,9'h15a: ascii=13;
            9'h066,9'h171: ascii=127;
            9'h00d: ascii=9;
            9'h076: ascii=27;
            default: ascii=0;
        endcase
    end
    wire letter=ascii>="a" && ascii<="z";
    wire [7:0] printable=letter && (caps ^ shifted) ? ascii-8'd32 : ascii;
    wire [7:0] value=!(|ctrl) ? printable :
                     ascii=="?" ? 8'd127 : {3'b0,ascii[4:0]};
    reg [7:0] fifo[0:7];
    reg [3:0] head,tail;
    assign valid=head!=tail;
    assign data=fifo[head[2:0]];
    wire full=(tail-head)==8;
    always @(posedge clk) begin
        toggle<=key[10];
        if(reset) begin
            caps<=0;caps_down<=0;shift<=0;ctrl<=0;head<=0;tail<=0;
        end else begin
            if(take && valid) head<=head+1'b1;
            if(osd) begin
                shift<=0;ctrl<=0;caps_down<=0;
            end else if(changed) case(scan)
                9'h012: shift[0]<=pressed;
                9'h059: shift[1]<=pressed;
                9'h014: ctrl[0]<=pressed;
                9'h114: ctrl[1]<=pressed;
                9'h058: begin
                    if(pressed && !caps_down) caps<=!caps;
                    caps_down<=pressed;
                end
                default: if(pressed && ascii!=0 && (!full || take)) begin
                    fifo[tail[2:0]]<=value;
                    tail<=tail+1'b1;
                end
            endcase
        end
    end
endmodule
