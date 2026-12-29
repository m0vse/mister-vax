// KA42-A local register space. Longword HLTCOD and diagnostic LED latch.
module ka42_regs (
    input wire clk, reset, valid, write,
    input wire [31:0] address, wdata,
    input wire [1:0] size,
    output wire ready,
    output wire [31:0] rdata,
    output reg [31:0] halt_code, led,
    output wire check_parity
);
    wire halt_sel = address == 32'h20080000;
    wire led_sel = address == 32'h20080010;
    wire parity_sel = address == 32'h20080014 && (size == 0 || size == 2);
    reg [31:0] parity_control;
    assign check_parity = parity_control[1];
    assign ready = (halt_sel && size == 2) || (led_sel && (size == 2 || size == 0)) || parity_sel;
    assign rdata = halt_sel ? halt_code : led_sel ? led : size == 0 ? {24'b0,parity_control[7:0]} : parity_control;
    always @(posedge clk) begin
        if (reset) begin
            halt_code <= 0;
            led <= 0;
            parity_control <= 0;
        end else if (valid && ready && write) begin
            if (halt_sel) halt_code <= wdata;
            if (parity_sel) parity_control <= size == 0 ? {parity_control[31:8],wdata[7:0]} : wdata;
            if (led_sel) led <= size == 0 ? {led[31:8],wdata[7:0]} : wdata;
        end
    end
endmodule
