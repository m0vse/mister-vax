// Feed physical PROM pins and operand buses through FPA16-20 together.
module fp_control_tb;
    reg clk=0, b_fall=0, m_clk_l_rise=0, d_clk_enable=0, mem_stall=0;
    reg [3:0] cs_fpa=0;
    reg [7:0] xbuf=8'h41;
    reg mseq_init_l=0, ird1=0, utrap_l=1, m_clk_enable=1;
    reg expor=0, exbus9=0, csbus63=0, fault=0, nsbus63=0;
    reg done_next_l=1, fpa_z_l=1, clean_fov_l=1;
    reg sync_phase1=1, latched_mbus15_l=1, sll=0;
    reg [7:0] mbus_exp_l=0;
    reg [15:7] wbus=0;
    reg fs=0, fda_gen_and_ageb=0, wr_dis_dirty0_l=1;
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
    task fetch(input [8:0] want);
        begin
            #1;
            opcode_data=op[opcode_addr];
            ird_l=ird[ird_addr];
            butctrl=branches[butctrl_addr];
            sign_data=signs[sign_addr][3:1];
            #1;
            if(store_addr!==want) $fatal(1,"ROM fetch %h expected %h",store_addr,want);
            store_data=rom[store_addr];
            tick();
        end
    endtask
    integer i,j;
    initial begin
        m_clk_l_rise=1; tick(); m_clk_l_rise=0;
        if($test$plusargs("prom")) begin
            $readmemh("fp_store.hex",rom);
            $readmemh("fp_opcode.hex",op);
            $readmemh("fp_ird.hex",ird);
            $readmemh("fp_butctrl.hex",branches);
            $readmemh("fp_sign.hex",signs);
            b_fall=1;
            fetch(9'h03f);
            mseq_init_l=1; #1; butctrl=branches[butctrl_addr]; #1;
            if(store_addr!==9'h120 || opcode!==5) $fatal(1,"initial word %h opcode %h addr %h ctrl %h",uword,opcode,store_addr,butctrl);
            ird1=1; fetch(9'h1d5);
            ird1=0; fetch(9'h100);
            fetch(9'h091);
            if(uword!==80'h19181716151413121110) $fatal(1,"socket order");
            $display("PASS FP750 packed socket reads through INIT, IRD, sign and branch");
            $finish;
        end
        b_fall=1; tick(); mseq_init_l=1;
        // The MBUS latch precedes the sign register by one B edge.
        for(i=0;i<512;i=i+1) begin
            latched_mbus15_l=!i[8]; mbus_exp_l=~i[7:0];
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
        sll=1; mbus_exp_l=255; wbus=9'h101; tick(); tick();
        if({signa,signx,exa_eq_z,res_op}!==0) $fatal(1,"literal");
        sll=0; sync_phase1=0; tick(); tick();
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
        csbus63=0; nsbus63=1; store_data[53:48]=6'h3c; tick(); tick();
        if({signa,signb,signx}!==3'b011) $fatal(1,"bus signs");
        store_data[53:48]=6'h18; tick(); latched_mbus15_l=1; tick();
        if({signa,signb,signx}!==3'b111) $fatal(1,"X transfer");
        store_data[53:48]=6'h14; tick(); tick();
        if({signa,signb}!==2'b10) $fatal(1,"independent loads");
        store_data[53:48]=6'h0b; tick();
        for(j=0;j<16;j=j+1) begin
            {fs,sign_data}=j; tick();
            if(signa!==(fs ? j[2] : j[1]) || ffadif!==j[0] ||
               !sign_addr[7] || !wbus15_oe) $fatal(1,"sign PROM %d",j);
        end
        wr_dis_dirty0_l=0; #1;
        if(wbus15_oe!==0) $fatal(1,"WBUS conflict");
        $display("PASS FPA16-20 operand signs, zero, reserved operands, PROM and branches");
        $finish;
    end
endmodule
