// Native specifier decode. EK-KA750-TD-002 tables 2-7 and 2-13.
// The caller supplies the current stream bytes. Only a retired decode
// or load can change the latched state.
module ka750_operand(
    input wire clk, reset, commit,
    input wire [5:0] but_code,
    input wire [15:0] stream,
    output reg [7:0] ir, osr,
    output reg [2:0] count,
    output reg [1:0] size,
    output reg size_known,
    output reg [3:0] offset
);
    wire first = but_code == 4 || but_code == 5;
    wire increment = but_code == 6 || (but_code == 1 && count < 2);
    wire load = increment || but_code == 7;
    wire [7:0] specifier = first ? stream[15:8] : load ? stream[7:0] : osr;
    wire pc_reg = specifier[3:0] == 15;
    always @* begin
        case (specifier[7:4])
            0,1,2,3: offset = 3;
            4: offset = pc_reg ? 12 : 13;
            5: offset = 0;
            6: offset = 8;
            7: offset = 4;
            8: offset = pc_reg ? 2 : 1;
            9: offset = pc_reg ? 7 : 11;
            10,12,14: offset = pc_reg ? 5 : 6;
            default: offset = pc_reg ? 9 : 10;
        endcase
    end

    // CMT098 INTLOG.MIC pp.256-257, DEFIN.MIC OS1..OS6, UVERFY.MIC
    // MV.DSIZE.TEST. Fields run from the first operand at the low end.
    localparam [1:0] B=0, W=1, L=2, Q=3;
    wire [7:0] opcode = first ? stream[7:0] : ir;
    wire [2:0] index = first ? 0 : count + 3'd1;
    wire [1:0] width_code = opcode[6:5];
    reg [11:0] sizes;
    reg known;
    always @* begin
        sizes = 0;
        known = 1;
        if (opcode[7] && width_code != 3 && opcode[4:0] <= 5'h0e) begin
            // Two- and three-operand arithmetic, logical and MNEG.
            sizes[3:0] = {width_code,width_code};
            if (opcode[0]) sizes[5:4] = width_code;
        end else if (opcode[7] && width_code != 3 &&
                     opcode[4:0] >= 16 && opcode[4:0] <= 23) begin
            sizes[1:0] = width_code;
            if (!opcode[2]) sizes[3:2] = width_code;
        end else case (opcode)
            8'h8f,8'haf,8'hcf: sizes[5:0]={3{width_code}};
            8'h10,8'h11,8'h12,8'h13,8'h14,8'h15,8'h18,8'h19,
            8'h16,8'h17,8'h1a,8'h1b,8'h1c,8'h1d,8'h1e,8'h1f: sizes[1:0] = B;
            8'h00: sizes = {L,W,Q,L,W,B};
            8'h0a: sizes = {6{L}};
            8'h0b: sizes[7:0]={B,W,L,B};
            8'h21,8'h23,8'h25,8'h27: sizes={B,W,B,W,B,W};
            8'hf8: sizes={B,W,B,B,W,B};
            8'hf9: sizes[5:0]={B,W,L};
            8'h36: sizes[5:0]={L,B,W};
            8'h24,8'h26: sizes[9:0]={B,W,B,B,W};
            8'h08,8'h09,8'h20,8'h22,8'h37: sizes[7:0]={B,W,B,W};
            8'h34,8'h35: sizes[5:0]={B,B,W};
            8'h38: sizes[7:0]={B,B,B,W};
            8'h2a,8'h2b: sizes[7:0]={B,B,B,W};
            8'h39: sizes[7:0]={B,W,B,W};
            8'h0c,8'h0d,8'h3a,8'h3b: sizes[5:0] = {B,W,B};
            8'h2e,8'h2f: sizes={B,W,B,B,B,W};
            8'h2c,8'h2d: sizes[9:0]={B,W,B,B,W};
            8'h28,8'h29: sizes[5:0]={B,B,W};
            8'h30,8'h31,8'hba,8'hbb: sizes[1:0] = W;
            8'h58: sizes[3:0] = {W,W};
            8'h78,8'h9c: sizes[5:0] = {L,L,B};
            8'h79: sizes[5:0] = {Q,Q,B};
            8'h7a: sizes[7:0] = {Q,L,L,L};
            8'h7b: sizes[7:0] = {L,L,Q,L};
            8'hb8,8'hb9: sizes[1:0] = W;
            8'hdc: sizes[1:0] = L;
            8'h7c,8'h7f: sizes[1:0] = Q;
            8'h48,8'h49,8'h4a,8'h4b,8'h68,8'h69,8'h6a,8'h6b:
                sizes[3:0] = {opcode[1] ? L : opcode[1:0],opcode[5] ? Q : L};
            8'h4f,8'h40,8'h41,8'h42,8'h43,8'h44,8'h45,8'h46,8'h47: sizes[5:0] = {L,L,L};
            8'h60,8'h61,8'h62,8'h63,8'h64,8'h65,8'h66,8'h67,8'h6f: sizes[5:0] = {Q,Q,Q};
            8'h55: sizes[5:0]={B,W,L};
            8'h75: sizes[5:0]={B,W,Q};
            8'h54: sizes[9:0]={L,L,L,B,L};
            8'h74: sizes[9:0]={Q,L,Q,B,Q};
            8'h53: sizes[1:0] = L;
            8'h73: sizes[1:0] = Q;
            8'h4c, 8'h4d, 8'h6c, 8'h6d, 8'h6e:
                sizes[3:0] = {opcode[5] ? Q : L,opcode[1:0]};
            8'h4e, 8'h50, 8'h51, 8'h52: sizes[3:0] = {L,L};
            8'h56: sizes[3:0] = {Q,L};
            8'h70, 8'h71, 8'h72, 8'h7d: sizes[3:0] = {Q,Q};
            8'h76,8'h7e: sizes[3:0] = {L,Q};
            8'h33: sizes[3:0] = {B,W};
            8'hf6: sizes[3:0] = {B,L};
            8'hf7: sizes[3:0] = {W,L};
            8'h32,8'h3c,8'h3e: sizes[3:0] = {L,W};
            8'h3f,8'hbc,8'hbd,8'hbe,8'hbf: sizes[1:0] = W;
            8'h98,8'h9a,8'h9e: sizes[3:0] = {L,B};
            8'h99,8'h9b: sizes[3:0] = {W,B};
            8'h9f: sizes[1:0] = B;
            8'hf0: sizes[7:0] = {B,B,L,L};
            8'hea,8'heb,8'hec,8'hed,8'hee,8'hef: sizes[7:0] = {L,B,B,L};
            8'h9d: sizes[7:0]={W,B,B,B};
            8'h3d: sizes[7:0]={W,W,W,W};
            8'hf1: sizes[7:0]={W,L,L,L};
            8'hf2,8'hf3: sizes[5:0]={B,L,L};
            8'h5c,8'h5d: sizes[3:0]={Q,B};
            8'h5e,8'h5f: sizes[3:0]={L,Q};
            8'h0f: sizes[3:0]={L,B};
            8'h0e,8'hfa: sizes[3:0]={B,B};
            8'hfb: sizes[3:0]={B,L};
            8'he0,8'he1,8'he2,8'he3,8'he4,8'he5,8'he6,8'he7: sizes[3:0] = {B,L};
            8'hdb,8'hda,8'hd8,8'hd9,8'hde: sizes[3:0] = {L,L};
            8'he8,8'he9,8'hdd,8'hdf,8'hf4,8'hf5: sizes[1:0] = L;
            default: known = 0;
        endcase
    end

    always @(posedge clk) begin
        if (reset) begin
            ir <= 0;
            osr <= 0;
            count <= 0;
            size <= 0;
            size_known <= 0;
        end else if (commit) begin
            if (first) ir <= opcode;
            if (first || load) osr <= specifier;
            if (first || increment) begin
                count <= index;
                size_known <= known && index < 6;
                size <= index < 6 ? sizes[{index,1'b0} +: 2] : 0;
            end
        end
    end
endmodule
