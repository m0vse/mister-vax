// Feed physical PROM pins and operand buses through FP750 together.
module fp_control_tb;
    reg clk=0, b_fall=0, d_clk_enable=0, mem_stall=0;
    reg fpa_ucode_dis_l=1;
    reg [3:0] cs_fpa=0;
    reg [7:0] xbuf=8'h41;
    reg mseq_init_l=0, ird1=0, utrap_l=1, m_clk_enable=1;
    reg expor=0, fault=0;
    reg [9:0] exbus=0;
    reg [7:0] csbus_hi=0, mier=0;
    reg [63:0] nsbus=0;
    reg [31:0] mbus_l=0;
    reg [7:0] csbus_lo=0;
    reg [5:0] cs_wctrl=0;
    reg [2:0] wctrl_data=7;
    reg [3:0] fcs_sticky_l=15;
    reg sbrom_l=1;
    wire [8:0] sticky_addr;
    wire sticky_l, m_clk_l_rise;
    wire [7:0] wctrl_addr;
    wire wr_fpaena_l, ldpsl_l, rftc_l, fp_res_op_l;
    wire [63:0] bbus;
    wire wr_dis_dirty0_l, sext_l;
    wire [4:0] nop_unpack;
    wire [6:4] lit_frac_l;
    wire [15:8] emod_frac_l;

    reg ageb=0, sge64_l=1, csl64=0;
    reg [5:0] fqa_shift=0;
    reg [3:0] pack_data=0, norm0=0, norm1=0;
    wire [63:0] ppr;
    wire bbus_oe, sll, fqa_en_and_ageb;
    wire [8:0] pack_addr;
    wire [10:0] norm_addr;
    wire [7:0] lit_mbus_l, norm_count;
    wire [5:0] shift_count;
    wire [2:0] fqa_bsel, bleg;
    wire [1:0] fqa_asel, aleg, amux;
    wire [4:0] unpack;
    wire fqa_oen, bz, shiftb, cs_left64;
    wire lda_l, ldx_l, ldb_l, bmux, fex_cin_l, decrement_cin;

    reg fpa_z_l=1;
    reg [66:0] abus=0;
    wire [63:0] fpbus;
    wire [7:0] c_l, ic_l;
    wire bt, fs, fov, done_next_l, clean_fov_l;
    reg sync_phase1=1, latched_mbus15_l=1;
    reg [15:7] wbus=0;
    reg [3:1] sign_data=0;
    reg [5:0] ird_l=63, opcode_data=6'h05;
    reg [7:0] butctrl=8'h48;
    reg [79:0] store_data=80'h0000002c00001800a03f;
    wire [8:0] opcode_addr,store_addr;
    wire opcode_enable,fp_clk_l_rise,ird_enable;
    wire [5:0] opcode;
    wire [7:0] sign_addr,ird_addr,order_l;
    wire [4:0] butctrl_addr;
    wire [79:0] uword;
    wire cpu_rd_fpa,ustart,fpa_stall_l,ctr_cout;
    wire ffadif,wbus15_oe,signa,signb,signx,exa_eq_z,exb_eq_z,res_op;
    ka750_fp_control dut(.*);
    task tick;
        begin #1; clk=1; #1; clk=0; #1; end
    endtask
    // Supply the missing FMR digit and shifted accumulator externally.
    // Each step clocks a new product into PPR and adds
    // the previous high 56 bits through the fraction carry network.
    task product(input [55:0] a,b);
        integer k;
        reg [111:0] result, expected;
        begin
            expected=a*b;
            nsbus={a,8'b0}; abus=0;
            for(k=0;k<7;k=k+1) begin
                mier=b[8*k +: 8]; tick();
                if({fs,fov}!==0) $fatal(1,"fraction product flags at digit %d",k);
                result[8*k +: 8]=fpbus[7:0];
                abus={11'b0,fpbus[63:8]};
            end
            result[111:56]=abus[55:0];
            if(result!==expected) $fatal(1,"%h * %h got %h expected %h",a,b,result,expected);
        end
    endtask
    task branch(input [7:0] selector,input [8:0] want);
        begin
            butctrl=selector; #1;
            if(store_addr!==want)
                $fatal(1,"branch %h got %h want %h",selector,store_addr,want);
        end
    endtask
    reg [79:0] rom[0:511];
    reg [5:0] op[0:511],ird[0:255];
    reg [7:0] branches[0:31];
    reg [3:0] signs[0:255];
    reg [3:0] pack_rom[0:511], norm_lo[0:2047], norm_hi[0:2047];
    reg [2:0] wctrl_rom[0:255];
    reg sticky_rom[0:511];
    task settle_proms;
        begin
            #1;
            opcode_data=op[opcode_addr];
            ird_l=ird[ird_addr];
            butctrl=branches[butctrl_addr];
            sign_data=signs[sign_addr][3:1];
            pack_data=pack_rom[pack_addr];
            wctrl_data=wctrl_rom[wctrl_addr];
            norm0=norm_lo[norm_addr]; norm1=norm_hi[norm_addr];
            #1; sbrom_l=sticky_rom[sticky_addr];
            #1;
        end
    endtask
    task fetch(input [8:0] want);
        begin
            settle_proms();
            if(store_addr!==want) $fatal(1,"ROM fetch %h expected %h",store_addr,want);
            store_data=rom[store_addr];
            tick();
        end
    endtask
    integer i,j;
    initial begin
        tick();
        if($test$plusargs("prom")) begin
            $readmemh("fp_store.hex",rom);
            $readmemh("fp_opcode.hex",op);
            $readmemh("fp_ird.hex",ird);
            $readmemh("fp_butctrl.hex",branches);
            $readmemh("fp_sign.hex",signs);
            $readmemh("fp_wctrl.hex",wctrl_rom);
            $readmemh("fp_pack.hex",pack_rom);
            $readmemh("fp_norm0.hex",norm_lo);
            $readmemh("fp_norm1.hex",norm_hi);
            $readmemh("fp_sticky.hex",sticky_rom);
            cs_wctrl=6'h2a; csbus_hi=8'h5a;
            b_fall=1;
            repeat(2) fetch(9'h03f);
            mseq_init_l=1; settle_proms();
            if(store_addr!==9'h120 || opcode!==5) $fatal(1,"initial word %h opcode %h addr %h ctrl %h",uword,opcode,store_addr,butctrl);
            if({wr_fpaena_l,ldpsl_l,rftc_l}!==3'b101 || {bmux,unpack}!==6'b111001 ||
               norm_count!==14 || shift_count!==10 || sticky_l!==1)
                $fatal(1,"FPA PROMs %h %h %h %h %h",wctrl_data,pack_data,norm_count,shift_count,sticky_addr);
            ird1=1; fetch(9'h1d5);
            ird1=0; fetch(9'h100);
            fetch(9'h091);
            if(uword!==80'h19181716151413121110) $fatal(1,"socket order");
            $display("PASS FP750 packed socket reads through INIT, IRD, sign and branch");
            $finish;
        end
        b_fall=1; tick(); mseq_init_l=1; tick();
        // The MBUS latch precedes the sign register by one B edge.
        for(i=0;i<512;i=i+1) begin
            latched_mbus15_l=!i[8]; mbus_l[14:7]=~i[7:0];
            wbus={i[8],~i[7:0]};
            tick(); tick();
            if({signa,signx,signb}!=={3{i[8]}} || exa_eq_z!==(i[7:0]==0) ||
               exb_eq_z!==(i[7:0]==255)) $fatal(1,"exponent %h signs %b zero %b ctl %h opcode %h",i,{signa,signx,signb},{exa_eq_z,exb_eq_z},uword,opcode);
            if(sign_addr!=={1'b0,3'b101,1'b0,i[8],i[8],1'b0}) $fatal(1,"E41");
            branch(8'h47,i[8]);
            branch(8'h43,i[7:0]==255);
            branch(8'h38,(i[7:0]==0 ? 2 : 0) |
                         (i==256 || i==511 ? 0 : 4));
        end
        // Positive literal suppresses MBUS sign and exponent zero.
        store_data[54]=1; mbus_l[14:7]=255; wbus=9'h101;
        cs_fpa=2; tick();
        if(sll!==0) $fatal(1,"early literal");
        tick(); tick(); tick();
        if({signa,signx,exa_eq_z,res_op}!==0) $fatal(1,"literal");
        cs_fpa=0; tick();
        sync_phase1=0; tick(); tick();
        if(exa_eq_z!==0 || signx!==1) $fatal(1,"phase hold");
        sync_phase1=1; tick(); tick();
        if(res_op!==1) $fatal(1,"negative zero");
        // E56 WBUS inhibit, then non-floating operand. Sign register
        // updates happen on the cycle following the new opcode.
        wbus=9'h100; opcode_data=6'h20; ird1=1; tick(); ird1=0; tick();
        if(!exa_eq_z || exb_eq_z!==0) $fatal(1,"WBUS inhibit");
        opcode_data=6'h10; ird1=1; tick(); ird1=0; tick();
        if({signx,exa_eq_z,exb_eq_z,res_op}!==0) $fatal(1,"integer");
        // E69 select 3 takes bus signs. Select 1 transfers saved X
        // into A, with separate load enables for the two registers.
        opcode_data=0; ird1=1; tick(); ird1=0;
        csbus_hi[7]=0; nsbus[63]=1; store_data[53:48]=6'h3c; tick(); tick();
        if({signa,signb,signx}!==3'b011) $fatal(1,"bus signs");
        store_data[53:48]=6'h18; tick(); latched_mbus15_l=1; tick();
        if({signa,signb,signx}!==3'b111) $fatal(1,"X transfer");
        store_data[53:48]=6'h14; tick(); tick();
        if({signa,signb}!==2'b10) $fatal(1,"independent loads");
        mbus_l[14:7]=0; wbus=9'h001; store_data[53:48]=6'h2c; tick(); tick();
        nsbus=0;
        // Select BCOMPL independently of the sign PROM, with no carry.
        store_data[53:48]=6'h0b; store_data[47]=1; tick();
        for(j=0;j<16;j=j+1) begin
            store_data[34]=j[3]; sign_data=j[2:0]; tick(); tick();
            if(fs!==j[3]) $fatal(1,"E90 fraction sign %d",j);
            if(signa!==(fs ? j[2] : j[1]) || ffadif!==j[0] ||
               !sign_addr[7] || !wbus15_oe) $fatal(1,"sign PROM %d",j);
        end
        // E40/E35 branch on FPA06 from arithmetic results. Keep NEXT zero.
        store_data[34]=0; store_data[8:0]=9'h03f; tick();
        branch(8'h18,0);
        abus[55]=1; branch(8'h18,2);
        abus[63]=1; nsbus[63]=1; branch(8'h18,6);
        store_data[55]=1; tick();
        branch(8'h18,2);
        abus=0;
        if(wbus15_oe!==0) $fatal(1,"WBUS conflict");
        nsbus=64'hfedcba98765432ff; mier=8'hfe;
        store_data[24:23]=2'b10; tick();
        store_data[24:23]=2'b01; tick();
        if(ppr!==64'hfedcba98765432 * 254 || bbus_oe!==1 || bbus!==ppr) $fatal(1,"PPR");
        // PPR remains the selected B operand after a new NSBUS value.
        abus=7; nsbus=0; tick();
        if(fpbus!==ppr+7) $fatal(1,"PPR fraction sum %h",fpbus);
        store_data[23]=0; tick();
        if(fpbus!==7) $fatal(1,"NSBUS fraction sum %h",fpbus);
        if(ppr===0) $fatal(1,"PPR hold");
        store_data[24:23]=2'b11; tick();
        product(0,'1); product('1,'1); product(1,1);
        for(i=0;i<56;i=i+1) product('1,56'b1<<i);
        for(i=0;i<512;i=i+1) product({$urandom,$urandom},{$urandom,$urandom});
        $display("PASS FP750 56x56 via seven external digits, PPR and fraction ALU");
        $display("PASS FPA06-20 operand signs, zero, reserved operands, PROM and branches");
        $finish;
    end
endmodule
