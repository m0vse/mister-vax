`timescale 1ns/1ps
// Independent control-file adapter checks, without DPM or expected tape data.
module rdm_microcycle_tb;
    reg host_clk=0,write=0;
    reg [7:0] write_data=0;
    always #2 host_clk=~host_clk;
    reg reset=0, enabled=1, capture=1, mclk=1;
    reg [15:0] address=16'hf830;
    reg [13:0] cs=14'h1800;
    reg [7:0] cf=8'h77,control=0;
    reg [31:0] wbus=32'h11223344;
    wire drive_wbus,vbus_load,chi_capture;
    wire stop_clock,trace_enable,read_valid;
    wire [7:0] data;
    wire [31:0] holding;
    wire [5:0] pointer;
    rdm_microcycle_control dut(host_clk,reset,enabled,capture,write,address,write_data,
        mclk,cs,cf,control,wbus,stop_clock,trace_enable,data,read_valid,holding,pointer,drive_wbus,vbus_load,chi_capture,1'b0);
    task maintenance(input [7:0] value);
        begin
            @(negedge host_clk);address=16'hf81d;write_data=value;write=1;
            @(negedge host_clk);write=0;address=16'hf830;#1;
        end
    endtask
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
        wbus=32'h89abcdef;maintenance(8'h15);maintenance(8'h1d);
        if(holding!==32'h89abcdef || data!==8'hef) $fatal(1,"manual capture did not update shared WH");
        wbus=32'h76543210;maintenance(8'h1d);
        if(holding!==32'h89abcdef) $fatal(1,"held manual strobe recaptured WH");
        maintenance(8'h15);maintenance(8'h1d);maintenance(8'h05);
        if(holding!==32'h76543210) $fatal(1,"manual recapture/retention");
        address=16'hf833;#1;if(data!==8'h76) $fatal(1,"manual WH high byte");
        control=0;cf=8'h67;mclk=0;#5;mclk=1;#5;
        wbus=32'hfedcba98;mclk=0;#5;
        if(holding!==32'hfedcba98) $fatal(1,"CF capture did not replace manual WH");
        reset=1;#5;if(holding!==0) $fatal(1,"shared WH reset");
        reset=0;cf=8'h76;mclk=0;#5;mclk=1;#5;
        if(!vbus_load)$fatal(1,"CF bit zero did not assert VBUS load");
        cf=8'h77;#5;if(!vbus_load)$fatal(1,"Unlatched CF released VBUS load");
        mclk=0;#5;mclk=1;#5;
        if(vbus_load)$fatal(1,"CF VBUS load did not release");
        control=8'ha8;cf=8'h53;mclk=0;#5;mclk=1;#5;
        if(stop_clock || !drive_wbus)$fatal(1,"Forced fetch must suppress STOP while retaining the WD driver");
        control=0;#5;
        if(stop_clock)$fatal(1,"Releasing address inhibit activated an earlier STOP");
        mclk=0;#5;mclk=1;#5;
        if(!stop_clock)$fatal(1,"Executing the same CF must stop the clock");
        control=8'h9a;#5;
        control=8'h98;mclk=0;#5;mclk=1;#5;
        if(!stop_clock)$fatal(1,"Forced RUN must still latch STOP");
        control=2;#5;control=0;
        cf=8'h77;#5;if(trace_enable)$fatal(1,"Unlatched CF enabled trace");
        mclk=0;#5;mclk=1;#5;
        if(!trace_enable)$fatal(1,"Latched ENTRACE must be active for the next M clock");
        cf=8'h7b;#5;if(!trace_enable)$fatal(1,"Next CF disabled trace before the capture edge");
        cf=8'h37;mclk=0;#5;
        if(chi_capture)$fatal(1,"Unlatched CF strobed CHI");
        mclk=1;#5;
        if(chi_capture)$fatal(1,"CHI sampled before the low phase of M clock");
        mclk=0;#5;
        if(!chi_capture)$fatal(1,"Latched STROBE CHI did not sample the bus");
        $display("PASS: CF latch/STOP, shared manual/M CLOCK WH capture, hold and byte order");$finish;
    end
    initial begin #1000;$fatal(1,"CF adapter timeout");end
endmodule
