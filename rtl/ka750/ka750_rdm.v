// KC750 local console. The RDM firmware owns its parser and its RAM.
// External 8085, four 8251 channels and the museum ROM are board inputs.
`ifdef KA750_RDM
module ka750_rdm #(parameter integer BIT_CLOCKS=174) (
    output wire cmi_req,cmi_wr,
    output wire [31:0] cmi_ma,cmi_md,
    input wire cmi_done,cmi_fault,
    input wire [31:0] cmi_in,
    input wire clk, reset, locked, console_poll,
    output reg received_aclo,
    input wire [1:0] boot_device, panel_action,
    output wire ccs_scan,
    output wire [13:0] scan_address,
    input wire [79:0] scan_word,
    input wire scan_error,
    input wire [13:0] micro_address,
    input wire [31:0] wbus,
    input wire [3:0] probe_vector,
    input wire probe_irq_l,probe_timer_l,probe_trap,probe_init_l,probe_dinh_l,probe_gen_dest_l,probe_force_tb_l,probe_force_cache_l,probe_mbus15_l,probe_xb,probe_cm,probe_dst_rmode,probe_ld_osr_l,probe_ird1,probe_fetch,probe_service,probe_halt,
    input wire [1:0] probe_dsize,probe_isize_l,
    input wire retired,
    input wire [13:0] cpu_next,
    output wire execute, dcs_selected,
    output wire [79:0] diagnostic_word,
    output wire [31:0] wd,
    output wire drive, master_halt,
    input wire valid, input wire [7:0] data, output wire take,
    input wire cpu_tx, cpu_idle, cpu_take, output wire cpu_valid,
    output wire [7:0] cpu_data, output wire tx,
    output reg active,
    input wire [7:0] tape_in, input wire tape_valid, tape_ready,
    output wire [7:0] tape_out, output wire tape_send, tape_accept, tape_break
);
    wire [15:0] addr, sp_addr;
    wire [7:0] dout, sp_lo, sp_hi, uart_rd;
    wire rd, wr, push;
    wire ready;
    reg odd;
    reg [7:0] io_data, rom_q, even_q, odd_q;
    reg [1:0] source;
    reg [7:0] rom [0:8191];
    reg [7:0] even_ram [0:7167], odd_ram [0:7167];
    initial $readmemh("RDM.mem",rom);
    wire ram = addr>=16'h8000 && addr<16'hb800;
    wire stack = push && sp_addr>=16'h8000 && sp_addr<16'hb7ff;
    wire [12:0] even_index = stack ? sp_addr[13:1]+{12'b0,sp_addr[0]} : addr[13:1];
    wire [12:0] odd_index = stack ? sp_addr[13:1] : addr[13:1];
    wire [7:0] din = source==0 ? rom_q : source==1 ? (odd ? odd_q : even_q) : io_data;
    wire uart_sel = addr[15:3]==13'h1f01;
    wire [13:0] cs_bus,trap_address;
    wire dcs_enabled,parity_fault;
    wire [7:0] clock_address, control_byte, status;
    reg [3:0] control;
    wire [7:0] wh_byte;
    // Keep the base sequencer parked while the independent RDM clock
    // supplies the datapath. Release it for the firmware RET handshake.
    reg initialized, returning;
    assign master_halt = active && !returning && (control[3] || dcs_enabled);
    ka750_maintenance maintenance(.cmi_req(cmi_req),.cmi_wr(cmi_wr),.cmi_ma(cmi_ma),.cmi_md(cmi_md),
        .cmi_done(cmi_done),.cmi_fault(cmi_fault),.cmi_in(cmi_in),.clk(clk),.reset(reset),.write(wr),
        .probe_service(probe_service),.probe_halt(probe_halt),
        .probe_ld_osr_l(probe_ld_osr_l),.probe_ird1(probe_ird1),.probe_fetch(probe_fetch),
        .probe_irq_l(probe_irq_l),.probe_timer_l(probe_timer_l),
        .probe_vector(probe_vector),.probe_trap(probe_trap),.probe_init_l(probe_init_l),
        .probe_dinh_l(probe_dinh_l),.probe_gen_dest_l(probe_gen_dest_l),.probe_force_tb_l(probe_force_tb_l),.probe_force_cache_l(probe_force_cache_l),
        .probe_mbus15_l(probe_mbus15_l),.probe_xb(probe_xb),.probe_cm(probe_cm),.probe_dst_rmode(probe_dst_rmode),.probe_dsize(probe_dsize),.probe_isize_l(probe_isize_l),
        .ccs_scan(ccs_scan),.scan_address(scan_address),.scan_error(scan_error),.scan_word(scan_word),
        .enabled(dcs_enabled),.parity_fault(parity_fault),
        .execute(execute),.dcs_selected(dcs_selected),.retired(retired),.cpu_next(cpu_next),.diagnostic_word(diagnostic_word),
        .cs_bus(cs_bus),.trap_address(trap_address),.micro_address(micro_address),
        .clock_address(clock_address),.control_byte(control_byte),.status(status),
        .address(addr),.data(dout),.wbus(wbus),.wd(wd),.drive(drive),.read_byte(wh_byte));
    ka750_rdm_read_timing timing(.clk(clk),.reset(reset),.rd(rd),
        .local_memory(addr<8192 || ram),.running(dcs_selected && !status[7]),.ready(ready));
    always @(posedge clk) begin
        source <= addr<8192 ? 0 : ram ? 1 : 2;
        rom_q <= rom[addr[12:0]];
        even_q <= even_ram[even_index];
        odd_q <= odd_ram[odd_index];
        odd <= addr[0];
        if(stack || (ram && wr && !addr[0]))
            even_ram[even_index] <= stack ? (sp_addr[0] ? sp_hi : sp_lo) : dout;
        if(stack || (ram && wr && addr[0]))
            odd_ram[odd_index] <= stack ? (sp_addr[0] ? sp_lo : sp_hi) : dout;
        // F81E RDCTRL<7> drives the UBI14 AC LO input independently
        // of DC LOW (bit 6) and the visibility bus load (bit 4).
        if(reset) received_aclo<=0;
        else if(wr && addr==16'hf81e) received_aclo<=dout[7];
        if(reset) control<=0;
        else if(wr && addr==16'hf81e) control<=dout[3:0];
        case(addr)
            16'hf803: io_data<=control_byte;
            16'hf806: io_data<=status;
            16'hf820: io_data<={2'b11,parity_fault,1'b0,panel_action,boot_device};
            16'hf821: io_data<={locked,4'b1111,control[2:0]};
            16'hf822: io_data<=trap_address[7:0];
            16'hf823: io_data<={2'b0,trap_address[13:8]};
            16'hf824: io_data<=cs_bus[7:0];
            16'hf825: io_data<={2'b0,cs_bus[13:8]};
            16'hf827: io_data<=clock_address;
            16'hf818,16'hf819,16'hf81a,16'hf81b,
            16'hf830,16'hf831,16'hf832,16'hf833: io_data<=wh_byte;
            default: io_data<=uart_sel ? uart_rd : 0;
        endcase
    end

    wire [3:0] enabled, sending, tx_irq, rx_irq;
    wire [3:0] irq=tx_irq|rx_irq;
    wire [31:0] bytes, commands;
    i8085_cpu processor(.clk(clk),.reset_n(!reset),.bus_addr(addr),.bus_rd(rd),
        .bus_wr(wr),.bus_data_out(dout),.bus_data_in(din),.bus_ready(ready),
        .stack_wr(push),.stack_wr_addr(sp_addr),.stack_wr_data_lo(sp_lo),
        .stack_wr_data_hi(sp_hi),.io_data_in(8'b0),.sid(1'b0),
        .int_req(irq[0] || irq[1] || irq[3]),.int_is_trap(1'b0),
        .int_vector(irq[0] ? 16'h10 : irq[1] ? 16'h18 : 16'h08),
        .rst55_level(1'b0),.rst65_level(tx_irq[2]),.rst75_level(rx_irq[2]));

    // CN.GET.CHAR polls RXCS at 0964. Never intercept a guest read.
    // The ROM sends CR to its CPU UART on power up and again on RET.
    wire enter = console_poll && !locked && valid && data==4;
    wire local_ready, local_tx;
    wire local_rx = active && !returning && valid && enabled[1] && !rx_irq[1] && initialized;
    always @(posedge clk) begin
        if(reset) begin initialized<=0; active<=0; returning<=0; end
        else begin
            if(enter) active<=1;
            if(sending[0] && bytes[7:0]==13) begin
                initialized<=1;
                if(initialized && active) returning<=1;
            end
            if(returning && cpu_take) begin active<=0; returning<=0; end
        end
    end
    assign cpu_valid = active ? returning && local_ready && !sending[1] : valid && !enter;
    assign cpu_data = active ? 8'd13 : data;
    assign take = active ? local_rx : cpu_take;
    assign tx = active && cpu_idle ? local_tx : cpu_tx;
    assign tape_send = sending[2];
    assign tape_out = bytes[23:16];
    assign tape_break = commands[19];
    assign tape_accept = enabled[2] && !rx_irq[2];
    ka750_rdm_uart_bank ports(.clk(clk),.reset(reset),.select(uart_sel),.rd(rd),.wr(wr),
        .address(addr[2:0]),.data_in(dout),.data_out(uart_rd),.cts(4'h7),.dsr(4'h7),
        .rx_valid({1'b0,tape_valid && tape_accept,local_rx,1'b0}),
        .rx_data({8'b0,tape_in,data,8'b0}),.rx_parity_error(4'b0),.rx_framing_error(4'b0),
        .rx_break(4'b0),.rx_enabled(enabled),.tx_valid(sending),.tx_data(bytes),
        .tx_ready({1'b1,tape_ready,local_ready && (!active || cpu_idle),1'b1}),
        .tx_irq(tx_irq),.rx_irq(rx_irq),.commands(commands));
    ka750_console #(.BIT_CLOCKS(BIT_CLOCKS)) serial(.clk(clk),.reset(reset),.crar(2'b0),
        .read_enable(1'b0),.write_enable(active && cpu_idle && sending[1] && local_ready),
        .write_data({8'b0,bytes[15:8],16'b0}),.rx_valid(1'b0),.rx_data(8'b0),
        .tx(local_tx),.tx_ready(local_ready));
endmodule
`endif

// KA750 TD section 2.1: two phases per 320 ns microcycle.
// Approximate one 8085 T state per unstretched microcycle while the
// two processors run together. Budget three T states per local read.
// The 8085 holds its address until READY. Sample timing only at RD,
// so a concurrent clock stop cannot lose or duplicate the reply.
// Idle operation and single-shot peripheral reads keep normal latency.
module ka750_rdm_read_timing(
    input wire clk,reset,rd,local_memory,running,
    output reg ready
);
    reg [4:0] pending;
    wire paced = local_memory && running;
    always @(posedge clk) begin
        if(reset) begin
            pending <= 0;
            ready <= 0;
        end else begin
            pending <= {pending[3:0],rd && paced};
            ready <= (rd && !paced) || pending[4];
        end
    end
endmodule
