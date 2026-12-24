// DC630 INT: EK-GA750-RM-001 pp.150-161 and MP01024 UBI15 E98.
`include "chipmacros.vh"
module ka750_psl(
    input reset,m_clk_l,b_clk_l,d_clk_enable_h,
    input [5:0] cs_wctrl_h,
    input [31:0] wbus_h,
    output reg [31:0] wbus_out_h,
    input proc_init_l,do_service_l,utrap_l,pte_check_or_probe_h,uvector_branch_h,
    input power_fail_l,write_error_l,corrected_data_l,timer_int_l,serial_int_l,
    input [3:0] bus_request_h,
    output reg int_pending_l,
    output reg [2:0] vector_out_h
);
    reg [5:0] wctrl;
    reg is;
    reg [1:0] current_mode,previous_mode;
    reg [4:0] ipl,hsipr;
    reg [2:0] ast_level;
    reg [1:0] last_bus_priority;
    reg power_pending=0,write_error_pending=0,corrected_data_pending=0;
    reg [2:0] interrupt_code;
    reg [2:0] selected_code;
    reg [4:0] selected_priority;
    wire init=reset | ~proc_init_l;
    wire d_clk_l=b_clk_l | ~d_clk_enable_h;
    wire [1:0] bus_priority=bus_request_h[3] ? 2'd3 : bus_request_h[2] ? 2'd2 :
                            bus_request_h[1] ? 2'd1 : 2'd0;
    wire [4:0] bus_ipl={3'b101,bus_priority};
    wire vector_release=pte_check_or_probe_h | (~utrap_l & do_service_l);
    wire interrupt_ack=~m_clk_l & uvector_branch_h & ~vector_release &
                       (wctrl!=6'h37) & (wctrl!=6'h10);
    // The power, write-error and corrected-data inputs are momentary; DC630
    // specifies SR latches. COMET ties the cache-parity interrupt input high.
    `RSFF( ~power_fail_l, (init | (interrupt_ack & interrupt_code==3'd7)), power_pending )
    `RSFF( ~write_error_l, (init | (interrupt_ack & interrupt_code==3'd6)), write_error_pending )
    `RSFF( ~corrected_data_l, (init | (interrupt_ack & interrupt_code==3'd4)), corrected_data_pending )

    // Priority and vector are sampled together at the trailing edge of M CLK.
    always @* begin
        if(power_pending) begin selected_priority=5'h1e;selected_code=7;end
        else if(write_error_pending) begin selected_priority=5'h1d;selected_code=6;end
        else if(corrected_data_pending) begin selected_priority=5'h1a;selected_code=4;end
        else if(!timer_int_l) begin selected_priority=5'h18;selected_code=3;end
        else if(|bus_request_h) begin selected_priority=bus_ipl;selected_code=2;end
        else if(!serial_int_l) begin selected_priority=5'h14;selected_code=1;end
        else begin selected_priority=hsipr;selected_code=0;end
    end
    always @(posedge m_clk_l or posedge init) begin
        if(init) begin interrupt_code<=0;int_pending_l<=1;end
        else begin interrupt_code<=selected_code;int_pending_l<=selected_priority<=ipl;end
    end

    wire saved_is=wbus_h[26];
    wire [1:0] saved_mode=wbus_h[25:24],saved_previous=wbus_h[23:22];
    wire [4:0] saved_ipl=wbus_h[20:16];
    wire rei_ast=~saved_is & ({1'b0,saved_mode}>=ast_level);
    wire rei_invalid=(saved_mode<current_mode) | (saved_is & ~is) |
        (saved_is & (saved_mode!=0)) | (saved_is & (saved_ipl==0)) |
        ((saved_ipl!=0) & (saved_mode!=0)) | (saved_previous<saved_mode) | (saved_ipl>ipl);
    always @* begin
        if(vector_release) vector_out_h=3'b111;
        else if(wctrl==6'h37) vector_out_h={1'b0,rei_invalid,rei_ast};
        else if(wctrl==6'h10) vector_out_h={is,current_mode};
        else vector_out_h=int_pending_l ? 3'b010 : interrupt_code;
    end
    always @(posedge m_clk_l or posedge reset)
        if(reset) wctrl<=2;else wctrl<=cs_wctrl_h;
    // CMT098 INIT.MIC pp.147-148 loads PSL and ASTLVL before the
    // processor-initialize pulse at 086B. Keep the programmed state.
    // Request latches and the last granted priority still use init.
    always @(posedge d_clk_l or posedge reset) begin
        if(reset) begin is<=0;current_mode<=0;previous_mode<=0;ipl<=0;hsipr<=0;ast_level<=0;end
        else case(wctrl)
            6'h00: begin
                is<=wbus_h[26];current_mode<=wbus_h[25:24];
                previous_mode<=wbus_h[23:22];ipl<=wbus_h[20:16];
            end
            6'h31: previous_mode<=wbus_h[23:22];
            6'h35: begin previous_mode<=current_mode;is<=wbus_h[26];current_mode<=wbus_h[25:24];end
            6'h3d: ipl<=wbus_h[20:16];
            6'h38: ast_level<=wbus_h[26:24];
            6'h3c: hsipr<=wbus_h[20:16];
        endcase
    end
    // The INT chip retains the priority of the requested BR on WCTRL/GRANT.
    // Actual UNIBUS BG/SACK arbitration is on the separate UBI sequencer.
    always @(posedge b_clk_l or posedge init) begin
        if(init) last_bus_priority<=0;
        else if(wctrl==6'h33) last_bus_priority<=bus_priority;
    end
    always @* begin
        wbus_out_h=32'hffffffff;
        case(wctrl)
            6'h04: begin
                wbus_out_h[26:22]={is,current_mode,previous_mode};
                wbus_out_h[20:16]=ipl;
            end
            6'h3a: wbus_out_h[26:24]=ast_level;
            6'h3f,6'h33: wbus_out_h[20:16]={3'b101,last_bus_priority};
        endcase
    end
endmodule
