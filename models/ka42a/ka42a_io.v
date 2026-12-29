// Board register subset used by KA42-A V1.3 early startup.
// Unmapped accesses remain pending on the bus.
module ka42a_io #(
    parameter integer CLOCKS_PER_US = 10,
    parameter [47:0] MAC = 48'h020000004201,
    parameter NVR_IMAGE = ""
) (
    input wire clk, reset, valid, write,
    input wire [31:0] address, wdata,
    input wire [1:0] size,
    output wire ready,
    output wire [31:0] rdata, halt_code, led,
    output wire [15:0] cursor_command,
    output wire [63:0] lines,
    output wire dz_clear, io_reset,
    output reg [7:0] interrupt_mask,
    input wire irq_ack,
    output wire [4:0] irq_level,
    output wire [2:0] irq_source,
    output wire dma_valid, dma_write, dma_byte,
    output wire [23:0] dma_addr,
    output wire [15:0] dma_wdata,
    input wire dma_ready,
    input wire [15:0] dma_rdata,
    input wire rx_valid,
    input wire [1:0] rx_channel,
    input wire [7:0] rx_data,
    output wire rx_accept, tx_valid,
    output wire [1:0] tx_channel,
    output wire [7:0] tx_data
);
    localparam DIV_BITS = CLOCKS_PER_US > 1 ? $clog2(CLOCKS_PER_US) : 1;
    reg [DIV_BITS-1:0] divider;
    wire tick_us = divider == DIV_BITS'(CLOCKS_PER_US-1);
    reg [15:0] timer;
    wire timer_byte = !write && size == 0 && address[31:1] == 31'h1004000f;
    wire timer_sel = timer_byte || (address == 32'h2008001e && (size == 1 || size == 2)) ||
                     (address == 32'h2008001c && size == 2);
    wire timer_hi = address == 32'h2008001e;
    always @(posedge clk) begin
        if (reset || tick_us) divider <= 0;
        else divider <= divider + 1'b1;
        if (reset) timer <= 0;
        else if (valid && write && timer_sel) timer <= timer_hi ? wdata[15:0] : wdata[31:16];
        else if (tick_us) timer <= timer + 1'b1;
    end
    wire lance_ready, lance_irq;
    wire [15:0] lance_data;
    ka42_lance lance(clk,reset || io_reset,valid,write,address,wdata[15:0],size,lance_ready,lance_data,
                     lance_irq,dma_valid,dma_write,dma_byte,dma_addr,dma_wdata,dma_ready,dma_rdata);
    wire nar_sel = !write && {address[31:5],5'b0} == 32'h20090000 &&
                   address[1:0] == 0 && size != 3;
    wire [7:0] nar_data;
    ka42_nar #(.MAC(MAC)) nar(address[4:2],nar_data);
    wire watch_ready;
    wire [31:0] watch_data;
    ka42_watch #(.IMAGE(NVR_IMAGE)) watch_chip(
        clk,tick_us,valid && !reset,write,address,wdata[9:0],size,watch_ready,watch_data);
    wire local_ready, dz_ready, cursor_ready;
    wire [31:0] local_data, dz_data;
    ka42_regs regs(clk,reset,valid,write,address,wdata,size,local_ready,local_data,halt_code,led);
    wire tx_ready, rx_ready;
    reg prev_ready, prev_rx, prev_lance;
    // Periodic vertical sync until the pixel clock is connected.
    reg [14:0] frame_us;
    wire vsync = tick_us && frame_us == 16666;
    wire request_sel = address == 32'h2008000f && size == 0;
    reg [7:0] pending;
    wire [7:0] enabled = pending & interrupt_mask;
    assign irq_source = enabled[7] ? 7 : enabled[6] ? 6 : enabled[5] ? 5 : 3;
    assign irq_level = |enabled ? 5'h14 : 0;
    wire [7:0] clear_bits = (irq_ack ? (8'd1 << irq_source) : 0) |
                            (dz_clear ? 8'hc0 : 0) |
                            (valid && request_sel && write ? wdata[7:0] : 0);
    wire [7:0] edges = {rx_ready && !prev_rx,tx_ready && !prev_ready,lance_irq && !prev_lance,1'b0,vsync,3'b0};
    always @(posedge clk) begin
        if (reset || vsync) frame_us <= 0;
        else if (tick_us) frame_us <= frame_us + 1'b1;
        prev_lance <= lance_irq;
        prev_ready <= tx_ready;
        prev_rx <= rx_ready;
        if (reset) pending <= 0;
        else pending <= (pending | edges) & ~clear_bits;
    end
    ka42_dz dz(clk,reset,valid,write,address,wdata[15:0],size,dz_ready,dz_clear,dz_data,lines,tx_ready,rx_ready,
               rx_valid,rx_channel,rx_data,rx_accept,tx_valid,tx_channel,tx_data);
    ka42_cursor cursor(clk,reset,valid,write,address,wdata[15:0],size,cursor_ready,cursor_command);
    reg video_select;
    reg [7:0] video_origin;
    wire video_sel = address == 32'h2008000e && size == 0;
    wire origin_sel = address == 32'h2008000d && size == 0;
    wire group_read = address == 32'h2008000c && !write && size == 2;
    wire mask_sel = address == 32'h2008000c && size == 0;
    // Diskless monochrome board, 16 MiB, cache and cursor test present.
    // Four unpopulated option ROM slots (SIMH vax4xx_stddev.c, or_rd).
    wire empty_rom = !write && address[31:20] == 12'h201 && size != 3;
    wire [31:0] open_bus = size == 0 ? 32'hff : size == 1 ? 32'hffff : 32'hffffffff;
    wire config_sel = address == 32'h20020000 && !write && (size == 2 || size == 0);
    wire reset_sel = address == 32'h20020000 && size == 0 && write;
    // SIMH vax420_sysdev.c maps this longword to null_rd/null_wr.
    wire unused_sel = address == 32'h20084000 && size == 2;
    assign ready = lance_ready || nar_sel || video_sel || origin_sel || group_read || request_sel || empty_rom || config_sel || watch_ready || timer_sel || local_ready || dz_ready || cursor_ready || mask_sel || reset_sel || unused_sel;
    assign rdata = lance_ready ? {16'b0,lance_data} :
                   nar_sel ? {24'b0,nar_data} : video_sel ? {31'b0,video_select} : origin_sel ? {24'b0,video_origin} :
                   group_read ? {pending,7'b0,video_select,video_origin,interrupt_mask} :
                   request_sel ? {24'b0,pending} : empty_rom ? open_bus : config_sel ? (size == 0 ? 32'h53 : 32'h0f53) : watch_ready ? watch_data :
                   timer_byte ? {24'b0,address[0] ? timer[15:8] : timer[7:0]} :
                   timer_sel ? (timer_hi ? {16'b0,timer} : {timer,16'b0}) :
                   local_ready ? local_data : dz_ready ? dz_data :
                   mask_sel ? {24'b0,interrupt_mask} : 0;
    assign io_reset = valid && reset_sel;
    always @(posedge clk) begin
        if (reset) begin
            video_select <= 0;
            video_origin <= 0;
        end else if (valid && write) begin
            if (video_sel) video_select <= wdata[0];
            if (origin_sel) video_origin <= wdata[7:0];
        end
        if (reset) interrupt_mask <= 0;
        else if (valid && write && mask_sel) interrupt_mask <= wdata[7:0];
    end
endmodule
