// MiSTer Set 2 events to LK201 key divisions. The LK201 device in
// the board handles command acknowledgements and ID responses.
module ka42_keys(
    input wire clk,reset,osd,
    input wire [10:0] key,
    input wire command_valid,
    input wire [7:0] command,
    output wire valid,
    output wire [7:0] data,
    input wire take
);
    reg [11:0] mapping;
    always @* case(key[8:0])
        9'h01c: mapping=12'h1c2;
        9'h032: mapping=12'h1d9;
        9'h021: mapping=12'h1ce;
        9'h023: mapping=12'h1cd;
        9'h024: mapping=12'h1cc;
        9'h02b: mapping=12'h1d2;
        9'h034: mapping=12'h1d8;
        9'h033: mapping=12'h1dd;
        9'h043: mapping=12'h1e6;
        9'h03b: mapping=12'h1e2;
        9'h042: mapping=12'h1e7;
        9'h04b: mapping=12'h1ec;
        9'h03a: mapping=12'h1e3;
        9'h031: mapping=12'h1de;
        9'h044: mapping=12'h1eb;
        9'h04d: mapping=12'h1f0;
        9'h015: mapping=12'h1c1;
        9'h02d: mapping=12'h1d1;
        9'h01b: mapping=12'h1c7;
        9'h02c: mapping=12'h1d7;
        9'h03c: mapping=12'h1e1;
        9'h02a: mapping=12'h1d3;
        9'h01d: mapping=12'h1c6;
        9'h022: mapping=12'h1c8;
        9'h035: mapping=12'h1dc;
        9'h01a: mapping=12'h1c3;
        9'h045: mapping=12'h1ef;
        9'h016: mapping=12'h1c0;
        9'h01e: mapping=12'h1c5;
        9'h026: mapping=12'h1cb;
        9'h025: mapping=12'h1d0;
        9'h02e: mapping=12'h1d6;
        9'h036: mapping=12'h1db;
        9'h03d: mapping=12'h1e0;
        9'h03e: mapping=12'h1e5;
        9'h046: mapping=12'h1ea;
        9'h029: mapping=12'h1d4;
        9'h04e: mapping=12'h1f9;
        9'h055: mapping=12'h1f5;
        9'h054: mapping=12'h1fa;
        9'h05b: mapping=12'h1f6;
        9'h05d: mapping=12'h1f7;
        9'h04c: mapping=12'h1f2;
        9'h052: mapping=12'h1fb;
        9'h041: mapping=12'h1e8;
        9'h049: mapping=12'h1ed;
        9'h04a: mapping=12'h1f3;
        9'h00e: mapping=12'h1bf;
        9'h070: mapping=12'h292;
        9'h069: mapping=12'h296;
        9'h072: mapping=12'h297;
        9'h07a: mapping=12'h298;
        9'h06b: mapping=12'h299;
        9'h073: mapping=12'h29a;
        9'h074: mapping=12'h29b;
        9'h06c: mapping=12'h29d;
        9'h075: mapping=12'h29e;
        9'h07d: mapping=12'h29f;
        9'h077: mapping=12'h2a1;
        9'h14a: mapping=12'h2a2;
        9'h07c: mapping=12'h2a3;
        9'h07b: mapping=12'h2a4;
        9'h079: mapping=12'h29c;
        9'h071: mapping=12'h294;
        9'h15a: mapping=12'h295;
        9'h066: mapping=12'h3bc;
        9'h05a: mapping=12'h4bd;
        9'h00d: mapping=12'h4be;
        9'h058: mapping=12'h5b0;
        9'h011: mapping=12'h5b1;
        9'h111: mapping=12'h5b1;
        9'h012: mapping=12'h6ae;
        9'h059: mapping=12'h6ae;
        9'h014: mapping=12'h6af;
        9'h114: mapping=12'h6af;
        9'h16b: mapping=12'h7a7;
        9'h174: mapping=12'h7a8;
        9'h175: mapping=12'h8aa;
        9'h172: mapping=12'h8a9;
        9'h170: mapping=12'h98b;
        9'h171: mapping=12'h98c;
        9'h16c: mapping=12'h98a;
        9'h169: mapping=12'h98d;
        9'h17d: mapping=12'h98e;
        9'h17a: mapping=12'h98f;
        9'h005: mapping=12'ha56;
        9'h006: mapping=12'ha57;
        9'h004: mapping=12'ha58;
        9'h00c: mapping=12'ha59;
        9'h003: mapping=12'ha5a;
        9'h00b: mapping=12'hb64;
        9'h083: mapping=12'hb65;
        9'h00a: mapping=12'hb66;
        9'h001: mapping=12'hb67;
        9'h009: mapping=12'hb68;
        9'h078: mapping=12'hc71;
        9'h007: mapping=12'hc72;
        9'h076: mapping=12'hc71;
        default: mapping=0;
    endcase
    wire [3:0] division=mapping[11:8];
    reg [15:0] updown;
    reg toggle,param_next;
    reg [255:0] held;
    reg [7:0] down;
    reg [7:0] fifo[0:15];
    reg [3:0] head,tail;
    assign data=fifo[head];
    assign valid=head!=tail;
    wire [7:0] code=mapping[7:0];
    wire report=updown[division] ? key[9]!=held[code] : key[9];
    always @(posedge clk) begin
        toggle<=key[10];
        if(reset) begin
            head<=0; tail<=0; down<=0; held<=0; param_next<=0;
            updown<=16'h0240;
        end else begin
            if(command_valid && (command!=0 || param_next)) begin
                param_next<=!command[7];
                if(!param_next && (command==8'hfd || command==8'hd3))
                    updown<=16'h0240;
                else if(!param_next && !command[0])
                    updown[command[6:3]]<=command[2:1]==3;
            end
            if(valid && take) head<=head+1'b1;
            if(toggle!=key[10] && code!=0 && (!osd || !key[9]) &&
               report && tail+4'd1!=head) begin
                if(updown[division]) begin
                    held[code]<=key[9];
                    down<=key[9] ? down+1'b1 : down-1'b1;
                end
                fifo[tail]<=!key[9] && down==1 ? 8'hb3 : code;
                tail<=tail+1'b1;
            end
        end
    end
endmodule
