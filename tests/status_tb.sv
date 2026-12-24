`timescale 1ns/1ps
module status_tb;
    reg clk=0, reset=1, commit=0;
    reg [5:0] op;
    reg [31:0] data;
    wire [31:0] value, mask;
    wire [4:0] ipl, software_level;
    wire [2:0] ast_level;
    wire is;
    wire [1:0] mode, prior_mode, rei;
    ka750_status regs(clk,reset,commit,op,data,value,mask,ipl,software_level,
                      ast_level,is,mode,prior_mode,rei);
    task automatic cycle(input [5:0] operation,input [31:0] word,input strobe);
        begin
            op=operation; data=word; commit=strobe;
            #2;clk=1;#2;clk=0;#2;
        end
    endtask
    task automatic check_return(input [31:0] saved,input [1:0] expected);
        begin
            cycle('h37,saved,0);
            if(rei!==expected) $fatal(1,"REI %h gave %b expected %b",saved,rei,expected);
        end
    endtask
    initial begin
        cycle(0,'1,1);
        if({is,mode,prior_mode,ipl,software_level,ast_level}!==0) $fatal(1,"cold reset");
        reset=0;
        // CMT098 INIT.MIC pp.147-148, issue the programmed writes in order.
        cycle('h00,32'h041f0000,1);
        cycle('h3c,0,1);
        cycle('h38,32'h04000000,1);
        cycle('h24,0,1);
        cycle('h00,0,0);
        cycle('h04,0,0);
        if(value!==32'h041f0000 || mask!==32'h07df0000) $fatal(1,"INIT PSL %h",value);
        cycle('h3a,0,0);
        if(value!==32'h04000000 || mask!==32'h07000000) $fatal(1,"INIT ASTLVL");
        check_return(0,0);
        check_return('h04000000,2);
        check_return('h041f0000,0);
        check_return('h07df0000,2);
        check_return('h03c00000,0);
        check_return('h03c10000,2);
        check_return('h03000000,2);
        cycle('h38,32'h03000000,1);
        check_return('h03c00000,1);
        check_return('h02800000,0);
        cycle(0,32'h00080000,1);
        check_return('h00090000,2);
        check_return('h04080000,2);
        cycle('h35,32'h02000000,1);
        check_return('h01400000,2);
        cycle('h35,32'h01000000,1);
        if({mode,prior_mode}!==4'b0110) $fatal(1,"mode transfer");
        cycle('h31,32'h00c00000,1);
        cycle('h3c,32'h00070000,1);
        cycle('h3d,32'h00030000,1);
        if(prior_mode!==3 || software_level!==7 || ipl!==3 || mask!==0)
            $fatal(1,"independent fields");
        $display("PASS DC630 register slice, INIT writes, gated clock and REI checks");
        $finish;
    end
endmodule
