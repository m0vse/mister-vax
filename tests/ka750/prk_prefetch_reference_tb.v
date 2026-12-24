`timescale 1ns/1ps
module prk_prefetch_reference_tb;
    reg clk=1;
    reg [4:0] ms=0;
    reg r0=0,r1=0,x0=0,x1=0,pc=0,ab=0;
    integer v,offset,size;
    reg rq0=0,rq1=0,sel=0,both=0;
    reg [1:0] pcbyte=0;
    reg expected;
    dc624_prk dut(.b_clk_l(clk),.mseq_init_l(1'b0),.phase_1_h(1'b1),
        .m_clk_en_h(1'b0),.d_clk_en_h(1'b0),.msrc_h(ms),.wctrl_h(6'h02),
        .bus_4_h(1'b0),.lbus_h(4'h7),.utrap_l(1'b1),.snapshot_cmi_l(1'b1),
        .status_valid_l(1'b1),.ld_osr_l(1'b1),.isize_l(2'b11),.ird1_h(1'b0),
        .psl_cm_h(1'b0),.dst_rmode_h(1'b0),.xb_pc_h(2'b0));
    initial begin
        force dut.reset_xb0_ldd_h=r0; force dut.reset_xb1_ldd_h=r1;
        force dut.xb0_ldd_h=x0; force dut.xb1_ldd_h=x1;
        force dut.prefetch_cyc_h=pc; force dut.aborted_cyc_h=ab;
        for(v=0;v<16;v=v+1) begin
            {x1,x0,pc,ab}=v; #1;
            expected=(!x1 && !x0) || ((!x1 || !x0) && (!pc || ab));
            if(dut.prefetch_req_h!==expected) $fatal(1,"PREFETCH REQ table row=%h",v);
        end
        force dut.bytes_req_0_h=rq0;force dut.bytes_req_1_h=rq1;
        force dut.xb_pc_h=pcbyte;
        for(offset=0;offset<4;offset=offset+1) for(size=0;size<4;size=size+1) begin
            pcbyte=offset;{rq1,rq0}=size;#1;
            expected=offset+(size==3 ? 4 : size)>4;
            if(dut.both_xbs_req_h!==expected) $fatal(1,"XB crossing offset=%d size=%d",offset,size);
        end
        // DC624 p.283: XB in-use selection is opposite the refill selector.
        force dut.xb_sel_h=sel; force dut.both_xbs_req_h=both;
        for(v=0;v<64;v=v+1) begin
            {r0,r1,rq1,rq0,sel,both}=v; #1;
            if(dut.xb_in_use_l[1]!==!( !r1 && (rq0 || rq1) && (both || !sel)) ||
               dut.xb_in_use_l[0]!==!( !r0 && (rq0 || rq1) && (both || sel)))
                $fatal(1,"XB in-use truth table row=%h",v);
        end
        sel=0;#1;release dut.xb_sel_h;release dut.both_xbs_req_h;
        force dut.pc_enable_h=1;force dut.cyc_in_prog_h=0;
        #1;clk=0;#1;
        if(dut.pc_clk_req_h!==1) $fatal(1,"PC CLK REQ did not sample falling edge");
        clk=1;#1;force dut.pc_enable_h=0;#1;
        if(dut.pc_clk_req_h!==1) $fatal(1,"PC CLK REQ changed without clock");
        clk=0;#1;if(dut.pc_clk_req_h!==0) $fatal(1,"PC CLK REQ did not clear falling edge");
        clk=1;#1;
        r1=1; r0=0; #1; clk=0; #1;
        if(dut.xb_sel_h!==0) $fatal(1,"XB SEL changed on falling B CLK L");
        clk=1; #1; if(dut.xb_sel_h!==1) $fatal(1,"XB1 reset did not select XB1 for refill");
        r1=0; r0=1; #1; clk=0; #1;
        if(dut.xb_sel_h!==1) $fatal(1,"XB SEL changed on falling B CLK L");
        clk=1; #1; if(dut.xb_sel_h!==0) $fatal(1,"XB0 reset did not select XB0 for refill");
        force dut.steer_va_h=0; force dut.force_va_h=0;
        force dut.ena_msrc_add_h=0; force dut.ena_pre_add_h=0;
        ms=2; #1; clk=0; #1; clk=1; #1;
        if(dut.ma_sel_s1_h!==0) $fatal(1,"MSRC1 bypassed ENA MSRC ADD");
        // DC624 p.280: either member of each OR group permits LATCH MA.
        force dut.utrap_h=0; force dut.ena_msrc_add_h=0;
        force dut.prefetch_h=1; force dut.mem_req_h=1;
        force dut.inval_check_h=0;force dut.inval_write_h=0;
        force dut.add_reg_ena_h=0;force dut.cyc_in_prog_h=0;#1;
        if(dut._lma_j_h!==1) $fatal(1,"LATCH MA OR groups rejected idle path");
        force dut.inval_check_h=1;#1;
        if(dut._lma_j_h!==0) $fatal(1,"LATCH MA ignored invalidation");
        force dut.inval_write_h=1;force dut.add_reg_ena_h=1;force dut.cyc_in_prog_h=1;#1;
        if(dut._lma_j_h!==1) $fatal(1,"LATCH MA OR groups rejected write/enable path");
        force dut.latch_ma_h=1;clk=0;#1;clk=1;#1;
        if(dut.latch_ma_del_h!==1) $fatal(1,"LATCH MA delay inverted");
        force dut.latch_ma_h=0;clk=0;#1;clk=1;#1;
        if(dut.latch_ma_del_h!==0) $fatal(1,"LATCH MA delay held stale state");
        force dut.bus_cyc_dec_h=1;force dut.d_clk_en_h=1;
        force dut.latched_bus_h=5'h10;force dut.load_mdr_h=0;
        clk=0;#1;clk=1;#1;
        if(dut.mdr_ldd_h!==0)$fatal(1,"Read did not invalidate initial MDR data");
        force dut.latched_bus_h=5'h18;force dut.load_mdr_h=1;
        clk=0;#1;clk=1;#1;
        if(dut.mdr_ldd_h!==1)$fatal(1,"MDR load did not establish validity");
        force dut.load_mdr_h=0;clk=0;#1;clk=1;#1;
        if(dut.mdr_ldd_h!==1)$fatal(1,"Write invalidated MDR read data");
        force dut.latched_bus_h=5'h10;clk=0;#1;clk=1;#1;
        if(dut.mdr_ldd_h!==0)$fatal(1,"Read did not invalidate MDR until completion");
        // DC624 p.277: source TB DATA can select MMUX with no cycle in progress.
        force dut.snapshot_cmi_l=1; force dut.either_xb_stall_h=0;
        force dut.ena_msrc_add_h=0; force dut.prefetch_l=1;
        force dut.cyc_in_prog_h=0; ms=5'h1f; #1;
        clk=0;#1;clk=1;#1;
        if(dut.mmux_sel_s1_h!==1)$fatal(1,"Idle TB DATA did not select MMUX");
        force dut.cyc_in_prog_h=1;
        clk=0;#1;clk=1;#1;
        if(dut.mmux_sel_s1_h!==0)$fatal(1,"Busy cycle allowed TB DATA to select MMUX");
        // A PA request can acquire the MA latch before retirement.
        // At retirement the hold must release, including when the
        // preceding phase sourced VA directly and never set the hold.
        force dut.prefetch_h=0;force dut.mem_req_h=0;force dut.pa_bus_req_h=1;
        force dut.ma_sel_s1_h=1;force dut.ma_sel_s0_h=1;
        force dut.phase_1_h=0;force dut.latched_utrap_h=0;
        force dut.m_clk_en_h=0;#1;
        if(dut._lma_j_h!==1)$fatal(1,"PA request could not acquire MA");
        force dut.m_clk_en_h=1;#1;
        if({dut._lma_j_h,dut._lma_k_h}!==2'b01)$fatal(1,"Retiring PA request reacquired MA");
        force dut.utrap_h=1;#1;
        if(dut._lma_j_h!==1)$fatal(1,"PA retirement suppressed trap");
        $display("PASS PRK prefetch request, XB selection and MA selection"); $finish;
    end
endmodule
