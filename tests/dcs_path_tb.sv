// Exercise real ECKAB orders without requiring a diagnostic tape in CI.
module dcs_path_tb;
    reg aclo=0, clk=0, reset=1, wd_drive=0;
    reg [31:0] wd=0, cm_stream=0;
    reg [79:0] diagnostic_word=80'hc8000364030004701801;
    wire [31:0] wbus;
    reg absent=1,corrected=0,peer=0,unlock=0,nxm=0,ready=0,rdm_vector=0;
    wire commit, parity_error, probe_dinh_l;
    ka750_engine #(.WITH_FP_MULF(1),.WITH_FP_CVT(1),.WITH_FP_ADD(1),.WITH_ECC(1),.WITH_MAINT(1),.WITH_CMI_PEER(1)) cpu(
        .peer_lock_request(peer),.peer_unlock(unlock),
        .clk(clk),.reset(reset),.advance(1'b1),.external_enable(1'b0),
        .ccs_scan(1'b0),.scan_address(14'b0),.scan_error(),.scan_word(),
        .dcs_execute(1'b1),.diagnostic_word(diagnostic_word),
        .wd_drive(wd_drive),.wd(wd),.wbus(wbus),.commit(commit),
        .parity_error(parity_error),.probe_dinh_l(probe_dinh_l),
        .fp_absent(absent),.panel_halt(1'b0),.panel_locked(1'b0),.aclo(aclo),
        .rdm_vector(rdm_vector),.rdm_data(32'h0002a55a),.br_level(2'd1), .br5_vector(10'b0),.rx_valid(1'b0),.memory_ready(ready),.memory_read_data(32'h44332211),
        .memory_corrected(corrected && ready),.memory_fault(nxm),.memory_nxm(nxm),.caer(4'b0));
    task tick;
        begin #1; clk=1; #1; clk=0; #1; end
    endtask
    task issue(input [79:0] u);
        begin
            diagnostic_word=u; #1;
            if(commit!==1 || parity_error!==0) $fatal(1,"order %h",u);
            tick();
        end
    endtask
    task read_order(input [79:0] u,input [31:0] expected);
        begin
            diagnostic_word=u; #1;
            tick();
            if(!cpu.data_request || cpu.memory_address!==0)
                $fatal(1,"MDR read %h VA %h address %h",u,cpu.va,cpu.memory_address);
            ready=1; tick(); ready=0; #1;
            if(!commit) $fatal(1,"no read retirement");
            tick();
            if(cpu.mdr!==expected) $fatal(1,"MDR %h expected %h",cpu.mdr,expected);
        end
    endtask
    // ECKAB E5, FLOAT.MIC FI.EMODF. Exercise both reads and
    // the extension byte through the shared FPA multiplier.
    reg [31:0] emod_bus;
    task emod_pair(input [31:0] a,ext,b,integer_part,fraction_part);
        begin
            reset=1; tick(); reset=0;
            force cpu.available=1; force cpu.stream=32'h54;
            issue(80'h48000364170004701806);
            release cpu.stream; release cpu.available;
            issue(80'h48000364030004711807);
            force cpu.mbus=emod_bus;
            emod_bus=a; issue(80'h48000364030004711808);
            emod_bus=ext; issue(80'hc8000364030004711809);
            emod_bus=b; issue(80'hc800036403000471180a);
            release cpu.mbus;
            diagnostic_word=80'he800036403000474180b; #1;
            repeat(300) if(!commit) tick();
            if(commit!==1 || wbus!==integer_part)
                $fatal(1,"EMODF integer %h expected %h",wbus,integer_part);
            tick();
            diagnostic_word=80'h2800036403010474180c; #1;
            if(commit!==1 || wbus!==fraction_part)
                $fatal(1,"EMODF fraction %h expected %h",wbus,fraction_part);
            tick();
            if(cpu.nzvc[2] !== (fraction_part==0)) $fatal(1,"EMODF zero");
        end
    endtask
    initial begin
        tick(); reset=0;
        // ECKAC 067. Read the branch pins and the reversed serial
        // vector together for executive access to rotated PTEs.
        force cpu.current_mode=1;
        diagnostic_word=80'hc80003647b0005609800;
        wd_drive=1; wd='h150; #1;
        if(cpu.cpu_next!==14'h1803 || cpu.probe_vector!==4'hc) $fatal(1,"valid PTE");
        wd='h38; #1;
        if(cpu.cpu_next!==14'h1800 || cpu.probe_vector!==0) $fatal(1,"denied PTE");
        // ECKAC 06A, access denied on a valid TB hit.
        diagnostic_word=80'h08005be47a1405e09800;
        force cpu.mme=1; force cpu.hits=1; force cpu.allowed=0; #1;
        if(cpu.branch_mask!==2 || cpu.probe_vector!==4) $fatal(1,"probe readback %h %h",cpu.branch_mask,cpu.probe_vector);
        release cpu.mme; release cpu.hits; release cpu.allowed;
        release cpu.current_mode;
        wd_drive=0;
        // ECKAB A7. BUTXB sees the preceding clock, including a
        // suppressed write, and does not retain it across a NOP.
        force cpu.inhibit=1;
        force cpu.trap=1;
        tick();
        release cpu.trap;
        release cpu.inhibit;
        diagnostic_word=80'h08000364830004701800; #1;
        if(cpu.cpu_next!==14'h1800) $fatal(1,"previous inhibit");
        issue(80'hc8000364030004701801);
        diagnostic_word=80'h08000364830004701800; #1;
        if(cpu.cpu_next!==14'h1801) $fatal(1,"previous enable");
        reset=1; tick(); reset=0;
        // ECKAB4 lines 6230, 6240, 6405. The two PSL branches
        // sample independent bits, and REGMODE drives MIC04 as well.
        wd_drive=1; wd=32'h40000001;
        issue(80'h48000364030000701802);
        wd_drive=0; diagnostic_word=80'h08000364bf0004701800; #1;
        if(cpu.cpu_next!==14'h1801) $fatal(1,"PSL TP");
        diagnostic_word=80'h08000364970004701800; #1;
        if(cpu.cpu_next!==14'h1801) $fatal(1,"PSL C");
        force cpu.osr=8'h57;
        diagnostic_word=80'h48000364930004701800; #1;
        if(cpu.cpu_next!==14'h1801 || cpu.probe_dst_rmode!==1) $fatal(1,"register");
        force cpu.osr=8'h67; #1;
        if(cpu.cpu_next!==14'h1800 || cpu.probe_dst_rmode!==0) $fatal(1,"deferred");
        release cpu.osr;
        reset=1; tick(); reset=0;
        // ECKAC 071 and 072. Mixed bytes distinguish rotation
        // from shifts and verify preservation of earlier MDR lanes.
        wd_drive=1; wd=3; issue(80'h4800036403004a701806);
        wd_drive=0;
        read_order(80'h4800036403000420180c,32'h33221144);
        if(cpu.saved_mode!==4) $fatal(1,"physical saved mode");
        wd_drive=1; wd=1; issue(80'h4800036403004a701806);
        wd_drive=0;
        read_order(80'h48000364030004601808,32'h11221144);
        reset=1; tick(); reset=0;
        // ECKAC 073. Capture old MDR on simultaneous source and
        // read, then verify the inhibited reference leaves MDR intact.
        wd_drive=1; wd=32'habcdef01; issue(80'hc8000364030046701802);
        wd_drive=0; issue(80'h48005be403d84a701803);
        read_order(80'h08125924030004001804,32'h44332211);
        issue(80'hcd800364030004701805);
        diagnostic_word=80'h88125924030004001806; #1;
        if(probe_dinh_l!==0 || wbus!==32'habcdef01 || !commit) $fatal(1,"second MDR %h",wbus);
        tick();
        if(cpu.mdr!==32'h44332211 || probe_dinh_l!==1) $fatal(1,"MDR restore");
        reset=1; tick(); reset=0;
        // ECKAB AA subtest 2, DPM16 E43.
        force cpu.timer_service=1; force cpu.alu_state=0;
        diagnostic_word=80'h08000364b30184701800; #1;
        if(cpu.branch_mask!==1) $fatal(1,"timer branch");
        force cpu.alu_state=2; #1;
        if(cpu.branch_mask!==2) $fatal(1,"CCBR1 priority");
        release cpu.timer_service; release cpu.alu_state;
        // DPM18 and OSR.MIC. MOVL at CNT0 selects OS.WRT for
        // memory or the register destination, then inhibits at CNT1.
        force cpu.available=1;
        force cpu.stream=32'h000060d0;
        issue(80'hc8000364170004701808);
        force cpu.stream=32'h00000060;
        diagnostic_word=80'h88000364070004701813; #1;
        if(cpu.dispatch!==11'h158 || cpu.probe_ld_osr_l!==0) $fatal(1,"memory IRDX %h",cpu.dispatch);
        force cpu.stream=32'h00000050; #1;
        if(cpu.dispatch!==11'h0f1 || cpu.probe_ld_osr_l!==0) $fatal(1,"register IRDX");
        tick();
        if(cpu.dispatch!==11'h0ee || cpu.probe_ld_osr_l!==1) $fatal(1,"CNT1 IRDX %h",cpu.dispatch);
        force cpu.stream=32'h00000008;
        cpu.fpd=1; diagnostic_word=80'h080003641300047003f9; #1;
        if(cpu.dispatch!==11'h378 || cpu.probe_ld_osr_l!==1) $fatal(1,"FPD restart");
        release cpu.stream;
        release cpu.available;
        reset=1; tick(); reset=0;
        // ECKAB 083. HALT size PROM entries B,W,L,Q,W,L.
        force cpu.stream=0;
        force cpu.available=1;
        issue(80'h48000364170004701806);
        for(integer k=0;k<6;k=k+1) begin
            if(k!=0) issue(80'h480003641b000470180a);
            diagnostic_word=80'h88000364c70204701800; #1;
            if(cpu.probe_dsize!==(k%4+(k>=4)) ||
               cpu.probe_isize_l!==(k==0 ? 2 : k==1 || k==4 ? 1 : 0))
                $fatal(1,"size %d D=%h I_L=%h",k,cpu.probe_dsize,cpu.probe_isize_l);
        end
        release cpu.stream; release cpu.available;
        reset=1; tick(); reset=0;
        // ECKAB CF. In class B1 the PROM code is 41 for all
        // eight words. BUT and XB must still see the original byte.
        cpu.compatibility_mode=1;
        force cpu.available=1;
        force cpu.stream=cm_stream;
        // ECKAB 071 and ECKAC 061, subtests 3 and 4.
        cm_stream=32'h00ff;
        issue(80'hc800036417000470180d);
        cm_stream=0;
        issue(80'hc800036403005e70180b);
        if(cpu.mdr!==32'hff) $fatal(1,"CM OSR readback %h",cpu.mdr);
        issue(80'h48000364030056701810);
        if(cpu.mdr!==0) $fatal(1,"CM IR readback %h",cpu.mdr);
        for(integer n=0;n<8;n=n+1) begin
            cm_stream=32'h1000+(n<<8);
            issue(80'hc800036417000470180d);
            cm_stream=0;
            diagnostic_word=80'h08000364670004701800; #1;
            if(cpu.ir!==8'h41 || cpu.cpu_next!==14'h1800+n)
                $fatal(1,"CM branch %d IR=%h next=%h",n,cpu.ir,cpu.cpu_next);
            issue(80'h48000364030056701810);
            if(cpu.mdr!==16+n) $fatal(1,"CM INSTR REG %h",cpu.mdr);
        end
        release cpu.stream; release cpu.available;
        reset=1; tick(); reset=0;
        // DC622 class B1. ECKAB D6, D8 and DA all exercise 4000.
        cpu.compatibility_mode=1;
        force cpu.stream=32'h4000;
        force cpu.available=1;
        diagnostic_word=80'h8800036413000470180e; #1;
        if(cpu.dispatch!==11'h2d0 || !cpu.recognized) $fatal(1,"CM first");
        issue(80'h48000364170004701811);
        force cpu.stream=0;
        diagnostic_word=80'h08000364070004701812; #1;
        if(cpu.ir!==8'h44 || cpu.dispatch!==11'h354) $fatal(1,"CM saved IR");
        tick();
        if(cpu.dispatch!==11'h3e5) $fatal(1,"CM second IRDX");
        release cpu.stream;
        release cpu.available;
        // ECKAB6 lines 1688-1701. PC uses special offsets for
        // automatic decrement and increment in compatibility mode.
        force cpu.stream=32'h19c0; diagnostic_word=80'h8800036413000470180e; #1;
        if(cpu.dispatch!==11'h2db) $fatal(1,"CM autodecrement PC");
        force cpu.stream=32'h15c0; #1;
        if(cpu.dispatch!==11'h2df) $fatal(1,"CM immediate");
        release cpu.stream;
        // ECKAC 062 and TD Table 2-23. Changing the bus function
        // exposes the entire address again without reloading VA.
        wd_drive=1; wd=32'hffffffff;
        issue(80'hc800036403004a701802);
        wd_drive=0;
        diagnostic_word=80'h081b002403d804701803; #1;
        if(wbus!==32'hffff) $fatal(1,"CM VA %h",wbus);
        diagnostic_word[24:20]=8; #1;
        if(cpu.va!==32'hffffffff) $fatal(1,"CM physical");
        reset=1; tick(); reset=0;
        // 06D and 06F. Keep the two address latches distinct.
        for(integer i=0;i<4;i++) begin
            wd_drive=1;
            wd=i<<22; issue(80'h48000364030024701802);
            wd=(3-i)<<22; issue(80'hc8000364030026701802);
            wd_drive=0;
            issue(80'h48000364030034701803);
            if(wbus[25:24]!==i[1:0]) $fatal(1,"CRAR %h",wbus);
            issue(80'hc8000364030036701803);
            if(wbus[25:24]!==~i[1:0]) $fatal(1,"TRAR %h",wbus);
        end
        // ECKAB 06E, iterations 5 and 6. Command status bit 6
        // follows the halt latch independently of bit 7.
        wd_drive=1; wd='hc00000; issue(80'h48000364030024701802);
        wd='h100000; issue(80'h08005be403082c701803);
        wd_drive=0; issue(80'h4800036403003c701804);
        if(wbus[23:22]!==1) $fatal(1,"CON halt not set");
        wd_drive=1; wd='hc00000; issue(80'h48005be4030c2c701803);
        wd_drive=0; issue(80'h4800036403003c701804);
        if(wbus[23:22]!==2) $fatal(1,"CON cold status");
        // 066. The first destination after RET.DINH must be suppressed.
        issue(80'hc8405b70030004701802);
        issue(80'hc8000364030004705803);
        issue(80'hc80003640f0004701804);
        if(probe_dinh_l!==0) $fatal(1,"missing inhibit");
        diagnostic_word=80'h0840e770030004701805; #1;
        if(commit!==0 || cpu.dcs_advance!==1 || parity_error!==0) $fatal(1,"retry clocks");
        tick();
        issue(80'h48005be4030004701806);
        if(wbus!==0 || probe_dinh_l!==1) $fatal(1,"RTEMP0 %h",wbus);
        // TD 2-134, ECKAC4 lines 6242–6260. WRITE.SEC uses
        // the previous size, even though the second order says LONG.
        reset=1; tick(); reset=0;
        force cpu.rbus=32'h89abcdef;
        for(integer width=0;width<3;width++) begin
            force cpu.va=0;
            diagnostic_word=width==0 ? 80'hc8005be400d85d801808 :
                            width==1 ? 80'h88005be401d85d801808 :
                                       80'h88005be402d85d801808;
            tick(); ready=1; tick(); ready=0; tick();
            release cpu.va;
            for(integer offset=0;offset<4;offset++) begin
                force cpu.va=offset;
                diagnostic_word=80'hc8005be4021054a0180a;
                tick();
                if(cpu.memory_request!==1 || cpu.memory_write!==1 ||
                   cpu.memory_lanes!==(width<2 || offset<2 ? 4'h1 : offset==2 ? 4'h3 : 4'h7) ||
                   cpu.memory_write_data!==32'h89abcdef)
                    $fatal(1,"second write %d %d mask %h data %h",width,offset,cpu.memory_lanes,cpu.memory_write_data);
                ready=1; tick(); ready=0; tick();
            end
        end
        release cpu.rbus; release cpu.va;
        // ECKAC4 6366–6375. The read-lock runs concurrently with
        // unrelated microorders. Exercise both release and expiry.
        for(integer expire=0;expire<2;expire++) begin
            reset=1; tick(); reset=0;
            peer=1; issue(80'hc8000364030004701801); peer=0;
            force cpu.va=32'h100;
            diagnostic_word=80'h88000364020005301808; tick();
            if(cpu.memory_request!==0 || !cpu.memory_read_lock) $fatal(1,"lock escaped");
            tick(); release cpu.va;
            if(!cpu.lock_waiting) $fatal(1,"read lock did not issue");
            repeat(4) issue(80'hc8000364030004701801);
            if(!expire) begin
                unlock=1; tick(); unlock=0;
                if(!cpu.memory_request || cpu.memory_address!==32'h100 || !cpu.memory_read_lock)
                    $fatal(1,"lock address lost");
                ready=1; tick(); ready=0; tick();
                if(cpu.mdr!==32'h44332211 || cpu.lock_waiting || cpu.nxm)
                    $fatal(1,"lock release MDR %h",cpu.mdr);
            end else begin
                repeat(251) issue(80'hc8000364030004701801);
                if(cpu.cpu_next!==14'h28 || cpu.memory_request)
                    $fatal(1,"lock timeout vector %h",cpu.cpu_next);
                tick();
                if(cpu.peer_lock_granted || cpu.lock_waiting || !cpu.nxm || !cpu.bus_error || !cpu.vector_written)
                    $fatal(1,"lock timeout status");
            end
        end
        // FPA17 and ECKAB DF/E0. The accelerator starts at
        // IRD1TEST, stalls an early read and accepts a paired transfer.
        reset=1; tick(); reset=0; absent=0;
        force cpu.available=1; force cpu.stream=32'h40;
        issue(80'h48000364170004701806);
        release cpu.stream; release cpu.available;
        diagnostic_word=80'h68000364030004741806; #1;
        if(commit!==0 || !cpu.fp_read) $fatal(1,"missing FPA stall");
        issue(80'h48000364030004711807);
        force cpu.mbus=32'haaaaaaaa;
        wd_drive=1; wd=32'haaaaaaaa;
        issue(80'hc8005be4030004731808);
        release cpu.mbus; wd_drive=0;
        diagnostic_word=80'h68000364030004741809; #1;
        repeat(40) if(!commit) tick();
        if(commit!==1 || wbus!==32'haaaaab2a)
            $fatal(1,"FP paired sum %h valid %b",wbus,cpu.fp_valid);
        tick();
        // ECKAB E1. Overflow must take the UTR path without
        // retiring the read or losing the reason for the fault.
        force cpu.available=1; force cpu.stream=32'h40;
        issue(80'h48000364170004701806);
        release cpu.stream; release cpu.available;
        issue(80'hc8000364030004711806);
        force cpu.mbus=32'hffffffff;
        wd_drive=1; wd=32'hffffffff;
        issue(80'hc8005be4030004731807);
        release cpu.mbus; wd_drive=0;
        diagnostic_word=80'he8000364030004741808; #1;
        repeat(40) if(!cpu.fp_valid) tick();
        if(cpu.cpu_next!==14'h2c || cpu.probe_trap!==1 || commit!==0)
            $fatal(1,"FP fault %h trap %b commit %b",cpu.cpu_next,cpu.probe_trap,commit);
        tick();
        diagnostic_word=80'h4800036403000670180b; #1;
        if(wbus!==3) $fatal(1,"FPTCR %h",wbus);
        tick();
        // ECKAB E2. CVTFB of 256 with IV set returns 100 on
        // WBUS, then requests arithmetic service after IRD1TEST.
        reset=1; tick(); reset=0;
        cpu.control.bank0[18]=80'h486b0364230006700ff8;
        wd_drive=1; wd=32'h20;
        issue(80'h88005bf4030000701806);
        wd_drive=0;
        force cpu.available=1; force cpu.stream=32'h48;
        issue(80'hc8000364170004701807);
        force cpu.mbus=32'h4480;
        issue(80'h08010364030004711808);
        issue(80'h88010364030004711809);
        release cpu.mbus;
        diagnostic_word=80'h6800036403000474180a; #1;
        repeat(40) if(!commit) tick();
        if(commit!==1 || wbus!==256) $fatal(1,"CVTFB %h",wbus);
        tick();
        force cpu.stream=0;
        issue(80'hc800036417000470180b);
        release cpu.stream; release cpu.available;
        diagnostic_word=80'h4800036403000470180c; #1;
        if(cpu.cpu_next!==14'h12 || cpu.probe_service!==1 || cpu.probe_trap!==0)
            $fatal(1,"FP service %h",cpu.cpu_next);
        tick(); tick();
        if(cpu.fp_trap_pending!==0) $fatal(1,"FP service retrigger");
        // ECKAB 095 iteration 8, byte ALU overflow with IR=48.
        reset=1; tick(); reset=0;
        force cpu.available=1; force cpu.stream=32'h48;
        issue(80'h48000364170004701809);
        release cpu.stream; release cpu.available;
        force cpu.rbus=32'hff;
        issue(80'h08005be5030c0470180a);
        force cpu.rbus=0;
        issue(80'h8800039000050470180b);
        release cpu.rbus;
        if(cpu.nzvc[1]!==1) $fatal(1,"CCC lost ALU overflow with idle FPA");
        // ECKAB E6. A decoded CVTLF inhibits CPU zero even before
        // any input is transferred to the installed accelerator.
        force cpu.available=1; force cpu.stream=32'h4e;
        issue(80'h48000364170004701809);
        release cpu.stream; release cpu.available;
        force cpu.rbus=32'hffff0000;
        issue(80'h88005be401090470180b);
        release cpu.rbus;
        if(cpu.nzvc[2]!==0) $fatal(1,"FPA decode failed to inhibit CPU zero");
        // ECKAB E7. The first MBUS tick starts the sequencer.
        // Order 5 drives the saved condition codes without FPAWAIT.
        for(integer negative=0;negative<2;negative=negative+1) begin
            reset=1; tick(); reset=0;
            force cpu.available=1; force cpu.stream=32'h76;
            issue(80'h48000364170004701805);
            release cpu.stream; release cpu.available;
            force cpu.mbus=emod_bus;
            emod_bus='h4080; issue(80'hc8000364030004711806);
            emod_bus=negative ? 'hc080 : 0; issue(80'h48000364030004711807);
            emod_bus=0; issue(80'h48000364030004711808);
            release cpu.mbus;
            issue(80'h68000364030004741809);
            diagnostic_word=80'h4800036403000475180a; #1;
            if(wbus!==(negative ? 8 : 4)) $fatal(1,"FPA.CC %h",wbus);
        end
        emod_pair(0,0,0,0,0);
        emod_pair('h4000,0,'h4000,0,'h3f80);
        emod_pair('h40c0,0,'h4080,1,'h4000);
        emod_pair('hc0c0,0,'h4080,-1,'hc000);
        emod_pair('h4080,'h80,'h4080,1,'h3480);
        tick(); absent=1;
        // ECKAB 09B, GA750 p.92. The request survives until the
        // read phase of IE.ATCR, even with DCS selected at departure.
        reset=1; tick(); reset=0;
        cpu.control.bank0[17]=80'h086b036403000e700f84;
        force cpu.ir=8'h58;
        force cpu.psw_controls=4'h2;
        issue(80'h0800036403008e70180a);
        release cpu.ir; release cpu.psw_controls;
        force cpu.available=1; force cpu.stream=32'h50505000;
        issue(80'hc800036417000470180b);
        release cpu.stream; release cpu.available;
        diagnostic_word=80'h4800036403000470180c; #1;
        if(cpu.cpu_next!==14'h11 || !cpu.overflow_pending)
            $fatal(1,"arithmetic service %h",cpu.cpu_next);
        tick();
        if(cpu.vector_atcr_read!==1 || cpu.overflow_pending!==1)
            $fatal(1,"missing ATCR read phase");
        tick();
        if(cpu.overflow_pending!==0 || cpu.vector_atcr_read!==0)
            $fatal(1,"ATCR read did not clear request");
        // ECKAC 07F. An I/O operand inhibits interrupt presentation
        // across a corrected RAM read until the instruction fetch.
        reset=1; tick(); reset=0;
        wd_drive=1; wd=32'h00f20004; issue(80'h4800036403004a701806);
        wd_drive=0;
        diagnostic_word=80'h48000364030004001804; tick();
        if(!cpu.data_request || cpu.memory_address!==32'h00f20004)
            $fatal(1,"CSR read %h",cpu.memory_address);
        ready=1; tick(); ready=0; tick();
        wd_drive=1; wd=0; issue(80'h4800036403004a701806);
        wd_drive=0;
        corrected=1;
        read_order(80'h48000364030004001804,32'h44332211);
        corrected=0; #1;
        if(!cpu.crd_pending || !cpu.crd_request || cpu.probe_irq_l!==1)
            $fatal(1,"CRD inhibit %b %b %b",cpu.crd_pending,cpu.crd_request,cpu.probe_irq_l);
        force cpu.available=1;
        force cpu.stream=32'h50505000;
        issue(80'h48000364170004701806);
        release cpu.stream; release cpu.available;
        diagnostic_word=80'hc8000364030004701807; #1;
        if(cpu.cpu_next!==14'h3c || cpu.probe_irq_l!==0)
            $fatal(1,"CRD vector %h",cpu.cpu_next);
        tick();
        if(cpu.crd_pending) $fatal(1,"CRD acknowledge");
        // ECKAC 07A orders 0D–11. An unanswered write raises WEIR
        // at the next service window, without poisoning MDR.
        reset=1; tick(); reset=0;
        force cpu.va=32'h00f10000;
        nxm=1; diagnostic_word=80'hc800036403000480180e; tick(); #1;
        if(!cpu.memory_request || !cpu.memory_write) $fatal(1,"WRITE.PHY");
        tick(); nxm=0; release cpu.va;
        repeat(2) issue(80'hc8000364030004701801);
        if(!cpu.nxm || !cpu.bus_error || !cpu.we_pending || cpu.mdr_fault)
            $fatal(1,"write error status");
        force cpu.available=1;
        force cpu.stream=32'h50505000;
        issue(80'h48000364170004701806);
        release cpu.stream; release cpu.available;
        diagnostic_word=80'hc8000364030004701807; #1;
        if(cpu.cpu_next!==14'h3e || cpu.probe_vector!==7)
            $fatal(1,"WEIR vector %h %h",cpu.cpu_next,cpu.probe_vector);
        tick();
        if(cpu.we_pending || !cpu.nxm) $fatal(1,"WEIR acknowledge");
        // UBI14/15 and DC630. Ignore the initial ACLO pulse, then
        // capture ACLO when RSBC coincides with its second M clock.
        reset=1; tick(); reset=0;
        aclo=1; repeat(2) issue(80'hc8000364030004701801);
        if(cpu.power_pending!==0) $fatal(1,"ACLO during init");
        aclo=0; repeat(2) issue(80'hc8000364030004701801);
        aclo=1; issue(80'hc8000364030004701801);
        issue(80'h4d800364030004701802);
        if(cpu.power_pending!==1 || cpu.probe_irq_l!==0) $fatal(1,"missing SPFI");
        force cpu.available=1;
        force cpu.stream=32'h50505000;
        issue(80'h48000364170004701806);
        release cpu.stream;
        release cpu.available;
        diagnostic_word=80'hc8000364030004701807; #1;
        if(cpu.cpu_next!==14'h3f || cpu.probe_vector!==15) $fatal(1,"power vector %h",cpu.cpu_next);
        tick();
        repeat(2) issue(80'hc8000364030004701801);
        if(cpu.power_pending!==0) $fatal(1,"held ACLO retriggered");
        aclo=0; repeat(2) issue(80'hc8000364030004701801);
        aclo=1; repeat(2) issue(80'hc8000364030004701801);
        if(cpu.power_pending!==1) $fatal(1,"second SPFI");
        diagnostic_word=80'hc8000364030004701801;
        rdm_vector=1; tick(); rdm_vector=0; tick();
        if(cpu.mdr!==32'h0002a55a || cpu.vector_written!==1)
            $fatal(1,"CMI write vector");
        // IANDE.MIC MICRO VECTOR? after rollback, independent of IRD.
        force cpu.ipl=0;
        force cpu.power_pending=0;
        force cpu.timer_irq=0;
        force cpu.console_irq=1;
        force cpu.br5_vector=0;
        diagnostic_word=80'hc90003647b0004708038; #1;
        if(cpu.int_check!==0 || cpu.cpu_next!==14'h39) $fatal(1,"serial microvector %h",cpu.cpu_next);
        force cpu.br5_vector=10'h1fc; #1;
        if(cpu.cpu_next!==14'h3a) $fatal(1,"BR5 priority");
        force cpu.timer_irq=1; #1;
        if(cpu.cpu_next!==14'h3b) $fatal(1,"timer priority");
        force cpu.ipl=5'h18; #1;
        if(cpu.cpu_next!==14'h38) $fatal(1,"masked interrupt");
        // IANDE.MIC p.916 acknowledges WEIR before checking for
        // a second error during machine-check stack construction.
        force cpu.ipl=5'h1c; cpu.we_pending=1;
        diagnostic_word=80'h480003647b0004708ecf; #1;
        if(!commit || cpu.irq_code!==6) $fatal(1,"missing write interrupt");
        tick();
        if(cpu.we_pending!==0) $fatal(1,"write interrupt repeated");

        // GA750 ADK REPLACE. Ignore wait clocks, unblocked prefetch
        // and speculative memory traffic. CLKX changes the phase.
        force cpu.tbgdr=8; tick();
        if(cpu.replace_group!==0) $fatal(1,"force group zero");
        force cpu.tbgdr=0;
        force cpu.prefetch=1; force cpu.stream_op=1; force cpu.available=0;
        force cpu.order_complete=0;
        repeat(5) tick();
        if(cpu.replace_group!==0) $fatal(1,"wait changed group");
        ready=1; tick(); ready=0;
        if(cpu.replace_group!==1) $fatal(1,"blocked refill phase");
        force cpu.available=1; ready=1; tick(); ready=0;
        if(cpu.replace_group!==1) $fatal(1,"unblocked fetch changed phase");
        force cpu.order_complete=1; tick();
        if(cpu.replace_group!==0) $fatal(1,"missing CLKX phase");
        force cpu.tbgdr=12; repeat(2) tick();
        if(cpu.replace_group!==1) $fatal(1,"force group one");
        $display("PASS DCS return inhibit and independent DC611 address latches");
        $finish;
    end
endmodule
