`timescale 1ns/1ps
// DC628 p.381: the high-bit driver enable is UTRAP OR PTE CHECK/PROBE.
module utr_enable_tb;
    reg trap=0,probe=0,service_l=1;
    reg bus_trap_enabled=0,probe_encode=0;
    reg [2:0] encoded_trap=0;
    reg [22:1] priorities=0;
    reg held=0;
    wire [3:0] out;
    reg [3:0] expected;
    dc628_utr dut(.do_srvc_l(service_l),.pte_check_or_probe_h(probe),
        .enc_utrap_l(probe_encode ? 3'b110 : ~encoded_trap),
        .acv_bus_fault_h(|encoded_trap),.acv_always_fault_h(&encoded_trap[2:1]),
        .micro_vector_out_h(out));
    initial begin
        force dut.utrap_h=trap;
        force dut.mvec_d_h=2'b10;
        force dut.uvector_h=4'b1000;
        for(integer i=0;i<8;i=i+1) begin
            {trap,probe,service_l}=i;#3;
            expected[3]=1'b1;
            expected[2]=((trap || probe) && service_l) ? 1'b0 : 1'b1;
            expected[1:0]=(trap && service_l) ? 2'b00 : 2'b11;
            if(out!==expected) $fatal(1,"UTR vector enable %b%b%b got=%b expected=%b",trap,probe,service_l,out,expected);
        end
        $display("PASS: UTR high-vector enable in microtrap, probe and service combinations");
        force dut.bus_utrap_ena_h=bus_trap_enabled;
        for(integer i=0;i<16;i=i+1) begin
            {bus_trap_enabled,encoded_trap}=i[3:0];#3;
            if(dut.enc_utrap_h!==((encoded_trap>=6) || (bus_trap_enabled && encoded_trap!=0)))
                $fatal(1,"UTR encoded trap code=%h enable=%b",encoded_trap,bus_trap_enabled);
        end
        encoded_trap=0;bus_trap_enabled=1;probe_encode=1;#3;
        if(dut.enc_utrap_h!==0) $fatal(1,"Probe-only ENC0 generated a trap");
        $display("PASS: UTR encoded trap gate for all codes and bus enables");
        // Retiring the request must preserve the class of the selected
        // vector until B releases the latched trap. Test both directions.
        service_l=1;
        trap=1;
        force dut.utrap_pend_h=1;
        force dut.latched_utrap_h=held;
        force dut.utrap_pri_enc_h=priorities;
        for(integer n=1;n<=22;n=n+1) begin
            held=0; priorities=22'b1<<(n-1); #3;
            if(dut.gen_dest_inh_l!==(n>18)) $fatal(1,"live priority %d",n);
            held=1; #3;
            priorities=0; #3;
            if(dut.gen_dest_inh_l!==(n>18)) $fatal(1,"held priority %d",n);
        end
        $display("PASS UTR destination inhibit across microtrap handoff");$finish;
    end
endmodule
