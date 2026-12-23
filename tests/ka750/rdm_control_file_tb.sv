`timescale 1ns/1ps
module rdm_control_file_tb;
    reg clk=0,reset=1,write=0;
    reg [15:0] address=0;
    reg [7:0] data=0;
    reg [13:0] cs=14'h1803;
    wire [79:0] word_value;
    wire [7:0] cf,host_cf;
    wire [5:0] pointer;
    always #5 clk=~clk;
    rdm_control_store dut(.host_clk(clk),.reset(reset),.write(write),
        .address(address),.write_data(data),.cs_address(cs),.trace_enable(1'b0),
        .write_valid(),.physical_word(word_value),.control_file(cf),
        .read_pointer(pointer),.host_control_file(host_cf));
    task put(input [15:0] reg_address,input [7:0] value);
        begin
            @(negedge clk);address=reg_address;data=value;write=1;
            @(negedge clk);write=0;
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
        $display("PASS: DCS host control-file readback and read-modify-write");
        $finish;
    end
endmodule
