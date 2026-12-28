// Board register subset used by KA42-A V1.3 early startup.
// Unmapped accesses remain pending on the bus.
module ka42a_io (
    input wire clk, reset, valid, write,
    input wire [31:0] address, wdata,
    input wire [1:0] size,
    output wire ready,
    output wire [31:0] rdata, halt_code, led,
    output wire [15:0] cursor_command,
    output wire [63:0] lines,
    output wire dz_clear, io_reset,
    output reg [7:0] interrupt_mask
);
    wire local_ready, dz_ready, cursor_ready;
    wire [31:0] local_data, dz_data;
    ka42_regs regs(clk,reset,valid,write,address,wdata,size,local_ready,local_data,halt_code,led);
    ka42_dz dz(clk,reset,valid,write,address,wdata[15:0],size,dz_ready,dz_clear,dz_data,lines);
    ka42_cursor cursor(clk,reset,valid,write,address,wdata[15:0],size,cursor_ready,cursor_command);
    wire mask_sel = address == 32'h2008000c && size == 0;
    wire reset_sel = address == 32'h20020000 && size == 0 && write;
    // SIMH vax420_sysdev.c maps this longword to null_rd/null_wr.
    wire unused_sel = address == 32'h20084000 && size == 2;
    assign ready = local_ready || dz_ready || cursor_ready || mask_sel || reset_sel || unused_sel;
    assign rdata = local_ready ? local_data : dz_ready ? dz_data :
                   mask_sel ? {24'b0,interrupt_mask} : 0;
    assign io_reset = valid && reset_sel;
    always @(posedge clk) begin
        if (reset) interrupt_mask <= 0;
        else if (valid && write && mask_sel) interrupt_mask <= wdata[7:0];
    end
endmodule
