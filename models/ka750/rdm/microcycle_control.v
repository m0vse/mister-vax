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
    output drive_wbus
);
    reg [7:0] active_cf;
    assign drive_wbus = enabled && !active_cf[5];
    assign stop_clock = enabled && !active_cf[2];
    assign trace_enable = enabled && !control_file[3];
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
    always @(posedge m_clk_l or posedge clear_cf) begin
        if(clear_cf) active_cf<=8'hff;
        else if(enabled) active_cf<=control_file;
    end
    // M CLOCK H rising (M CLOCK L falling), after micro-orders have settled.
    always @(negedge m_clk_l or posedge reset) begin
        if(reset) holding<=0;
        else if(enabled && capture_enable && !active_cf[4]) holding<=wbus;
    end
    // Counter used by the monitor to verify the stopped DCS location.
    always @(posedge m_clk_l or posedge reset) begin
        if(reset) execute_pointer<=0;
        else if(enabled) execute_pointer<=cs_address[5:0]+1'b1;
    end
endmodule
