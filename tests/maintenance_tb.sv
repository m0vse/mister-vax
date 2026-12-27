// ECKAA scans 39-41. Exercise the bus separately from the 8085.
module maintenance_tb;
    wire cmi_req,cmi_wr;
    wire [31:0] cmi_ma,cmi_md;
    reg cmi_done=0,cmi_fault=0;
    reg [31:0] cmi_in=0;
    reg clk=0, reset=1, write=0;
    reg [15:0] address=0;
    reg [7:0] data=0;
    wire [13:0] cs_bus,trap_address;
    wire execute,dcs_selected,enabled,parity_fault;
    reg [3:0] probe_vector=4'h5;
    reg probe_irq_l=1,probe_timer_l=1;
    reg probe_trap=1,probe_init_l=1,probe_dinh_l=0,probe_gen_dest_l=1;
    reg probe_service=0,probe_halt=0;
    reg probe_force_tb_l=1,probe_force_cache_l=0;
    reg probe_mbus15_l=0,probe_xb=0,probe_cm=0,probe_dst_rmode=0,probe_ld_osr_l=1,probe_ird1=0,probe_fetch=0;
    reg [1:0] probe_dsize=0,probe_isize_l=3;
    wire [79:0] diagnostic_word;
    reg retired=1;
    reg [13:0] micro_address='h966;
    reg override_next=0;
    wire [13:0] cpu_next=override_next ? 14'h1800 : micro_address;
    wire [31:0] wd;
    wire drive;
    reg [31:0] other=32'h01234567;
    wire [31:0] wbus=drive ? wd : other;
    wire [7:0] read_byte,clock_address,control_byte,status;
    wire ccs_scan;
    wire [13:0] scan_address;
    wire [79:0] scan_word=80'h9862db24032f84700ff1;
    reg scan_error=0;
    always @(posedge clk) scan_error<=scan_address==14'h801;
    ka750_maintenance dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task store(input [15:0] a, input [7:0] b);
        begin address=a; data=b; write=1; tick(); write=0; end
    endtask
    task check(input [31:0] value);
        for(integer i=0;i<4;i=i+1) begin
            address=16'hf830+i; #1;
            if(read_byte!==value[8*i+:8]) $fatal(1,"WH %h byte %d",read_byte,i);
        end
    endtask
    initial begin
        tick(); reset=0;
        check(0);
        // ECKAC 074. The same four MH bytes capture either driver.
        for(integer j=0;j<4;j++) begin
            store('hf810+j,8'h80+j);
            store('hf814+j,8'h42-j);
        end
        for(integer source=0;source<2;source++) begin
            store('hf81d,source ? 'h41 : 'h81);
            store('hf81d,source ? 'h61 : 'ha1);
            store('hf81d,1);
            for(integer j=0;j<4;j++) begin
                address='hf818+j; #1;
                if(read_byte!==(source ? 8'h42-j : 8'h80+j)) $fatal(1,"MH byte %d",j);
            end
        end
        check(0);
        // ECKAC 075/078. Stall the responder and hold the 8085 write
        // across completion to check that a single strobe issues once.
        store('hf813,'hf8);
        store('hf81c,'h68);
        write=1; repeat(4) tick();
        if(!cmi_req || !cmi_wr || cmi_ma!==32'hf8828180 || cmi_md!==32'h3f404142)
            $fatal(1,"CMI request changed");
        cmi_done=1; tick(); cmi_done=0; tick(); write=0; tick();
        if(cmi_req || status[5:3]!==7) $fatal(1,"CMI write response");
        store('hf81c,1); tick();
        if(status[5:3]!==0) $fatal(1,"CMI clear");
        store('hf813,0);
        store('hf81c,'h48);
        if(!cmi_req || cmi_wr) $fatal(1,"CMI read");
        cmi_in=32'h12345678; cmi_done=1; tick(); cmi_done=0;
        if(status[5:3]!==6) $fatal(1,"CMI read response");
        store('hf813,'hf8);
        store('hf81c,'h68);
        cmi_fault=1; cmi_done=1; tick(); cmi_done=0; cmi_fault=0;
        if(status[5:3]!==4 || cmi_req) $fatal(1,"CMI NXM");
        address='hf818; #1;
        if(read_byte!==8'h78) $fatal(1,"NXM corrupted MH");
        store('hf81c,1); tick();
        store('hf82c,'h78); store('hf82d,'h56); store('hf82e,'h34); store('hf82f,'h12);
        store('hf81d,'h15);
        if(wbus!==32'h12345678) $fatal(1,"WD order");
        store('hf81d,'h1d); store('hf81d,'h15); store('hf81d,'h05);
        if(drive!==0) $fatal(1,"WD still enabled");
        check('h12345678);
        store('hf81d,'h0d); check(other);
        other=32'h89abcdef; store('hf81d,'h0d); check('h01234567);
        store('hf81d,'h05); store('hf81d,'h0d); check(other);
        // Stream two DCS rows across the 6-bit wrap. WD drives WH on
        // the first M clock and the second row stops the clock.
        store('hf81d,5);
        store('hf801,63);
        store('hf800,'hcf);
        repeat(10) store('hf800,0);
        store('hf800,'hfb);
        repeat(10) store('hf800,'hff);
        store('hf801,63);
        if(control_byte!=='hcf) $fatal(1,"control byte alignment");
        store('hf802,0);
        tick();
        if(status[7] || clock_address!==63) $fatal(1,"first B clock");
        tick();
        if(clock_address!==0 || status[7]) $fatal(1,"wrap");
        retired=0;tick();tick();tick();
        if(!execute || clock_address!==0) $fatal(1,"CMI wait");
        retired=1;tick();
        if(clock_address!=='hc1 || !status[7]) $fatal(1,"STOP.CLOCK");
        check('h12345678);
        store('hf801,63);
        store('hf804,'hff);store('hf805,'h18);
        store('hf802,'hee);
        if(cs_bus!=='h18ff) $fatal(1,"inhibit");
        store('hf802,'hcc);tick();store('hf802,'hee);
        if(trap_address!==micro_address) $fatal(1,"early M clock");
        store('hf802,'hcc);tick();store('hf802,'hee);
        if(trap_address!=='h18ff) $fatal(1,"two ticks");
        store('hf804,0);store('hf802,'hac);tick();tick();
        if(trap_address!=='h1800 || !status[7]) $fatal(1,"single step");
        store('hf802,'h60);
        if(cs_bus!==micro_address) $fatal(1,"release");
        store('hf81e,'h40);store('hf81e,'h50);store('hf81e,'h40);
        if(status[7]) $fatal(1,"DC LOW clock");
        repeat(28) begin store('hf805,'h80);store('hf805,0);end
        if(status[0]!==1) $fatal(1,"VBUS DISABLE HI NEXT");
        repeat(11) begin store('hf805,'h80);store('hf805,0);end
        if(status[0]!==0) $fatal(1,"VBUS MSEQ INIT");
        // ECKAB scan 62, row 00 (NOP, NEXT/1802). Invert one
        // serial bit to check parity detection independently of execution.
        store('hf81e,0);
        // The serial VBUS shift above cleared CSAMR's high byte.
        // Select the DCS bank explicitly for this wiring test.
        store('hf805,'h18);
        for(integer flip=0;flip<2;flip=flip+1) begin
            store('hf801,0);store('hf800,'h77);
            for(integer k=0;k<10;k=k+1)
                store('hf800,(80'h01017404400405ca0060 >> (8*k)) ^ (k==0 && flip));
            store('hf801,0);store('hf802,'he8);
            store('hf81e,'h40);store('hf81e,0);
            if(parity_fault!==flip[0]) $fatal(1,"DCS parity");
            store('hf802,'ha8);tick();tick();
            if(!flip && diagnostic_word!==80'hc8000364030004701802) $fatal(1,"DCS wiring");
        end
        override_next=1;
        store('hf802,'h70); tick();
        if(execute || !dcs_selected || cs_bus!==14'h1800) $fatal(1,"stopped NEXT");
        override_next=0;
        // DPM21 parallel capture via the diagnostic control file alone.
        store('hf801,0);store('hf800,'h76);repeat(10) store('hf800,0);
        store('hf800,'h73);repeat(10) store('hf800,0);
        store('hf801,0);store('hf802,'hea);store('hf802,'ha8);tick();tick();
        probe_mbus15_l=1;probe_service=1;probe_halt=1;probe_xb=1;probe_fetch=1;probe_ird1=1;probe_ld_osr_l=0;probe_cm=1;probe_dst_rmode=1;probe_dsize=2;probe_isize_l=1;
        store('hf802,0);tick();tick();
        probe_irq_l=0;probe_timer_l=0;
        probe_trap=0;probe_init_l=0;probe_dinh_l=1;probe_vector=0;
        probe_force_tb_l=0;probe_force_cache_l=1;
        probe_mbus15_l=0;probe_service=0;probe_halt=0;probe_xb=0;probe_fetch=0;probe_ird1=0;probe_ld_osr_l=1;probe_cm=0;probe_dst_rmode=0;probe_dsize=1;probe_isize_l=2;
        for(integer bitno=0;bitno<40;bitno=bitno+1) begin
            if((bitno<2 || bitno==5 || bitno==34 || bitno==35 || bitno==3 || (bitno>=8 && bitno<=12) || bitno==13 || bitno==15 || bitno==27 || bitno==14 || bitno==7 || bitno==25 || bitno==28 || bitno==16 || bitno==24 || bitno==26 || bitno==30 || bitno==31 || bitno==32 || bitno==33 || bitno==36 || bitno==37) &&
               status[0]!==((bitno==0)||(bitno==5)||(bitno==34 || bitno==35)||(bitno==8)||(bitno==10)||(bitno==12)||(bitno==15)||(bitno==27)||(bitno==14)||(bitno==28)||(bitno==16)||(bitno==24)||(bitno==26)||(bitno==31)||(bitno==32)||(bitno==37))) $fatal(1,"VBUS size %d",bitno);
            store('hf805,'h80);store('hf805,0);
        end
        // ECKAA BURST_CLOCK. Drive CSAMR through the same comparator.
        store('hf81e,'h28);
        store('hf804,0);store('hf805,'h1a);
        // DCS address inhibit drives CSAMR without freezing the
        // previously loaded order (ECKAB6 DA first IRDX).
        store('hf801,63);store('hf802,'h80);tick();
        if(!execute || cs_bus!=='h1a00) $fatal(1,"forced burst datapath");
        tick();
        if(status[7] || trap_address!=='h1a00) $fatal(1,"DCS region");
        store('hf802,'he0);
        store('hf804,'h28);store('hf805,0);
        store('hf801,63);store('hf802,'h80);tick();tick();
        if(!status[7] || trap_address!=='h28) $fatal(1,"trap halt");
        store('hf804,'h30);store('hf802,'ha0);tick();tick();
        if(trap_address!=='h28) $fatal(1,"lost first vector");
        store('hf81e,'h08);store('hf802,'ha0);tick();tick();
        if(trap_address!=='h30) $fatal(1,"trap release");
        // ECKAB B4: the base word and DCS control latch share M CLK.
        store('hf81e,0);store('hf802,'he0);
        store('hf804,'hf6);store('hf805,'h0f);
        store('hf802,'he8);store('hf802,'ha8);
        if(!ccs_scan || scan_address!=='hff6) $fatal(1,"CCS address");
        tick();tick();
        if(diagnostic_word!==scan_word || cs_bus!=='hff6)
            $fatal(1,"forced base word");
        // Force an error at 0801 across the bank boundary. Check
        // the pipeline delay and CSBUF retention after DC LOW.
        store('hf802,'he0);store('hf804,'hfe);store('hf805,7);
        store('hf802,'hf8);store('hf81e,0);store('hf81e,'h48);
        repeat(10) tick();
        if(!parity_fault || ccs_scan || cs_bus!=='h803)
            $fatal(1,"PARCHK stop %h",cs_bus);
        store('hf81e,0); repeat(2) tick();
        if(cs_bus!=='h803) $fatal(1,"lost PARCHK address");
        reset=1; tick(); check(0);
        $display("PASS KC750 WD drive, WH edge capture and byte addressing");
        $finish;
    end
endmodule
