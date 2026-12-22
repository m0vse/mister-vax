`timescale 1ns/1ps
module tlb_reference_tb;
    reg [23:0] drive=24'hffffff;
    wire [23:0] outpad;
    wire [23:0] pad=drive & outpad;
    reg [31:0] mad=0;
    reg clk=1, pcheck=0, outena=1, forcepe=1;
    reg [1:0] wr=0, hit=0;
    wire perr,valid,val,mb;
    wire [3:0] ac;
    wire [1:0] tagerr,hits;
    integer grp,i;
    reg [23:0] pattern;
    tlb dut(pad,mad,clk,wr,pcheck,outena,forcepe,hit,perr,tagerr,outpad,val,valid,ac,hits,mb);
    initial begin
        // MIC14..17: independent groups, address halves, AC3..0 and M.
        for(grp=0;grp<2;grp=grp+1) for(i=0;i<256;i=i+1) begin
            mad={i[7],15'h1572,i[6:0],9'b0};
            pattern={15'h1234 ^ {7'b0,i[7:0]},1'b1,i[3:0],i[4],3'b0};
            drive=pattern; pcheck=0; outena=1; hit=0; wr=1<<grp; #2;
            clk=0; #2; clk=1; #2; wr=0; #2;
            hit=1<<grp; pcheck=1; outena=0; drive=24'hffffff; #2;
            if(outpad[23:9]!==pattern[23:9] || ac!==pattern[7:4] || mb!==pattern[3] || valid!==1'b1)
                $fatal(1,"TB group=%d index=%d data=%h AC=%h M=%b",grp,i,outpad,ac,mb);
            if(perr!==0 || tagerr[grp]!==0 || hits[grp]!==1)
                $fatal(1,"TB parity/tag group=%d index=%d perr=%b tag=%b hit=%b",grp,i,perr,tagerr,hits);
        end
        outena=1; #2; if(outpad!==24'hffffff) $fatal(1,"TB did not release PAD");
        pcheck=0; drive=24'h000100; #2;
        if(valid!==1 || ac!==0 || mb!==0) $fatal(1,"PTE valid must be PAD08");
        drive=24'h000020; #2;
        if(valid!==0 || ac!==2) $fatal(1,"PTE access is PAD07..04");
        $display("PASS TB mux, parity and 512 group/index writes"); $finish;
    end
endmodule
