`timescale 1ns/1ps
module rdm_control_file_tb;
    reg clk=0,reset=1,write=0,mclk=1,sequential=0,strobe_inhibit=0,trace_enable=0;
    reg [13:0] trace_write_address=0;
    reg [15:0] address=0;
    reg [7:0] data=0;
    reg [13:0] cs=14'h1803;
    wire [79:0] word_value;
    wire [7:0] cf,host_cf;
    wire [5:0] pointer;
    always #5 clk=~clk;
    rdm_control_store dut(.host_clk(clk),.reset(reset),.write(write),.m_clk_l(mclk),.sequential_execution(sequential),
        .address(address),.write_data(data),.cs_address(cs),.trace_enable(trace_enable),.strobe_inhibit(strobe_inhibit),
        .trace_write_address(trace_write_address),
        .write_valid(),.physical_word(word_value),.control_file(cf),
        .read_pointer(pointer),.host_control_file(host_cf));
    task put(input [15:0] reg_address,input [7:0] value);
        begin
            @(negedge clk);address=reg_address;data=value;write=1;
            @(negedge clk);write=0;
        end
    endtask
    task microstep;
        begin
            @(negedge clk);mclk=0;repeat(2)@(negedge clk);
            mclk=1;repeat(2)@(negedge clk);
        end
    endtask
    integer i;
    initial begin
        repeat(2)@(negedge clk);reset=0;
        put(16'hf801,3);put(16'hf800,8'h67);
        for(i=0;i<10;i=i+1)put(16'hf800,i);
        put(16'hf800,8'h73);
        for(i=0;i<10;i=i+1)put(16'hf800,8'h80+i);
        // Original monitor reads F803 at the maintenance pointer, with
        // microcode still pointing to a different DCS word.
        put(16'hf801,4);put(16'hf801,4);
        if(host_cf!==8'h73 || cf!==8'h67 || pointer!==4)
            $fatal(1,"CF readback must use maintenance address");
        put(16'hf800,host_cf | 8'h04);
        cs=14'h1804;#1;
        if(cf!==8'h77 || word_value!==80'h89888786858483828180)
            $fatal(1,"Read-modify-write damaged DCS word");
        put(16'hf801,3);
        if(host_cf!==8'h67 || cf!==8'h77)
            $fatal(1,"Readback of another word changed executing CF");
        put(16'hf802,8'h62);put(16'hf802,8'h60);
        if(host_cf!==8'hff)$fatal(1,"Clearing the CF latch did not change F803");
        put(16'hf801,3);
        if(host_cf!==8'h67)$fatal(1,"Clearing the CF latch damaged the stored byte");
        strobe_inhibit=1;put(16'hf801,4);
        if(host_cf!==8'h67 || pointer!==4)$fatal(1,"STBINH did not hold the CF latch");
        strobe_inhibit=0;put(16'hf801,3);
        // The RDM DCS counter advances regardless of the low CPU address
        // produced by a microbranch, while the high address selects DCS.
        sequential=1;cs=14'h1802;#1;
        if(cf!==8'h67 || pointer!==3)$fatal(1,"DCS start pointer ignored");
        cs=14'h1aaa;microstep;
        if(cf!==8'h77 || pointer!==4 || word_value!==80'h89888786858483828180)
            $fatal(1,"DCS address followed CPU microbranch instead of incrementing");
        @(negedge clk);mclk=0;repeat(2)@(negedge clk);
        address=16'hf81d;write=1;mclk=1;repeat(2)@(negedge clk);write=0;
        if(pointer!==5)$fatal(1,"Unrelated RDM write suppressed DCS increment");
        put(16'hf801,5);put(16'hf800,8'h75);
        microstep;if(pointer!==0)$fatal(1,"Control-file DCS address clear ignored");
        cs=14'h0028;microstep;if(pointer!==0)$fatal(1,"DCS advanced outside DCS region");
        cs=14'h2000;microstep;if(pointer!==0 || cf!==8'hff) $fatal(1,"DCS drove absent PCS range");
        trace_enable=1;trace_write_address=14'h1234;put(16'hf801,4);
        microstep;if(pointer!==5 || cf!==8'hff)$fatal(1,"Trace write did not advance the DCS address");
        trace_enable=0;cs=14'h1800;put(16'hf801,4);
        if(host_cf!==8'h34 || word_value!==80'h89888786858483828112)
            $fatal(1,"Trace write did not replace exactly the two address bytes");
        $display("PASS: DCS host control-file readback and read-modify-write");
        $finish;
    end
endmodule
