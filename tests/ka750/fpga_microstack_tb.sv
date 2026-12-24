`timescale 1ns/1ps
// DM85S68 output-store truth table, sampled on the FPGA fast clock.
module fpga_microstack_tb;
    reg fast=0,write_clock=0,nwe=1,nos=0,disable_output=0;
    reg [3:0] address=0,data=0;
    wire [3:0] q;
    always #5 fast=~fast;
    ram_85S68 dut(.fpga_clk(fast),.A(address),.D(data),.Q(q),
        .nOS(nos),.nWE(nwe),.OD(disable_output),.clk(write_clock));
    task settle;begin repeat(3) @(negedge fast);end endtask
    integer i;
    reg [3:0] expected;
    initial begin
        settle;
        if(q!==4'bxxxx) $fatal(1,"Microstack output fabricated power-up data");
        disable_output=1;#1;
        if(q!==15) $fatal(1,"Microstack OD did not release output");
        for(i=0;i<16;i=i+1) begin
            address=i;data=~(i^10);nwe=0;settle;
            write_clock=1;settle;
            // CS address can settle after the sampled start of M CLK H.
            data=i^10;settle;write_clock=0;settle;
        end
        nwe=1;disable_output=0;
        for(i=0;i<16;i=i+1) begin
            nos=1;address=i;expected=i^10;settle;
            if(q!==expected) $fatal(1,"Microstack read address=%d got=%h expected=%h",i,q,expected);
            nos=0;address=~i;settle;
            if(q!==expected) $fatal(1,"Microstack failed output-store hold");
            disable_output=1;#1;if(q!==15) $fatal(1,"Microstack OD failed while held");
            disable_output=0;#1;if(q!==expected) $fatal(1,"Microstack OD destroyed held data");
        end
        // Write enable alone is not a write-clock edge.
        address=0;data=0;nwe=0;settle;nwe=1;nos=1;settle;
        if(q!==10) $fatal(1,"Microstack wrote without a write-clock edge");
        $display("PASS: sampled DM85S68 all16 addresses, unknown startup, write edges, output-store hold and OD polarity");
        $finish;
    end
endmodule
