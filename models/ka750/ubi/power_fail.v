// MP01024 UBI15 E127 and UBI14 E132/E30/E65; ACLO synchronizer,
// initialization latch and active-low synchronized power-fail pulse.
module ka750_power_fail(
    input host_clk, m_clk_l, reset, dc_low, mseq_init_l,
    input received_aclo_h, rtut_dinh_l, rtut_dinh_request_h,
    output reg sync_aclo_h=0,
    output spfi_l
);
    reg previous_aclo_h=0,init_time_l=0,previous_m=0,coincident_spfi_h=0;
    always @(posedge host_clk) begin
        previous_m<=m_clk_l;
        // UBI03 E17 and UBI14 E132 update on the same M edge. In the
        // original asynchronous E30/E65 path, enabling INIT TIME as Q3
        // retires the ACLO edge generates the SPFI pulse that INT latches.
        // Preserve that coincident transition on the sampled FPGA clock.
        coincident_spfi_h<=!reset && !dc_low && mseq_init_l &&
            m_clk_l && !previous_m && sync_aclo_h && !previous_aclo_h && rtut_dinh_request_h;
        if(reset) sync_aclo_h<=0;
        else if(m_clk_l && !previous_m) sync_aclo_h<=received_aclo_h;
        if(reset || dc_low) previous_aclo_h<=0;
        else if(m_clk_l && !previous_m) previous_aclo_h<=sync_aclo_h;
        if(reset || !mseq_init_l) init_time_l<=0;
        else if(!rtut_dinh_l) init_time_l<=1;
    end
    assign spfi_l=~((sync_aclo_h && !previous_aclo_h && init_time_l) || coincident_spfi_h);
endmodule
