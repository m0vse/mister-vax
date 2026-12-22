// Functional DC630 INT register subset: EK-GA750-RM-001 pp.150-151,
// MP01024 UBI15 E98. Interrupt arbitration/REI vectors remain unimplemented.
module ka750_psl(
    input reset,m_clk_l,b_clk_l,d_clk_enable_h,
    input [5:0] cs_wctrl_h,
    input [31:0] wbus_h,
    output reg [31:0] wbus_out_h
);
    reg [5:0] wctrl;
    reg is;
    reg [1:0] current_mode,previous_mode;
    reg [4:0] ipl,hsipr;
    reg [2:0] ast_level;
    wire d_clk_l=b_clk_l | ~d_clk_enable_h;
    always @(posedge m_clk_l or posedge reset)
        if(reset) wctrl<=2;else wctrl<=cs_wctrl_h;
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
    always @* begin
        wbus_out_h=32'hffffffff;
        case(wctrl)
            6'h04: begin
                wbus_out_h[26:22]={is,current_mode,previous_mode};
                wbus_out_h[20:16]=ipl;
            end
            6'h3a: wbus_out_h[26:24]=ast_level;
            6'h3f: wbus_out_h[20:16]=hsipr;
        endcase
    end
endmodule
