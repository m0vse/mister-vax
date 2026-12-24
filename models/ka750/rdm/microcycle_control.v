// Functional RDM control-file execution boundary. DPM latches micro-orders at
// the ending edge of active-low M CLOCK; execute its CF during that microcycle.
// CF bits are active-low: 2 STOP, 3 TRACE, 4 WBUS->WH, 5 WD->WBUS.
module rdm_microcycle_control(
    input host_clk, reset, enabled, capture_enable,
    input write,
    input [15:0] address,
    input [7:0] write_data,
    input m_clk_l,
    input [13:0] cs_address,
    input [7:0] control_file, dcs_control,
    input [31:0] wbus,
    output stop_clock, trace_enable,
    output reg [7:0] read_data,
    output read_valid,
    output reg [31:0] holding,
    output reg [5:0] execute_pointer,
    output drive_wbus,
    output vbus_load, chi_capture,
    input strobe_inhibit
);
    reg [7:0] active_cf;
    assign drive_wbus = enabled && !active_cf[5];
    assign stop_clock = enabled && !active_cf[2];
    // CF bit 0 drives the active-low visibility shift-register load.
    assign vbus_load = enabled && !active_cf[0];
    // ECKAA control file bit 6 is STROBE CHI. Like WBUS capture, the
    // latched order samples the bus after the microinstruction settles.
    assign chi_capture=enabled && capture_enable && !m_clk_l && !active_cf[6];
    // ECKAA §5.1.8: ENTRACE samples CS on the next rising M clock.
    assign trace_enable = enabled && !active_cf[3];
    assign read_valid = enabled && (address==16'hf827 ||
        (address>=16'hf830 && address<=16'hf833));
    always @* begin
        read_data=8'hxx;
        case(address)
            16'hf827: read_data={2'b0,execute_pointer};
            16'hf830: read_data=holding[7:0];
            16'hf831: read_data=holding[15:8];
            16'hf832: read_data=holding[23:16];
            16'hf833: read_data=holding[31:24];
        endcase
    end
    // CLEAR CONTROL FILE resets the output latch, not the stored CF bytes.
    wire clear_cf = reset || dcs_control[1];
    wire forced_fetch=dcs_control[7] && dcs_control[6:5]!=0;
    always @(posedge m_clk_l or posedge clear_cf) begin
        if(clear_cf) active_cf<=8'hff;
        else if(enabled && !strobe_inhibit) begin
            // ECKAA START_EXECUTION loads the specified micro-order with
            // MICRO ADDRESS INHIBIT asserted. ECKAB D8 fetches a word with
            // STOP set in this mode and then starts the execution burst.
            // Only an execution cycle may latch a persistent clock stop.
            active_cf<=control_file | {5'b0,forced_fetch,2'b0};
        end
    end
    // The maintenance WB->WH order and CF HRWBUS order address the same
    // physical WH register (ECKAA equates pp.39-41; ECKAB test 003 pp.67-68).
    // Keep one capture path so manual and microcycle reads cannot diverge.
    reg manual_wh_strobe;
    always @(posedge host_clk or posedge reset) begin
        if(reset) manual_wh_strobe<=0;
        else if(write && address==16'hf81d) manual_wh_strobe<=write_data[3];
    end
    // Functional strobe combination; exact L0006 latch circuitry is unknown.
    // CF capture occurs at M CLOCK H rising, after micro-orders settle.
    wire wh_capture_h=enabled && capture_enable &&
        (manual_wh_strobe || (!m_clk_l && !active_cf[4]));
    always @(posedge wh_capture_h or posedge reset) begin
        if(reset) holding<=0;
        else holding<=wbus;
    end
    // Counter used by the monitor to verify the stopped DCS location.
    always @(posedge m_clk_l or posedge reset) begin
        if(reset) execute_pointer<=0;
        else if(enabled) execute_pointer<=cs_address[5:0]+1'b1;
    end
endmodule
