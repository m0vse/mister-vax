`timescale 1ns/1ps
// DC617 pp.293–295, SAC Tables 5/6 and ENABLE UVECT truth table.
module sac_service_vector_tb;
    reg phase=1,init_l=1,but_service=1,parity=0,inhibit_l=1,utrap=0;
    reg [5:0] requests=0;
    wire [2:0] address_l;
    wire service_l,vector;
    integer row;
    reg [2:0] expected;
    dc617_sac dut(.mclk_h(1'b0),.mseq_init_l(init_l),.addr_inh_l(inhibit_l),
        .cs_par_err_h(parity),.arith_trap_l(!requests[5]),.fpa_trap_l(!requests[4]),
        .tmr_svc_h(requests[3]),.con_halt_l(!requests[2]),.int_pend_l(!requests[1]),
        .psl_tp_h(requests[0]),.cs_addr_l(address_l),.do_service_l(service_l),.uvector_h(vector));
    initial begin
        force dut.phase_ff_h=phase;
        force dut.but_svc_ff_h=but_service;
        force dut.utrap_ff_h=utrap;
        for(row=0;row<64;row=row+1)begin
            requests=row;#2;
            if(requests[5])expected=1;
            else if(requests[4])expected=2;
            else if(requests[3])expected=4;
            else if(requests[2])expected=6;
            else if(requests[1])expected=0;
            else if(requests[0])expected=5;
            else expected=0;
            if(address_l!==~expected || service_l!==(requests==0) ||
               vector!==(requests[1] && !(|requests[5:2])))
                $fatal(1,"SAC service priority %h CS=%h SERVICE=%b UVECT=%b",requests,~address_l,service_l,vector);
        end
        requests=1;inhibit_l=0;#2;
        if(address_l!==3'b111)$fatal(1,"SAC address inhibit did not release outputs");
        inhibit_l=1;parity=1;#2;
        if(address_l!==3'b111 || service_l!==1)$fatal(1,"SAC CS parity inhibit");
        parity=0;but_service=0;#2;
        if(address_l!==3'b111 || service_l!==1)$fatal(1,"SAC service latch gate");
        utrap=1;#2;if(vector!==1)$fatal(1,"SAC microtrap vector enable");
        phase=0;#2;if(vector!==0)$fatal(1,"SAC vector phase gate");
        $display("PASS: all 64 SAC service requests, address output polarity and micro-vector enable");$finish;
    end
endmodule
