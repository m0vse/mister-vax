// L0001, DEC MP01269 FPA17-19. External memory data is in physical
// pin order (D0 at bit 0), including active-low outputs. E32 and E37
// are combinational PROMs. The ten 27S27s latch on FP CLK L rising.
// uword exposes the captured PROM data before the USTART address override.
module ka750_fp_sequencer(
    input wire clk, b_fall, m_clk_l_rise, d_clk_enable, mem_stall,
    input wire [3:0] cs_fpa,
    input wire [7:0] xbuf,
    input wire mseq_init_l, ird1, utrap_l, m_clk_enable,
    input wire expor, exbus9, exb_eq_z, csbus63, fault, nsbus63, signa,
    input wire done_next_l, fpa_z_l, exa_eq_z_l, clean_fov_l, res_op,
    input wire [5:0] ird_l, opcode_data,
    input wire [7:0] butctrl,
    input wire [79:0] store_data,
    input wire fpa_ucode_dis_l,
    output wire [8:0] opcode_addr,
    output wire opcode_enable, fp_clk_l_rise,
    output reg [5:0] opcode,
    output wire [7:0] ird_addr,
    output wire ird_enable,
    output wire [4:0] butctrl_addr,
    output wire [8:0] store_addr,
    output wire [79:0] uword,
    output wire [7:0] order_l,
    output wire cpu_rd_fpa, ustart, fpa_stall_l, ctr_cout
);
    wire [3:0] cpufpa;
    wire cpu_wr_sll;
    // FPA18 E13 (74126) drives ground while enabled. R15 pulls
    // SYNCHR UCODE DIS H high when E13 releases it. Both banks
    // disconnect without stopping the PROM registers. Treat open
    // TTL inputs as high in the absence of an external fixture.
    reg [79:0] captured;
    assign uword = fpa_ucode_dis_l ? captured : {80{1'b1}};
    // E16 bit 5. The output enable on E15 affects only byte zero.
    assign fpa_stall_l = uword[13];
    ka750_fp_interface interface_reg(
        .clk(clk), .m_clk_l_rise(m_clk_l_rise), .cs_fpa(cs_fpa), .xbuf(xbuf),
        .mseq_init_l(mseq_init_l), .ird1(ird1), .utrap_l(utrap_l),
        .fpa_stall_l(fpa_stall_l), .m_clk_enable(m_clk_enable),
        .cpufpa(cpufpa), .order_l(order_l), .cpu_rd_fpa(cpu_rd_fpa),
        .cpu_wr_sll(cpu_wr_sll), .ustart(ustart),
        .opcode_addr(opcode_addr), .opcode_enable(opcode_enable));

    // E19 byte 3 bits 4:1 feed FPA20. E56 clocks independently
    // through E54/E59. D5:D0 are WBUS OPERAND L, FLOATING OPERAND L,
    // DIV H, IR04 H, IR02 H, IR01 H.
    ka750_fp_clock timing(
        .clk(clk), .b_fall(b_fall), .fpclk(uword[26:25]), .prr(uword[28:27]),
        .mem_stall(mem_stall), .m_clk_enable(m_clk_enable),
        .d_clk_enable(d_clk_enable), .ustart(ustart), .cpu_nop_l(order_l[0]),
        .fp_clk_l_rise(fp_clk_l_rise));
    always @(posedge clk)
        if (b_fall && opcode_enable) opcode <= opcode_data;

    // E38 74161. ENT is tied high, so carry stays asserted at 15
    // even if ENP is low. The counter sees the preceding ROM outputs.
    reg [3:0] step;
    assign ctr_cout = &step;
    always @(posedge clk) begin
        if (fp_clk_l_rise) begin
            captured <= store_data;
            if (!uword[15]) step <= uword[19:16];
            else if (uword[14]) step <= step + 4'd1;
        end
    end

    // E32 and E37. FPA orders 8-F supply their own low three bits.
    assign ird_addr = xbuf;
    assign ird_enable = ustart && !cpufpa[3];
    assign butctrl_addr = {ustart, uword[12:9]};
    wire [5:0] entry = ird_enable ? ~ird_l : 6'b0;
    wire [2:0] cpu_entry = cpufpa[3] ? cpufpa[2:0] : 3'b0;

    // E40 uses its inverted W output. E35 uses both non-inverting
    // outputs, with active-low enables. Convert a low wire to a set bit.
    wire [7:0] mux0 = {signa, nsbus63, fault, csbus63, exb_eq_z,
                       exbus9, expor, cpu_wr_sll};
    wire [3:0] mux1a = {exa_eq_z_l, fpa_z_l, done_next_l, order_l[3]};
    wire [3:0] mux1b = {res_op, 1'b1, clean_fov_l, 1'b1};
    wire [3:0] branch;
    assign branch[0] = !butctrl[3] && mux0[butctrl[2:0]];
    assign branch[1] = !butctrl[6] && !mux1a[butctrl[5:4]];
    assign branch[2] = !butctrl[6] && !mux1b[butctrl[5:4]];
    assign branch[3] = butctrl[7] && ctr_cout; // E30

    // E13/E34 override NEXT on USTART. E14/E12 NAND the
    // active-low NEXT lines with the pulled-up dispatch/branch bus.
    wire [8:0] next_addr = ustart ? (mseq_init_l ? 9'h1c0 : 9'h03f)
                                  : {uword[8:6], ~uword[5:0]};
    assign store_addr = next_addr | {3'b0,entry} | {6'b0,cpu_entry} | {5'b0,branch};
endmodule
