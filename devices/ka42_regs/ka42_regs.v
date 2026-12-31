// KA42-A local register space. Longword HLTCOD and diagnostic LED latch.
module ka42_regs (
    input wire clk, reset, valid, write,
    input wire [31:0] address, wdata,
    input wire [1:0] size,
    output wire ready,
    output wire [31:0] rdata,
    output reg [31:0] halt_code, led,
    output wire check_parity, lance_bank
);
    wire halt_sel = address == 32'h20080000;
    wire led_sel = address == 32'h20080010;
    // VMS selects the LANCE bank via a byte access at 20080017.
    // The console uses a longword and also writes parity at 20080014.
    wire parity_sel = address[31:2] == 30'h08020005 &&
                      (size == 0 || (size == 2 && address[1:0] == 0));
    wire [4:0] lane = {address[1:0],3'b000};
    reg [31:0] parity_control;
    assign lance_bank = parity_control[24];
    assign check_parity = parity_control[1];
    assign ready = (halt_sel && size == 2) || (led_sel && (size == 2 || size == 0)) || parity_sel;
    assign rdata = halt_sel ? halt_code : led_sel ? led : size == 0 ? {24'b0,parity_control[lane+:8]} : parity_control;
    always @(posedge clk) begin
        if (reset) begin
            halt_code <= 0;
            led <= 0;
            parity_control <= 0;
        end else if (valid && ready && write) begin
            if (halt_sel) halt_code <= wdata;
            if (parity_sel) begin
                if (size == 0) parity_control[lane+:8] <= wdata[7:0];
                else parity_control <= wdata;
            end
            if (led_sel) led <= size == 0 ? {led[31:8],wdata[7:0]} : wdata;
        end
    end
endmodule
