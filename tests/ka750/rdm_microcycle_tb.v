`timescale 1ns/1ps
// Independent control-file adapter checks, without DPM or expected tape data.
module rdm_microcycle_tb;
    reg reset=0, enabled=1, capture=1, mclk=1;
    reg [15:0] address=16'hf830;
    reg [13:0] cs=14'h1800;
    reg [7:0] cf=8'h77,control=0;
    reg [31:0] wbus=32'h11223344;
    wire drive_wbus;
    wire stop_clock,trace_enable,read_valid;
    wire [7:0] data;
    wire [31:0] holding;
    wire [5:0] pointer;
    rdm_microcycle_control dut(1'b0,reset,enabled,capture,1'b0,address,8'b0,
        mclk,cs,cf,control,wbus,stop_clock,trace_enable,data,read_valid,holding,pointer,drive_wbus);
    initial begin
        reset=1;#5;reset=0;#5;
        if(holding!==0 || stop_clock!==0) $fatal(1,"reset state");
        cf=8'h67;#5;
        if(holding!==0 || stop_clock!==0) $fatal(1,"raw CF must not capture WB");
        mclk=0;#5;mclk=1;#5; // latch CF and address
        if(pointer!==1 || holding!==0) $fatal(1,"CF load ordering");
        mclk=0;#5; // execute the latched HRWBUS order
        if(holding!==32'h11223344 || data!==8'h44) $fatal(1,"WBUS capture/byte order");
        wbus=32'h89abcdef;#5;
        if(holding!==32'h11223344) $fatal(1,"WH must hold between capture edges");
        address=16'hf833;#5;if(data!==8'h11) $fatal(1,"WH high byte");
        cf=8'h73;#5;if(stop_clock!==0) $fatal(1,"unlatched STOP asserted");
        mclk=1;#5;if(stop_clock!==1) $fatal(1,"latched STOP missing");
        control=2;#5;if(stop_clock!==0 || holding!==32'h11223344) $fatal(1,"CLEAR CF must preserve WH");
        control=0;mclk=0;#5;
        if(holding!==32'h11223344) $fatal(1,"cleared CF captured WBUS");
        cf=8'h57;mclk=1;#5;
        if(drive_wbus!==1) $fatal(1,"latched WBUSDR missing");
        cf=8'h77;#5;
        if(drive_wbus!==1) $fatal(1,"raw CF changed latched WD enable");
        mclk=0;#5;mclk=1;#5;
        if(drive_wbus!==0) $fatal(1,"WD enable did not release");
        cf=8'h57;mclk=0;#5;mclk=1;#5;control=2;#5;
        if(drive_wbus!==0) $fatal(1,"CLEAR CF must release WD");
        $display("PASS: CF latch/STOP, M CLOCK capture, WH hold and byte order");$finish;
    end
    initial begin #1000;$fatal(1,"CF adapter timeout");end
endmodule
