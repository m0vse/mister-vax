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
    output reg register_dest, previous_reg,
    output reg [3:0] old_rn,
    output reg [1:0] access_type, data_length,
    output reg [31:0] mid
);
    localparam IID=0, SECOND=1, THIRD=2, EXEC=4, INDEX_BASE=5;
    reg [2:0] phase, next_phase;
    assign iid = phase == IID;
    wire [7:0] op = phase == IID ? window[7:0] : opcode;
    wire [7:0] spec = phase == IID ? window[15:8] : window[7:0];
    wire word_disp = op == 8'h31;
    wire conditional = op == 8'h12 || op == 8'h13 || op == 8'h19 || op == 8'h1f;
    wire branch = word_disp || op == 8'h11 || conditional;
    wire movzwl = op == 8'h3c;
    wire compare = op == 8'hd1;
    wire extract = op == 8'hef;
    wire ash = op == 8'h78;
    wire three = op == 8'hf1 || op == 8'hc1 || op == 8'hc3 || ash;
    wire two_alu = op == 8'hc0 || op == 8'hca;

    wire mfpr = op == 8'hdb;
    wire cmpzv = op == 8'hed;
    wire field_op = cmpzv || extract;
    wire bit_branch = op == 8'he1 || op == 8'he0;
    wire byte_disp = opcode == 8'he1 || opcode == 8'he0 || opcode == 8'hf5 || opcode == 8'hf3;
    wire aobleq = op == 8'hf3;
    wire modify = op == 8'hf5 || op == 8'hd7;
    wire clear_op = op == 8'hd4 || op == 8'h94;
    wire bicw = op == 8'haa;
    wire movab = op == 8'h9e;
    wire move = op == 8'h90 || op == 8'h7d || op == 8'hd0 || op == 8'hb0;
    wire mtpr = op == 8'hda;
    wire mcom = op == 8'hd2;
    wire address_operand = field_op ? phase == THIRD :
                           three ? phase == THIRD : phase == SECOND && !mtpr && !compare;
    wire reg_mode = spec[7:4] == 5 && spec[3:0] != 15;
    wire deferred = (move || compare || bit_branch) && spec[7:4] == 6 && spec[3:0] != 15;

    wire displacement = phase == SECOND && (move || compare) && spec[7:4] == 10 && spec[3:0] != 15;
    assign need_bytes = phase != EXEC;
    reg invalid;
    assign bad = invalid && (!need_bytes || ready);
    always @* begin
        consumed = 0;
        imab = 11'h7fe;
        next_phase = IID;
        invalid = 0;
        if (load_id) begin
            consumed = byte_disp || data_length == 0 ? 1 : (opcode == 8'hf1 || data_length == 1) ? 2 : 4;
        end else if (phase == EXEC) begin
            case (opcode)
                8'hda: imab = 11'h4b0; // MTPR
                8'h90,8'hd0,8'hb0,8'h9e,8'h3c,8'h7d: imab = register_dest ? 11'h59e : 11'h59c;
                8'hd2: imab = 11'h428; // MCOMX
                8'hdb: imab = 11'h4b4; // MFPR, memory
                8'hd1: imab = register_dest ? 11'h406 : 11'h404;
                8'hef: imab = register_dest ? 11'h50a : 11'h508;
                8'hf1: imab = 11'h48e; // ACBL register index
                8'h78: imab = register_dest ? 11'h45e : 11'h45c;
                8'hc0: imab = register_dest ? 11'h40e : 11'h40c;
                8'hca: imab = register_dest ? 11'h41a : 11'h418;
                8'hc3: imab = register_dest ? 11'h436 : 11'h434;
                8'hc1: imab = register_dest ? 11'h432 : 11'h430;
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
                imab = conditional ? 11'h19e : 11'h192;
                consumed = word_disp ? 3 : 2;
            end else if (movzwl && phase == IID) begin
                invalid = spec != 8'h9f;
                imab = 11'h092;
                consumed = 6;
                next_phase = SECOND;
            end else if ((extract && phase == THIRD && spec == 8'hef) || (phase == INDEX_BASE && spec == 8'hef)) begin
                invalid = spec != 8'hef;
                imab = phase == INDEX_BASE ? 11'h0d4 : 11'h094;
                consumed = 5;
                next_phase = phase == INDEX_BASE ? THIRD : 3;
            end else if (three && phase == SECOND && spec[7:4] == 4) begin
                invalid = spec[3:0] == 15;
                imab = 11'h082;
                next_phase = INDEX_BASE;
                consumed = 1;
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
                invalid = spec != 8'hcf && spec != 8'hef;
                next_phase = SECOND;
                imab = 11'h094;
                consumed = spec == 8'hcf ? 4 : 6;
            end else if (move && phase == IID && spec == 8'hcf) begin
                imab = 11'h094;
                consumed = 4;
                next_phase = SECOND;
            end else if (move && phase == SECOND && spec[7:4] == 8 && spec[3:0] != 15) begin
                imab = 11'h08c;
                consumed = 1;
                next_phase = EXEC;
            end else if (mfpr || field_op || compare || movzwl || three || two_alu || bit_branch || mtpr || move || mcom || movab || aobleq || bicw) begin
                next_phase = (phase == SECOND && !field_op && !three) ||
                             (phase == THIRD && three) ? EXEC : phase + 3'd1;
                if (spec == 8'h8f && ((phase == IID && (compare || move || mcom || bicw || two_alu || three)) ||
                                         (compare && phase == SECOND))) begin
                    imab = 11'h08e;
                    consumed = phase == IID ? 2 : 1;
                end else if (((address_operand || (compare && phase == SECOND)) && (reg_mode || deferred)) || ((compare || move || three || field_op || two_alu || (mtpr && phase == IID)) && reg_mode)) begin
                    imab = reg_mode ? 11'h084 : 11'h086;
                    consumed = phase == IID ? 2 : 1;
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
            old_rn <= 0;
            previous_reg <= 0;
            register_dest <= 0;
        end else if (advance && (ready || !need_bytes)) begin
            if (!load_id) phase <= next_phase;
            if (load_id)
                mid <= byte_disp ? {{24{window[7]}},window[7:0]} :
                       opcode == 8'hf1 ? {{16{window[15]}},window[15:0]} :
                       data_length == 0 ? {24'b0,window[7:0]} :
                       data_length == 1 ? {16'b0,window[15:0]} : window[31:0];
            else if (phase != EXEC) begin
                if (phase == IID) opcode <= op;
                if (branch)
                    mid <= word_disp ? {{16{window[23]}},window[23:8]} :
                                       {{24{window[15]}},window[15:8]};
                else begin
                    literal <= spec[5:0];
                    old_rn <= rn;
                    previous_reg <= register_dest;
                    rn <= spec[3:0];
                    register_dest <= reg_mode;
                    if ((clear_op || movzwl) && phase == IID && spec == 8'h9f) mid <= window[47:16];
                    if (spec == 8'hef && phase != IID) mid <= window[39:8];
                    if (displacement) mid <= {{24{window[15]}},window[15:8]};
                    if ((movab || move) && phase == IID && spec == 8'hcf)
                        mid <= {{16{window[31]}},window[31:16]};
                    if (movab && phase == IID && spec == 8'hef) mid <= window[47:16];
                    if (address_operand && spec == 8'h9f) mid <= window[39:8];
                    // IPLA R=2, V=1. WSN selects W0, W2, W4, SC.
                    access_type <= (op == 8'hf1 && phase == THIRD) || modify || ((bicw || two_alu) && phase == SECOND) || (aobleq && phase == SECOND) ? 3 : movab && phase == IID ? 0 :
                                   (extract && phase == 3) || address_operand || clear_op ? 1 : 2;
                    data_length <= op == 8'h7d ? 3 : op == 8'h94 || op == 8'h90 || (ash && phase == IID) || (bit_branch && address_operand) || (movab && phase == IID) ||
                                   (field_op && (phase == SECOND || phase == THIRD)) ? 0 :
                                   (op == 8'hb0 || bicw || (movzwl && phase == IID)) ? 1 : 2;
                    case (phase)
                        IID: wsn <= 32;
                        INDEX_BASE: wsn <= wsn;
                        SECOND: wsn <= 34;
                        THIRD:  wsn <= 36;
                        default: wsn <= 39;
                    endcase
                end
            end
        end
    end
endmodule
