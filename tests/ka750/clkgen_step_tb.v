`timescale 1ns/1ps
// Individual clock-generator/SAC regression. No RDM, DPM datapath or ROM.
module clkgen_step_tb;
    reg osc=0;
    always #5 osc=~osc;
    reg init_l=0;
    reg [1:0] control=3;
    wire bclk_l,mclk_l;
    integer b=0,m=0,before_b,before_m,pair_m,i;
    always @(negedge bclk_l) b=b+1;
    always @(negedge mclk_l) m=m+1;
    clkgen dut(
        .mseq_init_l(init_l), .sac_reset_h(1'b0), .cpu_osc_in_h(osc),
        .mic_mem_stall_h(1'b0), .double_enable_h(1'b0), .clkx_h(1'b0),
        .fpa_wait_l(1'b1), .fpa_stall_l(1'b1), .but_cc_a_h(1'b0),
        .but_h(3'b0), .psl_cm_h(1'b0), .gen_dest_inh_l(1'b1), .ld_osr_l(1'b1),
        .mic_utrap_l(1'b1), .cs_par_err_h(1'b0), .psl_tp_h(1'b0),
        .arith_trap_l(1'b1), .fpa_trap_l(1'b1), .tmr_svc_h(1'b0),
        .int_pend_l(1'b1), .con_halt_l(1'b1), .clk_ctrl_h(control),
        .addr_inh_l(1'b0), .b_clk_l(bclk_l), .m_clk_l(mclk_l));
    task check_halted;
        begin
            before_b=b;before_m=m;#1000;
            if(b!=before_b || m!=before_m || bclk_l!==1 || mclk_l!==1)
                $fatal(1,"clock did not remain halted");
        end
    endtask
    initial begin
        #1000;init_l=1;#1000;control=0;#1000;check_halted;
        pair_m=m;
        for(i=0;i<8;i=i+1) begin
            // Vary request alignment against the oscillator/base clock.
            #(i+1);before_b=b;before_m=m;control=1;#2000;
            if(b-before_b!=1) $fatal(1,"single tick must produce exactly one B CLOCK pulse");
            if(m-before_m<0 || m-before_m>1) $fatal(1,"single tick M CLOCK count");
            control=0;#1000;check_halted;
            if(i%2==1) begin
                if(m-pair_m!=1) $fatal(1,"two ticks must produce one M CLOCK pulse");
                pair_m=m;
            end
        end
        for(i=0;i<4;i=i+1) begin
            #(i+1);before_b=b;before_m=m;control=2;#2000;
            if(b-before_b!=2 || m-before_m!=1)
                $fatal(1,"single step must produce two B CLOCK pulses and one M CLOCK pulse");
            control=0;#1000;check_halted;
        end
        $display("PASS: clock-generator/SAC module, eight ticks, four steps, halted hold");
        $finish;
    end
    initial begin #100000;$fatal(1,"clock-generator module timeout");end
endmodule
