// Bring-up subset of the CVAX execution and instruction boxes. One clock
// per microword. The instruction source supplies six bytes at PC, with
// the opcode in the low byte. Unsupported work stops before writeback.
module cvax_powerup #(
    parameter IMAGE = "build/cvax/cvax2.hex"
) (
    input wire clk, reset, hold,
    input wire [47:0] instruction,
    input wire mem_ready,
    input wire [4:0] irq_level,
    input wire [9:0] irq_vector,
    output wire irq_ack,
    input wire [31:0] mem_rdata,
    output wire mem_valid, mem_write,
    output wire [31:0] va,
    output wire [31:0] mem_wdata,
    output wire [1:0] mem_size,
    input wire ready,
    output wire request, zap_tb,
    output reg [31:0] p1lr,
    output wire [31:0] pc, psl, sp, savepc, savepsl,
    output reg [31:0] viba,
    output wire [10:0] upc,
    output wire [40:0] mib,
    output wire unsupported, retired,
    output reg mapen, prefetch,
    output wire clear_buffers, clear_mmgt_td, clear_state54, map_jizj,
    output wire ipr_write,
    output wire [3:0] ipr,
    output wire [31:0] ipr_data
);
    localparam [5:0] SP=14, PC=15, ISP=20, SAVEPSL=21, SAVEPC=22,
                     SC=39, PSL=43, Q=44;
    reg [31:0] rf [0:63];
    wire [31:0] mid;
    reg [2:0] alu_nzv;
    reg alu_carry;
    reg [2:0] state_bits;
    reg [1:0] micro_dl;
    reg dl_override;
    reg [31:0] iccs, cadr, p0lr, slr;
    assign pc = rf[PC];
    assign sp = rf[SP];
    assign psl = rf[PSL];
    assign savepc = rf[SAVEPC];
    assign savepsl = rf[SAVEPSL];

    wire [10:0] fetch;
    wire [4:0] bcs;
    wire dispatch, illegal;
    wire [10:0] imab;
    wire [7:0] opcode;
    wire [3:0] rn;
    wire register_dest, previous_reg;
    wire [3:0] old_rn;
    reg [3:0] override_rn;
    reg rn_active, restore_pending;
    wire [5:0] spec_literal, wsn;
    wire [1:0] access_type, operand_dl;
    wire [1:0] dl = dl_override ? micro_dl : operand_dl;
    wire [2:0] consumed;
    wire need_bytes, bad_decode, iid;
    wire load_id = mib[12] && bcs == 5'h1e;
    reg branch_condition;
    always @* begin
        case (opcode)
            8'h12: branch_condition = !psl[2];
            8'h13: branch_condition = psl[2];
            8'h14: branch_condition = !psl[3] && !psl[2];
            8'h15: branch_condition = psl[3] || psl[2];
            8'h18: branch_condition = !psl[3];
            8'h19: branch_condition = psl[3];
            8'h1a: branch_condition = !psl[0] && !psl[2];
            8'h1b: branch_condition = psl[0] || psl[2];
            8'h1c: branch_condition = !psl[1];
            8'h1d: branch_condition = psl[1];
            8'h1e: branch_condition = !psl[0];
            8'h1f: branch_condition = psl[0];
            8'he0,8'he2,8'he4,8'he8: branch_condition = !alu_nzv[1];
            8'he1,8'he3,8'he5,8'he9: branch_condition = alu_nzv[1];
            default: branch_condition = 0;
        endcase
    end
    wire take_branch = mib[23:19] == 5'h18 && branch_condition;
    // At an initial decode the PC still addresses the unconsumed opcode.
    // Enter IE.VAX.INTERRUPT instead of advancing the specifier counter.
    wire take_irq = dispatch && iid && prefetch && irq_level > psl[20:16];
    wire decode = (dispatch && !take_irq) || load_id;
    reg [4:0] accepted_ipl;
    cvax_ibox ibox(
        .clk(clk), .reset(reset), .advance(retired && decode && !bad_decode),
        .ready(ready), .load_id(load_id), .window(instruction), .need_bytes(need_bytes), .iid(iid),
        .bad(bad_decode), .imab(imab), .consumed(consumed), .opcode(opcode), .rn(rn), .register_dest(register_dest),
        .previous_reg(previous_reg), .old_rn(old_rn),
        .literal(spec_literal), .wsn(wsn), .access_type(access_type), .data_length(operand_dl), .mid(mid)
    );
    reg [5:0] prior_sc;
    reg [2:0] utest;
    reg bad_case;
    always @* begin
        utest = 0;
        bad_case = 0;
        case (bcs)
            5'h10: utest = alu_nzv;
            5'h11: utest = {alu_nzv[2:1],alu_carry};
            5'h12: utest = prior_sc[2:0];
            5'h13: utest = prior_sc[5:3];
            5'h15: utest = psl[26:24];
            5'h16: utest = state_bits;
            5'h1a: utest = 0; // Physical write probe succeeded.
            5'h1b: utest = {1'b0,dl};
            5'h1c: utest = {1'b0,previous_reg,register_dest};
            5'h1d: utest = opcode[2:0];
            5'h1e: utest = {access_type[1],1'b0,!ready};
            default: bad_case = mib[12] && bcs[4];
        endcase
    end
    wire wait_spec = dispatch && !iid && need_bytes && !ready;
    wire stall = hold || unsupported || (mem_valid && !mem_ready) || wait_spec;
    cvax_store #(.IMAGE(IMAGE)) store(clk, fetch, mib);
    cvax_useq sequencer(
        .clk(clk), .reset(reset), .stall(stall), .seq(mib[12:0]),
        .access_type(access_type), .data_length(dl), .imab(take_irq ? 11'h302 : bad_decode ? 11'h7fe : imab), .utest(utest),
        .trap(take_branch && !hold), .trap_base(11'h100), .trap_test(3'b0),
        .upc(upc), .fetch(fetch), .dispatch(dispatch), .illegal(illegal), .bcs(bcs)
    );
    assign request = decode && need_bytes && prefetch && !hold;

    wire [2:0] format = mib[40:38];
    wire [4:0] fn = mib[37:33];
    wire [5:0] a = mib[18:13];
    wire [3:0] b = mib[31:28];
    wire [4:0] misc = mib[23:19];
    wire [1:0] dst = mib[27:26];
    wire [5:0] a_reg = a == 6'h2a || a == 6'h3a ? {2'b0,rn_active ? override_rn : rn} : a == 6'h28 ? wsn : a;
    wire [31:0] aval = a == 6'h2e ? 32'd1 :
                       a == 6'h2f ? {32{alu_nzv[2]}} : rf[a_reg];
    reg [31:0] va_base, vap;
    wire [31:0] bval = b == 11 ? 32'd1 << dl : b == 12 ? va_base : b == 13 ? vap : b == 10 ? mid : b == 8 ? rf[wsn] : rf[{2'b10,b}];
    // One SMULS step. The last step's negative-multiplier correction
    // is a separate subtraction in DEC's INT.MULT.NEG routine.
    wire [32:0] product_sum = {aval[31],aval} +
                              (rf[Q][0] ? {bval[31],bval} : 33'b0);
    wire [31:0] literal = {24'b0, mib[34:27]} << {mib[39:38], 3'b000};
    // FIELD.1 rotates using the SC value before the previous write.

    wire [4:0] shift = misc == 5'h1b ? {3'b0,dl} : fn == 0 ? prior_sc[4:0] : fn;
    wire [31:0] upper = !mib[32] && dst == 1 ? 0 :
                        a == 6'h2f ? {32{bval[31]}} : aval;
    wire [31:0] lower = mib[32] && dst == 3 ? 0 : bval;
    wire [5:0] amount = mib[32] ? 6'd32 - {1'b0,shift} : {1'b0,shift};
    wire [63:0] pair = {upper,lower};
    wire memory = format == 1 && (fn == 0 || fn == 4 || fn == 8);
    assign irq_ack = retired && format == 1 && fn == 15;
    assign va = memory && fn == 4 ? vap : va_base;
    assign mem_write = b[3];
    assign mem_size = mib[32] && dl != 3 ? dl : 2;
    assign mem_wdata = aval;
    assign mem_valid = memory && !reset && !hold && !unsupported && !wait_spec;
    assign ipr = {fn[0], b[2:0]};
    assign ipr_data = aval;
    reg [31:0] result;
    reg [5:0] dest;
    reg write_reg, bad_data, bad_misc, write_ipr;
    always @* begin
        result = 0;
        dest = a == 6'h38 ? wsn : a == 6'h39 ? wsn + 1'b1 : a_reg;
        write_reg = 0;
        write_ipr = 0;
        bad_data = 0;
        case (format)
            0: if (mib[37:28] != 10'd1 && mib[37:28] != 10'h20 && mib[37:28] != 2 && mib[37:28] != 10'h254) bad_data = 1; // clear STATE<5:4>
            1: begin
                // MXPS0/MXPS1. Route writes to the owning hardware block.
                if (memory) begin
                    write_reg = !mem_write && dst != 0;
                    result = mem_write ? aval : mem_rdata;
                    if ((mapen && fn != 8) || (fn != 8 && b != 2 && b != 6 && b != 12 && !(fn == 4 && (b == 8 || b == 0)))) bad_data = 1;
                    if (fn == 8 && (b != 0 || dst != 1)) bad_data = 1;
                end else if (fn == 15 && b == 0 && dst == 1) begin
                    result = {22'b0,irq_vector};
                    write_reg = 1;
                end else if (fn == 16 && (b == 2 || b == 12)) begin
                    // Probe checks translation and protection only. With
                    // MAPEN off, even a worst-case SP probe beyond RAM succeeds.
                    bad_data = mapen;
                end else if (fn == 29 && (b[2:0] == 1 || b[2:0] == 2 || b[2:0] == 4)) begin
                    // Translation length registers are stored in E-box format.
                    write_reg = !b[3];
                    result = b[3] ? aval : b == 1 ? p0lr : b == 2 ? p1lr : slr;
                end else if (fn != 30 && fn != 31) bad_data = 1;
                else if (b[3]) begin
                    case (ipr)
                        4'h4: write_ipr = 0; // delayed RN restore
                        4'h1, 4'h6, 4'h8, 4'h9, 4'hd: write_ipr = 1;
                        default: bad_data = 1;
                    endcase
                    if (dst != 0) bad_data = 1;
                end else if (ipr == 2 && dst == 1) begin
                    result = {27'b0,accepted_ipl};
                    write_reg = 1;
                end else if (ipr == 4 && dst == 1) begin
                    result = register_dest ? {24'b0,4'h5,rn} : {26'b0,spec_literal};
                    write_reg = 1;
                end else if (ipr == 9 && dst == 1) begin
                    result = cadr;
                    write_reg = 1;
                end else if (ipr == 8 && dst == 1) begin
                    result = iccs;
                    write_reg = 1;
                end else if (ipr == 4'hd && dst == 1) begin
                    result = {31'b0,mapen};
                    write_reg = 1;
                end else bad_data = 1;
            end
            2,3: begin

                write_reg = dst != 0;
                if (dst == 2) dest = wsn;
                if (dst == 3) dest = b == 8 ? wsn : b == 9 ? wsn + 1'b1 : {2'b10,b};
                if (format == 2) result = pair[amount +: 32];
                else case (fn)
                    0: result = aval + bval;
                    1: result = aval | bval;
                    3: result = aval - 1;
                    4: result = bval;
                    6: result = aval & ~bval;
                    8: result = ~bval;
                    9: result = aval ^ bval;
                    17: result = aval + bval + 1;
                    12: result = aval & bval;
                    13: result = product_sum[32:1];
                    20: result = aval - bval;
                    24: result = bval - aval;
                    25: result = aval + 1;
                    26: result = -bval;
                    10: result = aval;
                    default: bad_data = 1;
                endcase
            end
            4,5,6,7: begin
                write_reg = mib[26];
                case (mib[37:35])
                    0: result = aval - literal;
                    1: result = literal - aval;
                    2: result = aval + literal;
                    3: result = aval & literal;
                    4: result = aval | literal;
                    6: result = aval & ~literal;
                    7: result = aval ^ literal;
                    5: result = literal;
                    default: bad_data = 1;
                endcase
            end
            default: bad_data = 1;
        endcase
        bad_misc = misc == 5'h14; // SET.REEXECUTE needs instruction recovery
    end
    // A final DEC.NEXT may share a cycle with a store or flag update.
    // Retire it once, then park at IE.IID.STALL for an unknown next opcode.
    assign unsupported = !reset && (illegal || bad_case || bad_data || bad_misc ||
                          (decode && (!prefetch || (bad_decode && upc == 11'h7fe))));
    assign retired = !reset && !stall;
    assign ipr_write = retired && write_ipr;
    assign clear_buffers = retired && misc == 4;
    assign clear_mmgt_td = retired && misc == 5'h15;
    assign clear_state54 = retired && format == 0 && b == 1;
    assign zap_tb = retired && format == 0 && fn == 1;
    assign map_jizj = retired && misc == 5'h1d;

    wire compare = format == 3 && fn == 24;
    wire byte_cc = mib[32] && (format == 1 || format == 3) && dl == 0;
    wire word_cc = mib[32] && (format == 1 || format == 3) && dl == 1;
    wire [31:0] mask = byte_cc ? 32'hff : word_cc ? 32'hffff : 32'hffffffff;
    wire [31:0] lhs = (compare ? bval : aval) & mask;
    wire [31:0] rhs = (compare ? aval : bval) & mask;
    wire [31:0] sign_offset = (mask >> 1) + 1;
    wire negative = |(result & sign_offset);
    wire overflow = format == 3 && (
        ((fn == 20 || fn == 24) && |((lhs ^ rhs) & (lhs ^ result) & sign_offset)) ||
        (fn == 0 && |(~(lhs ^ rhs) & (lhs ^ result) & sign_offset)) ||
        (fn == 25 && lhs == sign_offset - 1) ||
        (fn == 3 && lhs == sign_offset) || (fn == 26 && rhs == sign_offset));
    wire zero = (result & mask) == 0 && (misc != 5'h1a || (mib[24] ? alu_nzv[1] : psl[2]));
    wire [2:0] nzv = {negative,zero,overflow};
    wire [3:0] flags = map_jizj ? {(lhs ^ sign_offset) < (rhs ^ sign_offset),
                                   lhs == rhs, 1'b0, lhs < rhs}
                                : {nzv,psl[0]};

    wire loop_taken = (opcode == 8'hf2 && alu_nzv[2] != alu_nzv[0]) ||
                      (opcode >= 8'he2 && opcode <= 8'he5 && branch_condition) ||
                      (opcode == 8'hf4 && !psl[3]) ||
                      (opcode == 8'hf5 && !psl[2] && psl[3] == psl[1]) ||
                      ((opcode == 8'hf3 || opcode == 8'hf1 || opcode == 8'h9d || opcode == 8'h3d) && (alu_nzv[1] || alu_nzv[2] != alu_nzv[0]));

    always @(posedge clk) begin
        if (reset) begin
            p0lr <= 0;
            slr <= 0;
            accepted_ipl <= 0;
            dl_override <= 0;
            state_bits <= 0;
            rn_active <= 0;
            restore_pending <= 0;
            rf[PC] <= 0;
            rf[PSL] <= 0;
            rf[SP] <= 0;
            rf[ISP] <= 0;
            mapen <= 0;
            prefetch <= 0;
            viba <= 0;
        end else if (retired) begin
            // FIELD.RMODE temporarily reads the previous specifier's GPR
            // pair. MXPS0[RN] takes effect after the second register read.
            restore_pending <= format == 1 && fn == 30 && b == 12;
            if (restore_pending || decode) rn_active <= 0;
            if (misc == 5'h17) begin
                rn_active <= 1;
                override_rn <= old_rn;
            end else if (misc == 8) begin
                rn_active <= 1;
                override_rn <= 0;
            end else if (misc == 9 && !decode) begin
                rn_active <= 1;
                override_rn <= (rn_active ? override_rn : rn) - 1'b1;
            end else if ((misc == 10 || (misc == 11 && dl == 3)) && !decode) begin
                rn_active <= 1;
                override_rn <= (rn_active ? override_rn : rn) + 1'b1;
            end
            if (take_irq) accepted_ipl <= irq_level;
            prior_sc <= rf[SC][5:0];
            if (write_reg) begin
                if (dest < 16 && format == 3 && byte_cc)
                    rf[dest][7:0] <= result[7:0];
                else if (dest < 16 && format == 3 && word_cc)
                    rf[dest][15:0] <= result[15:0];
                else if (dest >= 32 && dest <= SC && format == 3) rf[dest] <= result & mask;
                else rf[dest] <= result;
            end
            if (format == 3 && fn == 13) rf[Q] <= {product_sum[0],rf[Q][31:1]};
            if (misc == 1 || (format == 3 && dst == 3 && b == 12)) va_base <= result;
            if (memory) vap <= va + 4;
            if (misc == 2 || (write_reg && dest == 45)) vap <= result;
            if (misc == 17) state_bits[0] <= 1;
            if (misc == 3) rf[SC] <= result;
            if (decode) dl_override <= 0;
            else if (misc >= 12 && misc <= 15) begin
                dl_override <= 1;
                micro_dl <= misc[1:0];
            end
            if (misc == 16) state_bits <= 0;
            if (misc == 18) state_bits[1] <= 1;
            if (misc == 19) state_bits[2] <= 1;
            if (mib[24]) begin
                alu_nzv <= nzv;
                alu_carry <= (fn == 20 && aval >= bval) || (fn == 24 && bval >= aval);
            end
            if (mib[25]) rf[PSL][3:0] <= flags;
            if (write_ipr && ipr == 9) cadr <= aval;
            if (write_ipr && ipr == 8) iccs <= aval;
            if (write_ipr && ipr == 4'hd) mapen <= aval[0];
            if (misc == 6) prefetch <= 0;
            if (format == 1 && fn == 29 && b[3]) begin
                if (b == 9) p0lr <= aval;
                if (b == 10) p1lr <= aval;
                if (b == 12) slr <= aval;
            end
            if (misc == 5 || misc == 7) prefetch <= 1;
            if (misc == 5'h16 || take_branch ||
                (misc == 5'h19 && loop_taken)) begin
                viba <= result;
                rf[PC] <= result;
            end
            if (decode && ready && !bad_decode && consumed != 0)
                rf[PC] <= pc + {29'b0,consumed};
        end
    end
endmodule
