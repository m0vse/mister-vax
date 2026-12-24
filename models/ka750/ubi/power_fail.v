// MP01024 UBI15 E127 and UBI14 E132/E30/E65; ACLO synchronizer,
// initialization latch and active-low synchronized power-fail pulse.
module ka750_power_fail(
    input host_clk, m_clk_l, reset, dc_low, mseq_init_l,
    input received_aclo_h, rtut_dinh_l,
    output reg sync_aclo_h=0,
    output spfi_l
);
    reg previous_aclo_h=0,init_time_l=0,previous_m=0;
    always @(posedge host_clk) begin
        previous_m<=m_clk_l;
        if(reset) sync_aclo_h<=0;
        else if(m_clk_l && !previous_m) sync_aclo_h<=received_aclo_h;
        if(reset || dc_low) previous_aclo_h<=0;
        else if(m_clk_l && !previous_m) previous_aclo_h<=sync_aclo_h;
        if(reset || !mseq_init_l) init_time_l<=0;
        else if(!rtut_dinh_l) init_time_l<=1;
    end
    assign spfi_l=~(sync_aclo_h && !previous_aclo_h && init_time_l);
endmodule
