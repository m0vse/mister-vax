`timescale 1ns/1ps
module mic_decode_reference_tb;
    integer source,bus;
    reg expected;
    ka750_mic dut(.sac_reset_h(1'b0),.b_clk_l(1'b1),.dpm_mcs_tmp_l(1'b1),
        .dpm_phase1_h(1'b1),.dpm_m_clk_en_h(1'b0),.dpm_d_clk_en_h(1'b0),
        .dpm_mseq_init_l(1'b0),.ubi_rtut_dinh_l(1'b1));
    initial begin
        for(source=0;source<32;source=source+1) for(bus=0;bus<32;bus=bus+1) begin
            force dut.latched_msrc_h=source;
            force dut.latched_msrc_l=~source;
            force dut.latched_bus_h=bus;
            #1;
            // MIC04 E62 inputs: MSRC MI L, MSRC3, MSRC0, BUS3, BUS1.
            expected=(source==5'h12) && !(bus & 5'h0a);
            if(dut.smdr_dec_h!==expected)
                $fatal(1,"SMDR MSRC=%h BUS=%h got=%b",source,bus,dut.smdr_dec_h);
        end
        $display("PASS MIC04 SMDR decode: 1024 combinations"); $finish;
    end
endmodule
