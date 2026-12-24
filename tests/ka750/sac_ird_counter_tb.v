`timescale 1ns/1ps
// DC617 Table7 (printed p.298), including direct clear (p.296).
module sac_ird_counter_tb;
    reg mclk_l=0,init_l=1,service_l=1,trap=0;
    reg ld_osr_l=1,cm=0,cca=0;
    reg dest_inh_l=1;
    reg [2:0] but=0;
    wire [2:0] out;
    wire fetch;
    integer i,step,expected;
    dc617_sac dut(.mclk_h(~mclk_l),.mseq_init_l(init_l),
        .ld_osr_l(ld_osr_l),.psl_cm_h(cm),.but_cc_a_h(cca),.but_h(but),.ird_ctr_h(out),
        .gen_dest_inh_l(dest_inh_l),.ifetch_h(fetch));
    task tick;begin #2;mclk_l=1;#2;mclk_l=0;#2;end endtask
    task clear;begin init_l=0;#2;init_l=1;#2;end endtask
    initial begin
        force dut.do_service_l=service_l;
        force dut.utrap_ff_h=trap;
        for(i=0;i<256;i=i+1) begin
            // Start at zero, then exercise repeated transitions for all table
            // inputs; count>=2 must inhibit compatibility-mode IRDX increments.
            cca=0;but=0;clear;
            {service_l,trap,ld_osr_l,cm,cca,but}=i;
            expected=0;
            for(step=0;step<10;step=step+1) begin
                #1;
                if(service_l && !trap && cca && (but==4 || but==5)) begin
                    if(out!==7) $fatal(1,"SAC IRD1 output override");
                end else if(out!==expected[2:0]) $fatal(1,"SAC counter before edge case=%h",i);
                if(service_l && !trap) begin
                    if(cca && (but==4 || but==5)) expected=0;
                    else if((!ld_osr_l && (!cca || but<=3 || but==6)) ||
                            (ld_osr_l && cm && cca && but==1 && expected<=1))
                        expected=(expected+1)%8;
                end
                tick;
                if(!(service_l && !trap && cca && (but==4 || but==5)) && out!==expected[2:0])
                    $fatal(1,"SAC counter after edge case=%h step=%0d got=%h expected=%h",i,step,out,expected);
            end
        end
        cca=0;clear;if(out!==0) $fatal(1,"SAC direct initialization clear");
        for(i=0;i<32;i=i+1) begin
            {cca,but,dest_inh_l}=i;#1;
            if(fetch!==(cca && (but==4 || but==5) && dest_inh_l))
                $fatal(1,"SAC instruction-fetch qualification case=%h",i);
        end
        $display("PASS: SAC IRD counter, 256 control combinations, 2560 transitions, direct clear and IRD1 override");
        $finish;
    end
    initial begin #30000; $fatal(1,"SAC IRD counter timeout");end
endmodule
