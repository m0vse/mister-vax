`timescale 1ns/1ps
// DC623 pp.124,127-128: independently factor the printed D equation;
// compare both phases and real asynchronous-clear consumers. Forces isolate
// the equation's internal inputs, not any stored result or expected data.
module mic_status_protocol_tb;
    reg clk=1, are=0, inhibit=0, reset_are=0, final_cycle=0, timed_out=0, init=0;
    wire valid_l;
    reg expected_d, previous_q=0, sampled_d;
    integer row;
    dc623_cmk cmk(.b_clk_l(clk),.mseq_init_l(~init),.m_clk_en_h(1'b0),
        .d_clk_en_h(1'b0),.bus_4_h(1'b0),.lbus_h(4'h5),.prefetch_l(1'b1),
        .status_valid_l(valid_l));
    dc626_adk adk(.b_clk_l(clk),.status_valid_l(valid_l),.lbus_h(4'h5),
        .bus_4_h(1'b0),.m_clk_en_h(1'b0),.phase_1_h(1'b1));
    dc627_cak cak(.b_clk_l(clk),.status_valid_l(valid_l),.bus_h(5'h5),
        .wctrl_h(6'b0),.d_clk_en_h(1'b0),.m_clk_en_h(1'b0));
    dc628_utr utr(.b_clk_l(clk),.status_valid_l(valid_l));
    dc624_prk prk(.b_clk_l(clk),.status_valid_l(valid_l),.mseq_init_l(1'b1));
    task check_receivers;
        input d;
        begin
            if(adk.status_val_h!==d || cak.status_val_h!==d || utr.status_val_h!==d)
                $fatal(1,"CMK handoff lost in real receiver row=%d d=%b ADK=%b CAK=%b UTR=%b",
                       row,d,adk.status_val_h,cak.status_val_h,utr.status_val_h);
        end
    endtask
    initial begin
        force cmk.add_reg_ena_h=are;
        force cmk.inhibit_busy_h=inhibit;
        force cmk.reset_add_ena_h=reset_are;
        force cmk.final_cyc_dec_h=final_cycle;
        force cmk.timeout_h=timed_out;
        for(row=0;row<64;row=row+1) begin
            clk=0; #2;
            {are,inhibit,reset_are,final_cycle,timed_out,init}=row; #2;
            // Printed factored equation, independent of the RTL expansion.
            expected_d=((inhibit | !are) & ((are & reset_are) | final_cycle | timed_out)) | init;
            if(cmk._sv_d_h!==expected_d || valid_l!==!(previous_q | expected_d))
                $fatal(1,"Low-phase status equation row=%d",row);
            sampled_d=expected_d; clk=1; #2;
            if(cmk.status_valid_h!==sampled_d || valid_l!==!sampled_d)
                $fatal(1,"Rising-edge status row=%d",row);
            check_receivers(sampled_d);
            // Opposite inputs during the high phase must not leak through.
            {are,inhibit,reset_are,final_cycle,timed_out,init}=63-row; #2;
            expected_d=((inhibit | !are) & ((are & reset_are) | final_cycle | timed_out)) | init;
            if(valid_l!==!sampled_d || cmk.status_valid_h!==sampled_d)
                $fatal(1,"High-phase input leaked into status row=%d",row);
            clk=0; #2;
            if(valid_l!==!(sampled_d | expected_d)) $fatal(1,"Falling-edge lookahead row=%d",row);
            clk=1; #2;
            if(valid_l!==!expected_d) $fatal(1,"Second handoff row=%d",row);
            check_receivers(expected_d);
            previous_q=expected_d;
        end
        // PRK's documented preset/delayed FF retires status later than ADK.
        clk=0;{are,inhibit,reset_are,final_cycle,timed_out,init}=0;#2;
        clk=1;#2;clk=0;#2;clk=1;#2;
        clk=0;final_cycle=1;#2;clk=1;#2;
        if(prk.status_val_h!==1) $fatal(1,"PRK did not accept completion");
        clk=0;final_cycle=0;#2;clk=1;#2;
        if(prk.status_val_h!==1 || adk.status_val_h!==0)
            $fatal(1,"PRK retirement must differ from ADK's asynchronous clear");
        clk=0;#2;clk=1;#2;
        if(prk.status_val_h!==0) $fatal(1,"PRK did not retire completion");
        $display("PASS CMK: 64 D rows, 128 handoffs, both phases, real ADK/CAK/UTR/PRK receivers");
        $finish;
    end
    initial begin #10000; $fatal(1,"status protocol timeout");end
endmodule
