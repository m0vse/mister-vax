`timescale 1ns/1ps
// DC621 p.254 Table2: microtrap=20, service=10, interrupt=30 (hex).
module msq_service_vector_tb;
    reg vector=0,service_l=1,init_l=1,inh_l=1;
    wire [5:0] addr_l;
    dc621_msq dut(.bclk_l(1'b0),.mclk_l(1'b0),.next_h(6'h3f),.ustk_h(6'b0),
        .jsr_h(1'b0),.micro_addr_inh_l(inh_l),.but_cc_a_h(1'b1),.but_h(3'b0),
        .do_service_l(service_l),.uvector_h(vector),.irdctr_h(2'b0),.lit_h(2'b0),
        .init_l(init_l),.rom_os_inh_h(1'b0),.cs_addr_l(addr_l));
    task check;
        input [5:0] expected;
        begin #3;if(~addr_l!==expected) $fatal(1,"MSQ vector %h expected %h",~addr_l,expected);end
    endtask
    initial begin
        check(6'h3f);
        vector=1;check(6'h20);
        vector=0;service_l=0;check(6'h10);
        vector=1;check(6'h30);
        init_l=0;check(0);
        init_l=1;inh_l=0;check(0);
        $display("PASS: MSQ service vector bases and initialize/external priority");$finish;
    end
endmodule
