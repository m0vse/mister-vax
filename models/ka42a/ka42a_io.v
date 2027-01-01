// Board register subset used by KA42-A V1.3 early startup.
// Unmapped accesses remain pending on the bus.
module ka42a_io #(
    parameter bit EXTERNAL_TIME = 0,
    parameter integer CLOCKS_PER_US = 10,
    parameter [47:0] MAC = 48'h020000004201,
    parameter bit KEYBOARD = 0,
    parameter bit SERIAL_CONSOLE = 0,
    parameter bit GPX = 0,
    parameter NVR_IMAGE = "",
    parameter bit SPX = 0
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
    output wire [24:0] dma_addr,
    output wire [15:0] dma_wdata,
    input wire dma_ready,
    input wire [15:0] dma_rdata,
    input wire rx_valid,
    input wire [1:0] rx_channel,
    input wire [7:0] rx_data,
    output wire rx_accept, tx_valid,
    output wire [1:0] tx_channel,
    output wire [7:0] tx_data,
    input wire storage_present,
    output wire [15:0] storage_word,
    input wire [15:0] storage_data,
    output wire buffer_wait,
    input wire [31:0] sectors,
    output wire read_request,
    output wire [31:0] sector,
    output wire [8:0] byte_offset,
    input wire [7:0] media_data,
    input wire media_ready,
    output wire clock_tick,
    input wire write_protect, secondary_protect,
    input wire [31:0] secondary_sectors,
    output wire secondary, write_request, write_strobe,
    output wire [7:0] write_data,
    input wire link_up, in_valid, in_last, out_ready,
    input wire [7:0] in_data,
    output wire in_ready, out_valid, out_last,
    output wire [7:0] out_data,
    output wire cache_enabled,
    input wire elapsed_us,
    input wire rtc_load,
    input wire [55:0] rtc_time,
    input wire epoch_1970,
    input wire nv_load,
    input wire [7:0] nv_index, nv_byte,
    output wire nv_write,
    output wire [7:0] nv_slot, nv_value,
    output wire mem_parity,
    input wire [63:0] ram_line,
    output wire [63:0] read_line,
    input wire [31:0] b_sectors,
    input wire b_protect,
    input wire [7:0] b_media_data,
    output wire b_read, b_strobe,
    output wire [31:0] b_sector,
    output wire [8:0] b_offset,
    output wire [7:0] b_write_data,
    input wire [24:0] mouse,
    input wire raster_active,frame_toggle,
    output reg [7:0] video_origin,
    output wire [15:0] cursor_x,cursor_y,
    output wire [511:0] sprite,
    input wire serial_valid,
    input wire [7:0] serial_data,
    output wire serial_accept,
`ifdef KA42_GPX
    input wire g_sys,g_commit,g_pixel,g_busy,g_valid,
    input wire [63:0] g_din,
    input wire [8:0] g_index,
    output wire [23:0] g_colour,
    output wire g_wait,g_rd,g_wr,
    output wire [17:0] g_addr,
    output wire [63:0] g_dout,
    output wire [10:0] g_origin,
    output wire [15:0] g_command,g_cx,g_cy,
    output wire [511:0] g_sprite,
    input wire [2:0] g_page,
    output wire [47:0] g_sample,
`endif
`ifdef KA42_SPX_DDR
    input wire [2:0] s_page,
    output wire [47:0] s_sample,
    input wire s_sys,s_commit,s_pixel,s_busy,s_valid,
    input wire [63:0] s_din,
    input wire [7:0] s_index,
    output wire s_wait,s_rd,s_wr,
    output wire [18:0] s_addr,
    output wire [63:0] s_dout,
    output wire [7:0] s_be,
`endif
`ifdef KA42_SPX_VIDEO
    input wire [10:0] spx_x,spx_y,
    output wire [23:0] spx_rgb,
`endif
    input wire [2:0] memory_code,
    output wire [2:0] block_index, blocks_after
);
    localparam DIV_BITS = CLOCKS_PER_US > 1 ? $clog2(CLOCKS_PER_US) : 1;
    reg [DIV_BITS-1:0] divider;
    wire tick_us = EXTERNAL_TIME ? elapsed_us : divider == DIV_BITS'(CLOCKS_PER_US-1);
    reg [13:0] interval_us;
    assign clock_tick = tick_us && interval_us==9999;
    always @(posedge clk) begin
        if (reset || clock_tick) interval_us <= 0;
        else if (tick_us) interval_us <= interval_us+1'b1;
    end
    // The diagnostic counter measures milliseconds, independently of
    // the 100 Hz clock interrupt. Restart the prescaler on a timer load.
    reg [9:0] timer_us;
    reg [15:0] timer;
    wire timer_byte = !write && size == 0 && address[31:1] == 31'h1004000f;
    wire timer_sel = timer_byte || (address == 32'h2008001e && (size == 1 || size == 2)) ||
                     (address == 32'h2008001c && size == 2);
    wire timer_hi = address == 32'h2008001e;
    always @(posedge clk) begin
        if (reset || tick_us) divider <= 0;
        else divider <= divider + 1'b1;
        if (reset || (valid && write && timer_sel)) begin
            timer_us <= 0;
            timer <= reset ? 0 : timer_hi ? wdata[15:0] : wdata[31:16];
        end else if (tick_us) begin
            if (timer_us==999) begin
                timer_us <= 0;
                timer <= timer + 1'b1;
            end else timer_us <= timer_us + 1'b1;
        end
    end
    wire [1:0] selected;
    wire attention, ack, bus_reset, busy, req, disk_valid, disk_ready;
    wire [16:0] disk_offset;
    wire disk_receive;
    wire [7:0] disk_out;
    wire [2:0] phase;
    wire [7:0] initiator_data, target_data;
    // Each target has independent capacity, protection and sense state.
    wire busy0, req0, req1, read0, read1;
    wire [2:0] phase0, phase1;
    wire [7:0] data0, data1;
    wire [31:0] sector0, sector1;
    wire [8:0] offset0, offset1;
    assign busy = busy0 || secondary;
    assign req = req0 || req1;
    assign phase = secondary ? phase1 : phase0;
    assign target_data = secondary ? data1 : data0;
    assign read_request = read0 || read1;
    assign sector = secondary ? sector1 : sector0;
    assign byte_offset = secondary ? offset1 : offset0;
    wire wr0,wr1,strobe0,strobe1;
    wire [7:0] output0,output1;
    assign write_request = secondary ? wr1 : wr0;
    assign write_strobe = secondary ? strobe1 : strobe0;
    assign write_data = secondary ? output1 : output0;
    /* verilator lint_off PINNOCONNECT */
    scsi_disk dka0(clk,bus_reset,selected[0] && !secondary,attention,ack,initiator_data,
                   busy0,req0,phase0,data0,sectors,read0,sector0,offset0,media_data,
                   media_ready,write_protect,wr0,strobe0,output0,,);
    scsi_disk dka100(clk,bus_reset,selected[1] && !busy0,attention,ack,initiator_data,
                     secondary,req1,phase1,data1,secondary_sectors,read1,sector1,offset1,
                     media_data,media_ready,secondary_protect,wr1,strobe1,output1,block_index,blocks_after);
    /* verilator lint_on PINNOCONNECT */
    wire buffer_ready, disk_wait, cache_wait, cache_ready;
    wire [31:0] cache_data;
    wire spx_wait,spx_frame;
    assign buffer_wait = disk_wait || cache_wait || spx_wait;
    // Diagnostic parity injection. Track the most recent poisoned RAM
    // word and its byte lanes, independent of data and cache hits.
    wire force_parity, check_parity;
    reg [24:2] poisoned_word;
    reg [3:0] poisoned_bytes;
    wire [3:0] lanes = (size==0 ? 4'b1 : size==1 ? 4'b11 : 4'hf) << address[1:0];
    wire [3:0] bad_lanes = address[24:2]==poisoned_word ? poisoned_bytes : 4'b0;
    wire ram = address[31:25]==0 && address[24:22]<=memory_code;
    assign mem_parity = ram && check_parity && |(bad_lanes & lanes);
    always @(posedge clk) begin
        if (reset) begin
            poisoned_word <= 0;
            poisoned_bytes <= 0;
        end else if (valid && write && ram) begin
            if (force_parity) begin
                poisoned_word <= address[24:2];
                poisoned_bytes <= bad_lanes | lanes;
            end else if (address[24:2]==poisoned_word)
                poisoned_bytes <= poisoned_bytes & ~lanes;
        end
    end
    ka42_cache cache(clk,reset,valid && (ram || |address[31:25]),write,address,wdata,size,cache_ready,cache_wait,cache_data,cache_enabled,force_parity,
                     ram_line,dma_valid && dma_write && dma_ready,!dma_byte && dma_addr[2:0]==7,dma_addr[14:3],read_line);
    wire [31:0] buffer_data;
    // Both NCR5380s share the disk RAM. Alternate after completed bytes.
    // Hold the grant over a synchronous RAM read until its data returns.
    wire b_dma, b_receive, b_ready;
    wire [16:0] b_address;
    wire [7:0] b_data;
    reg prefer_b, hold_grant, owner_b;
    wire grant_b = hold_grant ? owner_b : b_dma && (!disk_valid || prefer_b);
    wire granted = grant_b ? b_dma : disk_valid;
    wire buffer_ack;
    assign disk_ready = !grant_b && buffer_ack;
    assign b_ready = grant_b && buffer_ack;
    always @(posedge clk) begin
        if (reset || io_reset) begin
            prefer_b <= 0;
            hold_grant <= 0;
            owner_b <= 0;
        end else begin
            hold_grant <= granted && !buffer_ack;
            owner_b <= grant_b;
            if (granted && buffer_ack) prefer_b <= !grant_b;
        end
    end
    ka42_disk_buffer disk_buffer(clk,reset || io_reset,valid && storage_present,write,
                                 address,wdata,size,buffer_ready,disk_wait,buffer_data,
                                 granted,grant_b ? b_address : disk_offset,
                                 grant_b ? b_data : target_data,buffer_ack,
                                 grant_b ? b_receive : disk_receive,disk_out);
    // The dual-SCSI option leaves the two ST506 ports unpopulated.
    wire empty_hdc = storage_present && address[31:3] == 29'h4018000 && size != 3;
    wire scsi_sel = storage_present && address[31:9] == 23'h100600 &&
                    address[7] && address[6:2] <= 20 && address[1:0]==0 && size != 3;
    wire [16:0] scsi_a, scsi_b;
    wire [1:0] scsi_irq;
    reg [1:0] prev_scsi;
    ncr5380 sca(clk,reset || io_reset,valid && scsi_sel && !address[8],write,
                address[6:2],size,wdata[16:0],scsi_a,scsi_irq[1],
                busy,req,phase,target_data,selected,attention,ack,bus_reset,initiator_data,
                disk_valid,disk_offset,disk_ready,disk_receive,disk_out);
    wire b_busy, b_req, b_atn, b_ack, b_reset;
    wire [1:0] b_selected;
    wire [2:0] b_phase;
    wire [7:0] b_initiator;
    ncr5380 scb(clk,reset || io_reset,valid && scsi_sel && address[8],write,
                address[6:2],size,wdata[16:0],scsi_b,scsi_irq[0],
                b_busy,b_req,b_phase,b_data,b_selected,b_atn,b_ack,b_reset,b_initiator,
                b_dma,b_address,b_ready,b_receive,disk_out);
    wire unused_b_write_request;
    /* verilator lint_off PINNOCONNECT */
    scsi_disk dkb0(clk,b_reset,b_selected==2'b01,b_atn,b_ack,b_initiator,
                   b_busy,b_req,b_phase,b_data,b_sectors,b_read,b_sector,b_offset,
                   b_media_data,media_ready,b_protect,unused_b_write_request,b_strobe,b_write_data,,);
    /* verilator lint_on PINNOCONNECT */
    wire lance_ready, lance_irq;
    wire [15:0] lance_data;
    // KA42-A V1.3 at 20044D2C selects the DMA bank through PAR_CTL
    // before INIT. The AM7990 itself issues 24-bit byte addresses.
    wire lance_bank;
    wire [23:0] lance_addr;
    assign dma_addr = {lance_bank,lance_addr};
    ka42_lance lance(clk,reset || io_reset,valid,write,address,wdata[15:0],size,lance_ready,lance_data,
                     lance_irq,dma_valid,dma_write,dma_byte,lance_addr,dma_wdata,dma_ready,dma_rdata,
                     link_up,in_valid,in_last,out_ready,in_data,in_ready,out_valid,out_last,out_data);
    wire nar_sel = !write && {address[31:5],5'b0} == 32'h20090000 &&
                   address[1:0] == 0 && size != 3;
    wire [7:0] nar_data;
    ka42_nar #(.MAC(MAC)) nar(address[4:2],nar_data);
    wire watch_ready;
    wire [31:0] watch_data;
    ka42_watch #(.IMAGE(NVR_IMAGE)) watch_chip(
        clk,tick_us,valid && !reset,write,address,wdata[9:0],size,watch_ready,watch_data,
        rtc_load,rtc_time,epoch_1970,nv_load,nv_index,nv_byte,nv_write,nv_slot,nv_value);
    wire local_ready, dz_ready, cursor_ready;
    wire [31:0] local_data, dz_data;
    ka42_regs regs(clk,reset,valid,write,address,wdata,size,local_ready,local_data,halt_code,led,check_parity,lance_bank);
    wire tx_ready, rx_ready;
    reg prev_ready, prev_rx, prev_lance;
    // Use real vertical blank in workstation mode. Serial-only models
    // and CPU tests retain their independent 60 Hz timebase.
    reg [2:0] frames;
    always @(posedge clk) frames<=reset ? 3'b0 : {frames[1:0],frame_toggle};
    reg [14:0] frame_us;
    wire vsync = raster_active ? frames[2]!=frames[1] : SPX ? spx_frame : tick_us && frame_us == 16666;
    wire request_sel = address == 32'h2008000f && size == 0;
    wire graphics_ready, graphics_irq, fifo_irq;
    wire [31:0] graphics_data;
    generate if (GPX) begin : colour
        assign spx_wait=0;
        assign spx_frame=0;
        ka42_gpx gpx(
`ifdef KA42_GPX
                      g_sys,g_commit,g_pixel,g_busy,g_valid,g_din,g_index,g_colour,
                      g_wait,g_rd,g_wr,g_addr,g_dout,g_origin,g_command,g_cx,g_cy,g_sprite,g_page,g_sample,
`endif
                      clk,reset || io_reset,valid,write,address,wdata,size,vsync,
                      graphics_ready,graphics_data,graphics_irq,fifo_irq);
    end else if (SPX) begin : spx_display
`ifndef KA42_SPX_VIDEO
        wire [23:0] unused_rgb;
`endif
        ka42_spx_board #(.CLOCKS_PER_US(CLOCKS_PER_US)) spx(
`ifdef KA42_SPX_DDR
        .s_page(s_page),.s_sample(s_sample),
        .s_sys(s_sys),.s_commit(s_commit),.s_pixel(s_pixel),.s_busy(s_busy),.s_valid(s_valid),
        .s_din(s_din),.s_index(s_index),.s_wait(s_wait),.s_rd(s_rd),.s_wr(s_wr),
        .s_addr(s_addr),.s_dout(s_dout),.s_be(s_be),
`endif
            .clk(clk),.reset(reset || io_reset),.valid(valid),.write(write),
            .address(address),.wdata(wdata),.size(size),.ready(graphics_ready),
            .rdata(graphics_data),.origin(video_origin),
`ifdef KA42_SPX_VIDEO
            .x(spx_x),.y(spx_y),.rgb(spx_rgb),
`else
            .x(11'd0),.y(11'd0),.rgb(unused_rgb),
`endif
            .frame(spx_frame),.wait_request(spx_wait),
            .irq(graphics_irq),.scan_irq(fifo_irq));
    end else begin : builtin_display
        assign spx_wait=0;
        assign spx_frame=0;
        assign graphics_ready = 0;
        assign graphics_data = 0;
        assign graphics_irq = 0;
        assign fifo_irq = 0;
    end endgenerate
    reg [7:0] pending;
    wire [7:0] enabled = pending & interrupt_mask;
    assign irq_source = enabled[7] ? 7 : enabled[6] ? 6 : enabled[5] ? 5 : enabled[3] ? 3 : enabled[2] ? 2 : enabled[1] ? 1 : 0;
    assign irq_level = |enabled ? 5'h14 : 0;
    wire [7:0] clear_bits = (irq_ack ? (8'd1 << irq_source) : 0) |
                            (dz_clear ? 8'hc0 : 0) |
                            (valid && request_sel && write ? wdata[7:0] : 0);
    wire [7:0] edges = {rx_ready && !prev_rx,tx_ready && !prev_ready,lance_irq && !prev_lance,1'b0,vsync || graphics_irq,fifo_irq,scsi_irq & ~prev_scsi};
    always @(posedge clk) begin
        if (reset || vsync) frame_us <= 0;
        else if (tick_us) frame_us <= frame_us + 1'b1;
        prev_scsi <= scsi_irq;
        prev_lance <= lance_irq;
        prev_ready <= tx_ready;
        prev_rx <= rx_ready;
        if (reset) pending <= 0;
        else pending <= (pending | edges) & ~clear_bits;
    end
    wire kb_valid, kb_accept, dz_accept;
    wire [7:0] kb_data;
    wire keyboard_line = KEYBOARD && rx_channel==0;
    wire mouse_valid;
    wire [7:0] mouse_data;
    wire use_mouse=keyboard_line && mouse_valid && lines[28] && (!kb_valid || !lines[12]);
    // With the workstation console enabled, the printer port remains
    // a separate terminal. Respect each line's receiver enable and
    // acknowledge only the source that wins the shared DZ silo slot.
    wire use_serial=keyboard_line && serial_valid && lines[60] && !use_mouse &&
                    (!kb_valid || !lines[12]);
    assign serial_accept=use_serial && dz_accept;
    vsxxx pointer(clk,reset || !keyboard_line,mouse,tx_valid && tx_channel==1,tx_data,
                  mouse_valid,mouse_data,dz_accept && use_mouse);
    lk201 keyboard(clk,reset,tx_valid && tx_channel==0,tx_data,
                   rx_valid,rx_data,kb_accept,kb_valid,kb_data,dz_accept && keyboard_line && !use_mouse && !use_serial);
    assign rx_accept = keyboard_line ? kb_accept : dz_accept;
    ka42_dz dz(clk,reset,valid,write,address,wdata[15:0],size,dz_ready,dz_clear,dz_data,lines,tx_ready,rx_ready,
               keyboard_line ? kb_valid || use_mouse || use_serial : rx_valid,
               use_serial ? 2'd3 : use_mouse ? 2'd1 : rx_channel,
               use_serial ? serial_data : use_mouse ? mouse_data : keyboard_line ? kb_data : rx_data,dz_accept,tx_valid,tx_channel,tx_data);
    wire cursor_test_n;
    ka42_cursor cursor(clk,reset,valid,write,address,wdata[15:0],size,cursor_ready,cursor_command,vsync,cursor_test_n,cursor_x,cursor_y,sprite);
    reg video_select;

    wire video_sel = address == 32'h2008000e && size == 0;
    wire origin_sel = address == 32'h2008000d && size == 0;
    wire group_read = address == 32'h2008000c && !write && size == 2;
    wire mask_sel = address == 32'h2008000c && size == 0;
    // Memory straps encode the highest fitted 4 MiB bank.
    // Slot zero has two byte-wide ROMs on the lower half of the bus.
    // Slot one uses both bytes for SPGFX or just the low byte for 8PLN on the same
    // option bus. The host supplies the selected socket's data.
    assign storage_word = address[17:2];
    wire [31:0] socket = storage_present && address[19:18] == 0 ?
                         {16'hffff,storage_data} :
                         SPX && address[19:18] == 1 ? {16'hffff,storage_data} :
                         GPX && address[19:18] == 1 ?
                         {24'hffffff,storage_data[7:0]} : 32'hffffffff;
    wire [31:0] socket_read = socket >> {address[1:0],3'b0};
    wire option_sel = !write && address[31:20] == 12'h201 && size != 3;
    wire [31:0] size_mask = size == 0 ? 32'hff : size == 1 ? 32'hffff : 32'hffffffff;
    wire config_sel = address == 32'h20020000 && !write && size != 3;
    wire reset_sel = address == 32'h20020000 && size == 0 && write;
    assign ready = graphics_ready || empty_hdc || buffer_ready || scsi_sel || lance_ready || nar_sel || video_sel || origin_sel || group_read || request_sel || option_sel || config_sel || watch_ready || timer_sel || local_ready || dz_ready || cursor_ready || mask_sel || reset_sel || cache_ready;
    assign rdata = graphics_ready ? graphics_data :
                   empty_hdc ? size_mask : cache_ready ? cache_data : buffer_ready ? buffer_data : scsi_sel ? {15'b0,address[8] ? scsi_b : scsi_a} :
                   lance_ready ? {16'b0,lance_data} :
                   nar_sel ? {24'b0,nar_data} : video_sel ? {31'b0,video_select} : origin_sel ? {24'b0,video_origin} :
                   group_read ? {pending,7'b0,video_select,video_origin,interrupt_mask} :
                   request_sel ? {24'b0,pending} : option_sel ? (socket_read & size_mask) : config_sel ? {20'd0,size==0 ? 4'h0 : 4'hf,2'b01,SERIAL_CONSOLE && !keyboard_line,cursor_test_n,GPX || SPX,memory_code} : watch_ready ? watch_data :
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
