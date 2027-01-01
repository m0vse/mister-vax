// KA42-A. A single machine edge commits CPU, memory,
// device DMA and bus handshakes together, regardless of host latency.
// Monochrome uses LK201 events on line 0 and a VSXXX mouse on line 1.
// The serial console uses the terminal and external UART on line 3.
module ka42_machine #(parameter bit LOCAL_CONSOLE=0) (
`ifdef KA42_SPX_DDR
    input wire s_pixel,s_busy,s_valid,
    input wire [63:0] s_din,
    input wire [7:0] s_index,
    output wire s_rd,s_wr,
    output wire [18:0] s_addr,
    output wire [63:0] s_dout,
    output wire [7:0] s_be,
`endif
`ifdef KA42_SPX_DDR
    input wire [10:0] spx_x,spx_y,
    output wire [23:0] spx_rgb,
`endif
`ifdef KA42_GPX
    input wire g_pixel,g_busy,g_valid,
    input wire [63:0] g_din,
    input wire [8:0] g_index,
    output wire [23:0] g_colour,
    output wire g_rd,g_wr,
    output wire [17:0] g_addr,
    output wire [63:0] g_dout,
    output wire [10:0] g_origin,
    output wire [15:0] g_command,g_cx,g_cy,
    output wire [511:0] g_sprite,
`endif
    input wire clk,reset,net_enabled,autoboot,
    input wire [64:0] rtc,
    input wire [2:0] memory_code,
    input wire [1:0] watch_mode,
    input wire nv_load,
    input wire [7:0] nv_index,nv_byte,
    output wire nv_changed,
    output wire [7:0] nv_slot,nv_value,
    input wire download,loader_wr,
    input wire [26:0] loader_addr,
    input wire [7:0] loader_data,
    output wire loader_wait,loaded,
    output wire [7:0] panel_leds,
    input wire [2:0] media_changed,
    input wire [31:0] sectors,
    input wire protected_disk,secondary_protect,
    input wire [31:0] secondary_sectors,
    input wire [31:0] b_sectors,
    input wire b_protect,b_ack,
    output wire [31:0] b_lba,
    output wire b_rd,b_wr,
    output wire [7:0] b_din,
    output wire target,
    output wire [31:0] lba,
    output wire rd,wr,
    input wire ack,buff_wr,
    input wire [11:0] addr,
    output wire [2:0] block_count,
    input wire [7:0] dout,
    output wire [7:0] din,
    input wire rx_valid,
    input wire [7:0] rx_data,
    output wire take,
    output wire tx_valid,
    output wire [7:0] tx_data,
    input wire tx_busy,
    output wire fault,
    output wire [31:0] pc,
    input wire busy,valid,
    input wire [63:0] ddr_data,
    output wire ddr_rd,ddr_we,
    output wire [28:0] ddr_addr,
    output wire [63:0] ddr_out,
    output wire [7:0] be,
    input wire monochrome,frame_toggle,
    input wire [24:0] mouse,
    output wire [7:0] video_origin,
    output wire [15:0] cursor_x,cursor_y,cursor_command,
    output wire [511:0] sprite,
    output wire keyboard_command,
    input wire serial_valid,
    input wire [7:0] serial_data,
    output wire serial_take
);
`ifdef KA42_GPX
    localparam bit GPX=1;
    wire g_wait;
    wire [2:0] g_page;
    wire [47:0] g_sample;
`else
    localparam bit GPX=0;
    wire g_wait=0;
`endif
`ifdef KA42_SPX_DDR
    localparam bit SPX=1;
    wire [2:0] g_page;
    wire [47:0] g_sample;
    wire s_wait;
`else
    localparam bit SPX=0;
    wire s_wait=0;
`endif
    wire workstation=LOCAL_CONSOLE || monochrome;
    wire machine_reset=reset || !loaded || download;
    wire complete,stall,advance;
    wire machine_clk;
    wire enable=machine_reset || advance;
`ifdef VERILATOR
    reg run;
    always @(negedge clk) run<=enable;
    assign machine_clk=clk && run;
`else
    altclkctrl #(.clock_type("GLOBAL CLOCK"),.ena_register_mode("falling edge"),
        .intended_device_family("Cyclone V")) machine_gate(
        .inclk({3'b000,clk}),.clkselect(2'b00),.ena(enable),.outclk(machine_clk));
`endif
    wire fetch_needed,flush_fetch,unsupported,mem_valid,mem_write,mem_lock,io_ready,buffer_wait;
    wire [31:0] va,wdata,fetch,io_data,result;
    wire [1:0] size;
    wire [47:0] instruction;
    wire clock_tick,irq_ack,cache_enabled,mem_parity;
    wire [4:0] level;
    wire [2:0] src;
    reg [9:0] vectors[0:7];
    initial $readmemh("vectors.hex",vectors);
    wire dma_valid,dma_write,dma_byte;
    wire [24:0] dma_addr;
    wire [15:0] dma_wdata;
    wire [15:0] option_word;
    wire rx_accept,tx;
    wire [1:0] line;
    wire read_request,write_strobe,secondary;
    wire [2:0] block_index,blocks_after;
    wire [7:0] disk_data,disk_write;
    wire [31:0] sector;
    wire [8:0] offset;
    wire ram=va[31:25]==0 && va[24:22]<=memory_code;
    wire video=va[31:18]==14'hc00;
    wire rom=!mem_write && va[31:18]==14'h801;
    wire colour_rom=(GPX || SPX) && !mem_write && va[31:18]==14'h805;
    wire option_rom=colour_rom || (!mem_write && va[31:18]==14'h804);
    wire external=ram || video || rom;
    wire cpu_access=mem_valid && (external || option_rom);
    wire dma_ready=!mem_lock && !cpu_access;
    wire dma=dma_valid && dma_ready;
    // Allow a DMA burst to retain the bus after the first three accepted
    // words. Idle descriptor polls end after two words and never hold
    // the CPU. The counter wraps to give the CPU a turn on long packets.
    // Only an unlocked grant can start a burst. Keep device time running.
    reg [5:0] dma_words;
    always @(posedge machine_clk) begin
        if (machine_reset || !dma_valid) dma_words<=0;
        else if (dma) dma_words<=dma_words+1'b1;
    end
    wire dma_hold=dma_words>=6'd3;
    wire [25:0] location=dma ? {1'b0,dma_addr} :
        colour_rom && GPX ? {10'h216,option_word} :
        colour_rom ? {9'h10b,option_word,1'b0} :
        option_rom ? {9'h10a,option_word,1'b0} :
        rom ? {8'h84,va[17:0]} : {video,va[24:0]};
    // Reject an instruction request outside installed memory before
    // truncating the address to the DDR bridge width.
    wire fetch_rom=fetch[31:18]==14'h801;
    wire fetch_ram=fetch[31:25]==0 && fetch[24:22]<=memory_code;
    wire bad_fetch=fetch_needed && !fetch_rom && !fetch_ram;
    wire [25:0] code=fetch_rom ? {8'h84,fetch[17:0]} : {1'b0,fetch[24:0]};
    wire [63:0] ram_line,read_line;
    wire [7:0] cadr;
    wire ipr_write;
    wire [3:0] ipr;
    wire [31:0] ipr_data;
    wire instruction_lookup,instruction_fill,primary_hit,primary_miss;
    wire [22:0] instruction_tag;
    wire [63:0] instruction_line,primary_data;
    wire [31:0] primary_result;
    wire [1:0] parity_fault;
    wire i_cycle=instruction_lookup || instruction_fill;
    wire data_hit=!i_cycle && primary_hit;
    wire [1:0] primary_fault=i_cycle ? 2'b0 : parity_fault;
    wire mem_ready;
    wire ram_access=mem_valid && ram;
    // Select the snoop port from the grant alone. Device requests may
    // themselves depend on the board select, which uses the data hit.
    cvax_cache primary(.clk(clk),.reset(machine_reset),.cadr(cadr),
        .flush(advance && ipr_write && ipr==9 && !ipr_data[0]),
        .lookup(i_cycle ? !instruction_tag[22] : ram_access || dma_ready),
        .commit(i_cycle ? instruction_fill || primary_hit : advance && (dma_ready ? dma : mem_ready)),
        .instruction(i_cycle),.locked(!i_cycle && mem_lock),
        .write(!i_cycle && (dma_ready ? dma_write : mem_write)),.dma(!i_cycle && dma_ready),
        .address(i_cycle ? {3'd0,instruction_tag,3'd0} : dma_ready ? {4'd0,dma_addr} : va[28:0]),
        .size(i_cycle ? 2'd2 : dma_ready ? {1'b0,!dma_byte} : size),.wdata(wdata),
        .line_in(i_cycle ? instruction_line : read_line),
        .bus_error(!i_cycle && ram_access && !mem_write && mem_parity),.hit(primary_hit),
        .line_out(primary_data),.rdata(primary_result),.last_miss(primary_miss),
        .parity_fault(parity_fault));
    assign mem_ready=(external && !buffer_wait) || io_ready;
    assign fault=!machine_reset && complete && (bad_fetch || unsupported || (mem_valid && !mem_ready && !buffer_wait));
    wire elapsed_us;
    // Keep the watch running while the CPU is held in reset. The gated
    // clock is enabled during reset as well as accepted microsteps.
    reg power_on=1;
    always @(posedge clk) power_on<=0;
    ka42_timebase timebase(.clk(clk),.reset(power_on),
        .advance(machine_reset || advance),.tick_us(elapsed_us));
    wire rtc_load,epoch_1970,nv_write;
    wire [55:0] rtc_time;
    ka42_rtc calendar(.clk(clk),.startup(!loaded),.rtc(rtc),.mode(watch_mode),
        .load(rtc_load),.seed(rtc_time),.epoch_1970(epoch_1970));
    assign nv_changed=advance && nv_write;
    assign advance= !machine_reset && complete && !stall && !tx_busy && !fault;
    wire boot_valid;
    wire [7:0] boot_data;
    ka42_autoboot console_boot(.clk(clk),.reset(machine_reset),.enable(autoboot && !workstation),
        .manual(rx_valid),.tx_valid(tx_valid),.tx_data(tx_data),
        .take(advance && rx_accept),.valid(boot_valid),.data(boot_data));
    wire serial_accept;
    assign serial_take=advance && serial_accept;
    assign keyboard_command=advance && tx && line==0;
    assign take=advance && rx_accept && !boot_valid;
    assign tx_valid=advance && tx && line==3;

    // The KA750 mailbox address overlaps installed KA42 RAM. Place the
    // Ethernet mailbox at 311FE000, above both console and option ROMs.
    wire net_req,net_wr,net_done,link_up;
    wire [9:0] net_index;
    wire [63:0] net_data,cpu_data;
    wire cpu_rd,cpu_wr,cpu_busy,cpu_valid;
    wire [28:0] cpu_addr;
    wire [7:0] cpu_be,in_data,out_data;
    wire in_valid,in_ready,in_last,out_valid,out_ready,out_last;
    // The mailbox runs continuously. Byte transfers occur only on edges
    // that also clock the board and its DMA controller.
    wire [10:0] debug_upc;
    deuna_mailbox #(.SIGNATURE(64'h4b413432304e0101)) packets(
        .clk(clk),.reset(machine_reset),.enabled(net_enabled),
`ifdef KA42_GPX
        .g_page(g_page),.g_sample(g_sample),
`elsif KA42_SPX_DDR
        .g_page(g_page),.g_sample(g_sample),
`endif
        .micro_commit(advance),.dispatching(1'b0),
        .cpu_sample({8'h42,machine_reset,fault,unsupported,bad_fetch,mem_valid,
                     mem_write,mem_ready,complete,advance,g_wait,stall_a,stall_b,buffer_wait,debug_upc,pc}),
        .io_sample({va,lba}),
        .link_up(link_up),.out_valid(out_valid && advance),.out_data(out_data),
        .out_last(out_last),.out_ready(out_ready),.in_ready(in_ready && advance),
        .in_valid(in_valid),.in_last(in_last),.in_data(in_data),
        .net_req(net_req),.net_wr(net_wr),.net_index(net_index),.net_data(net_data),
        .net_done(net_done),.read_data(ddr_data));
    deuna_ddr #(.MAILBOX(19'h188ff)) mux(
        .clk(clk),.reset(reset),.cpu_rd(cpu_rd),.cpu_wr(cpu_wr),.cpu_addr(cpu_addr),
        .cpu_data(cpu_data),.cpu_be(cpu_be),.cpu_busy(cpu_busy),.cpu_valid(cpu_valid),
        .net_req(net_req && !machine_reset),.net_wr(net_wr),.net_index(net_index),
        .net_data(net_data),.net_done(net_done),.busy(busy),.valid(valid),
        .rd(ddr_rd),.wr(ddr_we),.addr(ddr_addr),.data(ddr_out),.be(be));

    ka42_ddr bridge(.memory_code(memory_code),.cache_enabled(cache_enabled),.clk(clk),.reset(reset),.download(download),.loader_wr(loader_wr),
        .loader_addr(loader_addr),.loader_data(loader_data),.loader_wait(loader_wait),.loaded(loaded),
        .instruction_lookup(instruction_lookup),.instruction_fill(instruction_fill),
        .instruction_tag(instruction_tag),.instruction_line(instruction_line),
        .primary_hit(primary_hit),.primary_data(primary_data),
        .flush_fetch(flush_fetch),.fetch_needed(fetch_needed && !bad_fetch),.fetch_address(code),.instruction(instruction),.access((cpu_access && !(ram && (data_hit || buffer_wait || io_ready))) || dma),
        .writing(dma ? dma_write : mem_write),.address(location),
        .wdata(dma ? {16'd0,dma_wdata} : wdata),.size(dma ? {1'b0,!dma_byte} : colour_rom && GPX ? 2'd0 : option_rom ? 2'd1 : size),
        .rdata(result),.ram_line(ram_line),.complete(complete),.advance(advance),.busy(cpu_busy),.valid(cpu_valid),
        .dout(ddr_data),.rd(cpu_rd),.we(cpu_wr),.addr(cpu_addr),.din(cpu_data),.be(cpu_be));
    cvax_powerup #(.PRIMARY(1),.IMAGE("cvax2.hex"),.CLOCK_CATCHUP(1)) cpu(.clk(machine_clk),.reset(machine_reset),
        .cadr(cadr),.ipr(ipr),.ipr_write(ipr_write),.ipr_data(ipr_data),
        .primary_miss(primary_miss),.primary_fault(primary_fault),
        .hold(dma_hold),.instruction(instruction),.ready(1'b1),.mem_ready(mem_ready),.mem_parity(mem_parity),
        .clock_tick(clock_tick),.irq_level(level),.irq_vector(vectors[src]),.irq_ack(irq_ack),
        .mem_rdata(data_hit ? primary_result : external && !io_ready ? result : io_data),.mem_valid(mem_valid),.mem_write(mem_write),
        .mem_lock(mem_lock),.va(va),.fetch_address(fetch),.mem_wdata(wdata),.mem_size(size),
        .flush_fetch(flush_fetch),.physical_request(fetch_needed),.upc(debug_upc),.pc(pc),.unsupported(unsupported));
    wire [31:0] led_latch;
    // Rear panel drivers are active low. Reset lights all eight.
    assign panel_leds=~led_latch[7:0];
    wire b_read,b_strobe,stall_a,stall_b;
    wire [31:0] b_sector;
    wire [8:0] b_offset;
    wire [7:0] b_write_data,b_media_data;
    assign stall=s_wait || g_wait || stall_a || stall_b;
    ka42a_io #(.SPX(SPX),.GPX(GPX),.SERIAL_CONSOLE(1),.KEYBOARD(1),.EXTERNAL_TIME(1)) board(
`ifdef KA42_GPX
        .g_sys(clk),.g_commit(advance),.g_pixel(g_pixel),.g_busy(g_busy),.g_valid(g_valid),
        .g_din(g_din),.g_index(g_index),.g_colour(g_colour),.g_wait(g_wait),
        .g_rd(g_rd),.g_wr(g_wr),.g_addr(g_addr),.g_dout(g_dout),.g_origin(g_origin),
        .g_command(g_command),.g_cx(g_cx),.g_cy(g_cy),.g_sprite(g_sprite),
        .g_page(g_page),.g_sample(g_sample),
`endif
`ifdef KA42_SPX_DDR
        .spx_x(spx_x),.spx_y(spx_y),.spx_rgb(spx_rgb),
        .s_page(g_page),.s_sample(g_sample),
        .s_sys(clk),.s_commit(advance),.s_pixel(s_pixel),.s_busy(s_busy),.s_valid(s_valid),
        .s_din(s_din),.s_index(s_index),.s_wait(s_wait),.s_rd(s_rd),.s_wr(s_wr),
        .s_addr(s_addr),.s_dout(s_dout),.s_be(s_be),
`endif
        .block_index(block_index),.blocks_after(blocks_after),
        .memory_code(memory_code),.elapsed_us(elapsed_us),.clk(machine_clk),.reset(machine_reset),
        .rtc_load(rtc_load),.rtc_time(rtc_time),.epoch_1970(epoch_1970),
        .nv_load(nv_load),.nv_index(nv_index),.nv_byte(nv_byte),.nv_write(nv_write),
        .ram_line(ram_line),.read_line(read_line),.mem_parity(mem_parity),.nv_slot(nv_slot),.nv_value(nv_value),
        .valid(mem_valid && !data_hit),.write(mem_write),.address(va),.wdata(wdata),.size(size),
        .ready(io_ready),.rdata(io_data),.led(led_latch),.irq_ack(irq_ack),.irq_level(level),.irq_source(src),
        .dma_valid(dma_valid),.dma_write(dma_write),.dma_byte(dma_byte),.dma_addr(dma_addr),
        .dma_wdata(dma_wdata),.dma_ready(dma_ready),.dma_rdata(result[15:0]),
        .serial_valid(serial_valid),.serial_data(serial_data),.serial_accept(serial_accept),
        .mouse(mouse),.raster_active(monochrome),.frame_toggle(frame_toggle),
        .video_origin(video_origin),.cursor_x(cursor_x),.cursor_y(cursor_y),.cursor_command(cursor_command),.sprite(sprite),
        .rx_valid(rx_valid || boot_valid),.rx_channel(workstation ? 2'd0 : 2'd3),.rx_data(boot_valid ? boot_data : rx_data),.rx_accept(rx_accept),
        .tx_valid(tx),.tx_channel(line),.tx_data(tx_data),.storage_present(1'b1),
        .storage_word(option_word),.storage_data(result[15:0]),.buffer_wait(buffer_wait),
        .sectors(sectors),.read_request(read_request),.sector(sector),.byte_offset(offset),
        .media_data(disk_data),.media_ready(1'b1),.clock_tick(clock_tick),
        .write_protect(protected_disk),.secondary_protect(secondary_protect),
        .b_sectors(b_sectors),.b_protect(b_protect),.b_media_data(b_media_data),
        .b_read(b_read),.b_strobe(b_strobe),.b_sector(b_sector),.b_offset(b_offset),.b_write_data(b_write_data),
        .secondary_sectors(secondary_sectors),.secondary(secondary),.write_strobe(write_strobe),
        .cache_enabled(cache_enabled),.write_data(disk_write),.link_up(link_up),.in_valid(in_valid),.in_ready(in_ready),
        .in_last(in_last),.in_data(in_data),.out_valid(out_valid),.out_ready(out_ready),
        .out_last(out_last),.out_data(out_data));
    ka42_media #(.MULTI(1)) disk(.block_index(block_index),.blocks_after(blocks_after),.block_count(block_count),
        .changed(media_changed[1:0]),.secondary(secondary),.target(target),.clk(clk),.reset(machine_reset),.advance(advance),.read_request(read_request),
        .write_strobe(write_strobe),.sector(sector),.offset(offset),.byte_in(disk_write),
        .byte_out(disk_data),.stall(stall_a),.lba(lba),.rd(rd),.wr(wr),.ack(ack),
        .buff_wr(buff_wr && ack),.addr(addr),.dout(dout),.din(din));
    // Bus B can make progress independently, including partial sector writes.
    ka42_media disk_b(.block_index(3'd0),.blocks_after(3'd0),.block_count(),
        .changed({1'b0,media_changed[2]}),.secondary(1'b0),.target(),.clk(clk),.reset(machine_reset),.advance(advance),
        .read_request(b_read),.write_strobe(b_strobe),.sector(b_sector),.offset(b_offset),
        .byte_in(b_write_data),.byte_out(b_media_data),.stall(stall_b),.lba(b_lba),
        .rd(b_rd),.wr(b_wr),.ack(b_ack),.buff_wr(buff_wr && b_ack),.addr(addr),.dout(dout),.din(b_din));
endmodule
