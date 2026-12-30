// FCC bitmap-to-host stream. In four-bit run mode equal nibbles
// introduce a repeat count (additional pixels after the first two).
// Short counts occupy one nibble, longer counts use a nibble length
// followed by the count, least significant nibble first.
module gpx_pack(
    input wire clk,reset,enable,compressed,byte_pack,
    input wire valid,last,
    input wire [15:0] data,
    output wire take,push,
    output wire [15:0] word_out,
    output wire empty
);
    reg [3:0] colour;
    reg [20:0] count;
    reg [47:0] bits;
    reg [5:0] used;
    reg flush;
    wire [19:0] extra=count[19:0]-20'd2;
    wire [3:0] length=|extra[19:16] ? 5 : |extra[15:12] ? 4 :
                      |extra[11:8] ? 3 : |extra[7:4] ? 2 : 1;
    wire [31:0] run=count==1 ? {28'd0,colour} :
                    extra<8 ? {20'd0,extra[3:0],colour,colour} :
                    {extra,1'b1,length[2:0],colour,colour};
    wire [5:0] width=count==1 ? 4 : extra<8 ? 12 : 12+{length,2'd0};
    wire end_run=count!=0 && (flush || count==21'h100000 || (valid && colour!=data[3:0]));
    assign push=enable && (used>=16 || (flush && count==0 && used!=0));
    // A partial flush overwrites only the occupied nibbles of the
    // output latch. Unwritten bits retain the preceding output word.
    reg [15:0] latch_word;
    wire [15:0] keep=16'hffff << used;
    assign word_out=(bits[15:0] & ~keep) | (latch_word & keep);
    always @(posedge clk)
        if (reset || !enable) latch_word<=0;
        else if (push) latch_word<=word_out;
    assign take=enable && valid && !push && !flush && !end_run;
    assign empty=used==0 && count==0;
    always @(posedge clk) begin
        if (reset || !enable) begin
            colour<=0; count<=0; bits<=0; used<=0; flush<=0;
        end else if (push) begin
            bits<=bits>>16; used<=used>16 ? used-16 : 0;
        end else if (end_run) begin
            bits<=bits | ({16'd0,run} << used);
            used<=used+width; count<=0;
        end else if (take) begin
            if (compressed) begin
                colour<=data[3:0]; count<=count+1'b1;
            end else begin
                bits<=bits | ({32'd0,byte_pack ? {8'd0,data[7:0]} : data} << used);
                used<=used+(byte_pack ? 8 : 16);
            end
            if (last) flush<=1;
        end else if (empty) flush<=0;
    end
endmodule
