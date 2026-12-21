// Functional KC750 clock/visibility interface for diagnostic 004.
// Addresses/bits: ECKAA pp.39-41,98; ECKAB test 004 pp.69-70.
// Detector timeout is an explicit simulation contract, not recovered RDM timing.
module rdm_clock_registers(
    input host_clk, reset, write,
    input [15:0] address,
    input [7:0] write_data,
    output reg [7:0] read_data,
    output read_valid, write_valid,
    input reference_osc, b_clk_l,
    input [39:0] vbus_parallel,
    output [1:0] clk_ctrl_h,
    output dc_low,
    output [7:0] rd_control,
    output clock_stopped
);
    reg [7:0] dcscr, rdctrl, match_hi;
    reg [39:0] vbus;
    reg previous_b;
    reg [5:0] age;
    reg clock_known;
    assign clk_ctrl_h = ~dcscr[6:5]; // DPM17: 00 HALT, 11 RUN
    assign dc_low = rdctrl[6];
    assign rd_control = rdctrl;
    assign read_valid = address == 16'hf806;
    assign write_valid = address == 16'hf802 || address == 16'hf81e ||
                         address == 16'hf805;
    assign clock_stopped = clock_known ? (age >= 16) : 1'bx;
    always @* begin
        read_data = 8'hxx;
        if (read_valid) read_data = {clock_stopped,6'b0,vbus[0]};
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
    always @(posedge host_clk) begin
        if (reset) begin
            dcscr <= 8'h60;
            rdctrl <= 0;
            match_hi <= 0;
            vbus <= 0;
        end else if (write) begin
            case (address)
                16'hf802: dcscr <= write_data;
                16'hf81e: begin
                    rdctrl <= write_data;
                    if (write_data[4]) vbus <= vbus_parallel;
                end
                16'hf805: begin
                    match_hi <= write_data;
                    if (write_data[7] && !match_hi[7])
                        vbus <= {1'b0,vbus[39:1]};
                end
            endcase
        end
    end
endmodule
