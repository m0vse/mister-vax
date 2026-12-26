// MP01269 L0001 FPA20. A tick denotes the falling edge of B CLK H.
// Use the enables before E51 changes state at that same edge.
module ka750_fp_clock(
    input wire clk, b_fall,
    input wire [1:0] fpclk, prr,
    input wire mem_stall, m_clk_enable, d_clk_enable, ustart, cpu_nop_l,
    output wire fp_clk_l_rise
);
    // E51 dual 74S112. Both clears are driven by FPCLK1. Mask the
    // stored Qs during clear and clear them on every system clock
    // while low, independent of the B tick.
    reg qa, qb;
    wire div23 = fpclk[1] && qb;
    always @(posedge clk) begin
        if (!fpclk[1]) begin
            qa <= 0;
            qb <= 0;
        end else if (b_fall) begin
            // K on both halves is Qb. E12 NAND drives Jb.
            qa <= qa ? !qb : fpclk[0];
            qb <= !qb && (!fpclk[0] || qa);
        end
    end

    // E29 pins 4/5/6 and 11/12/13/1. The two unused groups are
    // grounded. E50 supplies the common PRR and USTART terms.
    wire override_clk = (&prr) || div23;
    wire data_clk = d_clk_enable && cpu_nop_l && fpclk==2'b01;
    wire start_clk = m_clk_enable && ustart;
    assign fp_clk_l_rise = b_fall &&
        (override_clk || (!mem_stall && (start_clk || data_clk)));
endmodule
