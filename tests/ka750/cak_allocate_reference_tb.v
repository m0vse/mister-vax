`timescale 1ns/1ps
module cak_allocate_reference_tb;
    reg clk=1,inv=0,ena=0,err=0;
    integer v;
    dc627_cak dut(.b_clk_l(clk),.bus_h(5'h07),.m_clk_en_h(1'b0),.d_clk_en_h(1'b0));
    initial begin
        force dut.inval_check_h=inv; force dut.ena_allocate_h=ena;
        force dut.ena_cache_err_h=err; force dut.read_h=0;
        for(v=0;v<4;v=v+1) begin
            {inv,ena}=v; #1;
            if(dut._wa_k_h!==(!inv || !ena)) $fatal(1,"CAK write allocation K row=%d",v);
        end
        inv=0;ena=1;err=1; #1;clk=0;#1;clk=1;#1;
        if(dut.write_allocate_h!==1) $fatal(1,"Write allocation did not set");
        err=0;clk=0;#1;clk=1;#1;
        if(dut.write_allocate_h!==0) $fatal(1,"Write allocation kept cache in write mode");
        $display("PASS CAK allocation reset and completion");$finish;
    end
endmodule
