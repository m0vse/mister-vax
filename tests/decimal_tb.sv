module decimal_tb;
    reg clk=0, reset=1, external_enable=0;
    reg [13:0] external_address;
    wire [13:0] address;
    wire [31:0] pc, memory_address;
    wire [31:0] payload;
    wire [3:0] lanes;
    integer lane;
    wire memory_request, memory_write, parity_error, unsupported, commit;
    reg [31:0] ram[0:127];
    reg [1:0] delay_count=0;
    wire memory_ready=memory_request && delay_count==2;
    ka750_engine #(.IMAGE("build/init.hex")) cpu(
        .clk(clk), .reset(reset), .advance(1'b1), .external_enable(external_enable),
        .external_address(external_address), .boot_device(2'b11), .panel_action(2'b11),
        .panel_locked(1'b0), .panel_halt(1'b0), .aclo(1'b0), .rx_valid(1'b0), .rx_data(8'b0),
        .memscr(32'b0), .tu58_data(32'b0), .caer(4'b0), .memory_ready(memory_ready),
        .memory_nxm(1'b0), .memory_fault(1'b0), .memory_read_data(ram[memory_address[8:2]]),
        .memory_request(memory_request), .memory_write(memory_write), .memory_address(memory_address),
        .memory_write_data(payload), .memory_lanes(lanes),
        .pc(pc), .address(address), .commit(commit), .parity_error(parity_error), .unsupported(unsupported));
    always @(posedge clk) begin
        if(memory_ready && memory_write)
            for(lane=0;lane<4;lane=lane+1)
                if(lanes[lane]) ram[memory_address[8:2]][8*lane+:8]<=payload[8*lane+:8];
        if(reset || memory_ready) delay_count<=0;
        else if(memory_request) begin
            if(memory_address>=512) $fatal(1,"unexpected CMI access %h",memory_address);
            delay_count<=delay_count+1'b1;
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task enter(input [13:0] entry);
        begin external_enable=1; external_address=entry; tick(); external_enable=0; #1; end
    endtask
    integer i,n;
    // DECIMAL.MIC pp.649–650,681. Check state before reading the divisor.
    integer dividend,divisor;
    reg [3:0] dividend_sign;
    task setup(input integer a,b,c,offset,digits,input [3:0] sign);
        reg [127:0] magnitude, encoded, observed;
        integer pos, quotient;
        reg negative;
        reg fault;
        begin
            reset=1; fault=a>31 || b>31 || c>31;
            tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]='h58675627; ram[2]='h006b5a69;
            // Store the packed bytes most significant first, surrounded
            // by nonzero data to catch over-reads and bad lane selection.
            for(i=16;i<=20;i=i+1) ram[i]='habababab;
            magnitude=0;
            for(i=0;i<digits;i=i+1) magnitude[4*i+:4]=1+(i+2)%9;
            ram[24]=(dividend<<4)|dividend_sign;
            ram[32]='ha5a5a5a5;
            for(i=115;i<=120;i=i+1) ram[i]='hdeadcafe;
            if(a==1 && b==1 && c==1) magnitude=divisor;
            encoded={magnitude[123:0],sign};
            if(!fault) for(i=0;i<=a/2;i=i+1) begin
                pos=64+offset+a/2-i;
                ram[pos/4][8*(pos%4)+:8]=encoded[8*i+:8];
            end
            cpu.scratch[30]='hffff0000|a; cpu.scratch[31]=64+offset;
            cpu.scratch[32]='hffff0000|b; cpu.scratch[33]=96;
            cpu.scratch[34]='hffff0000|c; cpu.scratch[35]=128; cpu.scratch[38]=480;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<250 && address!=='h13c0 && address!=='hff8;n=n+1) begin
                if($test$plusargs("trace") && commit)
                    $display("%h pc %h w %h q %h d %h va %h count %d",address,pc,cpu.wbus,cpu.q,cpu.d,cpu.va,cpu.ird_count);
                if(parity_error!==0 || unsupported===1 || !cpu.present) $fatal(1,"DIVP at %h",address);
                tick();
            end
            if(pc!==11 || address!==(fault ? 14'hff8 : 14'h13c0) || cpu.fpd!==!fault)
                $fatal(1,"lengths %d %d %d at %h PC %h FPD %b",a,b,c,address,pc,cpu.fpd);
            if(!fault && (cpu.scratch[24]!=='h05000000 || cpu.scratch[25]!==64+offset ||
               cpu.scratch[27]!==96 || cpu.scratch[29]!==128 || cpu.nzvc!=={3'b0,c[0]} ||
               cpu.scratch[4]!==a || cpu.scratch[5]!==b || cpu.scratch[6]!==c/2 || cpu.d!==a/2 ||
               cpu.va!==65+offset+a/2 || cpu.scratch[28]!==(a<<16)))
                $fatal(1,"lengths %d %d %d R0 %h R1 %h R3 %h R5 %h CC %h temps %h %h %h D %h",
                    a,b,c,cpu.scratch[24],cpu.scratch[25],cpu.scratch[27],cpu.scratch[29],
                    cpu.nzvc,cpu.scratch[4],cpu.scratch[5],cpu.scratch[6],cpu.d);
            if(!fault) begin
                for(n=0;n<20 && (address=='h13c0 || address=='h13c1);n=n+1) begin
                    if(unsupported || !cpu.present || parity_error) $fatal(1,"read setup at %h",address);
                    tick();
                end
                if(address!==(a<8 ? 'h1080+a/2 : 'h1084) || cpu.step_count!==((a/2-4)&31))
                    $fatal(1,"divisor length %d branch %h count %d",a,address,cpu.step_count);
                for(i=0;i<4;i=i+1) cpu.scratch[i]='hdeadbeef;
                for(n=0;n<300 && address!=='h1093 && address!=='h1094;n=n+1) begin
                    if($test$plusargs("trace") && commit)
                        $display("%h w %h va %h tmp %h %h %h %h d %h R2 %h alus %b",address,cpu.wbus,cpu.va,
                            cpu.scratch[0],cpu.scratch[1],cpu.scratch[2],cpu.scratch[3],cpu.d,cpu.scratch[26],cpu.flow.alus);
                    if(address=='h13ce && cpu.flow.alus!=={(sign==11 || sign==13),~|magnitude[27:0]})
                        $fatal(1,"divisor sign %h magnitude %h ALUS %b",sign,magnitude,cpu.flow.alus);
                    if(unsupported || !cpu.present || parity_error) $fatal(1,"normalize at %h",address);
                    tick();
                end
                if(digits!=0) begin
                    // RTEMP8..11 hold the shifted divisor in memory order.
                    for(i=0;i<16;i=i+1)
                        observed[8*i+:8]=cpu.scratch[16+i/4][8*(3-i%4)+:8];
                    if(address!=='h1093 || observed!==magnitude || cpu.scratch[26]!==digits ||
                       cpu.flow.alus[1]!==((sign==11)||(sign==13)))
                        $fatal(1,"len %d result %h expected %h R2 %h at %h",a,observed,magnitude,cpu.scratch[26],address);
                    if(a==1 && b==1 && c==1) begin
                        for(n=0;n<250 && address!=='h130f;n=n+1) begin
                            if($test$plusargs("trace") && commit)
                                $display("%h pc %h w %h va %h d %h q %h tmp %h %h %h %h",address,pc,cpu.wbus,cpu.va,cpu.d,cpu.q,cpu.scratch[0],cpu.scratch[1],cpu.scratch[2],cpu.scratch[3]);
                            if(unsupported || !cpu.present || parity_error) $fatal(1,"stack at %h",address);
                            tick();
                        end
                        if(address!=='h130f || pc!==97 || cpu.scratch[38]!==464 || ram[119]!==(dividend<<24) ||
                           {ram[116],ram[117],ram[118]}!==96'b0 ||
                           ram[115]!=='hdeadcafe || ram[120]!=='hdeadcafe ||
                           cpu.scratch[1]!==ram[24] || cpu.scratch[2]!==!(sign==11 || sign==13) ||
                           cpu.va!==128 || cpu.scratch[4]!==0 || !cpu.flow.flag3 || !cpu.flow.flag2)
                            $fatal(1,"stack at %h pc %h sp %h stack %h",address,pc,cpu.scratch[38],ram[119]);
                        quotient=dividend/divisor;
                        negative=quotient!=0 && ((sign==11 || sign==13) != (dividend_sign==11 || dividend_sign==13));
                        for(n=0;n<250 && address!=='h131e;n=n+1) begin
                            if($test$plusargs("trace") && commit)
                                $display("ML %h pc %h w %h m8 %h digit %h alu %b carry %b",address,pc,cpu.wbus,cpu.scratch[8],cpu.scratch[0],cpu.flow.alus,cpu.flow.alkc);
                            if(unsupported || !cpu.present || parity_error) $fatal(1,"loop at %h",address);
                            tick();
                        end
                        if(address!=='h131e || cpu.scratch[0]!==(quotient<<4) || cpu.scratch[8]!==((dividend%divisor)<<24))
                            $fatal(1,"quotient %h at %h",cpu.scratch[0],address);
                        for(n=0;n<100 && address!=='h310;n=n+1) begin
                            if($test$plusargs("trace") && commit)
                                $display("END %h pc %h w %h nzvc %h ram %h",address,pc,cpu.wbus,cpu.nzvc,ram[32]);
                            if(unsupported || !cpu.present || parity_error) $fatal(1,"exit at %h",address);
                            tick();
                        end
                        if(address!=='h310 || pc!==13 || cpu.fpd!==0 || cpu.scratch[38]!==480 ||
                           cpu.scratch[24]!==0 || cpu.scratch[26]!==0 || cpu.scratch[28]!==0 ||
                           cpu.nzvc!==(negative ? 8 : quotient==0 ? 4 : 0) ||
                           ram[32]!==('ha5a5a500|(quotient<<4)|(negative ? 13 : 12)))
                            $fatal(1,"DIVP exit %h PC %h CC %h result %h",address,pc,cpu.nzvc,ram[32]);
                    end
                end else begin
                    if(address!=='h1094 || cpu.fpd!==0 || cpu.nzvc[1]!==1 || cpu.q!==6)
                        $fatal(1,"zero divisor at %h FPD %b NZVC %h",address,cpu.fpd,cpu.nzvc);
                    tick();
                    if(address!=='hfb9 || pc!==11) $fatal(1,"DIVP divide by zero PC %h at %h",pc,address);
                end
            end
        end
    endtask
    // EDIT.MIC pp.819–824, 836–837 and 841–846. MOVE one digit,
    // then END. Check the exit PC after the next two bytes are decoded.
    task edit_digit(input integer digit, sign, offset);
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]='h68675638; ram[2]='h69;
            ram[16][8*offset+:8]=(digit<<4)|sign;
            ram[24]='h91;
            expected='ha5a5a5a5; ram[32]=expected;
            expected[8*offset+:8]=digit==0 ? 32 : 48+digit;
            cpu.scratch[30]=1; cpu.scratch[31]=64+offset;
            cpu.scratch[32]=96; cpu.scratch[33]=128+offset;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<500 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"EDITPC at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==11 || cpu.fpd!==0 || ram[32]!==expected ||
               cpu.nzvc!==(digit==0 ? 4 : sign==13 ? 9 : 1) ||
               cpu.scratch[24]!==1 || cpu.scratch[25]!==64+offset || cpu.scratch[26]!==0 ||
               cpu.scratch[27]!==97 || cpu.scratch[28]!==0 || cpu.scratch[29]!==129+offset)
                $fatal(1,"EDITPC digit %d sign %h PC %h CC %h output %h",digit,sign,pc,cpu.nzvc,ram[32]);
        end
    endtask
    // Compare DEC's pair of nibble lookups to a bit-serial calculation.
    task crc_stream(input integer length, offset, input [31:0] seed);
        integer b, bitno;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]='h5857660b; ram[2]='h69;
            for(i=0;i<16;i=i+1) begin
                ram[16+i]=i;
                for(b=0;b<4;b=b+1)
                    ram[16+i]=(ram[16+i]>>1)^(ram[16+i][0] ? 32'hedb88320 : 0);
            end
            ram[16]='hdeadbeef; // Index zero must bypass memory (FLOAT.MIC p.423).
            expected=seed;
            for(b=0;b<length;b=b+1) begin
                ram[32+((b+offset)>>2)][8*((offset+b)%4)+:8]=(b*23)&255;
                expected=expected^((b*23)&255);
                for(bitno=0;bitno<8;bitno=bitno+1)
                    expected=(expected>>1)^(expected[0] ? 32'hedb88320 : 0);
            end
            cpu.scratch[30]=64; cpu.scratch[31]=seed;
            cpu.scratch[32]='ha5a50000|length; cpu.scratch[33]=128+offset;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<2000 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1 || memory_write)
                    $fatal(1,"CRC at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==11 || cpu.fpd!==0 ||
               cpu.nzvc!=={expected[31],expected==0,2'b00} ||
               cpu.scratch[24]!==expected || cpu.scratch[25]!==0 ||
               cpu.scratch[26]!==0 || cpu.scratch[27]!==128+offset+length)
                $fatal(1,"CRC len %d seed %h got %h expected %h CC %h R3 %h",
                       length,seed,cpu.scratch[24],expected,cpu.nzvc,cpu.scratch[27]);
        end
    endtask
    task floating_literal(input [7:0] opcode, input [5:0] value);
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]={8'b0,8'h52,2'b0,value,opcode};
            cpu.scratch[26]='hffffffff;
            cpu.scratch[27]='h12345678;
            expected=32'h4000+16*value;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1 || memory_write)
                    $fatal(1,"float literal at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==9 || cpu.nzvc[3:1]!==0 || cpu.scratch[26]!==expected ||
               cpu.scratch[27]!==(opcode==8'h70 ? 0 : 32'h12345678))
                $fatal(1,"op %h literal %h R2 %h R3 %h",opcode,value,cpu.scratch[26],cpu.scratch[27]);
        end
    endtask
    task fd_without_wcs(input [7:0] second);
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]={16'h5000,second,8'hfd};
            enter('h81e); tick(); enter('h817);
            for(n=0;n<100 && address!=='hecd;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1 || memory_write)
                    $fatal(1,"FD %h at %h",second,address);
                tick();
            end
            if(address!=='hecd || pc!==6 || cpu.pcback!==6 || cpu.q!==second ||
               cpu.va!==cpu.scbb+16)
                $fatal(1,"FD %h PC %h backup %h Q %h vector %h",second,pc,cpu.pcback,cpu.q,cpu.va);
        end
    endtask
    task return_frame(input [31:0] saved, input [13:0] stop);
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000; ram[1]=2;
            ram[96]=64; ram[97]=saved;
            cpu.scratch[38]=384;
            enter('h81e); tick(); enter('h817);
            cpu.status.interrupt_stack=1;
            cpu.status.ipl=30;
            for(n=0;n<100 && address!==stop;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1 || memory_write)
                    $fatal(1,"REI at %h",address);
                tick();
            end
            if(address!==stop || cpu.scratch[38]!==392 ||
               (stop=='h310 && (pc!==66 || cpu.nzvc!==saved[3:0] || cpu.ipl!==saved[20:16])))
                $fatal(1,"REI saved PSL %h PC %h SP %h exit %h",saved,pc,cpu.scratch[38],address);
        end
    endtask
    task deferred_add;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000; ram[1]='h9e5150c1;
            cpu.scratch[24]=23; cpu.scratch[25]=19; cpu.scratch[38]=384;
            ram[96]=128;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"ADDL3 at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==10 || cpu.scratch[38]!==388 || ram[96]!==128 || ram[32]!==42)
                $fatal(1,"ADDL3 SP %h result %h",cpu.scratch[38],ram[32]);
        end
    endtask
    task indexed_decrement;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000; ram[1]='h5071409e;
            cpu.scratch[24]=7; cpu.scratch[25]=64;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1 || memory_write)
                    $fatal(1,"MOVAB at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==10 || cpu.scratch[24]!==70 || cpu.scratch[25]!==63)
                $fatal(1,"MOVAB R0 %h R1 %h",cpu.scratch[24],cpu.scratch[25]);
        end
    endtask
    integer j,k;
    task interrupt_return;
        integer entries;
        begin
            reset=1; tick(); reset=0; entries=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            // Mask level 8, set requests 8 and 3, then lower IPL to 7.
            // Vector A0 selects interrupt stack, handler at 40 is REI.
            ram[0]='h44440000; ram[1]='hda1208da;
            ram[2]='h07da1552; ram[3]='h0051d612; ram[40]=65; ram[16]=2;
            cpu.scratch[38]=384; cpu.scratch[14]=0;
            cpu.scratch[26]='h108; cpu.scratch[25]=9;
            enter('h81e); tick(); enter('h817);
            cpu.status.interrupt_stack=1;
            for(n=0;n<250 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"interrupt entry at %h",address);
                if(cpu.native && commit && pc==64) begin
                    entries=entries+1;
                    if(cpu.ipl!==8 || cpu.scratch[38]!==376 || !cpu.interrupt_stack ||
                       cpu.scratch[25]!==9 || ram[94]!==13 || ram[95]!=='h04070000)
                        $fatal(1,"interrupt frame %h %h IPL %h",ram[94],ram[95],cpu.ipl);
                end
                tick();
            end
            if(entries!=1 || address!=='h310 || pc!==17 || cpu.scratch[25]!==10 ||
               cpu.ipl!==7 || cpu.software_level!==3 || cpu.scratch[15]!==8 ||
               cpu.scratch[38]!==384 || !cpu.interrupt_stack)
                $fatal(1,"interrupt return %h PC %h R1 %h",address,pc,cpu.scratch[25]);
            cpu.scratch[15]=0;
        end
    endtask
    task read_psl(input [7:0] dest);
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000; ram[1]={16'b0,dest,8'hdc};
            cpu.scratch[38]=384; cpu.scratch[25]=380;
            enter('h81e); tick(); enter('h817);
            cpu.status.interrupt_stack=1; cpu.status.ipl=21; cpu.nzvc=9;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"MOVPSL at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==8 || cpu.nzvc!==9 || cpu.scratch[38]!==(dest=='h7e ? 380 : 384) ||
               (dest=='h51 ? cpu.scratch[25] : ram[95])!=='h04150009)
                $fatal(1,"MOVPSL %h PC %h R1 %h RAM %h",dest,pc,cpu.scratch[25],ram[95]);
        end
    endtask
    initial begin
        interrupt_return();
        read_psl('h51); read_psl('h61); read_psl('h7e);
        $display("PASS software interrupt frame, REI and resumed INCL, MOVPSL register, memory and stack");
        return_frame('h041c0005,'h310);
        return_frame('h041f0005,'hf6a);
        return_frame('h041c0105,'hf7a);
        indexed_decrement();
        deferred_add();
        $display("PASS interrupt stack REI, illegal IPL and MBZ rejection, indexed MOVAB, deferred ADDL3");
        for(j=0;j<256;j=j+1) fd_without_wcs(j);
        $display("PASS all FD second bytes enter reserved instruction fault without WCS");
        for(j=0;j<64;j=j+1) begin
            floating_literal('h50,j);
            floating_literal('h70,j);
        end
        $display("PASS MOVF and MOVD all 64 short literals");
        for(j=0;j<=17;j=j+1) begin
            crc_stream(j,j%4,0);
            crc_stream(j,j%4,32'hffffffff);
        end
        $display("PASS CRC 36 streams including zero length and implicit zero entry");
        for(j=0;j<=9;j=j+1)
            for(k=0;k<4;k=k+1) begin
                edit_digit(j,12,k);
                edit_digit(j,13,k);
            end
        $display("PASS EDITPC MOVE 1 and END, signed digits across all byte lanes");
        for(divisor=1;divisor<=9;divisor=divisor+1)
            for(dividend=0;dividend<=9;dividend=dividend+1)
                for(dividend_sign=12;dividend_sign<=13;dividend_sign=dividend_sign+1) begin
                    setup(1,1,1,0,1,12);
                    setup(1,1,1,0,1,13);
                end
        for(j=1;j<32;j=j+1)
            for(k=0;k<4;k=k+1) setup(j,31-j,(j*7)%32,k,j,10+(j+k)%6);
        for(j=0;j<32;j=j+1) setup(31,1,1,j%4,j,13);
        setup(0,1,1,0,0,12);
        for(j=32;j<65536;j=j*2) begin
            setup(j,1,1,0,1,12); setup(1,j,1,0,1,12); setup(1,1,j,0,1,12);
        end
        $display("PASS DIVP length checks, normalization, zero exit and 360 signed single-digit divisions");
        $finish;
    end
endmodule
