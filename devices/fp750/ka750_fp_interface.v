// DEC MP01269, L0001 FPA17 (PDF page 28). Isolated until the FP750
// control store and data paths are present. No generated FPGA clocks.
module ka750_fp_interface(
    input wire clk,
    input wire m_clk_l_rise, // one system tick at the rising edge of M CLK L
    input wire [3:0] cs_fpa,
    input wire [7:0] xbuf,
    input wire mseq_init_l, ird1, utrap_l, fpa_stall_l, m_clk_enable,
    output reg [3:0] cpufpa,
    output wire [7:0] order_l,
    output wire cpu_rd_fpa, cpu_wr_sll,
    output wire ustart,
    output wire [8:0] opcode_addr,
    output wire opcode_enable
);
    // E27 74S175 has clear tied high. E7 74S138 is disabled by bit 3.
    always @(posedge clk)
        if (m_clk_l_rise) cpufpa <= cs_fpa;
    assign order_l = cpufpa[3] ? 8'hff : ~(8'b1 << cpufpa[2:0]);
    // E33 inverts E7 outputs 4 and 2. Pin 7 (order 7) is unused.
    assign cpu_rd_fpa = !order_l[4];
    assign cpu_wr_sll = !order_l[2];

    // E28 74S64 followed by E33. A stalled FP read blocks dispatch.
    assign ustart = !mseq_init_l || cpufpa[3] ||
                    (ird1 && utrap_l && (fpa_stall_l || order_l[4]));
    // E31 74S157 selects only A2:0. E54/E59 qualify the E56 opcode
    // ROM clock. Supply the enable separately for use at the B phase.
    assign opcode_addr = {cpufpa[3], xbuf[7:3], cpufpa[3] ? cpufpa[2:0] : xbuf[2:0]};
    assign opcode_enable = ustart && m_clk_enable;
endmodule
