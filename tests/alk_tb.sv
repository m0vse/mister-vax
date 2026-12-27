// ECKAB1.MAR lines 1490-1513, plus distinct M and D to check Q.
module alk_tb;
    reg clk=0,reset=1;
    reg external_drive=0;
    reg [5:0] external_low=0;
    reg [79:0] word=0;
    wire [31:0] wbus,d,q;
    wire driven;
    reg [31:0] m=32'h11223380,r=32'h12345678;
    ka750_flow dut(.resolved_wbus(external_drive ? {26'b0,external_low} : wbus),.clk(clk),.reset(reset),.execute(1'b1),.word(word),
        .fpa_present(1'b0),.pc_after_stream(0),.mbus(m),.rbus(r),
        .console_data(0),.memscr(0),.status_data(0),.tu58_data(0),
        .but_code(6'b0),.wbus(wbus),.d(d),.q(q),.driven(driven));
    task tick;
        begin #1;clk=1;#1;clk=0;#1;end
    endtask
    integer i,j;
    reg [31:0] patterns[0:5];
    reg [31:0] previous_d;
    initial begin
        tick();reset=0;
        for(i=0;i<6;i=i+1) begin
            word=80'h78002aaaaaaa84701802;tick();
            word=80'h0800004703d404701803;
            word[57:56]=i%3;
            word[52]=i>=3;
            word[41:40]=0;
            #1;
            if(!driven || wbus!==32'haaaaaaaa) $fatal(1,"WX_R %d",i);
            tick();
            if(d!==(i>=3 ? 32'haaaaaaaa : 0)) $fatal(1,"D %d",i);
            if(q!==(i%3==0 ? 32'h11223380 : i%3==1 ? 32'hffffff80 :
                    i==2 ? 0 : 32'haaaaaaaa)) $fatal(1,"Q %d %h",i,q);
        end
        patterns[0]='haaaaaaaa;patterns[1]='h55555555;
        patterns[2]='h33333333;patterns[3]='h0f0f0f0f;
        patterns[4]='h00ff00ff;patterns[5]='h0000ffff;
        for(i=0;i<6;i=i+1) begin
            for(j=0;j<3;j=j+1) begin
                word[77:76]=3;word[62:31]=~patterns[i];tick();
                word=80'h080003c703d404701803;tick();
                if(q!==patterns[i]) $fatal(1,"Q from LONLIT");
                previous_d=d;
                word[57:48]=j==0 ? 10'h2c7 : j==1 ? 10'h2d7 : 10'h0d7;
                #1;
                if(!driven || wbus!==patterns[i]) $fatal(1,"old Q");
                tick();
                if(q!==(j==2 ? 32'h11223380 : previous_d) ||
                   d!==(j==0 ? previous_d : patterns[i])) $fatal(1,"Q/D exchange");
            end
            word[77:76]=3;word[62:31]=~patterns[i];tick();
            word=80'h0800025703d404701803;tick();
            word[57:48]=10'h247;tick();
            word[57:48]=10'h2c7;#1;
            if(wbus!==patterns[i]) $fatal(1,"LONLIT to D to Q");
        end
        // ECKAB 01B QSI and 01D packed subtraction with DQ1=Q.
        word=80'h080003e5031004701800; r=32'haaaaaaaa; tick();
        word[63:48]=16'h1042; tick();
        if(q!==32'h55555555) $fatal(1,"Q left with one");
        word[63:48]=16'h0043; tick();
        if(q!==32'h2aaaaaaa) $fatal(1,"Q right with zero");
        m=32'hb1b1b1b1; r=32'hc0c0c0c0; word[63:48]=16'h0005;tick();
        if(q!==32'h91909090) $fatal(1,"BCD subtract Q %h",q);
        // TD p.273, negative divisor. Capture carry in Q on setup.
        m=32'he0000000; r=32'hf0000000; word[63:48]=16'h0057; tick();
        word[63:48]=16'h027e;word[41:40]=2;tick();
        if(d!==32'hc0000001 || q!==32'hc0000001) $fatal(1,"DIVSLOW %h %h",d,q);
        word[63:48]=16'h02d1; #1;
        if(wbus!==32'h80000002) $fatal(1,"D + Q");
        r=32'h80000000;word[63:48]=16'h0057;tick();
        word[63:48]=16'h622a;#1;
        if(wbus!==32'hc0000000) $fatal(1,"ALUSHF WBUS30 %h",wbus);
        r=32'hffffffff;word[63:48]=16'h5a7e;tick();
        if(dut.alu_so!==1) $fatal(1,"ALUCI before ALUS0");
        // A shift captures ASIO even if D and Q are not written.
        m=0;word[63:48]=16'h0057;tick();word[63:48]=16'h5998; m=1; #1;
        if(!driven || dut.serial_out!==0) $fatal(1,"XM.Q shift out");
        // MP01024 DPM10, ECKAB 31 vector 6. Carry and sign differ.
        reset=1;tick();reset=0;
        word[63:48]=16'h0057; m=64; r=32'hc0000000; tick();
        word[63:48]=16'h027e; tick();
        // ROT=0 admits the saved shift bit. ROT=3B clocks the
        // position/size logic and forces the shift input low (TD 2-195).
        word[63:48]=16'h027f; r=0; tick();
        if(q!==32'h102 || d!==1) $fatal(1,"DIVDA D=%h Q=%h",d,q);
        reset=1;tick();reset=0;
        word[63:48]=16'h0057; m=64; r=32'hc0000000; tick();
        word[63:48]=16'h027e; tick();
        word[63:48]=16'hee7f; r=0; tick();
        if(q!==32'h102 || d!==0) $fatal(1,"DIVDA ROT load D=%h Q=%h",d,q);
        // SRK must sample WD even while its own output is disabled.
        external_drive=1; external_low=6'h27;
        word[63:48]=16'hbf64;tick();
        external_low=2;word[63:48]=16'hff64;tick();
        external_drive=0;word[63:48]=16'hb347;#1;
        if(wbus!==32'h37) $fatal(1,"PL43 preserves PL5 and PL2:0 %h",wbus);
        word[77:76]=1;word[63:48]=16'he747;#1;
        if(wbus!==32'hffffffff) $fatal(1,"MINUS1 %h",wbus);
        // ECKAB 05F and 062. Exercise all eight FPLIT input lanes
        // and distinguish the two four-digit halves of CVTNP.
        word=80'h08007b4703d804701803; m=32'haaaaaaaa; #1;
        if(wbus!==32'h4aa0) $fatal(1,"FPLIT %h",wbus);
        m=32'h55555555; #1;
        if(wbus!==32'h4550) $fatal(1,"FPLIT %h",wbus);
        word[63:48]=16'h7f47;word[39:34]=1; m=0; r='1; #1;
        if(wbus!==32'hffff0000) $fatal(1,"CVTNP %h",wbus);
        // ECKAB B7. PHB sees WD on WBUS even while the ALP is idle.
        external_drive=1;external_low=6'h2a;
        word=80'hc8000364030030701803;tick();
        external_drive=0;word=80'hc8000364030038701804;#1;
        if(wbus[5:0]!==6'h2a) $fatal(1,"PHB flags %h",wbus);
        external_drive=1;external_low=6'h2a;
        word=80'h46800364030010701803;tick();
        external_drive=0;word=80'hc8000364030018701804;#1;
        if(wbus!==42) $fatal(1,"PHB step counter %h",wbus);
        // ECKAC 008, line 1153. VA receives WD via WBUS.
        external_drive=1;word=80'hc800036403004a701802;tick();
        if(dut.va!==42) $fatal(1,"external VA load %h",dut.va);
        external_drive=0;
        // ALUSHF/ONE clocks one bit on setup, then two on MULFAST.
        reset=1;tick();reset=0;word[41:40]=0;word[63:48]=16'h1279;
        tick();tick();
        if(q!==32'he0) $fatal(1,"QSIO7 %h",q);
        // DC614 Table 3. Exercise the latches through the external
        // WBUS port, including positions with PL<5> and carry out.
        external_drive=1;
        for (i=0;i<64;i=i+1) begin
            word=0;word[63:58]=6'h2f;external_low=i[5:0];tick();
            for (j=0;j<64;j=j+1) begin
                word[63:58]=6'h2d;external_low=j[5:0];tick();
                word[63:58]=6'h06;#1;
                if(dut.srk_status!=={j==0,((i&31)+j)>32})
                    $fatal(1,"SRK position %0d length %0d",i,j);
            end
        end
        $display("PASS ECKAB 009, 00C and 00D ALPCTL R, D and Q paths");
    end
endmodule
