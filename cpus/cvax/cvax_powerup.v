// Bring-up subset of the CVAX execution and instruction boxes. One clock
// per microword. The instruction source supplies three bytes at PC, with
// the opcode in the low byte. Unsupported work stops before writeback.
module cvax_powerup #(
    parameter IMAGE = "build/cvax/cvax2.hex"
) (
    input wire clk, reset, hold,
    input wire [23:0] instruction,
    input wire ready,
    output wire request,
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
    reg [31:0] mid;
    assign pc = rf[PC];
    assign sp = rf[SP];
    assign psl = rf[PSL];
    assign savepc = rf[SAVEPC];
    assign savepsl = rf[SAVEPSL];

    wire [10:0] fetch;
    wire [4:0] bcs;
    wire dispatch, illegal;
    wire branch_byte = instruction[7:0] == 8'h11;
    wire branch_word = instruction[7:0] == 8'h31;
    // IID with an empty, running prefetch queue selects IE.IID.STALL.
    wire [10:0] imab = ready ? 11'h192 : 11'h7fe;
    wire [2:0] utest = bcs == 5'h12 ? rf[SC][2:0] : psl[26:24];
    wire bad_seq = illegal || (mib[12] && bcs != 4 && bcs != 8 &&
                               bcs != 5'h12 && bcs != 5'h15);
    wire stall = hold || unsupported;
    cvax_store #(.IMAGE(IMAGE)) store(clk, fetch, mib);
    cvax_useq sequencer(
        .clk(clk), .reset(reset), .stall(stall), .seq(mib[12:0]),
        .access_type(2'b00), .data_length(2'b10), .imab(imab), .utest(utest),
        .trap(1'b0), .trap_base(11'b0), .trap_test(3'b0),
        .upc(upc), .fetch(fetch), .dispatch(dispatch), .illegal(illegal), .bcs(bcs)
    );
    assign request = dispatch && prefetch && !hold;
    wire accept = request && ready && !unsupported;

    wire [2:0] format = mib[40:38];
    wire [4:0] fn = mib[37:33];
    wire [5:0] a = mib[18:13];
    wire [3:0] b = mib[31:28];
    wire [4:0] misc = mib[23:19];
    wire [1:0] dst = mib[27:26];
    wire [31:0] aval = rf[a];
    wire [31:0] bval = b == 10 ? mid : rf[{2'b10,b}];
    wire [31:0] literal = {24'b0, mib[34:27]} << {mib[39:38], 3'b000};
    assign ipr = {fn[0], b[2:0]};
    assign ipr_data = aval;
    reg [31:0] result;
    reg [5:0] dest;
    reg write_reg, bad_data, bad_misc, write_ipr;
    always @* begin
        result = 0;
        dest = a;
        write_reg = 0;
        write_ipr = 0;
        bad_data = mib[25:24] != 0; // condition-code writes not implemented
        case (format)
            0: if (mib[37:28] != 10'd1) bad_data = 1; // clear STATE<5:4>
            1: begin
                // MXPS0/MXPS1. Route writes to the owning hardware block.
                if (fn != 30 && fn != 31) bad_data = 1;
                else if (b[3]) begin
                    case (ipr)
                        4'h1, 4'h6, 4'h8, 4'h9, 4'hd: write_ipr = 1;
                        default: bad_data = 1;
                    endcase
                    if (dst != 0) bad_data = 1;
                end else if (ipr == 4'hd && dst == 1) begin
                    result = {31'b0,mapen};
                    write_reg = 1;
                end else bad_data = 1;
            end
            3: begin
                if (mib[32] || dst == 2) bad_data = 1;
                write_reg = dst == 1 || dst == 3;
                if (dst == 3) dest = {2'b10,b};
                case (fn)
                    0: result = aval + bval;
                    1: result = aval | bval;
                    4: result = bval;
                    10: result = aval;
                    default: bad_data = 1;
                endcase
            end
            4,5,6,7: begin
                write_reg = mib[26];
                case (mib[37:35])
                    4: result = aval | literal;
                    5: result = literal;
                    default: bad_data = 1;
                endcase
            end
            default: bad_data = 1;
        endcase
        case (misc)
            0,4,5,6,5'h15,5'h16,5'h1d: bad_misc = 0;
            default: bad_misc = 1;
        endcase
    end
    assign unsupported = !reset && (bad_seq || bad_data || bad_misc ||
                          (dispatch && (!prefetch || (ready && !branch_byte && !branch_word))));
    assign retired = !reset && !stall;
    assign ipr_write = retired && write_ipr;
    assign clear_buffers = retired && misc == 4;
    assign clear_mmgt_td = retired && misc == 5'h15;
    assign clear_state54 = retired && format == 0;
    assign map_jizj = retired && misc == 5'h1d;

    always @(posedge clk) begin
        if (reset) begin
            rf[PC] <= 0;
            rf[PSL] <= 0;
            rf[SP] <= 0;
            rf[ISP] <= 0;
            mapen <= 0;
            prefetch <= 0;
            viba <= 0;
        end else if (retired) begin
            if (write_reg) rf[dest] <= result;
            if (write_ipr && ipr == 4'hd) mapen <= aval[0];
            if (misc == 6) prefetch <= 0;
            if (misc == 5) prefetch <= 1;
            if (misc == 5'h16) begin
                viba <= result;
                rf[PC] <= result;
            end
            if (accept) begin
                rf[PC] <= pc + (branch_byte ? 32'd2 : 32'd3);
                mid <= branch_byte ? {{24{instruction[15]}},instruction[15:8]} :
                                     {{16{instruction[23]}},instruction[23:8]};
            end
        end
    end
endmodule
