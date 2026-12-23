// MP01024 DPM10 E13, 74LS374: D0..D7=IR7..IR0, Q0..Q7 to CCC.
// Output enable is grounded; BUF M CLK L clocks the eight positive-edge FFs.
module ka750_ccc_ir_buffer(input m_clk_l,input [7:0] ir_h,output reg [7:0] q_h);
    always @(posedge m_clk_l) q_h <= ir_h;
endmodule
