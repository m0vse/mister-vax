// L0001 FPA16 (MP01269 sheet 16). Input buses use the polarity
// indicated by each name. sign_data is the high three bits of E41.
module ka750_fp_sign(
    input wire clk, b_fall, sync_phase1, fp_clk_l_rise,
    input wire [7:0] mbus_exp_l,
    input wire latched_mbus15_l, sll,
    input wire [15:7] wbus,
    input wire [5:0] opcode, // physical E36 outputs
    input wire [5:0] sign_control, // E23 D5:0
    input wire csbus63, nsbus63, fs, fda_gen_and_ageb, wr_dis_dirty0_l,
    input wire [3:1] sign_data,
    output wire [7:0] sign_addr,
    output wire ffadif, wbus15_oe,
    output reg signa, signb, signx, exa_eq_z, exb_eq_z,
    output wire res_op
);
    wire [1:0] sel = sign_control[5:4];
    // E139/E60. SLL forces a positive, nonzero-exponent short literal.
    reg mbus_zero;
    always @(posedge clk)
        if (b_fall && sync_phase1) mbus_zero <= (&mbus_exp_l) && !sll;
    wire mbus_sign = !latched_mbus15_l && !sll;
    // E55/E65. E36 D5 is WBUS OPERAND L.
    wire wbus_zero = !(|wbus[14:7]) && !opcode[5];

    // E41/E46 and E69. D10 is open on sheet 16. Model its TTL input as high.
    assign sign_addr = {sign_control[1], opcode[2:0], fda_gen_and_ageb, signa, signb, 1'b0};
    assign ffadif = sign_data[1];
    wire sign_result = (fs && sign_data[3]) || (!fs && sign_data[2]);
    wire [3:0] a_inputs = {csbus63, mbus_sign, signx, sign_result};
    wire [3:0] b_inputs = {nsbus63, wbus[15], mbus_sign, 1'b1};

    // E68 is enabled by FLOATING OPERAND L. E44 and E45 load
    // independently, both using the old register values on a shared edge.
    always @(posedge clk) begin
        if (fp_clk_l_rise) begin
            if (sign_control[3]) begin
                signa <= a_inputs[sel];
                signx <= !opcode[4] && (sel[1] ? mbus_sign : signx);
                exa_eq_z <= !opcode[4] && (sel[1] ? mbus_zero : exa_eq_z);
            end
            if (sign_control[2]) begin
                signb <= b_inputs[sel];
                exb_eq_z <= !opcode[4] && (sel[1] ? wbus_zero : mbus_zero);
            end
        end
    end
    // E63 detects a negative operand with a zero exponent. E39
    // drives SIGNA on WBUS bit 15 only while its enable is asserted.
    assign res_op = (signx && exa_eq_z) || (signb && exb_eq_z);
    assign wbus15_oe = sign_control[0] && wr_dis_dirty0_l;
endmodule
