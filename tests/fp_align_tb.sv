// MP01269 FPA14/15. Exercise the routing at the DC641/642 boundaries.
module fp_align_tb;
    reg clk=0, fp_clk_l_rise=1;
    reg [7:0] rom9=0,rom8=0,rom6=0,rom5=0,rom4=0;
    reg [1:0] rom7_hi=0;
    reg cpu_wr_sll=0,cpu_wr_dot_l=1,div_op=0,exa_eq_z=0,wr_dis_dirty0_l=1,fov=0;
    reg [7:0] mbus_exp_l=0,csbus_hi=0;
    reg [5:3] mbus_lit_l=0;
    reg [9:0] exbus=0;
    reg ageb=0,sge64_l=1,csl64=0;
    reg [5:0] fqa_shift=0;
    reg [3:0] pack_data=0,norm0=0,norm1=0;
    wire [8:0] pack_addr;
    wire [10:0] norm_addr;
    wire [7:0] lit_mbus_l,norm_count;
    wire [5:0] shift_count;
    wire [2:0] fqa_bsel,bleg;
    wire [1:0] fqa_asel,aleg,amux;
    wire [4:0] unpack;
    wire fqa_oen,fqa_en_and_ageb,bz,shiftb,cs_left64;
    wire lda_l,ldx_l,ldb_l,bmux,fex_cin_l,decrement_cin,sll;
    ka750_fp_align dut(.*);
    task tick;
        begin #1; clk=1; #1; clk=0; #1; end
    endtask
    integer i;
    reg enabled,ge;
    initial begin
        tick();
        for(i=0;i<256;i=i+1) begin
            mbus_exp_l=~i; #1;
            if(lit_mbus_l!==mbus_exp_l) $fatal(1,"MBUS");
        end
        cpu_wr_sll=1; tick();
        if(sll!==0) $fatal(1,"literal disabled");
        rom6[6]=1; tick();
        cpu_wr_sll=0; fp_clk_l_rise=0; tick();
        for(i=0;i<64;i=i+1) begin
            mbus_lit_l=~i[5:3]; #1;
            if((~lit_mbus_l)!==(8'd128+i[5:3])) $fatal(1,"short literal %h",i);
        end
        fp_clk_l_rise=1; tick();
        if(sll!==0) $fatal(1,"literal clear");
        for(i=0;i<512;i=i+1) begin
            {wr_dis_dirty0_l,rom7_hi[1],rom9[3:0],rom8[7],rom7_hi[0],div_op}=i;
            pack_data=i; #1;
            if(pack_addr!==i[8:0] || bmux!==i[3] || unpack!=={i[2],2'b10,i[1:0]})
                $fatal(1,"E8 %h",i);
        end
        for(i=0;i<2048;i=i+1) begin
            {rom4[7:5],csbus_hi}=i;
            norm0=i; norm1=i>>4; #1;
            if(norm_addr!==i[10:0] || norm_count!==i[3:0] ||
                shift_count!=={i[10],i[7:4],i[0]} || decrement_cin!==(i[3:0]!=0))
                $fatal(1,"E61/62 %h",i);
        end
        // Capture EXPC with the quick aligner off, then switch drivers.
        rom9=0; exbus=10'h3a0; tick();
        rom5[1]=1; rom9[1]=1; exbus=1; tick();
        if(norm_count!==8'ha0 || decrement_cin!==0) $fatal(1,"EXPC hold");
        rom9[1]=0; tick();
        if(norm_count!==1 || decrement_cin!==1) $fatal(1,"EXPC load");
        for(i=0;i<65536;i=i+1) begin
            {rom5[7],rom5[1],exa_eq_z,ageb,wr_dis_dirty0_l,rom9[1],
             rom8[6:2],rom4[4:3],sge64_l,csl64,cpu_wr_dot_l}=i;
            rom5[6:2]=i; fqa_shift=i; #1;
            enabled=rom5[1] && !exa_eq_z;
            ge=enabled && ageb;
            if(fqa_oen!==enabled || fqa_en_and_ageb!==(ge || !wr_dis_dirty0_l))
                $fatal(1,"comparison %h",i);
            if(fqa_asel!==i[4:3] || fqa_bsel!==(cpu_wr_dot_l ? i[2:0] : {i[2:1],1'b0}))
                $fatal(1,"E54 %h",i);
            if(enabled && shift_count!==i[5:0]) $fatal(1,"shift bus");
            if(cs_left64!==(!sge64_l || (enabled && csl64))) $fatal(1,"E58");
            if(rom5[7]) begin
                if(lda_l!==(ge || !wr_dis_dirty0_l) ||
                   {aleg,bleg}!=={!ge,rom8[5],!ge,rom8[3],!ge}) $fatal(1,"E10 add %h",i);
                if({bz,shiftb}!==(exa_eq_z ? 2'b11 : {rom4[3],ageb})) $fatal(1,"E42 add");
            end else begin
                if({lda_l,aleg,bleg}!=={rom9[1],rom8[6:2]}) $fatal(1,"E10");
                if({bz,shiftb}!=={rom4[3],rom4[4]}) $fatal(1,"E42");
            end
        end
        for(i=0;i<8;i=i+1) begin
            {fov,rom8[1:0]}=i; #1;
            if(fex_cin_l!==(i==2 || i==3 || i==6)) $fatal(1,"E54 round carry");
        end
        $display("PASS FPA14/15 literals, EXPC, E8, E61/62, dirty zero and exponent routing");
        $finish;
    end
endmodule
