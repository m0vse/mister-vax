`timescale 1ns/1ps
// EK-GA750-RM-001 p.383. A clean entry and a tag miss can coincide.
module utr_tb_miss_tb;
    reg enabled, write, modified, parity;
    reg [1:0] hits;
    reg expected;
    dc628_utr dut(.latched_bus_3_h(write),.m_bit_h(modified),.tb_parity_ena_h(parity));
    initial begin
        force dut.bus_utrap_ena_h=enabled;
        force dut.hit_h=hits;
        for(integer n=0;n<64;n=n+1) begin
            {enabled,write,modified,parity,hits}=n[5:0];
            #3;
            expected=enabled && (hits==0 || (write && !modified && parity));
            if(dut.tb_miss_h!==expected)
                $fatal(1,"DC628 TB MISS enable=%b write=%b M=%b parity=%b hits=%b got=%b expected=%b",
                       enabled,write,modified,parity,hits,dut.tb_miss_h,expected);
        end
        $display("PASS DC628 TB MISS for all 64 combinations");
        $finish;
    end
endmodule
