// Functional DC620 TOK register model. DPM13 E92, EK-GA750-RM-001
// pp.343-346. CPU B-clock sampling; not a transistor/delay-level model.
module ka750_timer(
    input reset,m_clk_l,b_clk_l,d_clk_enable_h,usec_clk_h,
    input [5:0] cs_wctrl_h,
    input [31:0] wbus_h,
    output [31:0] wbus_out_h,
    output reg service_h,
    output reg timer_int_l
);
    reg [5:0] wctrl;
    reg [15:0] inir,iicr;
    reg error,tvp,irq,ie,sc,transfer,sr,tr,vp,run;
    reg rec_clk,dly1,dly2,inc_clk;
    wire tick=rec_clk && dly1 && !dly2;
    wire write_csr=d_clk_enable_h && wctrl==6'h0b;
    wire inc_request=(sc || transfer || (run && tick)) &&
        !(write_csr && (wbus_h[21] || wbus_h[20]));
    // DC620 pp.343,345: IICR clocks on the rising INC CLK, while T
    // clears on the following B CLK edge that samples INC CLK high.
    wire increment=inc_request && !inc_clk;
    // A transfer selects the parallel load, so it cannot carry out of IICR.
    wire overflow=increment && !transfer && iicr==16'hffff;
    assign wbus_out_h=wctrl==6'h0e ? {16'hffff,inir} :
        wctrl==6'h0f ? {error,6'h3f,tvp,irq,ie,sc,transfer,sr,tr,vp,run,iicr} : 32'hffffffff;
    always @(posedge m_clk_l or posedge reset)
        if(reset) wctrl<=0;else wctrl<=cs_wctrl_h;
    always @(posedge b_clk_l or posedge reset) begin
        if(reset) begin
            error<=0;tvp<=0;irq<=0;ie<=0;sc<=0;transfer<=0;
            sr<=0;tr<=0;vp<=0;run<=0;service_h<=0;
            rec_clk<=0;dly1<=0;dly2<=0;inc_clk<=0;timer_int_l<=1;
        end else begin
            rec_clk<=usec_clk_h;dly1<=rec_clk;dly2<=dly1;
            inc_clk<=inc_request;
            if(inc_clk) transfer<=0;
            if(d_clk_enable_h) begin service_h<=sr | tr;timer_int_l<=~(irq && ie);end
            if(increment) begin
                iicr<=transfer || (iicr==16'hffff && vp) ? inir : iicr+1'b1;
                sc<=0;
            end
            if(overflow) begin
                if(sr || (vp && irq)) error<=1;
                if(vp) begin
                    irq<=1;
                    if(!tvp) begin tr<=1;vp<=0;end
                end else sr<=1;
            end
            if(d_clk_enable_h && wctrl==6'h0a) inir<=wbus_h[15:0];
            if(write_csr) begin
                if(wbus_h[31]) error<=0;
                tvp<=wbus_h[24];
                if(wbus_h[23]) irq<=0;
                ie<=wbus_h[22];sc<=wbus_h[21];transfer<=wbus_h[20];
                if(wbus_h[19]) sr<=0;
                if(wbus_h[18]) tr<=0;
                if(wbus_h[17]) vp<=1;
                if(wbus_h[20]) begin vp<=wbus_h[24];tr<=1;end
                run<=wbus_h[16];
            end
        end
    end
endmodule
