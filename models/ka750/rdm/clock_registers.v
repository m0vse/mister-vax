// Functional KC750 clock/visibility interface for diagnostics 004/005.
// Addresses/bits: ECKAA pp.39-41,98; ECKAB test 004 pp.69-70.
// Detector timeout is an explicit simulation contract, not recovered RDM timing.
module rdm_clock_registers(
    input host_clk, reset, write,
    input [15:0] address,
    input [7:0] write_data,
    output reg [7:0] read_data,
    output read_valid, write_valid,
    input reference_osc, b_clk_l, m_clk_l,
    input cf_trace_enable, microtrap_l, cf_vbus_load, cs_parity_error,
    input [13:0] cs_address,
    input [39:0] vbus_parallel,
    output [1:0] clk_ctrl_h,
    output dc_low,
    output [7:0] rd_control,
    output clock_stopped,
    output micro_addr_inh_l,
    output [13:0] address_drive,
    output [7:0] dcs_control,
    output reg [13:0] trace_write_address,
    output parity_scan_halt,
    output reg match_clock_stop,
    output reg trap_clock_stop
);
    reg [7:0] dcscr, rdctrl, match_hi, match_lo;
    reg [13:0] cs_trap;
    reg [39:0] vbus;
    reg cf_visibility_loaded;
    reg [39:0] trap_visibility;
    reg trap_visibility_toggle=0,trap_visibility_seen=0;
    reg previous_b;
    reg [5:0] age;
    reg clock_known;
    reg [13:0] scan_address;
    reg scan_sample_valid,scan_stopped,previous_scan_m;
    wire parity_scan=dcscr[7:3]==5'b11111;
    wire scan_running=parity_scan && dc_low && rdctrl[3] && !scan_stopped;
    wire counter_mode=dcscr[7] && dcscr[3];
    wire counter_running=counter_mode && !scan_stopped && (!parity_scan || scan_running);
    assign parity_scan_halt=scan_stopped &&
        (parity_scan || (counter_mode && dcscr[4] && rdctrl[3]));
    assign dcs_control = dcscr;
    assign clk_ctrl_h = scan_running ? 2'b11 : ~dcscr[6:5]; // DPM17: 00 HALT, 11 RUN
    assign dc_low = rdctrl[6];
    assign rd_control = rdctrl;
    assign micro_addr_inh_l = ~dcscr[7];
    assign address_drive = counter_mode ? scan_address :
        dcscr[7] ? {match_hi[5:0],match_lo} : 14'h3fff;
    assign read_valid = address == 16'hf806 || address == 16'hf822 || address == 16'hf823 || address == 16'hf824 || address == 16'hf825;
    assign write_valid = address == 16'hf802 || address == 16'hf81e ||
                         address == 16'hf805 || address == 16'hf804;
    assign clock_stopped = clock_known ? (age >= 16) : 1'bx;
    always @* begin
        read_data = 8'hxx;
        case (address)
            16'hf806: read_data = {clock_stopped,6'b0,vbus[0]};
            16'hf824: read_data=cs_address[7:0];
            16'hf825: read_data={2'bxx,cs_address[13:8]};
            16'hf822: read_data = cs_trap[7:0];
            16'hf823: read_data = {2'b0,cs_trap[13:8]};
        endcase
    end
    // ECKAF 014/015 use CSAMR as a counter with PAR CHK and uADDR INH.
    // DPM parity describes the word latched on the preceding M edge.
    // Advance on the detecting edge before holding CSBUF.
    always @(posedge host_clk) begin
        previous_scan_m<=m_clk_l;
        if(reset || !counter_mode) begin
            scan_address<={match_hi[5:0],match_lo};
            scan_sample_valid<=0;
            scan_stopped<=0;
        end else if(write && (address==16'hf804 || address==16'hf805)) begin
            if(address==16'hf804) scan_address[7:0]<=write_data;
            else scan_address[13:8]<=write_data[5:0];
            scan_sample_valid<=0;
            scan_stopped<=0;
        end else if(counter_running && m_clk_l && !previous_scan_m) begin
            scan_address<=scan_address+1'b1;
            scan_sample_valid<=1;
            if(scan_sample_valid && cs_parity_error) scan_stopped<=1;
        end
    end
    // Reference oscillator remains alive when CPU B CLOCK is stopped.
    // Observe the physical B CLOCK input; never derive status from CLK CTRL.
    always @(posedge reference_osc) begin
        if (reset) begin
            previous_b <= b_clk_l;
            age <= 0;
            clock_known <= 1;
        end else if (b_clk_l === 1'b0 || b_clk_l === 1'b1) begin
            clock_known <= 1;
            previous_b <= b_clk_l;
            if (b_clk_l !== previous_b) age <= 0;
            else if (age < 63) age <= age+1;
        end else begin
            clock_known <= 0;
        end
    end
    // CSTRP is supplied only by the actual control-store address bus at M
    // CLOCK. Trace enable must be asserted; changing CSAMR alone cannot fill it.
    // Ending edge of the active-low pulse; physical RDM edge remains provisional.
    // RDCTRL bits 3 and 5 enable the master halt and microtrap halt.
    // Observe the actual MIC UTRAP L signal at the microinstruction latch
    // edge, when the DPM drives the trap vector on the CS address bus.
    wire trap_enabled=rdctrl[3] && rdctrl[5];
    // ECKAA SE SO and DCSCR HALT_ON_MATCH compare the live CS address
    // independently of the sequential diagnostic-store address.
    wire match_enabled=rdctrl[3] && dcscr[0] && !dcscr[7];
    wire micro_match=match_enabled && cs_address=={match_hi[5:0],match_lo};
    wire clear_match_halt=reset || !match_enabled;
    // ECKAA BURST_CLOCK p.197 and ECKAB C2–CD: with trap halt enabled,
    // the RDM stops at the address generated when a DCS micro-order exits
    // the diagnostic-store region, including an ordinary IRD1/IRDX branch.
    wire in_dcs=cs_address[13:11]==3'b011;
    reg previous_dcs;
    always @(posedge m_clk_l or posedge reset) begin
        if(reset) previous_dcs<=0;
        else previous_dcs<=in_dcs;
    end
    // ECKAF 00C also tests a non-DCS address driven directly by CSAMR.
    wire address_trap=!in_dcs && (previous_dcs || dcscr[7]);
    // During MICRO ADDR INH the MIC cannot supply a vector on the CS bus.
    // ECKAF 00C/4 runs inside DCS even after an earlier pending microtrap.
    wire vector_trap=!dcscr[7] && !microtrap_l;
    wire clear_trap_halt=reset || !trap_enabled;
    always @(posedge m_clk_l or posedge clear_trap_halt) begin
        if(clear_trap_halt) trap_clock_stop<=0;
        else if(vector_trap || address_trap) trap_clock_stop<=1;
    end
    always @(posedge m_clk_l or posedge clear_match_halt) begin
        if(clear_match_halt) match_clock_stop<=0;
        else if(micro_match) match_clock_stop<=1;
    end
    always @(posedge m_clk_l or posedge reset) begin
        if (reset) begin
            cs_trap <= 0;
            trace_write_address <= 0;
            trap_visibility_toggle <= 0;
        end
        else if (!trap_clock_stop && !match_clock_stop) begin
            if(dcscr[2]) trace_write_address<=cs_trap;
            if (micro_match || (trap_enabled && (vector_trap || address_trap)) || dcscr[2] || cf_trace_enable)
                cs_trap <= cs_address;
            // ECKAC reads VBUS after a trap burst without issuing BUS_LOAD.
            // Sample the vector with CSTRP, before the next address settles.
            if (trap_enabled && vector_trap) begin
                trap_visibility<=vbus_parallel;
                trap_visibility_toggle<=~trap_visibility_toggle;
            end
        end
    end
    always @(posedge host_clk) begin
        if (reset) begin
            dcscr <= 8'h60;
            rdctrl <= 0;
            match_hi <= 0;
            match_lo <= 0;
            vbus <= 0;
            cf_visibility_loaded <= 0;
            trap_visibility_seen <= trap_visibility_toggle;
        end else begin
            if(write)case (address)
                16'hf802: begin
                    dcscr <= write_data;
                    if (!write_data[7] && write_data[6:5]==0 && dcscr[6:5]!=0)
                        cf_visibility_loaded <= 0;
                end
                16'hf804: match_lo <= write_data;
                16'hf81e: begin
                    rdctrl <= write_data;
                    if (write_data[4]) vbus <= vbus_parallel;
                end
                16'hf805: begin
                    match_hi <= write_data;
                    // ECKAF 013 clocks the active-low CSAMR serial input
                    // (bit 14) into VBUS on a rising bit 15.
                    if (write_data[7] && !match_hi[7])
                        vbus <= {~write_data[6],vbus[39:1]};
                end
            endcase
            // The 74LS165 parallel inputs are live while SH/LD is low.
            // Hold the last captured values when the CF load is released.
            if(cf_vbus_load) begin
                vbus<=vbus_parallel;
                cf_visibility_loaded<=1;
            end
            if(trap_visibility_toggle!=trap_visibility_seen) begin
                trap_visibility_seen<=trap_visibility_toggle;
                // ECKAC 07A strobes the write-error signal before the
                // CPU acknowledges it. A later trap must preserve that
                // explicit CF capture from the same burst.
                if(!cf_visibility_loaded && !cf_vbus_load)
                    vbus<=trap_visibility;
            end
        end
    end
endmodule
