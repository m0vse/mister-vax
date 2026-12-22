`include "chipmacros.vh"
module state_cells(input fpga_clk,event_clk,gate,data,j,k,preset,reset,
    output reg positive=0,negative=0,enabled=0,jkp=0,jkn=0,
    output reg async_reset=0,async_preset=0,both=0,rs=0,transparent=0,
    output reg negative_gate=0,reset_n_actual=0);
    `FF_P(event_clk,data,positive)
    `FF_N(event_clk,data,negative)
    `FF_EN_P(event_clk,gate,data,enabled)
    `JKFF_P(event_clk,j,k,jkp)
    `JKFF_N(event_clk,j,k,jkn)
    `FF_RESET_P(event_clk,reset,data,async_reset)
    `FF_PRESET_P(event_clk,preset,data,async_preset)
    `FF_PRESET_RESET_EN_P(event_clk,preset,reset,gate,data,both)
    `RSFF(preset,reset,rs)
    `LATCH_P(gate,data,transparent)
    `LATCH_N(gate,data,negative_gate)
    `FF_RESET_N(event_clk,reset,data,reset_n_actual)
endmodule
