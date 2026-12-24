`timescale 1ns/1ps
// CMT098 pp.210,216,251,253 and DPM18/19 pin packing, not host ISA execution.
module ird_prom_tb;
    reg [7:0] ir=8'hd0,xb=8'h00;
    reg [2:0] count=0;
    reg regmode=0,fpa=1,en=1,first=0,fpd=0,cm=0;
    wire [13:6] high;
    wire [5:0] low;
    wire [1:0] size;
    wire inhibit;
    wire [13:0] target={3'b000,high[10:6],~low};
    irdroms dut(.xbuf_h(xb),.ir_h(ir),.ird_ctr_h(count),.psl_cm_h(cm),.psl_cm_l(!cm),
        .psl_fpd_h(fpd),.en_ird_rom_h(en),.ird1_h(first),.ird1_l(!first),
        .reg_mode_h(regmode),.fpa_enabled_l(fpa),.cs_addr_l(low),.cs_addr_h(high),
        .dsize_h(size),.rom_os_inh_h(inhibit));
    integer op,c,r,f,index;
    reg [14:0] expected [0:2047];
    reg [14:0] expected_ird1 [0:1023];
    reg [21:0] expected_cm [0:2047];
    wire [13:0] target_ird1={4'b0000,high[9:6],~low};
    reg [13:0] want;
    initial begin
        $readmemh("rom/native-irdx-expected.hex",expected);
        for(index=0;index<2048;index=index+1) begin
            ir=index>>3;count=(index>>2)&1;fpa=(index>>1)&1;regmode=index&1;#2;
            if({inhibit,target}!==expected[index])
                $fatal(1,"IRDX pins index=%h got=%h expected=%h",index,{inhibit,target},expected[index]);
        end
        for(op=0;op<6;op=op+1) begin
            case(op) 0:ir=8'h90;1:ir=8'hb0;2:ir=8'hd0;
                     3:ir=8'h96;4:ir=8'hb6;5:ir=8'hd6;endcase
            for(c=0;c<2;c=c+1) for(r=0;r<2;r=r+1) for(f=0;f<2;f=f+1) begin
                count=c;regmode=r;fpa=f;#2;
                want=op<3 ? (c==1 ? 14'hee : r==1 ? 14'hf1 : 14'h150) :
                    (c==0 ? 14'h243 : 14'h3f8);
                if(target!==want || inhibit!==(op>=3 || c==1))
                    $fatal(1,"Recovered IRDX op=%h count=%d reg=%d fpa=%d got=%h expected=%h",ir,c,r,f,target,want);
            end
            count=7;#2;
            if(size!==(op%3))$fatal(1,"DSIZE opcode=%h got=%b",ir,size);
        end
        first=1;
        $readmemh("rom/native-ird1-expected.hex",expected_ird1);
        for(index=0;index<1024;index=index+1) begin
            xb=index>>2;fpa=(index>>1)&1;fpd=index&1;#2;
            if({inhibit,target_ird1}!==expected_ird1[index])
                $fatal(1,"IRD1 pins index=%h got=%h expected=%h",index,{inhibit,target_ird1},expected_ird1[index]);
        end
        first=1;xb=0;fpd=0;#2;
        // Native IRD1 externally forces address bit10 low (instrdec E22).
        if({3'b000,1'b0,high[9:6],~low}!==14'h310 || inhibit!==1)
            $fatal(1,"Original HALT IRD1 decode");
        cm=1;
        $readmemh("rom/cm-ird-expected.hex",expected_cm);
        for(index=0;index<2048;index=index+1) begin
            ir=index>>3;first=(index>>2)&1;count=(index>>1)&1;regmode=index&1;#2;
            if((target[10:0]&expected_cm[index][21:11])!==expected_cm[index][10:0])
                $fatal(1,"CM decode pins index=%h got=%h mask/expected=%h",
                    index,target[10:0],expected_cm[index]);
        end
        en=0;#2;if({high,low}!==14'h3fff)$fatal(1,"Disabled PROM bus release");
        $display("PASS: native IRD1/IRDX and compatibility PROM pins, DSIZE and HALT decode");$finish;
    end
endmodule
