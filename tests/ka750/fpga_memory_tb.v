`timescale 1ns/1ps
// Fast-clock SRAM contract: storage is not seeded; reads update on the clock;
// chip-select/OE polarity remains the physical part's truth table.
module fpga_memory_tb;
    reg clk=0,nwe=1,ncs=0,cs=1,noe=0;
    reg [2:0] selects=0;
    reg [9:0] address=0;
    reg [3:0] data=0;
    wire q25,nq21;
    wire [3:0] q22,nq16;
    integer i;
    reg [3:0] expected;
    ram_93425 r25(.fpga_clk(clk),.A(address),.D(data[0]),.Q(q25),.nCS(ncs),.nWE(nwe));
    ram_93422 r22(.fpga_clk(clk),.A(address[7:0]),.D(data),.Q(q22),.nOE(noe),.nCS(ncs),.CS(cs),.nWE(nwe));
    ram_93421 r21(.fpga_clk(clk),.A(address[7:0]),.D(data[0]),.nQ(nq21),.nCS(selects),.nWE(nwe));
    ram_16x4 r16(.fpga_clk(clk),.A(address[3:0]),.D(data),.nQ(nq16),.nCS(ncs),.nWE(nwe));
    task tick;begin #2;clk=1;#2;clk=0;#2;end endtask
    initial begin
        tick;
        if((^{q25,q22,nq21,nq16})!==1'bx) $fatal(1,"FPGA SRAM power-up data was fabricated");
        // Fill every address. Low address bits identify the expected word,
        // consistently across all four depths and inversion conventions.
        nwe=0;
        for(i=0;i<1024;i=i+1) begin address=i;data=i^4'ha;tick;end
        nwe=1;
        for(i=0;i<1024;i=i+1) begin
            address=i;expected=i^4'ha;tick;
            if(q25!==expected[0] || nq21!==~expected[0] || q22!==expected || nq16!==~expected)
                $fatal(1,"FPGA SRAM address=%h value/inversion mismatch",address);
        end
        // A write input change between fast-clock edges cannot store data.
        address=5;tick;data=4'h1;nwe=0;#1;nwe=1;tick;
        if(q22!==4'hf) $fatal(1,"FPGA SRAM wrote without a fast-clock edge");
        // OE controls output independently of the write port.
        nwe=0;noe=1;tick;nwe=1;noe=0;tick;
        if(q22!==4'h1) $fatal(1,"FPGA SRAM OE incorrectly blocked write");
        // Deselected memories neither drive nor accept a write.
        ncs=1;cs=0;selects=1;nwe=0;data=4'h2;tick;nwe=1;
        if(q25!==1 || nq21!==1 || q22!==4'hf || nq16!==4'hf) $fatal(1,"FPGA SRAM output disable");
        ncs=0;cs=1;selects=0;tick;
        if(q22!==4'h1) $fatal(1,"FPGA SRAM deselected write changed storage");
        $display("PASS: clocked FPGA SRAM all addresses, unknown power-up, edge write, polarity, select and OE");
        $finish;
    end
    initial begin #20000;$fatal(1,"FPGA SRAM test timeout");end
endmodule
