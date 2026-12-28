// Bring-up subset of the CVAX execution and instruction boxes. One clock
// per microword. The instruction source supplies six bytes at PC, with
// the opcode in the low byte. Unsupported work stops before writeback.
module cvax_powerup #(
    parameter IMAGE = "build/cvax/cvax2.hex"
) (
    input wire clk, reset, hold,
    input wire [47:0] instruction,
    input wire mem_ready,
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
                     SC=39, PSL=43;
    reg [31:0] rf [0:63];
    wire [31:0] mid;
    reg [2:0] alu_nzv;
    reg [31:0] iccs;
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
    wire [1:0] access_type, dl;
    wire [2:0] consumed;
    wire need_bytes, bad_decode, iid;
    wire load_id = mib[12] && bcs == 5'h1e;
    wire take_branch = mib[23:19] == 5'h18 &&
                       ((opcode == 8'h12 && !psl[2]) || (opcode == 8'h1f && psl[0]) || (opcode == 8'h19 && psl[3]) || (opcode == 8'h13 && psl[2]) || (opcode == 8'he1 && alu_nzv[1]) ||
                        (opcode == 8'he0 && !alu_nzv[1]));
    wire decode = dispatch || load_id;
    cvax_ibox ibox(
        .clk(clk), .reset(reset), .advance(retired && decode && !bad_decode),
        .ready(ready), .load_id(load_id), .window(instruction), .need_bytes(need_bytes), .iid(iid),
        .bad(bad_decode), .imab(imab), .consumed(consumed), .opcode(opcode), .rn(rn), .register_dest(register_dest),
        .previous_reg(previous_reg), .old_rn(old_rn),
        .literal(spec_literal), .wsn(wsn), .access_type(access_type), .data_length(dl), .mid(mid)
    );
    reg [5:0] prior_sc;
    reg [2:0] utest;
    reg bad_case;
    always @* begin
        utest = 0;
        bad_case = 0;
        case (bcs)
            5'h10: utest = alu_nzv;
            5'h12: utest = prior_sc[2:0];
            5'h13: utest = prior_sc[5:3];
            5'h15: utest = psl[26:24];
            5'h16: utest = 0; // LOOP.BR.LONG follows STATE3-0 clear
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
        .access_type(access_type), .data_length(dl), .imab(bad_decode ? 11'h7fe : imab), .utest(utest),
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
    wire [31:0] aval = a == 6'h2e ? 32'd1 : rf[a_reg];
    wire [31:0] bval = b == 11 ? 32'd1 << dl : b == 12 ? va : b == 10 ? mid : b == 8 ? rf[wsn] : rf[{2'b10,b}];
    wire [31:0] literal = {24'b0, mib[34:27]} << {mib[39:38], 3'b000};
    // FIELD.1 rotates using the SC value before the previous write.

    wire [4:0] shift = misc == 5'h1b ? {3'b0,dl} : fn == 0 ? prior_sc[4:0] : fn;
    wire [31:0] upper = !mib[32] && dst == 1 ? 0 :
                        a == 6'h2f ? {32{bval[31]}} : aval;
    wire [31:0] lower = mib[32] && dst == 3 ? 0 : bval;
    wire [5:0] amount = mib[32] ? 6'd32 - {1'b0,shift} : {1'b0,shift};
    wire [63:0] pair = {upper,lower};
    wire memory = format == 1 && (fn == 0 || fn == 4);
    reg [31:0] va_base;
    assign va = memory && fn == 4 ? va_base + 4 : va_base;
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
            0: if (mib[37:28] != 10'd1 && mib[37:28] != 10'h20) bad_data = 1; // clear STATE<5:4>
            1: begin
                // MXPS0/MXPS1. Route writes to the owning hardware block.
                if (memory) begin
                    write_reg = !mem_write;
                    result = mem_write ? aval : mem_rdata;
                    if (mapen || (b != 2 && b != 6 && b != 12 && !(fn == 4 && b == 8))) bad_data = 1;
                end else if (fn == 29 && b == 10) begin
                    result = aval; // MXPR P1LR
                end else if (fn != 30 && fn != 31) bad_data = 1;
                else if (b[3]) begin
                    case (ipr)
                        4'h4: write_ipr = 0; // delayed RN restore
                        4'h1, 4'h6, 4'h8, 4'h9, 4'hd: write_ipr = 1;
                        default: bad_data = 1;
                    endcase
                    if (dst != 0) bad_data = 1;
                end else if (ipr == 4 && dst == 1) begin
                    result = register_dest ? {24'b0,4'h5,rn} : {26'b0,spec_literal};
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
                if (dst == 3) dest = b == 8 ? wsn : {2'b10,b};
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
                    20: result = aval - bval;
                    24: result = bval - aval;
                    25: result = aval + 1;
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
        case (misc)
            0,1,3,4,5,6,7,10,11,12,13,5'he,5'h10,5'h15,5'h16,5'h17,5'h18,5'h19,5'h1a,5'h1b,5'h1c,5'h1d,5'h1e,5'h1f: bad_misc = 0;
            default: bad_misc = 1;
        endcase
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
    wire overflow = format == 3 && fn == 20 ? (aval[31] != bval[31]) && (result[31] != aval[31]) :
                    format == 3 && fn == 25 ? aval == 32'h7fffffff :
                    compare ? (bval[31] != aval[31]) && (result[31] != bval[31]) :
                    format == 3 && fn == 3 && aval == 32'h80000000;
    wire word_cc = mib[32] && !mib[40] && dl == 1;
    wire [2:0] nzv = {word_cc ? result[15] : result[31],
                      word_cc ? result[15:0] == 0 : result == 0 && (misc != 5'h1a || psl[2]), overflow};
    wire [3:0] flags = map_jizj ? {result[31] ^ overflow, result == 0, 1'b0, bval < aval}
                                : {nzv,psl[0]};

    wire loop_taken = (opcode == 8'hf5 && !psl[2] && psl[3] == psl[1]) ||
                      ((opcode == 8'hf3 || opcode == 8'hf1) && (alu_nzv[1] || alu_nzv[2] != alu_nzv[0]));

    always @(posedge clk) begin
        if (reset) begin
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
            end else if (misc == 10 && rn_active)
                override_rn <= override_rn + 1'b1;
            prior_sc <= rf[SC][5:0];
            if (write_reg) begin
                if (dest < 16 && format == 3 && mib[32] && dl == 1)
                    rf[dest][15:0] <= result[15:0];
                else rf[dest] <= result;
            end
            if (misc == 1) va_base <= result;
            if (misc == 3) rf[SC] <= result;
            if (mib[24]) alu_nzv <= nzv;
            if (mib[25]) rf[PSL][3:0] <= flags;
            if (write_ipr && ipr == 8) iccs <= aval;
            if (write_ipr && ipr == 4'hd) mapen <= aval[0];
            if (misc == 6) prefetch <= 0;
            if (format == 1 && fn == 29) p1lr <= aval;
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
