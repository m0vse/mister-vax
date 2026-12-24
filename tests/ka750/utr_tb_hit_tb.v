`timescale 1ns/1ps
// DC628 p.383: the two functional hit latches use different parity-disable
// qualification so a physical access appears as exactly one hit.
module utr_tb_hit_tb;
    reg [1:0] hit=0;
    reg parity_enable=0;
    reg [1:0] expected;
    dc628_utr dut(.tb_hit_h(hit),.tb_parity_ena_h(parity_enable));
    initial begin
        force dut.func_latch_ena_h=1'b1;
        for(integer i=0;i<8;i=i+1) begin
            {parity_enable,hit}=i;#2;
            expected=parity_enable ? hit : 2'b10;
            if(dut.hit_h!==expected)
                $fatal(1,"UTR HIT parity=%b pins=%b got=%b expected=%b",parity_enable,hit,dut.hit_h,expected);
        end
        force dut.func_latch_ena_h=1'b0;
        hit=0;parity_enable=0;#2;
        if(dut.hit_h!==2'b11) $fatal(1,"Closed HIT latch did not retain both bits");
        $display("PASS: UTR independent HIT latch equations and retention");$finish;
    end
endmodule
