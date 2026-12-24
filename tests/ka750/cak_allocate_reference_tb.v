`timescale 1ns/1ps
module cak_allocate_reference_tb;
    reg clk=1,inv=0,ena=0,err=0;
    reg d_enable=0,status=0;
    reg [4:0] bus=5'h07;
    wire [1:0] rotation;
    integer v;
    dc627_cak dut(.b_clk_l(clk),.bus_h(bus),.m_clk_en_h(1'b0),.d_clk_en_h(d_enable),
        .wctrl_h(6'h00),.dbus_rot_h(rotation));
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

        // DC627 READ ROT holds the original byte address through unrelated
        // microorders between the read launch and its CMI completion.
        force dut.latched_ma_h=2'b01;
        force dut.status_val_h=status;
        bus=5'h10;d_enable=1;clk=0;#1;clk=1;#1;
        if(rotation!==2'b01) $fatal(1,"READ did not select byte rotation");
        bus=5'h07;d_enable=0;#1;
        d_enable=1;clk=0;#1;clk=1;#1;
        if(rotation!==2'b01) $fatal(1,"Non-READ order cleared in-flight rotation");
        status=1;#1;
        if(rotation!==2'b00) $fatal(1,"READ rotation did not reset at completion");
        $display("PASS CAK allocation and read rotation through completion");$finish;
    end
endmodule
