// Partial CVAX IPLA and specifier counter. Window starts at the current PC.
// DEC.NEXT consumes opcode + first specifier, then successive specifiers,
// then dispatches execution without consuming another byte.
module cvax_ibox (
    input wire clk, reset, advance, ready, load_id,
    input wire [47:0] window,
    output wire need_bytes, bad, iid,
    output reg [10:0] imab,
    output reg [2:0] consumed,
    output reg [7:0] opcode,
    output reg [5:0] literal, wsn,
    output reg [3:0] rn,
    output reg register_dest,
    output reg [1:0] access_type, data_length,
    output reg [31:0] mid
);
    localparam IID=0, SECOND=1, THIRD=2, EXEC=4, INDEX_BASE=5;
    reg [2:0] phase, next_phase;
    assign iid = phase == IID;
    wire [7:0] op = phase == IID ? window[7:0] : opcode;
    wire [7:0] spec = phase == IID ? window[15:8] : window[7:0];
    wire word_disp = op == 8'h31;
    wire branch = word_disp || op == 8'h11 || op == 8'h13;
    wire mfpr = op == 8'hdb;
    wire cmpzv = op == 8'hed;
    wire bit_branch = op == 8'he1 || op == 8'he0;
    wire byte_disp = opcode == 8'he1 || opcode == 8'he0 || opcode == 8'hf5 || opcode == 8'hf3;
    wire aobleq = op == 8'hf3;
    wire modify = op == 8'hf5 || op == 8'hd7;
    wire clear_op = op == 8'hd4 || op == 8'h94;
    wire bicw = op == 8'haa;
    wire movab = op == 8'h9e;
    wire move = op == 8'hd0 || op == 8'hb0;
    wire mtpr = op == 8'hda;
    wire mcom = op == 8'hd2;
    wire address_operand = cmpzv ? phase == THIRD : phase == SECOND && !mtpr;
    wire reg_mode = (move || modify || clear_op || movab || aobleq) && spec[7:4] == 5 && spec[3:0] != 15;
    wire deferred = (move || bit_branch) && spec[7:4] == 6 && spec[3:0] != 15;

    wire displacement = phase == SECOND && move && spec[7:4] == 10 && spec[3:0] != 15;
    assign need_bytes = phase != EXEC;
    reg invalid;
    assign bad = invalid && (!need_bytes || ready);
    always @* begin
        consumed = 0;
        imab = 11'h7fe;
        next_phase = IID;
        invalid = 0;
        if (load_id) begin
            consumed = byte_disp ? 1 : data_length == 1 ? 2 : 4;
        end else if (phase == EXEC) begin
            case (opcode)
                8'hda: imab = 11'h4b0; // MTPR
                8'hd0,8'hb0,8'h9e: imab = register_dest ? 11'h59e : 11'h59c;
                8'hd2: imab = 11'h428; // MCOMX
                8'hdb: imab = 11'h4b4; // MFPR, memory
                8'hed: imab = 11'h508; // FIELDX, memory
                8'hf3: imab = 11'h48a; // AOBX.RMODE
                8'hf5: imab = 11'h504; // SOBX
                8'hd7: imab = 11'h584; // DECX
                8'haa: imab = 11'h418; // BICX2
                8'h94,8'hd4: imab = 11'h588; // CLRX
                8'he0,8'he1: imab = 11'h490; // BBX, memory
                default: invalid = 1;
            endcase
        end else if (ready) begin
            if (phase == IID && branch) begin
                imab = op == 8'h13 ? 11'h19e : 11'h192;
                consumed = word_disp ? 3 : 2;
            end else if (phase == INDEX_BASE) begin
                invalid = !deferred;
                next_phase = SECOND;
                imab = 11'h0c6;
                consumed = 1;
            end else if (move && phase == IID && spec[7:4] == 4) begin
                invalid = spec[3:0] == 15;
                next_phase = INDEX_BASE;
                imab = 11'h082;
                consumed = 2;
            end else if (displacement) begin
                next_phase = EXEC;
                imab = 11'h094;
                consumed = 2;
            end else if (clear_op && spec == 8'h9f) begin
                next_phase = EXEC;
                imab = 11'h092;
                consumed = 6;
            end else if (modify || clear_op || (aobleq && phase == SECOND)) begin
                invalid = !reg_mode;
                next_phase = EXEC;
                imab = 11'h084;
                consumed = aobleq ? 1 : 2;
            end else if (movab && phase == IID) begin
                invalid = spec != 8'hcf;
                next_phase = SECOND;
                imab = 11'h094;
                consumed = 4;
            end else if (mfpr || cmpzv || bit_branch || mtpr || move || mcom || movab || aobleq || bicw) begin
                next_phase = (phase == SECOND && !cmpzv) ? EXEC : phase + 3'd1;
                if (phase == IID && (move || mcom || bicw) && spec == 8'h8f) begin
                    imab = 11'h08e;
                    consumed = 2;
                end else if (address_operand && (reg_mode || deferred)) begin
                    imab = reg_mode ? 11'h084 : 11'h086;
                    consumed = 1;
                end else if (address_operand) begin
                    invalid = spec != 8'h9f;
                    imab = 11'h092;
                    consumed = 5;
                end else begin
                    invalid = spec[7:6] != 0;
                    imab = 11'h080;
                    consumed = phase == IID ? 2 : 1;
                end
            end else invalid = 1;
        end
    end
    always @(posedge clk) begin
        if (reset) begin
            phase <= IID;
            opcode <= 0;
            access_type <= 0;
            data_length <= 2;
            wsn <= 32;
            mid <= 0;
            literal <= 0;
            rn <= 0;
            register_dest <= 0;
        end else if (advance && (ready || !need_bytes)) begin
            if (!load_id) phase <= next_phase;
            if (load_id)
                mid <= byte_disp ? {{24{window[7]}},window[7:0]} :
                       data_length == 1 ? {16'b0,window[15:0]} : window[31:0];
            else if (phase != EXEC) begin
                if (phase == IID) opcode <= op;
                if (branch)
                    mid <= word_disp ? {{16{window[23]}},window[23:8]} :
                                       {{24{window[15]}},window[15:8]};
                else begin
                    literal <= spec[5:0];
                    rn <= spec[3:0];
                    register_dest <= reg_mode;
                    if (clear_op && spec == 8'h9f) mid <= window[47:16];
                    if (displacement) mid <= {{24{window[15]}},window[15:8]};
                    if (movab && phase == IID) mid <= {{16{window[31]}},window[31:16]};
                    if (address_operand && spec == 8'h9f) mid <= window[39:8];
                    // IPLA R=2, V=1. WSN selects W0, W2, W4, SC.
                    access_type <= modify || (bicw && phase == SECOND) || (aobleq && phase == SECOND) ? 3 : movab && phase == IID ? 0 :
                                   address_operand || clear_op ? 1 : 2;
                    data_length <= op == 8'h94 || (bit_branch && address_operand) || (movab && phase == IID) ||
                                   (cmpzv && (phase == SECOND || phase == THIRD)) ? 0 : (op == 8'hb0 || bicw) ? 1 : 2;
                    case (phase)
                        IID, INDEX_BASE: wsn <= 32;
                        SECOND: wsn <= 34;
                        THIRD:  wsn <= 36;
                        default: wsn <= 39;
                    endcase
                end
            end
        end
    end
endmodule
