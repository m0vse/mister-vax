// KC750 maintenance clock, diagnostic store and WBUS. ECKAA scans 39-42.
// F81D selects the WD driver and strobes the shared WH register.
// Capture the resolved processor bus, even when WD is not driving it.
module ka750_maintenance(
    output wire cmi_req,cmi_wr,
    output wire [31:0] cmi_ma,cmi_md,
    input wire cmi_done,cmi_fault,
    input wire [31:0] cmi_in,
    input wire clk, reset, write,
    input wire [15:0] address,
    input wire [7:0] data,
    input wire [31:0] wbus,
    output wire ccs_scan,
    output wire [13:0] scan_address,
    input wire [79:0] scan_word,
    input wire scan_error,
    input wire [13:0] micro_address,
    input wire [3:0] probe_vector,
    input wire probe_irq_l,probe_timer_l,probe_trap,probe_init_l,probe_dinh_l,probe_gen_dest_l,probe_force_tb_l,probe_force_cache_l,probe_mbus15_l,probe_xb,probe_cm,probe_dst_rmode,probe_ld_osr_l,probe_ird1,probe_fetch,probe_service,probe_halt,
    input wire [1:0] probe_dsize,probe_isize_l,
    input wire retired,
    input wire [13:0] cpu_next,
    output wire execute, dcs_selected, enabled,
    output reg parity_fault,
    output reg [79:0] diagnostic_word,
    output wire [13:0] cs_bus,
    output reg [13:0] trap_address,
    output reg [31:0] wd,
    output wire drive,
    output wire [7:0] clock_address, control_byte, status,
    output wire [7:0] read_byte
);
    reg [7:0] maintenance;
    reg [31:0] wh;
    wire [4:0] shift = {address[1:0],3'b0};
    // ECKAA equates pp. 13-15. F800 writes the active-low control
    // byte first, followed by ten bytes of diagnostic microinstruction.
    reg [7:0] controls[0:63];
    reg [79:0] store[0:63];
    reg [79:0] shift_data;
    reg [5:0] pointer;
    // One RAM read on the first B phase, output latch on M. ECKAA V08.05
    // bit routing table (tape offset 1C84), verified against the U rows
    // of ECKAB V09.01 scans 62-63. First serial byte occupies raw[7:0].
    reg [79:0] raw;
    always @(posedge clk) raw<=store[pointer];
    wire [79:0] unpacked_word={
        raw[19],raw[46],raw[32],raw[77],raw[50],raw[66],raw[51],raw[71],
        raw[65],raw[36],raw[37],raw[79],raw[67],raw[52],raw[44],raw[42],
        raw[8],raw[27],raw[28],raw[31],raw[12],raw[10],raw[60],raw[24],
        raw[39],raw[61],raw[62],raw[40],raw[55],raw[64],raw[53],raw[63],
        raw[43],raw[47],raw[38],raw[48],raw[78],raw[74],raw[72],raw[34],
        raw[41],raw[33],raw[76],raw[49],raw[75],raw[45],raw[54],raw[56],
        raw[15],raw[57],raw[18],raw[13],raw[14],raw[58],raw[16],raw[73],
        raw[21],raw[17],raw[22],raw[23],raw[9],raw[11],raw[59],raw[20],
        raw[35],raw[25],raw[7],raw[6],raw[5],raw[4],raw[3],raw[2],
        raw[1],raw[0],raw[69],raw[29],raw[70],raw[30],raw[26],raw[68]};
    reg [7:0] current_control;
    reg phase, inhibit, dc_low;
    reg match_enable,loaded,parity_check;
    wire bad_even=^{unpacked_word[78],unpacked_word[70:34],unpacked_word[32:31]};
    wire bad_odd=~^{unpacked_word[79],unpacked_word[77:71],unpacked_word[33],unpacked_word[30:0]};
    // ECKAB6 4941-51,4988-99. PARCHK clocks CSAMR while
    // DC LOW is asserted. The read latch and parity stop latch
    // leave CSBUF two increments beyond the offending word.
    reg scan_enable,scan_valid,scan_stopped;
    reg [13:0] match;
    assign scan_address=match;
    wire parity_scan=scan_enable && parity_check && inhibit && dc_low && !scan_stopped;
    wire scan_bad=match>14'h1800 ? bad_even || bad_odd : scan_error;
    always @(posedge clk) begin
        if(reset) scan_enable<=0;
        else if(write && address==16'hf802) scan_enable<=data[4];
        scan_valid<=parity_scan;
        if(reset || !dc_low) scan_stopped<=0;
        else if(parity_scan && scan_valid && scan_bad) scan_stopped<=1;
    end
    // ECKAB test 006 pulses DC LOW to sample the inhibited control store.
    always @(posedge clk) begin
        if(reset) begin parity_fault<=0;parity_check<=0;end
        else begin
            if(write && address==16'hf802) parity_check<=data[3];
            if(parity_scan) parity_fault<=scan_valid && scan_bad;
            else if(dc_low && !scan_enable) parity_fault<=inhibit && parity_check && (bad_even || bad_odd);
        end
    end

    reg [3:0] byte_index;
    reg [1:0] mode;
    reg [39:0] vbus;
    reg vclock;
    // ECKAA pp.41,197. RDCTRL master and trap halt must both be
    // armed. A forced CSAMR address also passes through this comparator.
    reg trap_enabled, trap_held, sampled;
    wire strobe=execute && !current_control[0] && !maintenance[1];

    assign enabled=maintenance[2];
    wire running=mode!=2'b11;
    // TD Fig. 2-30, ECKAB6 lines 4125-4133,4166-4173. Address
    // inhibit selects CSAMR at the pins. Loaded DCS orders still
    // clock the IR, OSR and operand counter during a forced burst.
    // ECKAB4 6050–6056. The last latched order continues to
    // drive NEXT after STOP CLOCK, even when CSAMR is released
    // later. Only the execute pulse advances the CPU.
    assign dcs_selected=enabled && loaded && !dc_low;
    assign execute=dcs_selected && running && phase;
    // A pending CMI transfer stretches the second phase until retirement.
    wire advance=enabled && running && (!execute || retired);
    wire m_clock=advance && phase;
    // TD 2.3 and ECKAB B4. CSAMR replaces the microaddress.
    // Read a base-store address on the first B clock and latch
    // the selected word on the second. The DCS control file
    // continues sequencing WH strobes and the clock counter.
    wire base_select=inhibit && match<14'h1800 && !dc_low;
    assign ccs_scan=parity_scan || (base_select && advance && !phase);
    // KA750 TD 2.3, Fig. 2-30. MICRO ADDR INH releases both
    // address drivers so the RDM can drive the match register.
    wire disable_hi_next=inhibit || dc_low || probe_service || probe_trap;
    assign cs_bus=inhibit ? match : dcs_selected ? cpu_next : micro_address;
    // MP01024 DPM21 E50/E58. The parallel load can come from
    // RDCTRL or the active-low control file strobe. Sample the latter
    // before the diagnostic word changes, retaining the snapshot while
    // the monitor shifts it out. Unwired probe positions remain zero.
    // DC630, ECKAB 07D lines 5382 and 5433. REI CHECK uses
    // the microvector branch lines without requesting a trap.
    wire vector_branch=probe_trap || (execute &&
        diagnostic_word[47:42]==6'h1e && diagnostic_word[30:25]==6'h37);
    wire [39:0] probes={!dc_low,1'b0,probe_dsize,probe_timer_l,probe_dst_rmode,probe_isize_l,
                        probe_cm,probe_ld_osr_l,1'b0,disable_hi_next,vector_branch,probe_ird1,!probe_service,probe_fetch,7'b0,probe_xb,probe_init_l,probe_mbus15_l,!probe_trap,probe_gen_dest_l,probe_vector,!probe_halt,1'b0,probe_irq_l,1'b0,probe_dinh_l,1'b0,probe_force_cache_l,probe_force_tb_l};
    wire departure=trap_enabled && cs_bus[13:11]!=3'b011;
    always @(posedge clk) begin
        if(reset) begin
            trap_enabled<=0;
            trap_held<=0;
            sampled<=0;
            inhibit<=0;
            dc_low<=0;
            match<=0;
            vbus<=0;
            vclock<=0;
            trap_address<=0;
        end else begin
            if(write && address==16'hf802) sampled<=0;
            if(strobe) sampled<=1;
            if(m_clock && !trap_held) begin
                trap_address<=cs_bus;
                if(departure) trap_held<=1;
            end
            // Preserve an earlier explicit control-file sample on a trap.
            if(strobe || (m_clock && departure && !trap_held && !sampled))
                vbus<=probes;
            if(parity_scan) match<=match+1'b1;
            if(write) case(address)
                16'hf802: inhibit<=data[7];
                16'hf804: match[7:0]<=data;
                16'hf805: begin
                    match[13:8]<=data[5:0];
                    vclock<=data[7];
                    if(data[7] && !vclock) vbus<={!data[6],vbus[39:1]};
                end
                16'hf81e: begin
                    trap_enabled<=data[3] && data[5];
                    if(!data[3] || !data[5]) trap_held<=0;
                    dc_low<=data[6];
                    if(data[4]) vbus<=probes;
                end
                default: ;
            endcase
        end
    end
    assign clock_address={mode,pointer};
    assign control_byte=controls[pointer];
    // ECKAC 075 and 078, lines 5358-5367 and 5787-5794.
    // Hold the request until the memory arbiter returns a response.
    reg [2:0] cmi_status;
    reg [1:0] cmi_cmd;
    reg ctl_held;
    wire ctl_write=write && address==16'hf81c;
    assign cmi_req=|cmi_cmd;
    assign cmi_wr=cmi_cmd[0];
    assign status={!running && !dc_low,1'b0,cmi_status,1'b0,maintenance[0],vbus[0]};
    assign drive = maintenance[4] || (execute && !current_control[5]);
    always @(posedge clk) begin
        if(reset || dc_low || (write && address==16'hf802 && data[1])) begin
            loaded<=0;
            current_control<=8'hff;
        end else if(m_clock) begin
            loaded<=1;
            diagnostic_word<=base_select ? scan_word : unpacked_word;
            current_control<=control_byte;
        end
    end

    // KA750 Technical Description 2.1.2.3. Two B clocks per unstalled
    // M clock. Clock enables keep both phases in the board clock domain.
    always @(posedge clk) begin
        if(reset) begin
            match_enable<=0;
            pointer<=0;
            byte_index<=0;
            mode<=2'b11;
            phase<=0;
        end else if(dc_low) begin
            phase<=0;
            mode<=2'b11;
        end else if(write && address==16'hf801) begin
            pointer<=data[5:0];
            byte_index<=0;
        end else if(write && address==16'hf800) begin
            if(byte_index==0) controls[pointer]<=data;
            shift_data<={data,shift_data[79:8]};
            if(byte_index==10) begin
                store[pointer]<={data,shift_data[79:8]};
                byte_index<=0;
                pointer<=pointer+1'b1;
            end else byte_index<=byte_index+1'b1;
        end else if(write && address==16'hf802) begin
            mode<=data[6:5];
            match_enable<=data[0];
        end else if(advance) begin
            phase<=!phase;
            if(mode==2'b10) mode<=2'b11;
            if(phase) begin
                pointer<=control_byte[1] ? pointer+1'b1 : 6'b0;
                if(departure || mode==2'b01 || !control_byte[2] || (match_enable && cs_bus==match)) mode<=2'b11;
            end
        end
    end
    // ECKAC 074 lines 5169–5173 and 5190–5194. MAIN32 selects
    // the MA or MD driver. MH samples the bus on the strobe edge
    // and remains readable after the drivers are released.
    reg [31:0] ma, md, mh;
    assign cmi_ma=ma;
    assign cmi_md=md;
    always @(posedge clk) begin
        ctl_held<=ctl_write;
        if(reset) begin
            ctl_held<=0;
            cmi_cmd<=0;
            cmi_status<=0;
        end else if(cmi_done) begin
            cmi_cmd<=0;
            cmi_status<={1'b1,!cmi_fault,cmi_wr && !cmi_fault};
        end else if(ctl_write && !ctl_held && !cmi_req) begin
            if(data[0]) cmi_status<=0;
            else if(data[3]) cmi_cmd<=data[6:5];
        end
    end
    wire [31:0] cmi_drive = ({32{maintenance[7]}} & ma) |
                            ({32{maintenance[6]}} & md);
    always @(posedge clk) begin
        if(reset) begin
            ma<=0; md<=0; mh<=0;
        end else if(m_clock && !maintenance[1] && !current_control[6]) begin
            mh<=cmi_in;
        end else if(cmi_done && !cmi_fault && cmi_cmd[1]) begin
            mh<=cmi_wr ? md : cmi_in;
        end else if(write) begin
            if(address[15:2]==14'h3e04) ma[shift +: 8]<=data;
            if(address[15:2]==14'h3e05) md[shift +: 8]<=data;
            if(address==16'hf81d && data[5] && !maintenance[5]) mh<=cmi_drive;
        end
    end
    assign read_byte = address[15:2]==14'h3e06 ? mh[shift +: 8] : wh[shift +: 8];
    always @(posedge clk) begin
        if(reset) begin
            maintenance <= 0;
            wd <= 0;
            wh <= 0;
        end else begin
            if(m_clock && !maintenance[1] && !current_control[4]) wh<=wbus;
            if(write && address[15:2]==14'h3e0b) wd[shift +: 8] <= data;
            if(write && address==16'hf81d) begin
                maintenance <= data;
                if(data[3] && !maintenance[3]) wh <= wbus;
            end
        end
    end
endmodule
