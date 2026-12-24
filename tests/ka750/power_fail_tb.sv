`timescale 1ns/1ps
module power_fail_tb;
    reg clk=0,m=0,reset=1,dclo=0,init_l=0,aclo=0,rtut_l=1,rtut_request=0;
    wire sync_aclo,spfi_l;
    always #1 clk=~clk;
    reg spfi_seen=0;
    always @(negedge spfi_l) spfi_seen=1;
    ka750_power_fail dut(.host_clk(clk),.m_clk_l(m),.reset(reset),.dc_low(dclo),
        .mseq_init_l(init_l),.received_aclo_h(aclo),.rtut_dinh_l(rtut_l),
        .rtut_dinh_request_h(rtut_request),.sync_aclo_h(sync_aclo),.spfi_l(spfi_l));
    task tick;begin m=0;#4;m=1;#4;end endtask
    initial begin
        #4;reset=0;init_l=1;aclo=1;tick;
        if(!sync_aclo || !spfi_l) $fatal(1,"ACLO interrupt escaped initialization gate");
        aclo=0;tick;tick;
        rtut_l=0;#4;rtut_l=1;
        aclo=1;tick;
        if(!sync_aclo || spfi_l) $fatal(1,"Synchronized rising ACLO did not generate SPFI");
        tick;if(!spfi_l) $fatal(1,"SPFI remained asserted beyond one M clock");
        tick;if(!spfi_l) $fatal(1,"Holding ACLO retriggered SPFI");
        aclo=0;tick;tick;aclo=1;tick;
        if(spfi_l) $fatal(1,"Second ACLO transition did not generate SPFI");
        init_l=0;#4;
        if(!spfi_l) $fatal(1,"MSEQ INIT did not clear the ACLO gate");
        // RDM sets ACLO before RSBC. E17's setting gate and E132's
        // retirement of ACLO are coincident at the second M clock edge.
        init_l=1;aclo=0;tick;tick;spfi_seen=0;
        aclo=1;tick;rtut_request=1;tick;rtut_request=0;
        if(!spfi_seen) $fatal(1,"Coincident RSBC and ACLO edge was lost");
        $display("PASS: UBI ACLO synchronizer and gated SPFI interrupt");$finish;
    end
endmodule
