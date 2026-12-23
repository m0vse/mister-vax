`ifndef MISTER_PLL_MODEL
`define MISTER_PLL_MODEL
`timescale 1ns/1ps
// PLL-only stimulus: the core clock follows the bench's 25 MHz reference,
// while video advances independently at 65 MHz, including sub-cycle phases.
module pll(input refclk,rst,output outclk_0,outclk_1,locked);
reg pixel_clk=0;
reg pixel_enabled=1;
always begin
    wait(pixel_enabled);
    #(1000.0/130.0) pixel_clk=~pixel_clk;
end
assign outclk_0=refclk,outclk_1=pixel_clk,locked=~rst;
endmodule
`endif
