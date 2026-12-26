// Feed physical PROM pins and operand buses through FP750 together.
module fp_control_tb;
    reg clk=0, b_fall=0, d_clk_enable=0, mem_stall=0;
    reg fpa_ucode_dis_l=1;
    reg [3:0] cs_fpa=0;
    reg [7:0] xbuf=8'h41;
    reg mseq_init_l=0, ird1=0, utrap_l=1, m_clk_enable=1;
    reg expor=0, fault=0;
    reg [9:0] exbus=0;
    reg [63:0] csbus=0;
    reg multiply_start=0, multiply_single=0;
    wire multiply_busy, multiply_valid;
    wire [111:0] fraction_product;
    wire [63:0] multiply_result;
    wire multiply_reserved, multiply_underflow, multiply_overflow;
    wire [7:0] mier;
    reg [63:0] nsbus=0;
    reg [31:0] mbus_l=0;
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
    // The bench supplies the two operands once. All digit selection,
    // accumulation and completion are in RTL.
    task product(input [55:0] a,b);
        integer k;
        reg [111:0] expected;
        begin
            expected=a*b;
            nsbus={a,8'hff}; csbus={b,8'hff}; abus='1;
            multiply_start=1; tick(); multiply_start=0;
            csbus=~csbus;
            if(!multiply_busy || multiply_valid) $fatal(1,"FMR start");
            for(k=0;k<(multiply_single ? 3 : 7);k=k+1) begin
                if(mier!==b[(multiply_single ? 32 : 0)+8*k +: 8])
                    $fatal(1,"MIER digit %d got %h",k,mier);
                tick();
                if({fs,fov}!==0 || !multiply_busy || multiply_valid)
                    $fatal(1,"fraction product flags at digit %d",k);
            end
            tick();
            if(multiply_busy || !multiply_valid || fraction_product!==expected)
                $fatal(1,"%h * %h got %h expected %h",a,b,fraction_product,expected);
        end
    endtask
    task packed_product(input single_mode, input [63:0] x,y,want, input [2:0] flags);
        reg [55:0] a,b;
        begin
            a={1'b1,x[6:0],x[31:16],x[47:32],x[63:48]};
            b={1'b1,y[6:0],y[31:16],y[47:32],y[63:48]};
            if(single_mode) begin a[31:0]=0; b[31:0]=0; end
            multiply_single=single_mode;
            latched_mbus15_l=!x[15]; mbus_l[14:7]=~x[14:7]; wbus=y[15:7];
            // Load A and B signs from MBUS and WBUS, then hold them.
            store_data[53:48]=6'h2c; tick(); tick();
            store_data[53:48]=0; tick();
            if({signa,signb}!=={x[15],y[15]}) $fatal(1,"operand signs");
            product(a,b);
            if({multiply_reserved,multiply_overflow,multiply_underflow,multiply_result}!=={flags,want})
                $fatal(1,"packed %h * %h got %b %b %b %h expected %b %h",x,y,
                       multiply_reserved,multiply_overflow,multiply_underflow,multiply_result,flags,want);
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
            cs_wctrl=6'h2a; csbus[63:56]=8'h5a;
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
        csbus[63]=0; nsbus[63]=1; store_data[53:48]=6'h3c; tick(); tick();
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
        store_data[55]=0;
        store_data[24:23]=2'b11; tick();
        product(0,'1); product('1,'1); product(1,1);
        for(i=0;i<56;i=i+1) product('1,56'b1<<i);
        for(i=0;i<512;i=i+1) product({$urandom,$urandom},{$urandom,$urandom});
        multiply_single=1;
        product(0,0); product({24'hffffff,32'b0},{24'hffffff,32'b0});
        for(i=0;i<512;i=i+1) product({$urandom,32'b0},{$urandom,32'b0});
        // Zero operands must not force BZ in the raw product checks.
        // Use FFADIF=0 with ADD/SUB clear, as for an unsigned sum.
        store_data[47]=0; sign_data=0;
        for(i=0;i<2;i=i+1) begin
            packed_product(i,16'h4080,16'h4080,16'h4080,0); // 1 * 1
            packed_product(i,16'hc0c0,16'h40c0,16'hc110,0); // -1.5 * 1.5
            packed_product(i,16'hc000,16'hc000,16'h3f80,0); // -.5 * -.5
            packed_product(i,16'h0080,16'h4000,0,1);
            packed_product(i,16'h7f80,16'h4100,0,2);
            packed_product(i,16'h807f,16'h4080,0,4);
            packed_product(i,16'h007f,16'h8000,0,4);
            packed_product(i,16'hffff,16'h007f,0,0);
        end
        // Just below a power of two. Rounding carries through the
        // entire significand and can rescue an exponent of zero.
        packed_product(1,32'hfffe407f,32'h00014080,16'h4080,0);
        packed_product(0,64'hfffeffffffff407f,64'h0001000000004080,16'h4080,0);
        packed_product(1,32'hfffe00ff,32'h00014000,16'h0080,0);
        packed_product(0,64'hfffeffffffff7fff,64'h0001000000004080,0,2);
        // Halfway results with an even low retained bit round upwards.
        packed_product(1,32'h00034080,16'h40c0,32'h000540c0,0);
        packed_product(0,64'h0003000000004080,16'h40c0,64'h00050000000040c0,0);
        $display("PASS F/D packed multiply signs, exponent limits, zero, reserved and ties");
        // Repeated LDPPR while disconnected must retain digit zero.
        // Then consume without loading, and pause the FP clock.
        multiply_single=0; nsbus=64'hfedcba98765432ff; csbus=64'h01fe00;
        store_data[24:23]=2'b10; multiply_start=1; tick(); multiply_start=0;
        repeat(3) tick();
        if(mier!==8'hfe || bbus!==nsbus || fraction_product!==0 ||
           ppr!==64'hfedcba98765432 * 254) $fatal(1,"PPR reload");
        store_data[24:23]=2'b01; tick();
        if(bbus!==ppr || fpbus!==ppr || mier!==1) $fatal(1,"PPR to BBUS");
        b_fall=0; tick(); tick(); b_fall=1;
        if(fraction_product!==0 || mier!==1) $fatal(1,"early consumption");
        tick(); tick();
        if(fraction_product!=={ppr,48'b0} || mier!==1) $fatal(1,"PPR double consumption");
        store_data[24:23]=2'b11; tick();
        repeat(7) tick();
        if(!multiply_valid || fraction_product!==112'hfedcba98765432*510)
            $fatal(1,"PPR resume %h",fraction_product);
        multiply_start=1; tick(); multiply_start=0;
        tick(); mseq_init_l=0; tick(); mseq_init_l=1;
        if(multiply_busy || multiply_valid) $fatal(1,"INIT did not cancel");
        product(17,19);
        $display("PASS FP750 PPR reload, clock hold, resume and INIT");
        $display("PASS FP750 F/D multiplier register, PPR and fraction feedback");
        $display("PASS FPA06-20 operand signs, zero, reserved operands, PROM and branches");
        $finish;
    end
endmodule
