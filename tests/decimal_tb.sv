module decimal_tb #(parameter FP_ARITH=0, parameter IMAGE="build/init.hex");
    reg clk=0, reset=1, external_enable=0;
    reg [13:0] external_address;
    wire [13:0] address;
    wire [31:0] pc, memory_address;
    wire [31:0] payload;
    wire [3:0] lanes;
    integer lane;
    wire memory_request, memory_write, parity_error, unsupported, commit;
    reg [31:0] ram[0:255];
    reg [9:0] br5_vector=0;
    wire br5_grant;
    reg [1:0] delay_count=0;
    wire memory_ready=memory_request && delay_count==2;
    ka750_engine #(.IMAGE(IMAGE), .WITH_FP_MULF(FP_ARITH), .WITH_FP_ADD(FP_ARITH), .WITH_FP_DIV(FP_ARITH), .WITH_FP_CVT(FP_ARITH)) cpu(.fp_absent(1'b0),
        .clk(clk), .reset(reset), .advance(1'b1), .external_enable(external_enable),
        .external_address(external_address), .boot_device(2'b11), .panel_action(2'b11),
        .panel_locked(1'b0), .panel_halt(1'b0), .aclo(1'b0), .rx_valid(1'b0), .rx_data(8'b0),
        .br_level(2'd1), .br5_vector(br5_vector), .br5_grant(br5_grant),
        .memscr(32'b0), .tu58_data(32'b0), .caer(4'b0), .memory_ready(memory_ready),
        .memory_nxm(1'b0), .memory_fault(1'b0), .memory_read_data(ram[memory_address[9:2]]),
        .memory_request(memory_request), .memory_write(memory_write), .memory_address(memory_address),
        .memory_write_data(payload), .memory_lanes(lanes),
        .pc(pc), .address(address), .commit(commit), .parity_error(parity_error), .unsupported(unsupported));
    always @(posedge clk) begin
        if(memory_ready && memory_write)
            for(lane=0;lane<4;lane=lane+1)
                if(lanes[lane]) ram[memory_address[9:2]][8*lane+:8]<=payload[8*lane+:8];
        if(reset || memory_ready) delay_count<=0;
        else if(memory_request) begin
            if(memory_address>=1024 || (memory_address>=520 && memory_address!='h3fc)) $fatal(1,"unexpected CMI access %h",memory_address);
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
    // EVKAB 153.8. The first significant byte is 01 after ten zero
    // bytes. The sign nibble B is the alternate negative sign.
    task automatic divp_long;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]='h58675627; ram[2]='h006b5a69;
            ram[16]='h5d3412; // -12345
            ram[26]='h23010000; ram[27]='h1b890344; // -1234403891
            ram[31]='ha5a5a5a5; ram[32]='ha5a5a5a5; ram[33]='ha5a5a5a5;
            cpu.scratch[30]=5; cpu.scratch[31]=64;
            cpu.scratch[32]=31; cpu.scratch[33]=96;
            cpu.scratch[34]=6; cpu.scratch[35]=128; cpu.scratch[38]=480;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<3000 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"DIVP multi-digit at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==13 || cpu.fpd!==0 || cpu.nzvc!==0 ||
               cpu.scratch[38]!==480 || ram[32]!==32'h2c999900 ||
               ram[31]!=='ha5a5a5a5 || ram[33]!=='ha5a5a5a5)
                $fatal(1,"DIVP expected +99992 at %h got %h CC %h",address,ram[32],cpu.nzvc);
        end
    endtask
    // EVKAB 161.16 and 161.30. Check both the text and the end pointers.
    task automatic edit_pattern(input bit floating_sign);
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]='h68675638; ram[2]='h69;
            ram[16]=floating_sign ? 'h0b00 : 'h9c08;
            ram[24]=floating_sign ? 'h54415340 : 'h03475240;
            ram[25]=floating_sign ? 'h01a2 : 'h93;
            ram[32]='ha5a5a5a5;
            cpu.scratch[30]=2; cpu.scratch[31]=64;
            cpu.scratch[32]=96; cpu.scratch[33]=128;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<500 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"EDITPC pattern at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==11 || cpu.fpd!==0 || cpu.nzvc!==(floating_sign ? 5 : 1) ||
               ram[32]!==(floating_sign ? 32'ha5545353 : 32'ha5393852) ||
               cpu.scratch[27]!==(floating_sign ? 102 : 101) || cpu.scratch[29]!==131)
                $fatal(1,"EDITPC pattern %b at %h result %h CC %h R3 %h R5 %h",
                    floating_sign,address,ram[32],cpu.nzvc,cpu.scratch[27],cpu.scratch[29]);
        end
    endtask
    // EDIT.MIC pp.819–824, 836–837 and 841–846. MOVE one digit,
    // then END. Check the exit PC after the next two bytes are decoded.
    task edit_digit(input integer digit, sign, offset, input bit load_fill=0);
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]='h68675638; ram[2]='h69;
            ram[16][8*offset+:8]=(digit<<4)|sign;
            // EVKAB 161.1. LOAD FILL '*', FILL 1, END.
            ram[24]=load_fill ? 'h00812a40 : 'h91;
            expected='ha5a5a5a5; ram[32]=expected;
            expected[8*offset+:8]=load_fill ? 42 : digit==0 ? 32 : 48+digit;
            cpu.scratch[30]=load_fill ? 0 : 1; cpu.scratch[31]=64+offset;
            cpu.scratch[32]=96; cpu.scratch[33]=128+offset;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<500 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"EDITPC at %h",address);
                if(load_fill && address=='h1559 && cpu.scratch[26][15:0]!==16'h202a)
                    $fatal(1,"LOAD FILL did not preserve sign byte");
                tick();
            end
            if(address!=='h310 || pc!==11 || cpu.fpd!==0 || ram[32]!==expected ||
               cpu.nzvc!==(digit==0 ? 4 : sign==13 ? 9 : 1) ||
               cpu.scratch[24]!==(load_fill ? 0 : 1) || cpu.scratch[25]!==64+offset || cpu.scratch[26]!==0 ||
               cpu.scratch[27]!==(load_fill ? 99 : 97) || cpu.scratch[28]!==0 || cpu.scratch[29]!==129+offset)
                $fatal(1,"EDITPC digit %d sign %h PC %h CC %h output %h",digit,sign,pc,cpu.nzvc,ram[32]);
        end
    endtask
    // Compare DEC's pair of nibble lookups to a bit-serial calculation.
    task crc_stream(input integer length, offset, input [31:0] seed, input integer fault=0);
        reg [31:0] state[0:3];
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
            if(fault!=0) begin
                // Stop on the byte fetch or either nibble-table read.
                for(n=0;n<400 && !(pc==132 && (fault==1 ? address=='h664 :
                    address=='h66f && cpu.step_count==(fault==2 ? 2 : 1)));n=n+1) tick();
                if(n==400) $fatal(1,"missing CRC fault %d",fault);
                cpu.scratch[12]='h200;
                enter('hfc3);
                for(n=0;n<60 && address!=='hf52;n=n+1) tick();
                for(i=0;i<4;i=i+1) state[i]=cpu.scratch[24+i];
                if(address!=='hf52 || state[1]!==64 || state[3]!==132 ||
                   state[2]!==((fault==1 ? 32'h30000 : 32'h80030000)+length-(fault==1 ? 5 : 4)))
                    $fatal(1,"CRC save %h R0..3 %h %h %h %h",address,state[0],state[1],state[2],state[3]);
                reset=1;tick();reset=0;
                ram[8]=ram[1];ram[9]=ram[2];ram[10]=0;ram[1]=2;
                ram[96]=32;ram[97]='h08000004;ram[32]=~ram[32];
                for(i=0;i<36;i=i+1) cpu.scratch[i]=0;
                for(i=0;i<4;i=i+1) cpu.scratch[24+i]=state[i];
                cpu.scratch[38]=384;cpu.status.ast_level=4;
                enter('h81e);tick();enter('h817);
            end
            for(n=0;n<2000 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1 || memory_write)
                    $fatal(1,"CRC at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(fault==0 ? 11 : 39) || cpu.fpd!==0 ||
               cpu.nzvc!=={expected[31],expected==0,2'b00} ||
               cpu.scratch[24]!==expected || cpu.scratch[25]!==0 ||
               cpu.scratch[26]!==0 || cpu.scratch[27]!==128+offset+length)
                $fatal(1,"CRC len %d seed %h got %h expected %h CC %h R3 %h",
                       length,seed,cpu.scratch[24],expected,cpu.nzvc,cpu.scratch[27]);
        end
    endtask
    // DEC FLOAT.MIC pp.275–277,290–291. Check both words of a D result
    // and the adjacent untouched longword for an F destination.
    task exact_conversion(input [7:0] opcode, input [31:0] src, input [63:0] expected,
                          input bit mem_src,mem_dst);
        reg [63:0] result;
        integer answers;
        begin
            answers=0;
            reset=1; tick(); reset=0;
            ram[0]='h44440000;
            ram[1]={8'b0,mem_dst ? 8'h64 : 8'h54,mem_src ? 8'h62 : 8'h52,opcode};
            ram[2]=0; ram[32]=src;
            cpu.scratch[26]=mem_src ? 128 : src;
            cpu.scratch[28]=mem_dst ? 64 : 'hbad; cpu.scratch[29]='hfeed;
            ram[16]='hbad; ram[17]='hfeed;
            result=opcode[5] ? expected : {32'hfeed,expected[31:0]};
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<180 && address!=='h310;n=n+1) begin
                if($test$plusargs("exact") && commit)
                    $display("%h op %h PC %h W %h MDR %h T2 %h size %d mask %h",address,opcode,pc,cpu.wbus,cpu.mdr,cpu.scratch[2],cpu.operand_size,cpu.branch_mask);
                if(unsupported!==0 || !cpu.present || parity_error || (memory_write && !mem_dst))
                    $fatal(1,"integer float %h at %h",opcode,address);
                if(commit && cpu.fp_read) answers=answers+1;
                tick();
            end
            if(answers!=(FP_ARITH ? (opcode[5] ? 2 : 1) : 0)) $fatal(1,"exact_conversion FP reads %d",answers);
            if(address!=='h310 || pc!==9 || cpu.nzvc!=={expected[15],expected==0,2'b00} ||
               cpu.scratch[26]!==(mem_src ? 128 : src) || ram[32]!==src ||
               {cpu.scratch[29],cpu.scratch[28]}!==(mem_dst ? 64'hfeed_00000040 : result) ||
               {ram[17],ram[16]}!==(mem_dst ? result : 64'hfeed_00000bad))
                $fatal(1,"integer float %h src %h NZVC %h PC %h reg %h %h memory %h %h",opcode,src,cpu.nzvc,pc,cpu.scratch[28],cpu.scratch[29],ram[16],ram[17]);
        end
    endtask
    task convert_float(input [31:0] src, expected, input mem_dest);
        integer answers;
        begin
            answers=0;
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            // Convert R0 to R1 or (R1), then convert R2 in place.
            ram[0]='h44440000; ram[1]=mem_dest ? 'h4e61504e : 'h4e51504e;
            ram[2]='h5252;
            cpu.scratch[24]=src; cpu.scratch[25]=192; cpu.scratch[26]=3;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<180 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"CVTLF %h uPC %h",src,address);
                if(commit && address=='h100 && pc==9 &&
                   cpu.nzvc!=={src[31],src==0,2'b00})
                    $fatal(1,"CVTLF %h flags %h",src,cpu.nzvc);
                if(commit && cpu.fp_read) answers=answers+1;
                tick();
            end
            if(answers!=(FP_ARITH ? 2 : 0)) $fatal(1,"convert_float FP reads %d",answers);
            if(address!=='h310 || pc!==12 || cpu.scratch[24]!==src ||
               cpu.scratch[25]!==(mem_dest ? 192 : expected) ||
               ram[48]!==(mem_dest ? expected : 0) || cpu.scratch[26]!=='h4140 || cpu.nzvc!==0)
                $fatal(1,"CVTLF %h got %h RAM %h R2 %h PC %h",src,cpu.scratch[25],ram[48],cpu.scratch[26],pc);
        end
    endtask
    // Both sources use the same floating read routines. Vary them
    // independently so a second read cannot silently overwrite the first.
    // One operand at a time, so source and destination widths can
    // differ. Deferred pointers always advance by one longword.
    task automatic fp_operand(input integer side,mode,width,input [31:0] value,
                              input [7:0] literal,inout integer at,output integer post);
        integer offset;
        reg [7:0] specifier;
        begin
            offset=64+8*side;
            cpu.scratch[26+2*side]=value; cpu.scratch[27+2*side]=0;
            ram[offset/4]=value; ram[offset/4+1]=0;
            case(mode)
                0: specifier=side ? 'h54 : 'h52;
                1: specifier=literal;
                2: specifier='h8f;
                3: specifier=side ? 'h67 : 'h66;
                4: specifier='haf;
                5: specifier=side ? 'ha7 : 'ha6;
                6: specifier=side ? 'h87 : 'h86;
                7: specifier=side ? 'h77 : 'h76;
                8: specifier='h9f;
                9: specifier='hbf;
                10: specifier=side ? 'hb7 : 'hb6;
                11: specifier=side ? 'h97 : 'h96;
                default: specifier=side ? 'h4b : 'h4a;
            endcase
            ram[32+side]=offset;
            cpu.scratch[30+side]=mode==3 || mode==6 ? offset :
                mode==7 ? offset+width :
                mode==10 ? 124+4*side : mode==11 ? 128+4*side : offset-4;
            if(mode==12) begin
                cpu.scratch[34+side]=2;
                cpu.scratch[30+side]=offset-2*width;
            end
            post=mode==7 ? offset : mode==6 ? offset+width :
                mode==11 ? 132+4*side : cpu.scratch[30+side];
            ram[at/4][8*(at%4)+:8]=specifier; at=at+1;
            if(mode==12) begin
                ram[at/4][8*(at%4)+:8]=side ? 'h67 : 'h66;
                at=at+1;
            end else if(mode==2) begin
                for(integer j=0;j<width;j++) begin
                    ram[at/4][8*(at%4)+:8]=value[7:0];
                    value=value>>8;
                    at=at+1;
                end
            end else if(mode==8) begin
                ram[at/4][8*(at%4)+:8]=offset;
                at=at+4;
            end else if(mode==4 || mode==5 || mode==9 || mode==10) begin
                ram[at/4][8*(at%4)+:8]=mode==4 ? offset-at-1 : mode==9 ? 128+4*side-at-1 : 4;
                at=at+1;
            end
        end
    endtask

    task automatic conversion_modes(input [7:0] op,input integer src,dst);
        integer at,src_width,dst_width,src_after,dst_after,reads,writes;
        reg [31:0] expected;
        bit from_int,to_int;
        begin
            from_int=op[4:2]==3;
            to_int=op[4:2]==2;
            src_width=from_int ? 1<<op[1:0] : op[5] ? 8 : 4;
            dst_width=to_int ? (op[1] ? 4 : 1<<op[1:0]) :
                      (from_int ? op[5] : !op[5]) ? 8 : 4;
            expected=to_int ? 1 : 'h4080;
            reset=1; tick(); reset=0;
            for(at=0;at<8;at=at+1) ram[at]=0;
            ram[0]='h44440000; ram[1]=op;
            at=5; reads=0; writes=0;
            fp_operand(0,src,src_width,from_int ? 1 : 'h4080,from_int ? 1 : 8,at,src_after);
            fp_operand(1,dst,dst_width,0,0,at,dst_after);
            cpu.scratch[29]='hfeed; ram[19]='hfeed;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(integer step=0;step<220 && address!=='h310;step++) begin
                if(unsupported || !cpu.present || parity_error)
                    $fatal(1,"CVT %h modes %d %d at %h",op,src,dst,address);
                if(commit && cpu.fp_read) reads++;
                if(memory_write && memory_ready) begin
                    if(!dst || memory_address!==72+4*writes ||
                       lanes!==(dst_width==1 ? 1 : dst_width==2 ? 3 : 15))
                        $fatal(1,"CVT %h modes %d %d write %h lanes %h",op,src,dst,memory_address,lanes);
                    writes++;
                end
                tick();
            end
            if(address!=='h310 || pc!==at+2 || cpu.nzvc!==0 ||
               reads!=((dst_width==8 ? 2 : 1)+(!to_int && !from_int)) ||
               writes!=(dst==0 ? 0 : dst_width==8 ? 2 : 1) ||
               cpu.scratch[30]!==src_after || cpu.scratch[31]!==dst_after ||
               (dst==0 ? cpu.scratch[28] : ram[18])!==expected ||
               (dst==0 ? cpu.scratch[29] : ram[19])!==(dst_width==8 ? 0 : 'hfeed))
                $fatal(1,"CVT %h modes %d %d PC %h at %h regs %h %h dst %h %h reads %d writes %d",
                    op,src,dst,pc,address,cpu.scratch[30],cpu.scratch[31],cpu.scratch[28],ram[18],reads,writes);
        end
    endtask

    task floating_sources(input bit dbl,input integer left_mode,right_mode,input integer operation=-1,input bit modify=0);
        reg [31:0] answer, answer_hi;
        integer at,side,mode,answers,writes;
        integer after_reg[0:1];
        begin
            reset=1; tick(); reset=0;
            for(at=0;at<8;at=at+1) ram[at]=0;
            ram[0]='h44440000; ram[1]=operation<0 ? (dbl ? 'h71 : 'h51) : (dbl ? 'h61 : 'h41)+operation*2;
            // A previous TEMP1 value must never supply the operand
            // when OS.FIDRED falls back to the CPU comparison path.
            cpu.scratch[1]='hffff7fff;
            answers=0;
            writes=0;
            if(modify) ram[1]=ram[1]-1;
            at=5;
            for(side=0;side<2;side=side+1) begin
                mode=side ? right_mode : left_mode;
                fp_operand(side,mode,dbl ? 8 : 4,side ? 'h4100 : 'h4080,
                           side ? 16 : 8,at,after_reg[side]);
            end
            // Carry nonzero low fraction bits through both D writes.
            answer_hi=0;
            if(dbl && modify) begin
                cpu.scratch[29]=32'h00020000;
                ram[19]=32'h00020000;
                answer_hi=operation==1 ? 32'h00040000 : 32'h00020000;
            end
            if(operation>=0) begin
                if(!modify) begin
                    ram[at/4][8*(at%4)+:8]='h58;
                    at=at+1;
                end
                cpu.scratch[32]='hbad; cpu.scratch[33]='hface;
                case(operation)
                    0: answer='h4140;
                    1: answer='h4080;
                    default: answer='h4100;
                endcase
            end
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<400 && address!=='h310;n=n+1) begin
                if(commit && cpu.fp_read) answers=answers+1;
                if(memory_write && memory_ready) begin
                    writes=writes+1;
                    if(!modify || memory_address!==72+4*(writes-1) || lanes!==15 || payload!==(writes==1 ? answer : answer_hi))
                        $fatal(1,"FP modify %d %d %d address %h data %h",operation,left_mode,right_mode,memory_address,payload);
                end
                if(unsupported || !cpu.present || parity_error || (!modify && memory_write))
                    $fatal(1,"FP op %d D %b modes %d %d at %h",operation,dbl,left_mode,right_mode,address);
                tick();
            end
            if(modify && (writes!=(right_mode==0 ? 0 : dbl ? 2 : 1) ||
               (right_mode==0 ? cpu.scratch[28] : ram[18])!==answer ||
               (dbl && (right_mode==0 ? cpu.scratch[29] : ram[19])!==answer_hi)))
                $fatal(1,"FP modify op %d modes %d %d writes %d at %h",operation,left_mode,right_mode,writes,address);
            if(answers!=(FP_ARITH ? (dbl && operation>=0 ? 2 : 1) : 0))
                $fatal(1,"op %d D %b modes %d %d FPA answers %d",operation,dbl,left_mode,right_mode,answers);
            if(address!=='h310 || pc!==at+2 || cpu.nzvc!==(operation<0 ? 8 : 0) ||
               cpu.scratch[30]!==after_reg[0] || cpu.scratch[31]!==after_reg[1] ||
               (operation>=0 && !modify && (cpu.scratch[32]!==answer || cpu.scratch[33]!== (dbl ? 0 : 'hface))))
                $fatal(1,"op %d D %b modes %d %d PC %h flags %h R8 %h R9 %h at %h",operation,dbl,left_mode,right_mode,pc,cpu.nzvc,cpu.scratch[32],cpu.scratch[33],address);
        end
    endtask
    // OS.QRED2 (04E4) dispatches to the D conversion before LOD.INC
    // requests the destination. Stale XB data here is not a specifier.
    task automatic delayed_destination(input [7:0] opcode, input bit mem);
        bit delayed;
        begin
            reset=1; tick(); reset=0; delayed=0;
            // NOP then CVTDx 92(SP),R8 or (R8). Destination at PC 8.
            ram[0]='h44440000; ram[1]={16'h5cae,opcode,8'h01};
            ram[2]=mem ? 'h68 : 'h58; ram[3]=0;
            cpu.scratch[38]=36; cpu.scratch[32]=mem ? 64 : 0;
            ram[16]=0; ram[32]='h40c0; ram[33]=0;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<200 && address!=='h310;n=n+1) begin
                if(address=='h4e4 && !delayed) begin
                    if(pc!==8) $fatal(1,"unexpected destination PC %h",pc);
                    cpu.xb.valid=0;
                    cpu.xb.xb0='he08fb904; cpu.xb.xb1='he08fb904;
                    delayed=1; #1;
                end
                if(unsupported!==0 || parity_error!==0 || !cpu.present)
                    $fatal(1,"D conversion %h at %h PC %h stream %h",opcode,address,pc,cpu.stream);
                tick();
            end
            if(!delayed || address!=='h310 || pc!==11 || cpu.nzvc!==0 ||
               (mem ? ram[16] : cpu.scratch[32])!==(opcode=='h6b ? 2 : 1))
                $fatal(1,"D conversion %h PC %h flags %h memory %h R8 %h",opcode,pc,cpu.nzvc,ram[16],cpu.scratch[32]);
        end
    endtask
    task float_to_integer(input [7:0] op,input [63:0] src,input [31:0] expected,input bit mem_src,mem_dst,
                      input [3:0] flags, input [13:0] stop=14'h310, input bit iv=0);
        reg [31:0] mask, result;
        reg [15:0] orders;
        begin
            orders=0;
            mask=op[1] ? 'hffffffff : op[0] ? 'hffff : 'hff;
            result=('hbad & ~mask) | (expected & mask);
            reset=1; tick(); reset=0;
            ram[0]='h44440000;
            ram[1]={8'b0,mem_dst ? 8'h64 : 8'h54,mem_src ? 8'h62 : 8'h52,op};
            ram[2]=0; {ram[33],ram[32]}=src;
            cpu.scratch[14]=0; cpu.scratch[38]=384;
            ram[6]=160; ram[13]=176; ram[40]=0; ram[44]=0;
            ram[93]=0; ram[94]=0; ram[95]=0;
            {cpu.scratch[27],cpu.scratch[26]}=mem_src ? 128 : src;
            cpu.scratch[28]=mem_dst ? 64 : 'hbad; cpu.scratch[29]='hfeed;
            ram[16]='hbad; ram[17]='hfeed;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15; cpu.psw_controls={2'b0,iv,1'b0};
            for(n=0;n<150 && address!=='h310 && address!=='hff8 && address!=='hffb;n=n+1) begin
                if(unsupported!==0 || !cpu.present || parity_error || (memory_write && (!mem_dst || stop!='h310)))
                    $fatal(1,"float to integer at %h",address);
                if(commit && cpu.fp_read) orders={orders[11:0],cpu.word[19:16]};
                tick();
            end
            if(orders!==(FP_ARITH ? (stop=='h310 ? 4'h4 : 0) : 0)) $fatal(1,"float_to_integer FP orders %h",orders);
            if(address!==stop || pc!==(stop=='h310 ? 9 : !FP_ARITH && op[5] ? 6 : 7) ||
               cpu.nzvc!==(stop=='h310 ? flags : 15) ||
               {cpu.scratch[27],cpu.scratch[26]}!==(mem_src ? 128 : src) || {ram[33],ram[32]}!==src ||
               cpu.scratch[28]!==(mem_dst ? 64 : result) || cpu.scratch[29]!=='hfeed ||
               ram[16]!==(mem_dst ? result : 'hbad) || ram[17]!=='hfeed)
                $fatal(1,"op %h src %h NZVC %h want %h PC %h reg %h memory %h want %h",
                       op,src,cpu.nzvc,flags,pc,cpu.scratch[28],ram[16],result);
        end
            // VARM 1987 pp.36,139. Post the trap after storing the
            // truncated result. A masked conversion still sets V.
            if(stop=='h310 && (cpu.fp_trap_pending !== (iv && flags[1] && FP_ARITH) ||
                               cpu.overflow_pending !== (iv && flags[1] && !FP_ARITH)))
                $fatal(1,"conversion service %h IV %b V %b",op,iv,flags[1]);
            if(iv && flags[1]) begin
                tick();
                if(address!==(FP_ARITH ? 'h12 : 'h11))
                    $fatal(1,"conversion service vector %h",address);
                if(FP_ARITH) begin
                    if(cpu.fptcr!==1) $fatal(1,"conversion FPTCR %h",cpu.fptcr);
                    tick();
                    if(cpu.fp_trap_pending!==0) $fatal(1,"conversion service repeated");
                end
            end
    endtask
    task narrow_float(input [63:0] src,input [31:0] expected,input bit mem_src,mem_dst,
                      input [13:0] stop=14'h310);
        reg [15:0] orders;
        begin
            orders=0;
            reset=1; tick(); reset=0;
            ram[0]='h44440000;
            ram[1]={8'b0,mem_dst ? 8'h64 : 8'h54,mem_src ? 8'h62 : 8'h52,8'h76};
            ram[2]=0; {ram[33],ram[32]}=src;
            cpu.scratch[14]=0; cpu.scratch[38]=384;
            ram[6]=160; ram[13]=176; ram[40]=0; ram[44]=0;
            ram[93]=0; ram[94]=0; ram[95]=0;
            {cpu.scratch[27],cpu.scratch[26]}=mem_src ? 128 : src;
            cpu.scratch[28]=mem_dst ? 64 : 'hbad; cpu.scratch[29]='hfeed;
            ram[16]='hbad; ram[17]='hfeed;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<150 && address!=='h310 && address!=='hff8 && address!=='hffb;n=n+1) begin
                if($test$plusargs("df") && commit)
                    $display("%h PC %h W %h MDR %h T1 %h Q %h D %h",address,pc,cpu.wbus,cpu.mdr,cpu.scratch[1],cpu.q,cpu.d);
                if(unsupported!==0 || !cpu.present || parity_error || (memory_write && (!mem_dst || stop!='h310)))
                    $fatal(1,"CVTDF at %h",address);
                if(commit && cpu.fp_read) orders={orders[11:0],cpu.word[19:16]};
                tick();
            end
            if(orders!==(FP_ARITH ? (stop=='h310 ? 8'h45 : 0) : 0)) $fatal(1,"narrow_float FP orders %h",orders);
            if(address!==stop || pc!==(stop=='h310 ? 9 : 7) ||
               cpu.nzvc!==(stop=='h310 ? {expected[15],expected==0,2'b00} : 15) ||
               {cpu.scratch[27],cpu.scratch[26]}!==(mem_src ? 128 : src) || {ram[33],ram[32]}!==src ||
               cpu.scratch[28]!==(mem_dst ? 64 : expected) || cpu.scratch[29]!=='hfeed ||
               ram[16]!==(mem_dst ? expected : 'hbad) || ram[17]!=='hfeed)
                $fatal(1,"CVTDF %h NZVC %h PC %h reg %h memory %h",src,cpu.nzvc,pc,cpu.scratch[28],ram[16]);
            if(stop!='h310) begin
                for(n=0;n<180 && address!=='h310;n=n+1) begin
                    if($test$plusargs("df") && commit)
                        $display("fault %h PC %h D %h VA %h W %h",address,pc,cpu.d,cpu.va,cpu.wbus);
                    if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                        $fatal(1,"CVTDF exception at %h",address);
                    tick();
                end
                if(address!=='h310 || pc!==(stop=='hff8 ? 162 : 178) ||
                   cpu.scratch[38]!==(stop=='hff8 ? 376 : 372) || ram[94]!==4 ||
                   ram[95]!==15 || ram[93]!==(stop=='hff8 ? 0 : 8))
                    $fatal(1,"CVTDF fault PC %h SP %h frame %h %h %h",pc,cpu.scratch[38],ram[93],ram[94],ram[95]);
            end
        end
    endtask
    task widen_float(input [31:0] src,input bit mem,mem_src,input bit postinc=0);
        reg [31:0] expected;
        reg fault;
        reg [15:0] orders;
        begin
            orders=0;
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]={8'b0,postinc ? 8'h84 : mem ? 8'h64 : 8'h54,mem_src ? 8'h62 : 8'h52,8'h56}; ram[2]=0;
            ram[32]=src;
            cpu.scratch[26]=mem_src ? 128 : src; cpu.scratch[28]=mem ? 64 : 'hbad; cpu.scratch[29]='hfeed;
            ram[16]='hbad; ram[17]='hfeed;
            fault=src[15:7]=='h100;
            expected=|src[14:7] ? src : 0;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<120 && address!=='h310 && address!=='hff8;n=n+1) begin
                if(unsupported || !cpu.present || parity_error || (memory_write && (!mem || fault)))
                    $fatal(1,"CVTFD at %h",address);
                if(commit && cpu.fp_read) orders={orders[11:0],cpu.word[19:16]};
                tick();
            end
            if(orders!==(FP_ARITH ? (fault ? 0 : 12'h445) : 0)) $fatal(1,"widen_float FP orders %h",orders);
            if(address!==(fault ? 'hff8 : 'h310) || pc!==(fault ? 7 : 9) ||
               cpu.nzvc!==(fault ? 15 : {expected[15],expected==0,2'b00}) || cpu.scratch[26]!==(mem_src ? 128 : src) || ram[32]!==src ||
               {cpu.scratch[29],cpu.scratch[28]}!==(postinc ? 64'hfeed_00000048 : mem ? 64'hfeed_00000040 : fault ? 64'hfeed_00000bad : {32'b0,expected}) ||
               {ram[17],ram[16]}!==((mem && !fault) ? {32'b0,expected} : 64'hfeed_00000bad))
                $fatal(1,"CVTFD %h mem %b flags %h PC %h reg %h %h memory %h %h",src,mem,cpu.nzvc,pc,cpu.scratch[28],cpu.scratch[29],ram[16],ram[17]);
        end
    endtask
    // CMPD uses OS.DRED for both operands. A deferred operand reads a
    // four-byte pointer even though the final value occupies eight bytes.
    task automatic deferred_cmpd(input [7:0] spec, input bit first);
        integer n, width, offset, disp, base;
        reg [63:0] code;
        begin
            reset=1; tick(); reset=0;
            width=spec=='h9e ? 0 : 1<<((spec[7:4]-11)/2);
            offset=first ? 2 : 3;
            base=width==0 ? 68 : 64;
            disp=spec[3:0]==15 ? 68-(4+offset+width) : 68-base;
            code=first ? 64'h71 : 64'h5271;
            code[8*(offset-1)+:8]=spec;
            if(width!=0) code[8*offset+:32]=disp;
            if(first) code[8*(offset+width)+:8]='h52;
            ram[0]='h44440000; {ram[2],ram[1]}=code; ram[3]=0;
            ram[17]=128;
            {ram[33],ram[32]}=64'h00000001_00004080;
            {cpu.scratch[27],cpu.scratch[26]}=64'h00000002_00004080;
            cpu.scratch[38]=base;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<160 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1 || memory_write)
                    $fatal(1,"deferred CMPD %h first %b at %h PC %h",spec,first,address,pc);
                tick();
            end
            if(address!=='h310 || pc!==9+width || cpu.nzvc!==(first ? 8 : 0) ||
               cpu.scratch[38]!==(width==0 ? 72 : 64) ||
               {cpu.scratch[27],cpu.scratch[26]}!==64'h00000002_00004080)
                $fatal(1,"deferred CMPD %h first %b PC %h SP %h NZVC %h",spec,first,pc,cpu.scratch[38],cpu.nzvc);
        end
    endtask
    task compare_double(input [63:0] a,b,input [3:0] expected,input bit fault=0);
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]='h00545271; ram[2]=0;
            {cpu.scratch[27],cpu.scratch[26]}=a; {cpu.scratch[29],cpu.scratch[28]}=b;
            enter('h81e); tick(); enter('h817); cpu.nzvc='hf;
            for(n=0;n<120 && address!=='h310 && address!=='hff8;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1 || memory_write)
                    $fatal(1,"CMPD at %h",address);
                // EVKAC 35/18 after the page fault. TEMP0 is dead at
                // this point and must not leak into R[ZERO].
                if(address=='h57e) begin cpu.scratch[0]='h8008e7ff; #1; end
                tick();
            end
            if(address!==(fault ? 'hff8 : 'h310) || pc!==(fault ? (!FP_ARITH && a[15:7]=='h100 ? 6 : 7) : 9) ||
               cpu.nzvc!==expected || {cpu.scratch[27],cpu.scratch[26]}!==a || {cpu.scratch[29],cpu.scratch[28]}!==b)
                $fatal(1,"CMPD %h %h uPC %h PC %h flags %h expected %h",a,b,address,pc,cpu.nzvc,expected);
        end
    endtask
    // FLOAT.MIC pp.367–370. Loop displacement follows the index.
    task acbf_case(input [31:0] lim,step,idx,result,input bit taken,
                   input bit mem=0,carry=1,fault=0,input [15:0] displacement=4);
        integer writes;
        reg [13:0] stop_at;
        begin
            reset=1; tick(); reset=0; writes=0; stop_at=fault ? 'hff8 : 'h310;
            ram[0]='h44440000; ram[1]=mem ? 'h6664624f : 'h5654524f;
            ram[2]={16'b0,displacement}; ram[3]=0; ram[4]=0;
            ram[16]=lim; ram[17]=step; ram[18]=idx;
            cpu.scratch[26]=mem ? 64 : lim;
            cpu.scratch[28]=mem ? 68 : step;
            cpu.scratch[30]=mem ? 72 : idx;
            enter('h81e); tick(); enter('h817); cpu.nzvc={3'b111,carry};
            for(n=0;n<250 && address!==stop_at;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"ACBF at %h",address);
                if(memory_ready && memory_write) begin
                    writes=writes+1;
                    if(memory_address!==72 || lanes!==15) $fatal(1,"ACBF write %h",memory_address);
                end
                tick();
            end
            if(address!==stop_at || writes!==(mem && !fault ? 1 : 0) ||
               ram[16]!==lim || ram[17]!==step || ram[18]!==(mem && !fault ? result : idx) ||
               cpu.scratch[26]!==(mem ? 64 : lim) || cpu.scratch[28]!==(mem ? 68 : step) ||
               cpu.scratch[30]!==(mem ? 72 : fault ? idx : result) ||
               (!fault && (pc!==12+(taken ? {{16{displacement[15]}},displacement} : 0) ||
                           cpu.nzvc!=={result[15],~|result,1'b0,carry})))
                $fatal(1,"ACBF expected %h R6 %h memory %h flags %h PC %h",result,cpu.scratch[30],ram[18],cpu.nzvc,pc);
        end
    endtask
    // FLOAT.MIC pp.290–316. R2,R4[,R6] or (R2),(R4)[,(R6)].
    task float_math_case(input [7:0] opcode,input [31:0] a,b,result,
                   input bit mem=0,input [13:0] stop_at='h310,input bit fu=0,input bit other_a=0,input bit other_b=0);
        bit ma,mb;
        reg [31:0] expected_b,expected_dst;
        integer writes,iterations,waits,orders,answers;
        begin
            ma=mem^other_a; mb=mem^other_b;
            waits=0; orders=0; answers=0;
            reset=1; tick(); reset=0; writes=0; iterations=0;
            ram[0]='h44440000;
            ram[1]={opcode[0] ? (mem ? 8'h66 : 8'h56) : 8'h00,mb ? 8'h64 : 8'h54,ma ? 8'h62 : 8'h52,opcode};
            ram[2]=0; ram[16]=a; ram[17]=b; ram[18]='hdeadbeef;
            cpu.scratch[26]=ma ? 64 : a;
            cpu.scratch[28]=mb ? 68 : b;
            cpu.scratch[30]=mem ? 72 : 'hdeadbeef;
            enter('h81e); tick(); enter('h817); cpu.nzvc='hf; cpu.psw_controls={1'b0,fu,2'b00};
            for(n=0;n<200 && address!==stop_at;n=n+1) begin
                if(FP_ARITH) begin
                    if(commit && cpu.fp_selected && cpu.word[19:16]!=0 && !cpu.fp_read)
                        orders=orders+1;
                    if(cpu.fp_read && !cpu.fp_valid) begin
                        waits=waits+1;
                        if(commit || memory_write) $fatal(1,"FPAWAIT side effect");
                    end
                    if(cpu.fp_read && commit) answers=answers+1;
                end
                if(commit && (address==14'h084 || address==14'h5c0)) iterations=iterations+1;
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"F %h at %h",opcode,address);
                if(memory_ready && memory_write) begin
                    writes=writes+1;
                    if(memory_address!==(opcode[0] ? 72 : 68) || lanes!==15)
                        $fatal(1,"F %h unexpected write %h lanes %b",opcode,memory_address,lanes);
                end
                tick();
            end
            if(FP_ARITH) begin
                if(iterations!=0 || orders!=(mb ? 2 : 1) || answers!=(stop_at=='h310) ||
                   (!opcode[0] && waits==0)) $fatal(1,"F orders %d answers %d waits %d",orders,answers,waits);
            end else if(opcode[2] && stop_at!='hff8 && stop_at!='hffc && iterations!==((|a[14:7] && |b[14:7]) ? 14 : 0))
                $fatal(1,"MULF/DIVF setup and iteration count %0d",iterations);
            expected_b=opcode[0] || stop_at!='h310 ? b : result;
            expected_dst=opcode[0] && stop_at=='h310 ? result : 'hdeadbeef;
            if(address!==stop_at || writes!=(mem && stop_at=='h310) ||
               cpu.scratch[26]!==(ma ? 64 : a) || cpu.scratch[28]!==(mb ? 68 : expected_b) ||
               cpu.scratch[30]!==(mem ? 72 : expected_dst) || ram[16]!==a ||
               ram[17]!==(mb ? expected_b : b) || ram[18]!==(mem ? expected_dst : 32'hdeadbeef) ||
               (stop_at=='h310 && (pc!==9+opcode[0] || cpu.nzvc!=={result[15],~|result,2'b0})))
                $fatal(1,"F %h %h %h expected %h R4 %h R6 %h mem %h %h flags %h PC %h uPC %h",
                       opcode,a,b,result,cpu.scratch[28],cpu.scratch[30],ram[17],ram[18],cpu.nzvc,pc,address);
        end
    endtask
    task compare_float(input [31:0] a,b,input [3:0] expected,input bit fault=0);
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]='h00545251; ram[2]=0;
            cpu.scratch[26]=a; cpu.scratch[28]=b;
            enter('h81e); tick(); enter('h817); cpu.nzvc='hf;
            for(n=0;n<120 && address!=='h310 && address!=='hff8;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1 || memory_write)
                    $fatal(1,"CMPF at %h",address);
                tick();
            end
            if(address!==(fault ? 'hff8 : 'h310) || pc!==(fault ? 7 : 9) ||
               cpu.nzvc!==expected || cpu.scratch[26]!==a || cpu.scratch[28]!==b)
                $fatal(1,"CMPF %h %h uPC %h PC %h flags %h expected %h",a,b,address,pc,cpu.nzvc,expected);
        end
    endtask
    task floating_test(input bit dbl, input [31:0] low, input bit literal=0);
        reg reserved;
        reg [3:0] expected;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000;
            ram[1]={16'b0,literal ? 8'h3f : 8'h52,dbl ? 8'h73 : 8'h53};
            ram[2]=0;
            cpu.scratch[26]=low; cpu.scratch[27]='h87654321;
            reserved=!literal && low[15] && !(|low[14:7]);
            expected=literal ? 0 : low[15] ? 8 : |low[14:7] ? 0 : 4;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc='hf;
            for(n=0;n<100 && address!=='h310 && address!=='hff8;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1 || memory_write)
                    $fatal(1,"float test D %b at %h",dbl,address);
                tick();
            end
            if(address!==(reserved ? 'hff8 : 'h310) || pc!==(reserved ? 6 : 8) ||
               cpu.nzvc!==(reserved ? 15 : expected) ||
               cpu.scratch[26]!==low || cpu.scratch[27]!=='h87654321)
                $fatal(1,"TST D %b %h uPC %h PC %h flags %h expected %h",dbl,low,address,pc,cpu.nzvc,expected);
        end
    endtask
    // FRED/DRED immediate, deferred, PC-relative and displaced reads.
    task floating_source(input [7:0] opcode, input integer kind);
        integer after_src;
        reg [7:0] source;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<16;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[16]='h1234c080; ram[17]='h87654321;
            source=kind==0 ? 'h8f : kind==1 ? 'h62 : kind==2 ? 'haf : 'ha2;
            ram[1]={16'b0,source,opcode};
            cpu.scratch[26]=kind==1 ? 64 : 60;
            cpu.scratch[28]='hbad; cpu.scratch[29]='hbad;
            if(kind==0) begin
                {ram[3],ram[2],ram[1][31:16]}={16'b0,opcode[5] ? ram[17] : 32'b0,ram[16]};
                after_src=opcode[5] ? 14 : 10;
            end else begin
                if(kind>=2) ram[1][23:16]=kind==2 ? 57 : 4;
                after_src=kind==1 ? 6 : 7;
            end
            if(opcode[1:0]!=3) begin
                ram[after_src/4][8*(after_src%4)+:8]='h54;
                after_src=after_src+1;
            end
            expected=opcode[1:0]==3 ? 'hbad : opcode[1] ? 'h12344080 : ram[16];
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1 || memory_write)
                    $fatal(1,"float %h source %h uPC %h",opcode,source,address);
                tick();
            end
            if(address!=='h310 || pc!==after_src+2 || cpu.scratch[28]!==expected ||
               cpu.scratch[29]!==((opcode[5] && opcode[1:0]!=3) ? ram[17] : 'hbad) ||
               cpu.nzvc!==(opcode[1:0]==3 ? 8 : opcode[1] ? 0 : 9))
                $fatal(1,"float %h source %h PC %h CC %h R4 %h R5 %h",
                       opcode,source,pc,cpu.nzvc,cpu.scratch[28],cpu.scratch[29]);
        end
    endtask
    task floating_register(input [7:0] opcode, input [31:0] low);
        reg [31:0] expected, high;
        reg reserved;
        begin
            reset=1; tick(); reset=0;
            // R2 (and R3) to R4 (and R5).
            ram[0]='h44440000; ram[1]={16'h0054,8'h52,opcode}; ram[2]=0;
            cpu.scratch[26]=low; cpu.scratch[27]='h89abcdef;
            cpu.scratch[28]='hbad; cpu.scratch[29]='hbad;
            reserved=low[15] && !(|low[14:7]);
            expected=|low[14:7] ? low ^ (opcode[1] ? 32'h8000 : 0) : 0;
            high=opcode[5] && !reserved ? (expected==0 ? 0 : 32'h89abcdef) : 'hbad;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            for(n=0;n<100 && address!=='h310 && address!=='hff8;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1 || memory_write)
                    $fatal(1,"op %h low %h at %h",opcode,low,address);
                tick();
            end
            if(address!==(reserved ? 'hff8 : 'h310) || pc!==(reserved ? 7 : 9) ||
               cpu.nzvc!==(reserved ? 4'hf : {expected[15],~|expected,1'b0,!opcode[1]}) ||
               cpu.scratch[26]!==low || cpu.scratch[27]!=='h89abcdef ||
               cpu.scratch[28]!==(reserved ? 'hbad : expected) || cpu.scratch[29]!==high)
                $fatal(1,"op %h low %h PC %h flags %h R4 %h R5 %h expected %h %h",
                       opcode,low,pc,cpu.nzvc,cpu.scratch[28],cpu.scratch[29],expected,high);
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
            expected=(32'h4000+16*value) ^ (opcode[1] ? 32'h8000 : 0);
            enter('h81e); tick(); enter('h817);
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1 || memory_write)
                    $fatal(1,"float literal at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==9 || cpu.nzvc[3:1]!=={opcode[1],2'b0} || cpu.scratch[26]!==expected ||
               cpu.scratch[27]!==(opcode[5] ? 0 : 32'h12345678))
                $fatal(1,"op %h literal %h R2 %h R3 %h",opcode,value,cpu.scratch[26],cpu.scratch[27]);
        end
    endtask
    // EVKAB test 1 and EVKAC test 1. Trace only the first instruction.
    task trace_step(input [31:0] instruction, input [31:0] next_pc, saved_psl);
        integer entries;
        begin
            reset=1; tick(); reset=0; entries=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000; ram[1]=instruction;
            ram[10]=128; ram[48]=instruction[7:0]=='h96 ? 31 : 0; ram[49]='h55555555;
            cpu.scratch[14]=0; cpu.scratch[38]=384;
            cpu.scratch[24]=192; cpu.scratch[25]=196;
            enter('h81e); tick(); enter('h817);
            cpu.psw_controls=5; cpu.nzvc=6;
            for(n=0;n<180 && (!entries || address!=='h310);n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"trace at %h",address);
                if(cpu.trace_vector && cpu.native && !cpu.available && !cpu.target_fault)
                    $fatal(1,"Trace preempted an ordinary XB refill");
                if(address=='h15 && commit) entries=entries+1;
                tick();
            end
            if(entries!=1 || address!=='h310 || pc!==130 || cpu.trace_pending ||
               cpu.scratch[38]!==376 || ram[94]!==next_pc || ram[95]!==saved_psl ||
               (instruction[7:0]=='h96 && ram[48]!==32) ||
               (instruction[7:0]=='h50 && ram[49]!==0))
                $fatal(1,"trace %h count %d PC %h saved %h %h",instruction,entries,pc,ram[94],ram[95]);
        end
    endtask
    // FLOAT.MIC p.384. The final R2 clear shares IRD1 with the
    // next fetch. A target TB miss must not expose the FPD count.
    task poly_fetch;
        begin
            reset=1; tick(); reset=0;
            enter('h6fe);
            cpu.scratch[26]='h200ff;
            cpu.mme=1;
            cpu.trace_pending=1;
            #1;
            if(!cpu.defer_fetch || !commit || cpu.service_vector)
                $fatal(1,"POLY completion interrupted at %h",address);
            tick();
            if(cpu.scratch[26]!==0 || address!=='h722 || !cpu.trace_pending)
                $fatal(1,"POLY clear R2 %h at %h",cpu.scratch[26],address);
        end
    endtask
    task movq_overflow;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]='h0054637d; // MOVQ (R3),R4
            ram[48]='hffffffff; ram[49]='hffffffff;
            cpu.scratch[27]=192;
            enter('h81e); tick(); enter('h817);
            cpu.psw_controls='ha; cpu.nzvc='hb;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(cpu.overflow_pending || unsupported || parity_error || !cpu.present)
                    $fatal(1,"MOVQ unexpected trap at %h",address);
                tick();
            end
            if(address!=='h310 || cpu.overflow_pending || cpu.nzvc!==9 ||
               {cpu.scratch[29],cpu.scratch[28]}!==64'hffffffffffffffff)
                $fatal(1,"MOVQ flags %h overflow %b",cpu.nzvc,cpu.overflow_pending);
        end
    endtask
    task compatibility_op(input [15:0] insn, input [13:0] stop_at, input [15:0] source_word=0,
                          input [31:0] initial_value=0, expected_value=0, input [3:0] expected_flags=0);
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]={16'h0003,insn}; // PDP-11 instruction followed by BPT
            cpu.scratch[24]='h1235; cpu.scratch[25]=0; cpu.scratch[29]='hffff;
            cpu.scratch[26]=194; ram[48]=457; ram[50]='h55555555; ram[114]='hffffffff;
            cpu.scratch[30]=196; ram[49]='h8000;
            if(insn[11:0]=='h2c8) begin
                cpu.scratch[27]=200; cpu.scratch[24]=192;
                ram[50]='hffff; ram[48]='hffff;
            end
            if(insn=='h7642) begin
                cpu.scratch[24]=0; cpu.scratch[25]=1; cpu.scratch[26]=15;
            end
            if(insn=='h7602 || insn=='h7002 || insn=='h7202) begin
                cpu.scratch[24]={16'b0,initial_value[31:16]};
                cpu.scratch[25]={16'b0,initial_value[15:0]};
                cpu.scratch[26]=source_word;
            end
            if(insn=='h7440) begin
                cpu.scratch[24]=source_word;
                cpu.scratch[25]=initial_value;
            end
            if(insn=='h7883) cpu.scratch[27]=194;
            if(insn=='h65c0) begin
                cpu.scratch[24]='h80000000; ram[1]={16'h0000,insn}; ram[2]=3;
            end
            if(insn=='hd45) cpu.scratch[29]='h1234;
            if(insn=='hc45) cpu.scratch[29]=0;
            if(insn=='hd2) ram[48]='h00fe01c9;
            if(insn=='hc52) ram[48]='h000101c9;
            if(insn=='hcc5) cpu.scratch[29]='h4000;
            if(insn=='h8cc5) cpu.scratch[29]='h3480;
            if(insn=='hc85) cpu.scratch[29]=0;
            if(insn=='h8c85) cpu.scratch[29]='h3401;
            if(insn=='ha85) cpu.scratch[29]='h7fff;
            if(insn=='h8ac5) cpu.scratch[29]='h3480;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<30 && address!=='h722;n=n+1) tick();
            if(address!=='h722) $fatal(1,"Missing IRD1");
            cpu.compatibility_mode=1; cpu.nzvc=11;
            for(n=0;n<120 && address!==stop_at;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"CM instruction at %h PC %h",address,pc);
                tick();
            end
            if(address!==stop_at || pc!==(insn=='h65c0 ? 10 : stop_at=='he || insn=='h1df7 ? 8 : 6))
                $fatal(1,"CM %h at %h PC %h",insn,address,pc);
            if(insn=='h8a2a && (ram[114]!=='hffff00ff || ram[50]!=='h55555555 ||
                cpu.scratch[26]!==192 || cpu.nzvc!==4)) $fatal(1,"CM deferred CLRB");
            if(insn=='h0b05 && (cpu.scratch[29][15:0]!==16'h0001 || cpu.nzvc!==1))
                $fatal(1,"CM NEG R5 %h NZVC %h",cpu.scratch[29],cpu.nzvc);
            if(insn=='h0b45 && (cpu.scratch[29][15:0]!==16'h0000 || cpu.nzvc!==5))
                $fatal(1,"CM ADC R5 %h NZVC %h",cpu.scratch[29],cpu.nzvc);
            if(insn=='h0b85 && (cpu.scratch[29][15:0]!==16'hfffe || cpu.nzvc!==8))
                $fatal(1,"CM SBC R5 %h NZVC %h",cpu.scratch[29],cpu.nzvc);
            if(insn=='h0bc5 && (cpu.scratch[29][15:0]!==16'hffff || cpu.nzvc!==8))
                $fatal(1,"CM TST R5 %h NZVC %h",cpu.scratch[29],cpu.nzvc);
            if(insn=='h0a45 && (cpu.scratch[29][15:0]!==16'h0000 || cpu.nzvc!==5))
                $fatal(1,"CM COM R5 %h NZVC %h",cpu.scratch[29],cpu.nzvc);
            if(insn=='h7642 && (cpu.scratch[24]!==0 || cpu.scratch[25]!=='h8000 || cpu.nzvc!==10))
                $fatal(1,"CM ASHC odd R1 %h NZVC %h",cpu.scratch[25],cpu.nzvc);
            if((insn=='h7602 || insn=='h7002 || insn=='h7202) && (cpu.scratch[24]!=={16'b0,expected_value[31:16]} ||
               cpu.scratch[25]!=={16'b0,expected_value[15:0]} || cpu.scratch[26]!=={16'b0,source_word} ||
               cpu.nzvc!==expected_flags))
                $fatal(1,"CM register pair %h %h NZVC %h",cpu.scratch[24],cpu.scratch[25],cpu.nzvc);
            if(insn=='h7440 && (cpu.scratch[24]!=={16'b0,source_word} ||
               cpu.scratch[25][15:0]!==expected_value[15:0] || cpu.nzvc!==expected_flags))
                $fatal(1,"CM ASH R0,R1 %h %h NZVC %h",cpu.scratch[24],cpu.scratch[25],cpu.nzvc);
            if(insn=='h7883 && (cpu.scratch[27]!==0 || cpu.nzvc!==5))
                $fatal(1,"CM XOR R2,R3 result or carry %h %h",cpu.scratch[27],cpu.nzvc);
            if(insn=='h65c0 && (cpu.scratch[24][15:0]!==0 || cpu.nzvc!==4))
                $fatal(1,"CM ADD #0,R0 result or NZVC %h %h",cpu.scratch[24],cpu.nzvc);
            if(insn[11:0]=='h2c8 && (cpu.nzvc!==(insn=='h62c8 ? 9 : 4) ||
               ram[48][15:0]!==(insn=='h62c8 ? 16'hfffe : insn=='he2c8 ? 16'h0000 : 16'hffff)))
                $fatal(1,"CM %h memory pair %h NZVC %h",insn,ram[48],cpu.nzvc);
            if(insn=='hd45 && (ram[48]!=='h123401c9 || cpu.scratch[30]!==194 || cpu.nzvc!==1))
                $fatal(1,"MFPI R5");
            if(insn=='hd85 && (cpu.scratch[29]!=='h8000 || cpu.scratch[30]!==198 || cpu.nzvc!==9))
                $fatal(1,"MTPI R5");
            if(insn=='hc45 && (cpu.scratch[29]!==1 || cpu.nzvc!==0))
                $fatal(1,"CM ROL through carry");
            if(insn=='hd2 && (ram[48]!=='hfe0001c9 || cpu.scratch[26]!==196 || cpu.nzvc!==4))
                $fatal(1,"CM SWAB (R2)+ %h R2 %h NZVC %h",ram[48],cpu.scratch[26],cpu.nzvc);
            if(insn=='hc52 && (ram[48]!=='h000301c9 || cpu.scratch[26]!==196 || cpu.nzvc!==0))
                $fatal(1,"CM ROL (R2)+ %h R2 %h NZVC %h",ram[48],cpu.scratch[26],cpu.nzvc);
            if(insn=='hcc5 && (cpu.scratch[29]!=='h8000 || cpu.nzvc!==10))
                $fatal(1,"CM ASL R5 %h NZVC %h",cpu.scratch[29],cpu.nzvc);
            if(insn=='h8cc5 && (cpu.scratch[29]!=='h3400 || cpu.nzvc!==7))
                $fatal(1,"CM ASLB R5 %h NZVC %h",cpu.scratch[29],cpu.nzvc);
            if(insn=='hc85 && (cpu.scratch[29]!==0 || cpu.nzvc!==4))
                $fatal(1,"CM ASR zero must clear C and V");
            if(insn=='h8c85 && (cpu.scratch[29]!=='h3400 || cpu.nzvc!==7))
                $fatal(1,"CM ASRB one R5 %h NZVC %h",cpu.scratch[29],cpu.nzvc);
            if(insn=='ha85 && (cpu.scratch[29]!=='h8000 || cpu.nzvc!==11))
                $fatal(1,"CM INC overflow");
            if(insn=='h8ac5 && (cpu.scratch[29]!=='h347f || cpu.nzvc!==3))
                $fatal(1,"CM DECB overflow");
            if(insn=='h1001 && (cpu.scratch[25]!=='h1235 || cpu.nzvc!==1))
                $fatal(1,"CM MOV R1 %h",cpu.scratch[25]);
            if((insn=='ha05 || insn=='h8a05) &&
               (cpu.nzvc!==4 || cpu.scratch[29][15:0]!==(insn[15] ? 16'hff00 : 16'h0000)))
                $fatal(1,"CM %h R5 %h NZVC %h",insn,cpu.scratch[29],cpu.nzvc);
        end
    endtask
    // VAX Architecture Reference Manual, literal mode and process context.
    // Both faults must save the instruction PC and use the kernel stack.
    task decode_fault(input [31:0] instruction,input [1:0] mode,input [7:0] vector);
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000; ram[1]=instruction; ram[vector>>2]=128;
            cpu.scratch[26]=0; cpu.scratch[27]=1; // EXTV position and size
            cpu.scratch[14]=0; cpu.scratch[38]=mode==0 ? 384 : 320;
            cpu.scratch[40]=384;
            enter('h81e); tick(); enter('h817);
            cpu.status.mode=mode; cpu.status.interrupt_stack=0;
            cpu.nzvc=9;
            for(n=0;n<180 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"decode fault %h at %h",instruction,address);
                tick();
            end
            if(address!=='h310 || pc!==130 || cpu.status.mode!==0 ||
               cpu.scratch[38]!==376 || ram[94]!==4 || ram[95][25:24]!==mode || ram[95][3:0]!==9)
                $fatal(1,"fault %h vector %h at %h PC %h SP %h frame %h %h",
                       instruction,vector,address,pc,cpu.scratch[38],ram[94],ram[95]);
        end
    endtask
    task convert_autoincrement;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000; ram[1]='h0087014c; // CVTBF #1,(R7)+
            cpu.scratch[31]=192;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<180 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"CVTBF at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==9 || ram[48]!=='h4080 || cpu.scratch[31]!==196)
                $fatal(1,"CVTBF at %h PC %h result %h R7 %h",address,pc,ram[48],cpu.scratch[31]);
        end
    endtask
    task arithmetic_flags(input bit rotate, input [31:0] addend);
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            // ROTL (R0),R1,(R2) or EMUL #1,R1,R2,R3.
            ram[1]=rotate ? 'h6251609c : 'h5251017a;
            ram[2]=rotate ? 0 : 'h53;
            cpu.scratch[24]=191; ram[47]='h01000000;
            cpu.scratch[25]=rotate ? 'h60000000 : 'hffffffff;
            cpu.scratch[26]=rotate ? 199 : addend;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=3; cpu.psw_controls=2;
            for(n=0;n<180 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present || cpu.overflow_pending)
                    $fatal(1,"arith flags at %h",address);
                tick();
            end
            if(address!=='h310 || (rotate ?
               ({ram[50][23:0],ram[49][31:24]}!=='hc0000000 || cpu.nzvc!==9) :
               (cpu.scratch[27]!==addend-1 || cpu.scratch[28]!==(addend==0 ? -1 : 0) ||
                cpu.nzvc!==(addend==0 ? 8 : addend==1 ? 4 : 0))))
                $fatal(1,"flags at %h NZVC %h",address,cpu.nzvc);
        end
    endtask
    // CMT098 DECIMAL.MIC p.789. STEPC is byte count minus one.
    // With one through four bytes left the low bits select width,
    // not the pending timer. Only the middle of the string can yield.
    task decimal_dispatch;
        integer count;
        begin
            reset=1; tick(); reset=0;
            for(count=0;count<6;count=count+1) begin
                enter('h13c1);
                cpu.flow.step_count=count[4:0];
                force cpu.timer_service=0;
                force cpu.irq_pending=0;
                #1;
                if(cpu.branch_mask!==(count<4 ? count : 4))
                    $fatal(1,"DS.READ idle count %d mask %h",count,cpu.branch_mask);
                force cpu.irq_pending=1;
                #1;
                if(cpu.branch_mask!==(count<4 ? count : 5))
                    $fatal(1,"DS.READ IRQ count %d mask %h",count,cpu.branch_mask);
                release cpu.irq_pending;
                force cpu.timer_service=1;
                #1;
                if(!cpu.present || cpu.branch_mask!==(count<4 ? count : 5))
                    $fatal(1,"DS.READ timer count %d mask %h",count,cpu.branch_mask);
                release cpu.timer_service;
            end
            reset=1; tick(); reset=0;
        end
    endtask
    // DEC VARM, PDP-11 Compatibility Mode, p.319. EVKAD 4.11.
    task automatic cm_signed_branches;
        bit less, take;
        for(integer op=4;op<=7;op++) for(integer flags=0;flags<16;flags++) begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]={16'h0003,op[7:0],8'h07};
            enter('h81e); tick(); enter('h817);
            for(integer k=0;k<30 && address!=='h722;k++) tick();
            if(address!=='h722) $fatal(1,"CM branch missing IRD1");
            cpu.compatibility_mode=1; cpu.nzvc=flags[3:0];
            less=flags[3]^flags[1];
            case(op)
                4: take=!less;
                5: take=less;
                6: take=!less && !flags[2];
                7: take=less || flags[2];
            endcase
            for(integer k=0;k<30 && address!=='h148c;k++) tick();
            if(address!=='h148c || pc!==(take ? 20 : 6) || cpu.nzvc!==flags[3:0])
                $fatal(1,"CM branch op %h NZVC %h PC %h uPC %h",op,flags,pc,address);
        end
    endtask
    task automatic cm_jsr;
        for(integer r=0;r<6;r++) begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]='h0010081f | (r<<6);
            ram[48]='haaaa5555;
            cpu.scratch[24+r]='h1234+r;
            cpu.scratch[30]=196;
            enter('h81e); tick(); enter('h817);
            for(integer k=0;k<30 && address!=='h722;k++) tick();
            if(address!=='h722) $fatal(1,"CM JSR missing IRD1");
            cpu.compatibility_mode=1; cpu.nzvc=2;
            for(integer k=0;k<60 && address!=='h1496;k++) tick();
            if(address!=='h1496 || pc!==16 || cpu.scratch[24+r]!==8 ||
               cpu.scratch[30]!==194 || ram[48]!==('h12345555+(r<<16)) || cpu.nzvc!==2)
                $fatal(1,"JSR R%d PC %h link %h SP %h stack %h uPC %h",r,pc,
                    cpu.scratch[24+r],cpu.scratch[30],ram[48],address);
        end
    endtask
    task trace_tests;
        begin
            decimal_dispatch();
            // EVKAB 137. MOVTUC remains in IR throughout vector entry.
            // The interrupt orders must leave V clear until an escape.
            for(integer edge_case=0;edge_case<2;edge_case++) begin
                reset=1; tick(); reset=0;
                enter(edge_case ? 'heee : 'heea);
                cpu.operands.ir='h2f; cpu.nzvc=4;
                for(n=0;n<20 && address!=='heec;n=n+1) tick();
                if(address!=='heec || cpu.nzvc!==4 || !cpu.present)
                    $fatal(1,"MOVTUC vector entry %h NZVC %h",address,cpu.nzvc);
            end
            for(integer m=1;m<=3;m++) begin
                decode_fault('h06,m[1:0],'h10);
                decode_fault('h07,m[1:0],'h10);
            end
            decode_fault('h0353620e,0,'h1c); // INSQUE (R2),R3
            decode_fault('h002e00f4,0,'h1c); // SOBGEQ #0,disp
            decode_fault('h008ff5,0,'h1c); // SOBGTR immediate
            decode_fault('h59035b55,0,'h1c); // POLYF R11,#3,R9
            decode_fault('h005352ee,0,'h1c); // EXTV R2,R3,literal
            decode_fault('h0350d0,0,'h1c); // MOVL R0,literal
            decode_fault('h5040d0,0,'h1c); // register as index base
            decode_fault('h4140d0,0,'h1c); // two index specifiers
            decode_fault('h009e,0,'h1c);
            decode_fault('h4fd0,0,'h1c);
            decode_fault('h1a94,0,'h1c);
            decode_fault('h3fb4,0,'h1c);
            decode_fault('h1f96,0,'h1c);
            decode_fault('h20d7,0,'h1c);
            poly_fetch();
            trace_step('h00003931,64,'h56); // BRW beyond both XB words
            trace_step('h01000031,7,'h56); // BRW +0
            trace_step('h01000111,7,'h56); // BRB +1
            trace_step('h016096,6,'h50); // INCB (R0)
            trace_step('h01616050,7,'h54); // MOVF (R0),(R1)
            movq_overflow();
            arithmetic_flags(1,0);
            for(integer a=0;a<3;a++) arithmetic_flags(0,a);
            convert_autoincrement();
            cm_signed_branches();
            cm_jsr();
            compatibility_op('h8a2a,'he); // CLRB @-(R2)
            compatibility_op('h0b05,'he); // NEG R5
            compatibility_op('h0b45,'he); // ADC R5
            compatibility_op('h0b85,'he); // SBC R5
            compatibility_op('h0bc5,'he); // TST R5
            compatibility_op('h0a45,'he); // COM R5
            compatibility_op('h22c8,'he); // CMP (R3),(R0)
            compatibility_op('ha2c8,'he); // CMPB (R3),(R0)
            // DIV R2,R0. The remainder has the dividend's sign.
            compatibility_op('h7202,'he,2,4,'h00020000,0);
            compatibility_op('h7202,'he,'hfffe,4,'hfffe0000,8);
            compatibility_op('h7202,'he,2,'hfffffffb,'hfffeffff,8);
            compatibility_op('h7202,'he,'hfffe,'hfffffffb,'h0002ffff,0);
            compatibility_op('h7202,'he,2,'hffff0000,'h80000000,8);
            // MUL R2,R0. C reports a product outside the signed word range.
            compatibility_op('h7002,'he,3,'h00020000,6,0);
            compatibility_op('h7002,'he,3,'hffff0000,'hfffffffd,8);
            compatibility_op('h7002,'he,'hfffd,'h00020000,'hfffffffa,8);
            compatibility_op('h7002,'he,'hfffd,'hffff0000,3,0);
            compatibility_op('h7002,'he,1,'h80000000,'hffff8000,8);
            compatibility_op('h7002,'he,'hffff,'h80000000,'h8000,1);
            compatibility_op('h7002,'he,'h7fff,'h7fff0000,'h3fff0001,1);
            compatibility_op('h7002,'he,0,'hffff0000,0,4);
            compatibility_op('h7642,'he); // ASHC R2,R1 aliases both halves
            // ASHC R2,R0. Check both halves across the word boundary.
            compatibility_op('h7602,'he,'hffff,'h80010001,'hc0008000,9);
            compatibility_op('h7602,'he,1,'h00018000,'h00030000,0);
            // CM.ASH R0,R1. Count uses only the low six bits.
            compatibility_op('h7440,'he,'hffc1,'h8000,0,7);
            compatibility_op('h7440,'he,63,'h8001,'hc000,9);
            compatibility_op('h7440,'he,63,'h8000,'hc000,8);
            compatibility_op('h7440,'he,14,1,'h4000,0);
            compatibility_op('h7883,'he);
            compatibility_op('h65c0,'he);
            compatibility_op('h62c8,'he); // ADD (R3),(R0)
            compatibility_op('he2c8,'he); // SUB (R3),(R0)
            compatibility_op('hd45,'he);  // MFPI R5
            compatibility_op('hd85,'he);  // MTPI R5
            compatibility_op('hc45,'he);  // ROL R5
            compatibility_op('hd2,'he);   // SWAB (R2)+
            compatibility_op('hc52,'he);  // ROL (R2)+
            compatibility_op('hcc5,'he);  // ASL R5
            compatibility_op('h8cc5,'he); // ASLB R5
            compatibility_op('hc85,'he);  // ASR R5
            compatibility_op('h8c85,'he); // ASRB R5
            compatibility_op('ha85,'he);  // INC R5
            compatibility_op('h8ac5,'he); // DECB R5
            compatibility_op('h1001,'he); // MOV R0,R1
            compatibility_op('h0a05,'he); // CLR R5
            compatibility_op('h8a05,'he); // CLRB R5
            compatibility_op('h1df7,'hfd9); // odd PC-relative source
            compatibility_op('h0a3f,'h1486); // PC deferred
            compatibility_op('h1201,'hfd9); // MOV (R0),R1 odd address
            compatibility_op('h0e10,'h10f); // reserved opcode, non-register

            $display("PASS EVKAB and EVKAC trace and MOVQ overflow");
        end
    endtask
    task opcode_fault(input [7:0] op, input [7:0] vector);
        integer entries;
        begin
            reset=1; tick(); reset=0; entries=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000; ram[1]={24'h03c4fe,op};
            ram[vector>>2]=128;
            cpu.scratch[14]=0; cpu.scratch[38]=384;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=9;
            for(n=0;n<180 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"fault opcode %h at %h",op,address);
                if(commit && address=='hecd) begin
                    entries=entries+1;
                    if(cpu.va!==vector || cpu.pcback!==6 || pc!==6)
                        $fatal(1,"opcode %h vector %h PC %h",op,cpu.va,pc);
                end
                tick();
            end
            if(entries!=1 || address!=='h310 || pc!==130 ||
               cpu.scratch[38]!==376 || ram[94]!==4 || ram[95]!==9)
                $fatal(1,"opcode %h PC %h SP %h saved PC/PSL %h %h",
                       op,pc,cpu.scratch[38],ram[94],ram[95]);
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
    // IANDE.MIC pp.968–969. Save the outgoing mode's SP after popping
    // the frame and select the target stack from the new PSL.
    task return_mode(input [1:0] from_mode, input [1:0] to_mode, input bit pending=0);
        integer slot;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000; ram[1]=2;
            ram[96]=64; ram[97]={6'b0,to_mode,to_mode,22'b0};
            cpu.scratch[38]=384;
            for(slot=0;slot<4;slot=slot+1) cpu.scratch[40+slot]=128+32*slot;
            enter('h81e); tick(); enter('h817);
            cpu.status.interrupt_stack=0;
            cpu.status.ipl=0;
            cpu.status.mode=from_mode;
            cpu.status.ast_level=pending ? 3 : 4;
            cpu.scratch[15]=0;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1 || memory_write)
                    $fatal(1,"REI %d to %d at %h",from_mode,to_mode,address);
                tick();
            end
            if(address!=='h310 || pc!==66 || cpu.status.mode!==to_mode ||
               cpu.scratch[38]!==(from_mode==to_mode ? 392 : 128+32*to_mode))
                $fatal(1,"REI %d to %d PC %h SP %h exit %h",from_mode,to_mode,pc,cpu.scratch[38],address);
            if(cpu.scratch[15]!==((pending && to_mode==3) ? 4 : 0) ||
               cpu.software_level!==((pending && to_mode==3) ? 2 : 0))
                $fatal(1,"REI AST SISR %h software level %d",cpu.scratch[15],cpu.software_level);
            for(slot=0;slot<4;slot=slot+1)
                if(cpu.scratch[40+slot]!==(slot==from_mode ? 392 : 128+32*slot))
                    $fatal(1,"REI stack %d changed to %h",slot,cpu.scratch[40+slot]);
        end
    endtask
    // IANDE.MIC pp.968–969. Finish an REI from kernel mode with a
    // cold translation buffer on the first outer-mode fetch.
    task automatic return_miss(input [1:0] mode);
        integer j;
        begin
            reset=1; tick(); reset=0;
            for(j=0;j<128;j=j+1) ram[j]=0;
            ram[0]='h44440000; ram[1]=2;
            ram[96]='h7ff97e72; ram[97]={6'b0,mode,mode,22'b0};
            cpu.scratch[38]=384; cpu.scratch[40+mode]='h7ffed24a;
            enter('h81e); tick(); enter('h817);
            cpu.status.interrupt_stack=0; cpu.status.ipl=0;
            cpu.status.mode=0; cpu.status.ast_level=4;
            for(j=0;j<100 && address!=='hfde;j=j+1) tick();
            if(address!=='hfde) $fatal(1,"REI PC load at %h",address);
            // The short bench reads the exception frame physically.
            // Enable translation before PC changes to the return address.
            for(j=0;j<256;j=j+1) begin
                cpu.translations.bank[0].ram[j]=40'h8000700000;
                cpu.translations.bank[1].ram[j]=40'h8000700000;
            end
            cpu.mme=1;
            for(j=0;j<100 && !cpu.trap;j=j+1) tick();
            if(cpu.trap!==1 || cpu.fetch_result!==1 || cpu.vector_bits!==9 || cpu.current_mode!==mode ||
               pc!=='h7ff97e72 || cpu.scratch[38]!=='h7ffed24a || cpu.scratch[40]!==392)
                $fatal(1,"REI fetch trap at %h PC %h mode %h SP %h KSP %h",address,pc,
                       cpu.current_mode,cpu.scratch[38],cpu.scratch[40]);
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
    task indexed_subtract;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            // SUBW2 R3,98(R2)[R5]. Target word is the upper half of longword 41.
            ram[0]='h44440000; ram[1]='ha24553a2; ram[2]='h62;
            cpu.scratch[27]=7; cpu.scratch[26]=64; cpu.scratch[29]=2;
            ram[41]='h0012beef;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"SUBW2 at %h PC %h",address,pc);
                tick();
            end
            if(address!=='h310 || pc!==11 || ram[41]!=='h000bbeef || cpu.nzvc!==0 ||
               cpu.scratch[27]!==7 || cpu.scratch[26]!==64 || cpu.scratch[29]!==2)
                $fatal(1,"SUBW2 PC %h data %h flags %h",pc,ram[41],cpu.nzvc);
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
    task save_context(input from_isp, input [4:0] level);
        integer writes;
        reg [31:0] expected_ksp;
        reg [19:0] touched;
        begin
            reset=1; tick(); reset=0; writes=0; touched=0;
            for(i=0;i<128;i=i+1) ram[i]='hdeadbeef;
            ram[0]='h44440000; ram[1]=7; ram[2]=0;
            ram[96]='h80001234; ram[97]='h03000005;
            for(i=0;i<14;i=i+1) cpu.scratch[24+i]='h12340000+i;
            cpu.scratch[38]=384; cpu.scratch[40]=360;
            cpu.scratch[41]=188; cpu.scratch[42]=144; cpu.scratch[43]=160;
            cpu.scratch[44]=480; cpu.scratch[45]=256;
            enter('h81e); tick(); enter('h817);
            cpu.status.interrupt_stack=from_isp; cpu.status.ipl=level;
            for(n=0;n<400 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"SVPCTX at %h",address);
                if(memory_ready && memory_write) begin
                    if(memory_address<256 || memory_address>=336 || lanes!==15 ||
                       touched[memory_address[6:2]]) $fatal(1,"unexpected PCB write %h",memory_address);
                    touched[memory_address[6:2]]=1;
                    writes=writes+1;
                end
                tick();
            end
            expected_ksp=from_isp ? 360 : 392;
            if(address!=='h310 || pc!==7 || writes!=20 || !(&touched) ||
               cpu.status.interrupt_stack!==1 || cpu.status.ipl!==(level==0 ? 1 : level) ||
               cpu.scratch[38]!==(from_isp ? 392 : 480) || cpu.scratch[40]!==expected_ksp ||
               ram[64]!==expected_ksp || ram[65]!==188 || ram[66]!==144 || ram[67]!==160 ||
               ram[82]!==ram[96] || ram[83]!==ram[97] || ram[84]!=='hdeadbeef)
                $fatal(1,"SVPCTX PC %h SP %h KSP %h IPL %h writes %d",
                       pc,cpu.scratch[38],ram[64],cpu.status.ipl,writes);
            for(i=0;i<14;i=i+1)
                if(ram[68+i]!=='h12340000+i) $fatal(1,"SVPCTX R%0d %h",i,ram[68+i]);
        end
    endtask
    task load_context(input from_isp, input [1:0] invalid);
        integer writes;
        begin
            reset=1; tick(); reset=0; writes=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            // LDPCTX, REI. Put distinct values in every PCB slot.
            ram[0]='h44440000; ram[1]='h206;
            ram[64]=384; ram[65]=128; ram[66]=144; ram[67]=160;
            for(i=0;i<14;i=i+1) ram[68+i]=32+i;
            ram[82]=64; ram[83]=5;
            ram[84]='h8012128c; ram[85]='h04000800;
            ram[86]='h7f802000; ram[87]='h200000;
            if(invalid==1) ram[85][22]=1;
            if(invalid==2) ram[87][30]=1;
            cpu.scratch[45]=256; cpu.scratch[38]=from_isp ? 500 : 384;
            cpu.scratch[44]=480; cpu.scratch[15]=0;
            enter('h81e); tick(); enter('h817);
            cpu.status.interrupt_stack=from_isp; cpu.status.ipl=8;
            cpu.flow.datapath.long_literal='hffffffff;
            for(n=0;n<600 && address!=='h310 && address!=='hff8;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"LDPCTX at %h",address);
                if(memory_ready && memory_write) begin
                    if(lanes!==15 || memory_address!==380-4*writes || payload!==(writes==0 ? 5 : 64))
                        $fatal(1,"LDPCTX write %h to %h",payload,memory_address);
                    writes=writes+1;
                end
                tick();
            end
            if(invalid!=0) begin
                if(address!=='hff8 || writes!=0)
                    $fatal(1,"LDPCTX accepted reserved length bits %d",invalid);
            end else begin
                for(i=0;i<14;i=i+1)
                    if(cpu.scratch[24+i]!==32+i) $fatal(1,"LDPCTX R%0d %h",i,cpu.scratch[24+i]);
                if(writes!=2 || address!=='h310 || pc!==66 || cpu.nzvc!==5 ||
                   cpu.ipl!==0 || cpu.interrupt_stack!==0 || cpu.scratch[38]!==384 ||
                   cpu.scratch[40]!==384 || cpu.scratch[41]!==128 || cpu.scratch[42]!==144 ||
                   cpu.scratch[43]!==160 || cpu.scratch[44]!==(from_isp ? 500 : 480))
                    $fatal(1,"LDPCTX/REI stack switch %h PC %h SP %h",address,pc,cpu.scratch[38]);
                if(cpu.ast_level!==4 || cpu.scratch[48]!==ram[84] || cpu.scratch[49]!=='h800 ||
                   cpu.scratch[50]!==ram[86] || cpu.scratch[51]!==ram[87])
                    $fatal(1,"LDPCTX page registers %h %h %h %h AST %h",cpu.scratch[48],cpu.scratch[49],cpu.scratch[50],cpu.scratch[51],cpu.ast_level);
            end
        end
    endtask
    task change_mode(input [1:0] requested, input [1:0] mode, input [15:0] code,input bit refill=0);
        reg [31:0] stack;
        integer walks;
        integer writes, probes, slot;
        reg [1:0] target;
        reg [31:0] saved_psl;
        begin
            reset=1; tick(); reset=0; writes=0; probes=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            // CHMx cannot reduce privilege. Its opcode still selects the vector.
            target=mode<requested ? mode : requested;
            ram[0]='h44440000; ram[1]={code,8'h8f,6'h2f,requested}; ram[16+requested]=128;
            cpu.scratch[14]=0; for(slot=0;slot<4;slot=slot+1) cpu.scratch[40+slot]=256+16*slot;
            stack=refill ? 'h80000380 : 384;
            walks=0;
            cpu.scratch[40+target]=stack;
            cpu.scratch[38]=mode==target ? stack : 448;
            enter('h81e); tick(); enter('h817);
            cpu.status.mode=mode; cpu.nzvc=9; cpu.psw_controls=14;
            saved_psl={6'b0,mode,16'b0,8'he9};
            if(refill) begin
                // Code page remains user accessible. Executive stack is
                // writable by executive mode only or more privileged.
                cpu.scratch[52]='h100; cpu.scratch[53]=3;
                ram[65]='hae000000;
                cpu.translations.bank[1].ram[129]=40'h8000700000;
                cpu.translations.bank[1].ram[0]={1'b1,16'b0,3'b111,20'b0};
                cpu.translations.bank[0].ram[0]={1'b0,16'h8000,2'b11,1'b0,15'b0,4'h4,1'b0};
                cpu.translations.bank[0].ram[129]=40'h8000700000;
                cpu.mme=1;
            end
            for(n=0;n<180 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"CHMx at %h",address);
                if(commit && address=='h179b) begin
                    if(cpu.va!==stack-(probes==0 ? 1 : 12) || cpu.access_mode!==target || !cpu.need_write)
                        $fatal(1,"CHMx probe %h mode %h",cpu.va,cpu.access_mode);
                    probes=probes+1;
                end
                if(refill && memory_ready && memory_address=='h104) begin
                    if(memory_write || cpu.current_mode!==target)
                        $fatal(1,"CHME stack PTE read in mode %h",cpu.current_mode);
                    walks=walks+1;
                end
                if(memory_ready && memory_write) begin
                    if(memory_address!==380-4*writes || lanes!==15)
                        $fatal(1,"CHMx stack write %h",memory_address);
                    writes=writes+1;
                end
                tick();
            end
            if(walks!=refill || probes!=2 || writes!=3 || address!=='h310 || pc!==130 ||
               cpu.scratch[38]!==stack-12 || cpu.scratch[40+mode]!==(mode==target ? stack : 448) ||
               cpu.current_mode!==target || cpu.status.prior_mode!==mode || cpu.interrupt_stack ||
               ram[93]!=={{16{code[15]}},code} || ram[94]!==8 || ram[95]!==saved_psl ||
               cpu.nzvc!==0 || cpu.psw_controls!==0)
                $fatal(1,"CHMx from %h code %h PC %h SP %h frame %h %h %h PSL %h",mode,
                    code,pc,cpu.scratch[38],ram[93],ram[94],ram[95],{cpu.psw_controls,cpu.nzvc});
        end
    endtask
    task add_interlocked(input integer dest, input [15:0] lhs, rhs, input [3:0] expected);
        integer locks, unlocks;
        begin
            reset=1; tick(); reset=0; locks=0; unlocks=0;
            ram[0]='h44440000;
            ram[1]={rhs,16'h8f58}; // ADAWI #rhs,R2 or (R2)
            ram[2]=dest==0 ? 'h52 : 'h62;
            cpu.scratch[26]=dest==0 ? {16'hdead,lhs} : 64+dest-1;
            ram[16]=dest==1 ? {16'hdead,lhs} : {lhs,16'hdead};
            enter('h81e); tick(); enter('h817);
            for(n=0;n<130 && address!=='h310 && address!=='hff8;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"ADAWI at %h PC %h",address,pc);
                if(memory_ready && !cpu.prefetch) begin
                    if(dest==0 || dest==2 || memory_address!==64 || lanes!==(dest==1 ? 3 : 12))
                        $fatal(1,"ADAWI access %h lanes %h",memory_address,lanes);
                    if(cpu.memory_read_lock && unlocks==0) locks=locks+1;
                    else if(cpu.memory_write_unlock && locks==1) unlocks=unlocks+1;
                    else $fatal(1,"ADAWI lock order");
                end
                tick();
            end
            if(dest==2 ? (address!=='hff8 || locks!=0 || unlocks!=0) :
               (address!=='h310 || pc!==11 || cpu.nzvc!==expected ||
                locks!=(dest!=0) || unlocks!=locks ||
                (dest==0 ? cpu.scratch[26] : ram[16])!==
                    (dest==3 ? {lhs+rhs,16'hdead} : {16'hdead,lhs+rhs})))
                $fatal(1,"ADAWI dest %d PC %h flags %h R2 %h memory %h",dest,pc,cpu.nzvc,cpu.scratch[26],ram[16]);
        end
    endtask
    // ADDL2 must carry across the page and preserve both adjacent words.
    // The second page can miss the TB or permit a read but deny the store.
    task page_modify(input bit deny, miss,input integer offset);
        integer beats;
        reg [63:0] before_pair;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<256;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            // VMS 5.5-2 startup at 80623356 uses ADDL2 R1,(R0)
            // with VA 80622FFD. Also exercise the other two split points.
            ram[1]='h006051c0;
            {ram[128],ram[127]}=64'h55aa000000005555 & ~(64'hffffffff << (8*offset)) |
                                 (64'h1234ffff << (8*offset));
            before_pair={ram[128],ram[127]};
            cpu.scratch[52]='h180; cpu.scratch[53]=2;
            ram['h184>>2]='hf0000001;
            enter('h81e); tick(); enter('h817);
            cpu.scratch[24]='h800001fc+offset;
            cpu.scratch[25]=1;
            cpu.translations.bank[0].ram[0]=40'h4000700005;
            cpu.translations.bank[0].ram[128]=40'h4000700005;
            cpu.translations.bank[0].ram[129]=miss ? 40'h8000700000 : deny ? 40'h4000700027 : 40'h4000600025;
            cpu.translations.bank[1].ram[0]=40'h8000700000;
            cpu.translations.bank[1].ram[128]=40'h8000700000;
            cpu.translations.bank[1].ram[129]=40'h8000700000;
            cpu.mme=1;
            beats=0;
            for(n=0;n<300 && address!=='h310 && !(deny && address=='h1583);n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"PB modify at %h VA %h",address,cpu.va);
                if(memory_ready && memory_write && memory_address!='h184) beats=beats+1;
                tick();
            end
            if(miss && ram['h184>>2]!=='hf4000001) $fatal(1,"missing dirty bit");
            if(deny ? (address!=='h1583 || beats!=0 || {ram[128],ram[127]}!==before_pair) :
               (address!=='h310 || beats!=2 || {ram[128],ram[127]}!==(before_pair+(64'd1 << (8*offset)))))
                $fatal(1,"PB modify %h VA %h beats %d data %h",address,cpu.va,beats,{ram[128],ram[127]});
        end
    endtask
    task page_write(input bit deny, miss);
        integer beats;
        reg checked;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<256;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]='h0060547d; // MOVQ R4,(R0)
            ram[127]='haaaa5555; ram[128]='h55aa55aa; ram[129]='hbbccddff;
            cpu.scratch[52]='h180; cpu.scratch[53]=2;
            ram['h184>>2]='hf0000001; // Second system PTE, M initially clear.
            cpu.scratch[28]='h12345678; cpu.scratch[29]='h9abcdef0;
            enter('h81e); tick(); enter('h817);
            // System VA 800001FE spans frames 0 and 1. Code is in P0.
            cpu.scratch[24]='h800001fe;
            cpu.translations.bank[0].ram[0]=40'h4000700005;
            cpu.translations.bank[0].ram[128]=40'h4000700005;
            cpu.translations.bank[0].ram[129]=miss ? 40'h8000700000 : deny ? 40'h4000700027 : 40'h4000600025;
            cpu.translations.bank[1].ram[0]=40'h8000700000;
            cpu.translations.bank[1].ram[128]=40'h8000700000;
            cpu.translations.bank[1].ram[129]=40'h8000700000;
            cpu.mme=1;
            checked=0; beats=0;
            for(n=0;n<300 && address!=='h310 && !(deny && address=='h1583);n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"PB write at %h VA %h",address,cpu.va);
                if(commit && address=='h133d && cpu.va=='h80000206) checked=1;
                if(memory_ready && memory_write) begin
                    if(!checked || deny) $fatal(1,"store before successful probe");
                    if(memory_address=='h184) begin
                        if(!miss || payload!=='hf4000001 || beats!=0) $fatal(1,"PTE write %h",payload);
                    end else beats=beats+1;
                end
                tick();
            end
            if(miss && ram['h184>>2]!=='hf4000001) $fatal(1,"missing page dirty bit");
            if(!checked || (deny ? (address!=='h1583 || cpu.split_active || beats!=0 || cpu.va!=='h800001fe ||
                 {ram[129],ram[128],ram[127]}!==96'hbbccddff55aa55aaaaaa5555) :
                (address!=='h310 || beats!=4 || {ram[129],ram[128],ram[127]}!==96'hbbcc9abcdef0123456785555)))
                $fatal(1,"PB write %h VA %h beats %d data %h",address,cpu.va,beats,{ram[129],ram[128],ram[127]});
        end
    endtask
    task br5_interrupt(input [9:0] vector);
        integer grants, entries;
        begin
            reset=1; tick(); reset=0; grants=0; entries=0;
            for(i=0;i<256;i=i+1) ram[i]=0;
            // Mask BR5 for INCL R4, then lower IPL to 7 and repeat.
            ram[0]='h44440000; ram[1]='h07da54d6; ram[2]='h0054d612;
            // UDA50 configuration A4FF selects vector 1FC. The UBI
            // adds 200 to give the SCB offset 3FC (UI750 Fig.3-25).
            // MBA0 instead supplies nexus vector 150 directly.
            ram[vector[9:2]]=65; ram[16]=2; // REI on ISP
            cpu.scratch[14]=0; cpu.scratch[38]=320; cpu.scratch[44]=384;
            cpu.scratch[28]=7;
            enter('h81e); tick(); enter('h817);
            cpu.status.ipl='h15; cpu.status.ast_level=4;
            br5_vector=vector;
            for(n=0;n<400 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"BR5 at %h PC %h MDR %h VA %h",address,pc,cpu.mdr,cpu.va);
                if(br5_grant) begin
                    grants=grants+1;
                    if(address!=='hf77 || cpu.ipl!==7 || cpu.scratch[28]!==8)
                        $fatal(1,"BR5 grant at %h IPL %h",address,cpu.ipl);
                end
                if(cpu.native && commit && pc==64) begin
                    entries=entries+1;
                    if(cpu.ipl!=='h15 || !cpu.interrupt_stack || cpu.vector_written ||
                       cpu.scratch[38]!==376 || ram[94]!==9 || ram[95]!=='h70000)
                        $fatal(1,"BR5 frame %h %h IPL %h",ram[94],ram[95],cpu.ipl);
                end
                tick();
                if(grants!=0) br5_vector=0;
            end
            if(grants!=1 || entries!=1 || address!=='h310 || pc!==13 || cpu.scratch[28]!==9 ||
               cpu.ipl!==7 || cpu.scratch[38]!==320 || cpu.interrupt_stack)
                $fatal(1,"BR5 exit %h PC %h R4 %h entries %d",address,pc,cpu.scratch[28],entries);
            $display("PASS BR5 masked at IPL 15, write vector SCBB+%h, interrupt frame and REI",vector);
        end
    endtask
    task interval_interrupt;
        integer entries;
        begin
            reset=1; tick(); reset=0; entries=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            // MTPR R2,NICR then transfer and single-step with IE set.
            // INCL R4 at IPL 18, lower IPL to 7, INCL R4 and HALT.
            ram[0]='h44440000; ram[1]='hda1952da; ram[2]='h57da1853;
            ram[3]='hda54d618; ram[4]='h54d61207;
            // SCBB+C0 selects ISP. Acknowledge IR via MTPR R8,ICCS and REI.
            ram[48]=65; ram[16]='h021858da;
            cpu.scratch[14]=0; cpu.scratch[38]=320; cpu.scratch[44]=384;
            cpu.scratch[26]='hffffffff; cpu.scratch[27]='h50; cpu.scratch[28]=7;
            cpu.scratch[31]='h60; cpu.scratch[32]='h80;
            enter('h81e); tick(); enter('h817);
            cpu.status.ipl='h18; cpu.status.ast_level=4;
            for(n=0;n<400 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"timer interrupt at %h PC %h",address,pc);
                if(cpu.interval_vector && (cpu.ipl!==7 || cpu.scratch[28]!==8 || commit))
                    $fatal(1,"timer priority IPL %h R4 %h",cpu.ipl,cpu.scratch[28]);
                if(cpu.native && commit && pc==64) begin
                    entries=entries+1;
                    if(cpu.ipl!=='h18 || !cpu.interrupt_stack || !cpu.timer_irq ||
                       cpu.scratch[38]!==376 || ram[94]!==18 || ram[95]!=='h70000)
                        $fatal(1,"timer frame %h %h IPL %h",ram[94],ram[95],cpu.ipl);
                end
                tick();
            end
            if(entries!=1 || address!=='h310 || pc!==22 || cpu.scratch[28]!==9 ||
               cpu.ipl!==7 || cpu.timer_irq || cpu.timer.ir || cpu.scratch[38]!==320 || cpu.interrupt_stack)
                $fatal(1,"timer exit %h PC %h R4 %h entries %d",address,pc,cpu.scratch[28],entries);
            $display("PASS interval overflow masked at IPL 18, SCBB+C0 interrupt, ICCS acknowledgement and REI");
        end
    endtask
    task interrupt_return(input on_isp);
        integer entries;
        begin
            reset=1; tick(); reset=0; entries=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            // Mask level 8, set requests 8 and 3, then lower IPL to 7.
            // Vector A0 selects interrupt stack, handler at 40 is REI.
            ram[0]='h44440000; ram[1]='hda1208da;
            ram[2]='h07da1552; ram[3]='h0051d612; ram[40]=65; ram[16]=2;
            cpu.scratch[38]=on_isp ? 384 : 320; cpu.scratch[14]=0; cpu.scratch[44]=384;
            cpu.scratch[26]='h108; cpu.scratch[25]=9;
            enter('h81e); tick(); enter('h817);
            cpu.status.interrupt_stack=on_isp; cpu.status.ast_level=4;
            for(n=0;n<250 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"interrupt entry at %h",address);
                if(cpu.native && commit && pc==64) begin
                    entries=entries+1;
                    if(cpu.ipl!==8 || cpu.scratch[38]!==376 || !cpu.interrupt_stack ||
                       cpu.scratch[25]!==9 || ram[94]!==13 || ram[95]!==(on_isp ? 'h04070000 : 'h00070000))
                        $fatal(1,"interrupt frame %h %h IPL %h",ram[94],ram[95],cpu.ipl);
                end
                tick();
            end
            if(entries!=1 || address!=='h310 || pc!==17 || cpu.scratch[25]!==10 ||
               cpu.ipl!==7 || cpu.software_level!==3 || cpu.scratch[15]!==8 ||
               cpu.scratch[38]!==(on_isp ? 384 : 320) || cpu.interrupt_stack!==on_isp)
                $fatal(1,"interrupt return %h PC %h R1 %h",address,pc,cpu.scratch[25]);
            cpu.scratch[15]=0;
        end
    endtask
    task interrupt_mode(input [1:0] mode);
        integer entries;
        begin
            reset=1; tick(); reset=0; entries=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            // Interrupt before the first increment. Vector A0 selects ISP and REI at 40.
            ram[0]='h44440000; ram[1]='h51d651d6; ram[40]=65; ram[16]=2;
            cpu.scratch[38]=320; cpu.scratch[14]=0; cpu.scratch[44]=384;
            cpu.scratch[25]=9;
            enter('h81e); tick(); enter('h817);
            cpu.status.interrupt_stack=0; cpu.status.ast_level=4;
            cpu.status.ipl=0; cpu.status.mode=mode; cpu.status.prior_mode=mode;
            cpu.scratch[15]='h100; cpu.status.software_level=8;
            for(n=0;n<250 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"mode interrupt at %h",address);
                if(cpu.native && commit && pc==64) begin
                    entries=entries+1;
                    if(cpu.ipl!==8 || cpu.scratch[38]!==376 || !cpu.interrupt_stack ||
                       cpu.status.mode!==0 || cpu.status.prior_mode!==0 ||
                       cpu.scratch[40+mode]!==320 || ram[94]!==4 || ram[95]!=={6'b0,mode,mode,22'b0})
                        $fatal(1,"mode %d interrupt frame %h %h PSL %h SP %h",mode,ram[94],ram[95],cpu.status.prior_mode,cpu.scratch[40+mode]);
                end
                tick();
            end
            if(entries!=1 || address!=='h310 || pc!==10 || cpu.scratch[25]!==11 ||
               cpu.status.mode!==mode || cpu.scratch[38]!==320 || cpu.interrupt_stack)
                $fatal(1,"mode %d interrupt return %h PC %h R1 %h entries %d",mode,address,pc,cpu.scratch[25],entries);
        end
    endtask
    // OS.WRT1. R1 holds the base and R2 the index. Every case targets
    // byte 380, optionally through the pointer at 360.
    task status_modes(input [7:0] spec, input integer extra, arg, base, after_base);
        reg [63:0] code;
        reg [31:0] displacement;
        begin
            // MOVPSL dst, MFPR src,R3 (src contains #IPL), MFPR #IPL,dst.
            for(integer form=0;form<3;form++) begin
                reset=1; tick(); reset=0;
                for(i=0;i<128;i=i+1) ram[i]=0;
                displacement=arg;
                if(form==2 && spec[3:0]==15 && spec[7:4]>=10)
                    displacement=arg-1; // Extra byte before PC-relative dst.
                case(form)
                    0: code={16'b0,displacement,spec,8'hdc};
                    1: code={16'b0,displacement,spec,8'hdb} | (64'h53 << (16+8*extra));
                    default: code={8'b0,displacement,spec,8'h12,8'hdb};
                endcase
                ram[0]='h44440000;
                {ram[2],ram[1]}=code;
                ram[90]=380;
                ram[95]=form==1 ? 18 : 0;
                cpu.scratch[38]=384; cpu.scratch[25]=base; cpu.scratch[26]=2;
                cpu.scratch[27]=0;
                enter('h81e);tick();enter('h817);
                cpu.status.interrupt_stack=1;cpu.status.ipl=21;cpu.nzvc=9;
                for(n=0;n<120 && address!=='h310 && !unsupported && !parity_error && cpu.present;n=n+1) tick();
                if(address!=='h310 || pc!==8+extra+(form==0 ? 0 : 1) || cpu.nzvc!==(form==0 ? 9 : 1) ||
                   ram[95]!==(form==0 ? 'h04150009 : form==1 ? 18 : 21) ||
                   cpu.scratch[27]!==(form==1 ? 21 : 0) || ram[90]!==380 || cpu.scratch[25]!==after_base)
                    $fatal(1,"status form %d spec %h at %h pc %h va %h r1 %h ram %h r3 %h cc %h",
                           form,spec,address,pc,cpu.va,cpu.scratch[25],ram[95],cpu.scratch[27],cpu.nzvc);
            end
        end
    endtask
    // VFIELD.MIC uses OS.RED for the CMPV/CMPZV value and OS.WRT1
    // for the find/extract result. Try the same addressing matrix.
    task field_modes(input [7:0] spec, input integer extra, arg, base, after_base);
        reg [31:0] displacement, expected;
        reg [3:0] flags;
        reg [7:0] op;
        begin
            for(integer j='hea;j<='hef;j++) begin
                op=j[7:0];
                reset=1; tick(); reset=0;
                for(i=0;i<128;i=i+1) ram[i]=0;
                displacement=spec[3:0]==15 && spec[7:4]>=10 ? arg-3 : arg;
                ram[0]='h44440000; ram[1]={24'h540800,op};
                {ram[3],ram[2]}={24'b0,displacement,spec};
                ram[90]=380;ram[95]=(op=='hec || op=='hed) ? 'h80 : 'hdeadbeef;
                cpu.scratch[25]=base;cpu.scratch[26]=2;cpu.scratch[28]='h80;
                case(op)
                    'hea: begin expected=7; flags=0; end
                    'heb: begin expected=0; flags=0; end
                    'hec: begin expected='h80; flags=8; end
                    'hed: begin expected='h80; flags=4; end
                    'hee: begin expected='hffffff80; flags=9; end
                    default: begin expected='h80; flags=1; end
                endcase
                enter('h81e);tick();enter('h817);cpu.nzvc=15;
                for(n=0;n<150 && address!=='h310 && !unsupported && !parity_error && cpu.present;n=n+1) tick();
                if(address!=='h310 || pc!==11+extra || cpu.nzvc!==flags || ram[95]!==expected ||
                   ram[90]!==380 || cpu.scratch[25]!==after_base || cpu.scratch[26]!==2)
                    $fatal(1,"field %h spec %h at %h PC %h R1 %h data %h flags %h",op,spec,address,pc,cpu.scratch[25],ram[95],cpu.nzvc);
            end
        end
    endtask
    task arithmetic_modes(input [7:0] spec, input integer extra, arg, base, after_base);
        reg [31:0] expected, displacement;
        reg [7:0] op;
        begin
            for(integer source=0;source<=1;source++) for(integer j=0;j<9;j++) begin
                reset=1;tick();reset=0;
                for(i=0;i<128;i=i+1) ram[i]=0;
                case(j)
                    0: begin op='hc1; expected=13; end // ADDL3
                    1: begin op='hc3; expected=9; end  // SUBL3
                    2: begin op='hc5; expected=22; end // MULL3
                    3: begin op='hc7; expected=5; end  // DIVL3
                    4: begin op='hc9; expected=11; end // BISL3
                    5: begin op='hcb; expected=9; end  // BICL3
                    6: begin op='hcd; expected=9; end  // XORL3
                    7: begin op='h78; expected=44; end // ASHL
                    default: begin op='h9c; expected=44; end // ROTL
                endcase
                displacement=spec[3:0]==15 && spec[7:4]>=10 ? arg-2+source : arg;
                ram[0]='h44440000;
                if(source) begin
                    {ram[3],ram[2],ram[1]}={24'b0,displacement,spec,8'd2,op} | (96'h53 << (24+8*extra));
                    ram[95]=11;cpu.scratch[27]='hdeadbeef;
                end else begin
                    {ram[2],ram[1]}={displacement,spec,8'd11,8'd2,op};
                    ram[95]='hdeadbeef;
                end
                ram[90]=380;
                cpu.scratch[25]=base;cpu.scratch[26]=2;
                enter('h81e);tick();enter('h817);cpu.nzvc=0;
                for(n=0;n<240 && address!=='h310 && !unsupported && !parity_error && cpu.present;n=n+1) tick();
                if(address!=='h310 || pc!==10+extra || cpu.nzvc!==0 || ram[95]!==(source ? 11 : expected) ||
                   (source && cpu.scratch[27]!==expected) ||
                   ram[90]!==380 || cpu.scratch[25]!==after_base || cpu.scratch[26]!==2)
                    $fatal(1,"math %h spec %h at %h PC %h R1 %h data %h flags %h",op,spec,address,pc,cpu.scratch[25],source ? cpu.scratch[27] : ram[95],cpu.nzvc);
            end
        end
    endtask

    // arg is relative to the PC after MOVPSL. Adjust for each longer
    // instruction before executing the same address calculation.
    task long_modes(input [7:0] spec, input integer extra, arg, base, after_base);
        begin
            status_modes(spec,extra,arg,base,after_base);
            field_modes(spec,extra,arg,base,after_base);
            arithmetic_modes(spec,extra,arg,base,after_base);
        end
    endtask
    // OS.RED 010D -> OS.BOA -> 010E. Check the first fetch only,
    // with (R1)[R2] and independent VAX byte/word/longword scales.
    task indexed_sources;
        reg [7:0] op;
        integer scale;
        begin
            for(integer j=0;j<256;j++) begin
                op=j[7:0];
                case(op)
                    'h79,'h8e,'h92,'h9c,'h9d,'hf8: scale=1;
                    'h08,'h09,'h20,'h21,'h22,'h23,'h24,'h25,'h26,'h27,'h28,'h29,'h2a,'h2b,
                    'h2c,'h2d,'h2e,'h2f,'h34,'h35,'h36,'h37,'h38,'h39,'h3d,'h58,'hae,'hb2,
                    'hb8,'hb9,'hba,'hbb: scale=2;
                    'h0a,'h7a,'h7b,'hce,'hd2,'hea,'heb,'hec,'hed,'hee,'hef,'hf1,'hf9,'hfb: scale=4;
                    default: scale=0;
                endcase
                if(scale!=0) begin
                    reset=1; tick(); reset=0;
                    for(i=0;i<128;i=i+1) ram[i]=0;
                    ram[0]='h44440000;
                    ram[1]={8'h63,8'h61,8'h42,op};
                    ram[32+scale]='h12345678;
                    cpu.scratch[25]=128;cpu.scratch[26]=4;
                    enter('h81e);tick();enter('h817);
                    for(n=0;n<50 && !(address=='h10e && commit) && !unsupported;n=n+1) tick();
                    if(address!=='h10e || commit!==1 || parity_error || !cpu.present || memory_address!==128+4*scale || pc!==7 || memory_write!==0)
                        $fatal(1,"access %h %h %h %h unsupported %b",op,address,pc,memory_address,unsupported);
                    tick();
                    if(cpu.mdr!==(32'h12345678 & (32'hffffffff >> (32-8*scale))) ||
                       cpu.scratch[25]!==128 || cpu.scratch[26]!==4 || unsupported)
                        $fatal(1,"data %h %h %h unsupported %b",op,address,cpu.mdr,unsupported);
                end
            end
        end
    endtask
    task indexed_result(input [7:0] op, input integer scale, input [31:0] result);
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]={8'h54,8'h61,8'h42,op};
            ram[2]=op=='h7a ? 'h5601 : op=='h3d ? 'h55 : op=='hce ? 0 : 'h56;
            ram[32+scale]='h12340002;
            cpu.scratch[25]=128;cpu.scratch[26]=4;
            cpu.scratch[28]=3;cpu.scratch[29]=0;
            cpu.scratch[30]=0;cpu.scratch[31]=0;
            enter('h81e);tick();enter('h817);
            for(n=0;n<180 && address!=='h310 && !unsupported && !parity_error && cpu.present;n=n+1) tick();
            if(address!=='h310 || (op=='hce ? cpu.scratch[28] : op=='h3d ? cpu.scratch[29] : cpu.scratch[30])!==result ||
               cpu.scratch[31]!==0)
                $fatal(1,"indexed %h uPC %h PC %h R4 %h R5 %h R6 %h R7 %h",op,address,pc,cpu.scratch[28],cpu.scratch[29],cpu.scratch[30],cpu.scratch[31]);
        end
    endtask
    // PATCH.EXE 16D10. CMPZV #0,#8,table[R0],values[R1].
    // OS.VADD scales by one, OS.RED by four. Both use long PC displacements.
    task patch_cmp(input bit sign_extend, input [31:0] rhs, input [3:0] flags);
        begin
            reset=1;tick();reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]=sign_extend ? 'h400800ec : 'h400800ed;
            ram[2]='h000073ef;
            ram[3]='hadef4100;
            ram[32]='hab123456;ram[50]=rhs;
            cpu.scratch[24]=3;cpu.scratch[25]=2;
            enter('h81e);tick();enter('h817);
            for(n=0;n<180 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present || memory_write===1 && memory_request)
                    $fatal(1,"PATCH CMP PC %h IR %h uPC %h",pc,cpu.ir,address);
                tick();
            end
            if(address!=='h310 || pc!==21 || cpu.nzvc!==flags || cpu.scratch[24]!==3 || cpu.scratch[25]!==2)
                $fatal(1,"PATCH CMP PC %h field %h cc %h expected %h",pc,cpu.scratch[2],cpu.nzvc,flags);
        end
    endtask
    task patch_ashl(input bit second);
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            // CLRL R0, ASHL byte_table[R6],long_table[R0],R1.
            // Both table bases are long PC-relative displacements.
            // PATCH.EXE at 16DD0 clears R0. Repeat with INCL to
            // check that the second index scales by four, the first by one.
            ram[1]=second ? 'h467850d6 : 'h467850d4;
            ram[2]={24'd87,8'hef};
            ram[3]='hb5ef4000;
            ram[4]={8'h51,24'b0};
            ram[26]='h00020000;
            ram[5]=0;
            ram[50]=3; ram[61]=5;
            cpu.scratch[30]=6;cpu.scratch[24]=10;
            enter('h81e);tick();enter('h817);
            for(n=0;n<180 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"PATCH ASHL PC %h IR %h uPC %h",pc,cpu.ir,address);
                tick();
            end
            if(address!=='h310 || pc!==22 || cpu.scratch[25]!==(second ? 20 : 12) || cpu.nzvc!==0)
                $fatal(1,"PATCH ASHL PC %h result %h cc %h",pc,cpu.scratch[25],cpu.nzvc);
        end
    endtask
    // VMS V4.6 at 8000AE52. Save the old stack top, replace its
    // original slot with the PSL, then change only the saved IPL.
    task stacked_psl;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]='haedc6edd; // PUSHL (SP), MOVPSL 4(SP)
            ram[2]='h1002f004; // INSV #2,#16,#5,4(SP)
            ram[3]='h0004ae05;
            ram[96]='h8000ae18;
            cpu.scratch[38]=384;
            enter('h81e); tick(); enter('h817);
            cpu.status.interrupt_stack=1; cpu.status.ipl=21; cpu.nzvc=9;
            for(n=0;n<160 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present)
                    $fatal(1,"stacked PSL PC %h IR %h uPC %h",pc,cpu.ir,address);
                if($test$plusargs("psltrace") && commit)
                    $display("pc %h upc %h ir %h sp %h va %h psl %h nzvc %h",pc,address,cpu.ir,cpu.scratch[38],cpu.va,ram[96],cpu.nzvc);
                tick();
            end
            if(address!=='h310 || pc!==17 || cpu.nzvc!==9 || cpu.status.ipl!==21 ||
               cpu.scratch[38]!==380 || ram[95]!=='h8000ae18 || ram[96]!=='h04020009)
                $fatal(1,"stacked PSL PC %h SP %h top %h saved %h flags %h",pc,cpu.scratch[38],ram[95],ram[96],cpu.nzvc);
            $display("PASS VMS PUSHL (SP), MOVPSL 4(SP), INSV saved IPL");
        end
    endtask
    task read_psl(input [7:0] dest);
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000; ram[1]={8'b0,(dest=='hae ? 8'hfc : 8'h00),dest,8'hdc};
            cpu.scratch[38]=384; cpu.scratch[25]=380;
            enter('h81e); tick(); enter('h817);
            cpu.status.interrupt_stack=1; cpu.status.ipl=21; cpu.nzvc=9;
            for(n=0;n<100 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"MOVPSL at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(dest=='hae ? 9 : 8) || cpu.nzvc!==9 || cpu.scratch[38]!==(dest=='h7e ? 380 : 384) ||
               (dest=='h51 ? cpu.scratch[25] : ram[95])!=='h04150009)
                $fatal(1,"MOVPSL %h PC %h R1 %h RAM %h",dest,pc,cpu.scratch[25],ram[95]);
        end
    endtask
    // Execute PROBEx #mode,FP,(AP). The 24-byte range spans pages
    // 1 and 2. Neither probing a page nor denying access reads its data.
    task probe_range(input writing, input [5:0] requested, input [1:0] prior,
                     input [3:0] first, last, input denied, refill, input integer count, input [1:0] indexed_operand);
        integer probes, walks, operand_reads, updates;
        reg [1:0] effective;
        begin
            reset=1; tick(); reset=0;
            effective=requested[1:0]>prior ? requested[1:0] : prior;
            probes=0; walks=0; operand_reads=0; updates=0;
            cpu.scratch[52]='h100; cpu.scratch[53]=3;
            ram[65]={1'b1,first,27'b0}; ram[66]={1'b1,last,27'b0};
            ram[0]='h44440000; ram[1]={16'h6c5d,2'b0,requested,7'h06,writing}; ram[2]=0;
            cpu.scratch[37]=24; cpu.scratch[36]='h800003f8;
            // (R6)[R4] reads mode at 16+3 or length at 16+2*3.
            // (AP)[R4] scales the address by one without reading it.
            cpu.scratch[28]=3; cpu.scratch[30]=16;
            ram[4]={2'b0,requested,24'hffffff}; ram[5]=32'h0018ffff;
            case(indexed_operand)
                1: begin ram[1]={24'h5d6644,7'h06,writing}; ram[2]='h6c; end
                2: begin ram[1]={16'h6644,2'b0,requested,7'h06,writing}; ram[2]='h6c; end
                3: begin
                    ram[1]={16'h445d,2'b0,requested,7'h06,writing}; ram[2]='h6c;
                    cpu.scratch[36]='h800003f5;
                end
                default: ;
            endcase
            enter('h81e); tick(); enter('h817);
            cpu.status.prior_mode=prior; cpu.status.mode=0;
            cpu.status.ipl=8; cpu.nzvc={3'b111,prior[0]};
            for(i=0;i<3;i=i+1) begin
                cpu.translations.bank[1].ram[i==0 ? 0 : 128+i]={1'b1,16'b0,3'b111,20'b0};
                cpu.translations.bank[0].ram[i==0 ? 0 : 128+i]={1'b0,16'h8000,2'b11,
                    ~^(i==0 ? 4'h2 : i==1 ? first : last),15'b0,
                    i==0 ? 4'h2 : i==1 ? first : last,1'b0};
            end
            if(refill) begin
                cpu.translations.bank[0].ram[129]=40'h8000700000;
                cpu.translations.bank[0].ram[130]=40'h8000700000;
            end
            cpu.mme=1;
            for(n=0;n<200 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present || cpu.trap)
                    $fatal(1,"PROBEx at %h PC %h",address,pc);
                // MM.MIC p.988 writes back a valid writable PTE with M set.
                if(memory_ready && memory_write) begin
                    if(!refill || !writing || memory_address!==(updates==0 ? 'h104 : 'h108) ||
                       lanes!==15 || payload!=={1'b1,updates==0 ? first : last,1'b1,26'b0})
                        $fatal(1,"probe PTE write %h data %h",memory_address,payload);
                    updates=updates+1;
                end else if(memory_ready && ((indexed_operand==1 && memory_address==16) ||
                                    (indexed_operand==2 && memory_address==20)))
                    operand_reads=operand_reads+1;
                else if(memory_ready && memory_address>8) begin
                    if(!refill || memory_address!==(walks==0 ? 'h104 : 'h108))
                        $fatal(1,"probe read %h",memory_address);
                    walks=walks+1;
                end
                if(commit && cpu.probe) begin
                    if(cpu.access_mode!==effective || cpu.need_write!==writing ||
                       cpu.va!==(probes==0 ? 'h800003f8 : 'h8000040f))
                        $fatal(1,"probe %h mode %h expected %h",cpu.va,cpu.access_mode,effective);
                    probes=probes+1;
                end
                tick();
            end
            if(address!=='h310 || pc!==(indexed_operand==0 ? 10 : 11) ||
               operand_reads!=((indexed_operand==1 || indexed_operand==2) ? 1 : 0) ||
               updates!=(refill && writing ? count : 0) || probes!=count || walks!=(refill ? count : 0) || cpu.nzvc!=={1'b0,denied,1'b0,prior[0]} ||
               cpu.status.mode!==0 || cpu.status.prior_mode!==prior || cpu.status.ipl!==8)
                $fatal(1,"probe exit %h count %d NZVC %h prior %h",address,probes,cpu.nzvc,cpu.status.prior_mode);
        end
    endtask
    function automatic [15:0] pack3(input integer value);
        pack3 = ((value < 0 ? -value : value) << 12) | (value < 0 ? 'hd00 : 'hc00);
    endfunction

    task automatic text_packed_case(input [7:0] sl,dl, input signed [127:0] value,
                           input [3:0] sign_code, input bit translated=0, input integer bad_byte=-1, input [7:0] bad_data=0);
        reg [255:0] src;
        reg [127:0] magnitude;
        reg [127:0] expected, actual;
        reg [3:0] flags;
        reg invalid, negative;
        integer j,writes;
        begin
            reset=1;tick();reset=0;
            ram[0]='h44440000;ram[1]={dl,8'h66,sl,8'h09};ram[2]='h67;ram[3]=0;
            if(translated) begin
                // Use a non-identity table indexed by the original digit/sign byte.
                ram[1]={16'h6866,sl,8'h26};
                ram[2]={16'b0,8'h67,dl};
                for(j=0;j<256;j=j+1) ram[64+j/4][8*(j%4)+:8]=j^8'hb6;
                cpu.scratch[32]=256;
            end
            invalid=sl>31 || dl>31;
            magnitude=value<0 ? -value : value;
            src={32{8'ha5}};
            src[7:0]=sign_code==13 ? "-" : sign_code==12 ? "+" : " ";
            for(j=sl;j>0 && !invalid;j=j-1) begin
                src[8*j+:8]=48+magnitude%10;
                magnitude=magnitude/10;
            end
            if(translated && !invalid) begin
                src={8'ha5,src[255:8]};
                if(sl) src[8*(sl-1)+:8]={src[8*(sl-1)+:4],sign_code}^8'hb6;
            end
            if(bad_byte>=0) src[8*bad_byte+:8]=bad_data;
            for(j=0;j<8;j=j+1) ram[16+j]=src[32*j+:32];
            for(j=31;j<41;j=j+1) ram[j]='ha5a5a5a5;
            for(j=24;j<30;j=j+1) cpu.scratch[j]='h55550000+j;
            cpu.scratch[30]=64;cpu.scratch[31]=128;
            negative=(sign_code==13 || (translated && sign_code==11)) && value!=0;
            magnitude=value<0 ? -value : value;
            expected=ap_bytes(negative ? -magnitude : magnitude,invalid ? 0 : dl);
            for(j=0;j<dl;j=j+1) magnitude=magnitude/10;
            flags=4'b0100;
            for(j=1;j<=dl && !invalid;j=j+1)
                if(expected[8*(dl/2-j/2)+4*(j%2)+:4]!=0) flags[3:2]={negative,1'b0};
            flags[1]=|magnitude;
            writes=0;
            enter('h81e);tick();enter('h817);cpu.nzvc=15;
            for(n=0;n<640 && address!==(invalid || bad_byte>=0 ? 'hff8 : 'h310);n=n+1) begin
                if(unsupported || !cpu.present || parity_error) $fatal(1,"CVTSP/CVTTP at %h",address);
                if(memory_ready && memory_write) begin
                    writes=writes+1;
                    if(memory_address<128 || memory_address>=144) $fatal(1,"CVTSP/CVTTP out of bounds");
                end
                tick();
            end
            for(j=0;j<4;j=j+1) actual[32*j+:32]=ram[32+j];
            if(bad_byte>=0) begin
                if(address!=='hff8) $fatal(1,"CVTSP/CVTTP accepted invalid byte %h at %d, address %h",bad_data,bad_byte,address);
            end else if(invalid) begin
                if(address!=='hff8 || writes!=0 || cpu.fpd!==0) $fatal(1,"CVTSP/CVTTP length");
                for(j=24;j<30;j=j+1)
                    if(cpu.scratch[j]!==('h55550000+j)) $fatal(1,"CVTSP/CVTTP register changed on fault");
            end else if(address!=='h310 || pc!==(translated?12:11) || cpu.fpd!==0 || cpu.nzvc!==flags ||
                cpu.scratch[24]!==0 || cpu.scratch[25]!==64 || cpu.scratch[26]!==0 || cpu.scratch[27]!==128 ||
                cpu.scratch[28]!=='h5555001c || cpu.scratch[29]!=='h5555001d ||
                {ram[23],ram[22],ram[21],ram[20],ram[19],ram[18],ram[17],ram[16]}!==src || actual!==expected ||
                ram[31]!=='ha5a5a5a5 || ram[36]!=='ha5a5a5a5)
                $fatal(1,"CVTSP/CVTTP %h %d to %d at %h PC %h got %h CC %h expected %h CC %h",
                    src,sl,dl,address,pc,actual,cpu.nzvc,expected,flags);
        end
    endtask

    task automatic packed_text_case(input [7:0] sl,dl, input signed [127:0] value,
                           input [3:0] sign_code, input bit translated=0);
        reg [127:0] src, magnitude;
        reg [255:0] expected, actual;
        reg [3:0] flags;
        reg invalid, negative;
        integer j,writes;
        begin
            reset=1;tick();reset=0;
            ram[0]='h44440000;ram[1]={dl,8'h66,sl,8'h08};ram[2]='h67;ram[3]=0;
            if(translated) begin
                // Use a non-identity table indexed by the original digit/sign byte.
                ram[1]={16'h6866,sl,8'h24};
                ram[2]={16'b0,8'h67,dl};
                for(j=0;j<256;j=j+1) ram[64+j/4][8*(j%4)+:8]=j^8'hb6;
                cpu.scratch[32]=256;
            end
            invalid=sl>31 || dl>31;
            src=ap_bytes(value,invalid ? 0 : sl);
            if(!invalid) src[8*(sl/2)+:4]=sign_code;
            {ram[19],ram[18],ram[17],ram[16]}=src;
            for(j=31;j<41;j=j+1) ram[j]='ha5a5a5a5;
            for(j=24;j<30;j=j+1) cpu.scratch[j]='h55550000+j;
            cpu.scratch[30]=64;cpu.scratch[31]=128;
            // CVTPS sets N and Z from the source, including on truncation.
            magnitude=value<0 ? -value : value;
            negative=(sign_code==11 || sign_code==13) && magnitude!=0;
            expected={32{8'ha5}};
            expected[7:0]=negative ? "-" : "+";
            for(j=dl;j>0 && !invalid;j=j-1) begin
                expected[8*j+:8]=48+magnitude%10;
                magnitude=magnitude/10;
            end
            if(translated && !invalid) begin
                expected={8'ha5,expected[255:8]};
                if(dl) expected[8*(dl-1)+:8]=src[8*(sl/2)+:8]^8'hb6;
            end
            flags={negative,value==0,|magnitude,1'b0};
            writes=0;
            enter('h81e);tick();enter('h817);cpu.nzvc=15;
            for(n=0;n<640 && address!==(invalid ? 'hff8 : 'h310);n=n+1) begin
                if(unsupported || !cpu.present || parity_error) $fatal(1,"CVTPS/CVTPT at %h",address);
                if(memory_ready && memory_write) begin
                    writes=writes+1;
                    if(memory_address<128 || memory_address>=160) $fatal(1,"CVTPS/CVTPT out of bounds");
                end
                tick();
            end
            for(j=0;j<8;j=j+1) actual[32*j+:32]=ram[32+j];
            if(invalid) begin
                if(address!=='hff8 || writes!=0 || cpu.fpd!==0) $fatal(1,"CVTPS/CVTPT length");
                for(j=24;j<30;j=j+1)
                    if(cpu.scratch[j]!==('h55550000+j)) $fatal(1,"CVTPS/CVTPT register changed on fault");
            end else if(address!=='h310 || pc!==(translated?12:11) || cpu.fpd!==0 || cpu.nzvc!==flags ||
                cpu.scratch[24]!==0 || cpu.scratch[25]!==64 || cpu.scratch[26]!==0 || cpu.scratch[27]!==128 ||
                cpu.scratch[28]!=='h5555001c || cpu.scratch[29]!=='h5555001d ||
                {ram[19],ram[18],ram[17],ram[16]}!==src || actual!==expected ||
                ram[31]!=='ha5a5a5a5 || ram[40]!=='ha5a5a5a5)
                $fatal(1,"CVTPS/CVTPT %h %d to %d at %h PC %h got %h CC %h expected %h CC %h",
                    src,sl,dl,address,pc,actual,cpu.nzvc,expected,flags);
        end
    endtask
    // Decimal reference using binary arithmetic, independent of the BCD ALU.
    function automatic [127:0] ap_bytes(input signed [255:0] value, input integer len);
        reg [255:0] magnitude;
        integer k;
        begin
            ap_bytes={16{8'ha5}};
            magnitude=value<0 ? -value : value;
            for(k=0;k<=len/2;k=k+1) ap_bytes[8*k+:8]=0;
            ap_bytes[8*(len/2)+:4]=value<0 ? 4'hd : 4'hc;
            for(k=1;k<=len;k=k+1) begin
                ap_bytes[8*(len/2-k/2)+4*(k%2)+:4]=magnitude%10;
                magnitude=magnitude/10;
            end
        end
    endfunction

    task automatic ap_case(input [7:0] op, input signed [127:0] a,b,
                           input [7:0] la,lb,ld);
        reg [127:0] left, right, dest, actual;
        reg [255:0] magnitude, limit;
        reg signed [255:0] result;
        reg [3:0] flags;
        reg invalid;
        integer k, writes;
        begin
            reset=1;tick();reset=0;
            if(!op[0]) ld=lb;
            invalid=la>31 || lb>31 || ld>31;
            ram[0]='h44440000; ram[1]={lb,8'h66,la,op};
            ram[2]=op[0] ? {8'h00,8'h68,ld,8'h67} : 'h67;
            ram[3]=0;
            left=ap_bytes(a,la>31 ? 0 : la);
            right=ap_bytes(b,lb>31 ? 0 : lb);
            {ram[19],ram[18],ram[17],ram[16]}=left;
            {ram[35],ram[34],ram[33],ram[32]}=right;
            for(k=48;k<52;k=k+1) ram[k]='ha5a5a5a5;
            for(k=24;k<30;k=k+1) cpu.scratch[k]='h55550000+k;
            cpu.scratch[30]=64;cpu.scratch[31]=128;cpu.scratch[32]=192;
            result=op==8'h25 ? b*a : op[1] ? b-a : b+a;
            magnitude=result<0 ? -result : result;
            limit=1;
            for(k=0;k<ld;k=k+1) limit=limit*10;
            flags={result<0 && magnitude%limit!=0,magnitude%limit==0,magnitude>=limit,1'b0};
            dest=ap_bytes(result,ld>31 ? 0 : ld);
            writes=0;
            enter('h81e);tick();enter('h817);cpu.nzvc=15;
            for(n=0;n<3000 && address!==(invalid ? 'hff8 : 'h310);n=n+1) begin
                if(unsupported || !cpu.present || parity_error) $fatal(1,"packed arithmetic %h at %h",op,address);
                if(memory_ready && memory_write) begin
                    writes=writes+1;
                    if(memory_address<(op[0]?192:128) || memory_address>=(op[0]?208:144))
                        $fatal(1,"packed arithmetic write outside destination %h",memory_address);
                end
                tick();
            end
            actual=op[0] ? {ram[51],ram[50],ram[49],ram[48]} : {ram[35],ram[34],ram[33],ram[32]};
            if(invalid) begin
                if(address!=='hff8 || writes!=0 || cpu.fpd!==0) $fatal(1,"packed arithmetic invalid length %h",op);
                for(k=24;k<30;k=k+1)
                    if(cpu.scratch[k]!==('h55550000+k)) $fatal(1,"packed arithmetic register changed on fault");
            end else if(address!=='h310 || pc!==(op[0]?13:11) || cpu.fpd!==0 || cpu.nzvc!==flags ||
                cpu.scratch[24]!==0 || cpu.scratch[25]!==64 || cpu.scratch[26]!==0 || cpu.scratch[27]!==128 ||
                cpu.scratch[28]!==(op[0]?0:'h5555001c) || cpu.scratch[29]!==(op[0]?192:'h5555001d) ||
                {ram[19],ram[18],ram[17],ram[16]}!==left || actual!==dest ||
                (op[0] && {ram[35],ram[34],ram[33],ram[32]}!==right))
                $fatal(1,"packed arithmetic %h %d %d lengths %d %d %d at %h got %h CC %h expected %h CC %h",
                    op,a,b,la,lb,ld,address,actual,cpu.nzvc,dest,flags);
        end
    endtask
    task automatic cvtlp_case(input [31:0] value, input [7:0] digits, input bit reg_length=0);
        reg [31:0] magnitude;
        reg [127:0] expected;
        reg zero;
        integer j, writes;
        begin
            reset=1;tick();reset=0;
            ram[0]='h44440000; ram[1]={8'h67,digits,8'h56,8'hf9};
            ram[2]=0; ram[3]=0;
            for(j=31;j<=36;j=j+1) ram[j]='ha5a5a5a5;
            for(j=24;j<28;j=j+1) cpu.scratch[j]='h55550000+j;
            cpu.scratch[30]=value; cpu.scratch[31]=128;
            if(reg_length) begin
                ram[1]='h675866f9; // (R6), R8.w, (R7)
                cpu.scratch[32]='h5a5a0000|digits;
                ram[16]=value;
                cpu.scratch[30]=64;
            end
            // Independent decimal division oracle, including unused bytes.
            magnitude=value[31] ? -value : value;
            expected={16{8'ha5}};
            zero=1;
            if(digits<=31) begin
                for(j=0;j<=digits/2;j=j+1) expected[8*j+:8]=0;
                expected[8*(digits/2)+:4]=value[31] ? 4'hd : 4'hc;
                for(j=1;j<=digits;j=j+1) begin
                    expected[8*(digits/2-j/2)+4*(j%2)+:4]=magnitude%10;
                    if(magnitude%10!=0) zero=0;
                    magnitude=magnitude/10;
                end
            end
            writes=0;
            enter('h81e);tick();enter('h817);cpu.nzvc=15;
            for(n=0;n<640 && address!==(digits>31 ? 'hff8 : 'h310);n=n+1) begin
                if(unsupported || !cpu.present || parity_error) $fatal(1,"CVTLP at %h",address);
                if(memory_ready && memory_write) begin
                    for(j=0;j<4;j=j+1) if(lanes[j]) writes=writes+1;
                end
                tick();
            end
            if(digits>31) begin
                if(address!=='hff8 || pc!==8 || cpu.fpd!==0 || writes!=0)
                    $fatal(1,"CVTLP length %d at %h PC %h",digits,address,pc);
                for(j=24;j<28;j=j+1)
                    if(cpu.scratch[j]!==('h55550000+j)) $fatal(1,"CVTLP register changed on fault");
            end else if(address!=='h310 || pc!==10 || cpu.fpd!==0 ||
                cpu.nzvc!=={value[31] && !zero,zero,|magnitude,1'b0} ||
                cpu.scratch[24]!==0 || cpu.scratch[25]!==0 || cpu.scratch[26]!==0 || cpu.scratch[27]!==128 ||
                (reg_length && cpu.scratch[32]!==(32'h5a5a0000|digits)) ||
                cpu.scratch[30]!==(reg_length ? 64 : value) || cpu.scratch[31]!==128 || writes!=digits/2+1 ||
                ram[31]!=='ha5a5a5a5 || ram[36]!=='ha5a5a5a5 ||
                {ram[35],ram[34],ram[33],ram[32]}!==expected)
                $fatal(1,"CVTLP %h digits %d at %h wrote %d bytes %h expected %h CC %h",
                    value,digits,address,writes,{ram[35],ram[34],ram[33],ram[32]},expected,cpu.nzvc);
        end
    endtask
    task automatic cvtpl_case(input [7:0] digits, input [127:0] packed_bytes,
                              input [31:0] result, input bit mem, overflow=0, post=0);
        integer writes;
        begin
            reset=1;tick();reset=0;
            ram[0]='h44440000; ram[1]={mem ? (post ? 8'h87 : 8'h67) : 8'h58,post ? 8'h86 : 8'h66,digits,8'h36};
            ram[2]=0; ram[3]=0;
            {ram[19],ram[18],ram[17],ram[16]}=packed_bytes;
            ram[32]='hdeadbeef;
            for(n=24;n<28;n=n+1) cpu.scratch[n]='h55550000+n;
            cpu.scratch[30]=64; cpu.scratch[31]=128; cpu.scratch[32]='h12345678;
            writes=0;
            enter('h81e);tick();enter('h817);cpu.nzvc=15;
            for(n=0;n<640 && address!==(digits>31 ? 'hff8 : 'h310);n=n+1) begin
                if(commit && $test$plusargs("cvtpl"))
                    $display("%h W %h M %h D %h step %h flags %b %b %h pc %h",
                             address,cpu.wbus,cpu.mbus,cpu.d,cpu.flow.step_count,
                             cpu.flow.flag0,cpu.flow.flag1,cpu.flow.alus,pc);
                if(unsupported || !cpu.present || parity_error) $fatal(1,"CVTPL at %h",address);
                if(memory_ready && memory_write) begin
                    if(!mem || memory_address!==128 || lanes!==15 || payload!==result)
                        $fatal(1,"CVTPL write %h at %h",payload,memory_address);
                    writes=writes+1;
                end
                tick();
            end
            if(digits>31) begin
                if(address!=='hff8 || pc!==7 || cpu.fpd!==0 || writes!=0)
                    $fatal(1,"CVTPL length %d at %h PC %h",digits,address,pc);
                for(n=24;n<28;n=n+1)
                    if(cpu.scratch[n]!==('h55550000+n)) $fatal(1,"CVTPL register changed on fault");
            end else if(address!=='h310 || pc!==10 || cpu.fpd!==0 || cpu.nzvc!=={result[31],~|result,overflow,1'b0} ||
               cpu.scratch[24]!==0 || cpu.scratch[25]!==64 || cpu.scratch[26]!==0 || cpu.scratch[27]!==0 ||
               cpu.scratch[30]!==64+post || cpu.scratch[31]!==128+4*(post && mem) ||
               {ram[19],ram[18],ram[17],ram[16]}!==packed_bytes ||
               writes!==mem || ram[32]!==(mem ? result : 32'hdeadbeef) || cpu.scratch[32]!==(mem ? 32'h12345678 : result))
                $fatal(1,"CVTPL %h expected %h got %h / %h CC %h R0..3 %h %h %h %h at %h",packed_bytes,result,cpu.scratch[32],ram[32],cpu.nzvc,cpu.scratch[24],cpu.scratch[25],cpu.scratch[26],cpu.scratch[27],address);
        end
    endtask

    // DECIMAL.MIC pp.734–735. Enter with the architected register
    // state for a fault on the final store. Only that store may repeat.
    task automatic cvtpl_resume(input [31:0] result, input [3:0] flags);
        integer writes;
        bit restored;
        begin
            restored=0;
            reset=1;tick();reset=0;
            ram[0]='h44440000; ram[1]='h67660336; ram[2]=0; ram[3]=0;
            ram[32]=~result;
            cpu.scratch[24]=128; cpu.scratch[25]=64;
            cpu.scratch[26]=8; cpu.scratch[27]=result;
            cpu.scratch[30]=64; cpu.scratch[31]=144;
            writes=0;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(address=='h722 && !restored) begin
                    cpu.fpd=1; cpu.nzvc=flags; restored=1;
                end
                if(commit && $test$plusargs("cvtpl")) $display("%h pc %h W %h FPD %b",address,pc,cpu.wbus,cpu.fpd);
                if(unsupported || !cpu.present || parity_error)
                    $fatal(1,"CVTPL restart at %h",address);
                if(memory_ready && memory_request && memory_address>=64) begin
                    if(!memory_write || memory_address!==128 || lanes!==15 || payload!==result)
                        $fatal(1,"CVTPL restart unexpected access %h",memory_address);
                    writes=writes+1;
                end
                tick();
            end
            if(!restored || address!=='h310 || pc!==10 || cpu.fpd!==0 || cpu.nzvc!==flags ||
               cpu.scratch[24]!==0 || cpu.scratch[25]!==64 || cpu.scratch[26]!==0 ||
               cpu.scratch[27]!==0 || writes!=1 || ram[32]!==result)
                $fatal(1,"CVTPL restart PC %h CC %h writes %d at %h",pc,cpu.nzvc,writes,address);
        end
    endtask

    task automatic cvtpl_value(input integer digits,input [103:0] magnitude,input [3:0] sign);
        reg [127:0] field;
        reg [103:0] rest;
        reg [31:0] result;
        reg negative, overflow;
        integer j;
        begin
            negative=sign==11 || sign==13;
            result=negative ? -magnitude[31:0] : magnitude[31:0];
            overflow=magnitude>(negative ? 104'd2147483648 : 104'd2147483647);
            field='0; rest=magnitude;
            field[8*(digits/2)+:4]=sign;
            for(j=1;j<=digits;j=j+1) begin
                field[8*(digits/2-j/2)+4*(j%2)+:4]=rest%10;
                rest=rest/10;
            end
            if(rest!=0) $fatal(1,"insufficient digits");
            cvtpl_case(digits,field,result,0,overflow);
            cvtpl_case(digits,field,result,1,overflow);
        end
    endtask

    task automatic cmpp_case(input [127:0] src, dst, input [3:0] flags,
                             input [7:0] digits=3, second=255);
        integer k;
        reg [127:0] left, right;
        reg bad_length;
    begin
        bad_length=digits>31 || (second!=255 && second>31);
        reset=1;tick();reset=0;
        ram[0]='h44440000; ram[1]={16'h6766,digits,8'h35}; ram[2]=0; ram[3]=0;
        if(second!=255) begin
            ram[1]={second,8'h66,digits,8'h37};
            ram[2]='h67;
        end
        left='1; right={4{32'ha5a5a5a5}};
        for(k=0;k<16 && k<=digits/2;k=k+1) begin
            left[8*k+:8]=src[8*k+:8];
        end
        for(k=0;k<16 && k<=(second==255 ? digits : second)/2;k=k+1)
            right[8*k+:8]=dst[8*k+:8];
        {ram[19],ram[18],ram[17],ram[16]}=left;
        {ram[35],ram[34],ram[33],ram[32]}=right;
        for(k=24;k<=27;k=k+1) cpu.scratch[k]='h55550000+k;
        cpu.scratch[30]=64;cpu.scratch[31]=128;
        enter('h81e);tick();enter('h817);cpu.nzvc=15;
        for(n=0;n<250 && address!==(bad_length ? 'hff8 : 'h310);n=n+1) begin
            if(unsupported || !cpu.present || parity_error || memory_write)
                $fatal(1,"CMPP length %d at %h",digits,address);
            tick();
        end
        if(bad_length) begin
            if(address!=='hff8 || cpu.fpd!==0 || pc!==(second==255 ? 8 : 9))
                $fatal(1,"CMPP length fault %d %d at %h PC %h",digits,second,address,pc);
            for(k=24;k<=27;k=k+1)
                if(cpu.scratch[k]!==('h55550000+k)) $fatal(1,"CMPP changed register before fault");
        end else if(cpu.fpd!==0 || address!=='h310 || pc!==(second==255 ? 10 : 11) || {ram[35],ram[34],ram[33],ram[32]}!==right || cpu.nzvc!==flags ||
           {ram[19],ram[18],ram[17],ram[16]}!==left || cpu.scratch[24]!==0 || cpu.scratch[25]!==64 ||
           cpu.scratch[26]!==0 || cpu.scratch[27]!==128)
            $fatal(1,"CMPP len %d %h %h NZVC %h PC %h at %h",digits,src,dst,cpu.nzvc,pc,address);
    end
    endtask

    task automatic movp_case(input [15:0] src, expected, input [3:0] flags,
                             input carry);
    begin
        reset=1;tick();reset=0;
        ram[0]='h44440000; ram[1]='h67660334; ram[2]=0; ram[3]=0;
        ram[31]=32'h76543210;ram[33]=32'h12345678;
        ram[16]={16'hffff,src};ram[32]='ha5a5a5a5;
        cpu.scratch[30]=64;cpu.scratch[31]=128;
        enter('h81e);tick();enter('h817);cpu.nzvc={3'b111,carry};
        for(n=0;n<200 && address!=='h310;n=n+1) begin
            if(unsupported || !cpu.present || parity_error) $fatal(1,"MOVP at %h",address);
            tick();
        end
        if(ram[31]!==32'h76543210 || ram[33]!==32'h12345678 ||
           address!=='h310 || ram[32]!=={16'ha5a5,expected} || cpu.nzvc!==flags ||
           ram[16]!=={16'hffff,src} || cpu.scratch[24]!==0 || cpu.scratch[25]!==64 ||
           cpu.scratch[26]!==0 || cpu.scratch[27]!==128)
            $fatal(1,"MOVP %h result %h NZVC %h R0..3 %h %h %h %h",src,ram[32],cpu.nzvc,
                   cpu.scratch[24],cpu.scratch[25],cpu.scratch[26],cpu.scratch[27]);
    end
    endtask

    task automatic muldiv_deferred(input [7:0] opcode, spec);
        integer width, n;
        reg [31:0] mask, expected;
        begin
            reset=1; tick(); reset=0;
            width=1<<((spec[7:4]-11)/2);
            // MULx3 or DIVx3 R0,R1,@12(AP) or PC-relative deferred.
            ram[0]='h44440000; ram[1]={spec,16'h5150,opcode};
            ram[2]=spec[3:0]==15 ? 64-8-width : 12; ram[3]=0;
            cpu.scratch[24]=3; cpu.scratch[25]=-12; cpu.scratch[36]=52;
            ram[16]=128; ram[32]='h12345678;
            mask=opcode[6:5]==0 ? 'hff : opcode[6:5]==1 ? 'hffff : 'hffffffff;
            expected=('h12345678 & ~mask) | ((opcode[1] ? -4 : -36) & mask);
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<180 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || !cpu.present)
                    $fatal(1,"deferred %h %h at %h PC %h",opcode,spec,address,pc);
                tick();
            end
            if(address!=='h310 || pc!==10+width || cpu.nzvc!==8 || ram[32]!==expected ||
               cpu.scratch[36]!==52 || ram[16]!==128)
                $fatal(1,"deferred %h %h PC %h NZVC %h result %h expected %h",opcode,spec,pc,cpu.nzvc,ram[32],expected);
        end
    endtask
    // INTLOG.MIC pp.233–239. Read a displaced quadword, then
    // reload OSR for the remainder after writing the quotient.
    task automatic ediv_displaced(input [7:0] spec, input bit mem, input signed [63:0] dividend);
        integer width, disp, at, n;
        reg [95:0] code;
        reg signed [63:0] quotient, remainder;
        begin
            reset=1; tick(); reset=0;
            width=1<<((spec[7:4]-10)/2);
            disp=spec[3:0]==15 ? 128-(7+width) : 20;
            code={72'b0,spec,16'h527b};
            code[24+:32]=disp;
            at=3+width;
            if(mem) begin
                code[8*at+:16]='hd4ae; // -44(SP)
                at=at+2;
            end else begin
                code[8*at+:8]='h54; at=at+1;
            end
            code[8*at+:8]='h53;
            ram[0]='h44440000; {ram[3],ram[2],ram[1]}=code; ram[4]=0;
            {ram[33],ram[32]}=dividend;
            cpu.scratch[38]=108; cpu.scratch[26]=11;
            cpu.scratch[27]='hdead; cpu.scratch[28]='hbad; ram[16]='hbad;
            quotient=dividend/11; remainder=dividend%11;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<180 && address!=='h310;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"EDIV %h mem %b at %h PC %h",spec,mem,address,pc);
                tick();
            end
            if(address!=='h310 || pc!==at+7 || cpu.scratch[38]!==108 ||
               {ram[33],ram[32]}!==dividend || cpu.scratch[27]!==remainder[31:0] ||
               cpu.scratch[28]!==(mem ? 'hbad : quotient[31:0]) ||
               ram[16]!==(mem ? quotient[31:0] : 'hbad) ||
               cpu.nzvc!=={quotient[31],~|quotient[31:0],2'b00})
                $fatal(1,"EDIV %h mem %b PC %h NZVC %h R3 %h R4 %h store %h",spec,mem,pc,cpu.nzvc,cpu.scratch[27],cpu.scratch[28],ram[16]);
        end
    endtask
    task automatic check_index(input signed [31:0] sub, low, high, scale, base,
                               input bit mem, input integer sources=0);
        integer n;
        reg [31:0] result, actual;
        reg outside_range;
        begin
            reset=1; tick(); reset=0; cpu.scratch[14]=0; cpu.scratch[38]=384;
            ram[13]=176; ram[44]=0;
            ram[93]=0; ram[94]=0; ram[95]=0;
            ram[0]='h44440000; ram[1]='h5251500a; // INDEX R0,R1,R2,R3,R4,R5 or (R6)
            ram[2]=mem ? 'h665453 : 'h555453; ram[3]=0;
            cpu.scratch[24]=sub; cpu.scratch[25]=low; cpu.scratch[26]=high;
            cpu.scratch[27]=scale; cpu.scratch[28]=base; cpu.scratch[30]=16;
            if(sources==1) begin
                // Read five consecutive longwords through (R7)+.
                cpu.scratch[31]=64;
                ram[1]='h8787870a; ram[2][15:0]='h8787;
                ram[16]=sub; ram[17]=low; ram[18]=high; ram[19]=scale; ram[20]=base;
            end else if(sources==2) begin
                ram[1]={high[7:0],low[7:0],sub[7:0],8'h0a};
                ram[2][15:0]={base[7:0],scale[7:0]};
            end
            result=(sub+base)*scale;
            ram[4]=~result; cpu.scratch[29]=~result;
            outside_range=sub<low || sub>high;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<160 && address!=='h310 && address!=='hf84;n=n+1) begin
                if($test$plusargs("ix") && commit)
                    $display("%h pc %h cnt %d osr %h mdr %h d %h q %h wb %h cc %h",address,pc,cpu.ird_count,cpu.osr,cpu.mdr,cpu.d,cpu.q,cpu.wbus,cpu.nzvc);
                if(parity_error!==0 || unsupported===1 || !cpu.present)
                    $fatal(1,"INDEX uPC %h PC %h",address,pc);
                tick();
            end
            actual=mem ? ram[4] : cpu.scratch[29];
            if(address!==(outside_range ? 'hf84 : 'h310) || pc!==(outside_range ? 11 : 13) ||
               (outside_range && (cpu.scratch[11]!==7 || !cpu.flow.flag3)) ||
               (sources==1 && cpu.scratch[31]!==84) ||
               actual!==result || (mem ? cpu.scratch[29] : ram[4])!==~result || cpu.nzvc!=={result[31],~|result,2'b0})
                $fatal(1,"INDEX %h uPC %h PC %h got %h want %h NZVC %h err %h",sub,address,pc,actual,result,cpu.nzvc,cpu.scratch[11]);
            if(outside_range) begin
                for(n=0;n<180 && address!=='h310;n=n+1) begin
                    if($test$plusargs("ix") && commit)
                        $display("trap %h pc %h VA %h W %h",address,pc,cpu.va,cpu.wbus);
                    if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                        $fatal(1,"INDEX exception at %h",address);
                    tick();
                end
                if(address!=='h310 || pc!==178 || cpu.scratch[38]!==372 ||
                   ram[93]!==7 || ram[94]!==11 || ram[95]!=={28'b0,result[31],~|result,2'b0})
                    $fatal(1,"INDEX trap PC %h SP %h frame %h %h %h",pc,cpu.scratch[38],ram[93],ram[94],ram[95]);
            end
        end
    endtask
    // FLOAT.MIC pp.317–349. Each vector exercises both forms and destinations.
    task double_case(input [7:0] op, input [63:0] a,b,result,input bit mem,input [13:0] stop_at='h310,
                     input bit fu=0,input bit other_a=0,input bit other_b=0,input bit postinc=0);
        bit success,ma,mb;
        integer steps;
        integer writes,answers,waits,orders;
        begin
            answers=0; waits=0; orders=0;
            ma=mem^other_a; mb=mem^other_b;
            reset=1; tick(); reset=0; writes=0; steps=0; success=stop_at=='h310;
            ram[0]='h44440000;
            ram[1]={op[0] ? (mem ? 8'h66 : 8'h56) : 8'h00,postinc ? 8'h84 : mb ? 8'h64 : 8'h54,ma ? 8'h62 : 8'h52,op};
            ram[2]=0; ram[3]=0;
            {ram[17],ram[16]}=a; {ram[19],ram[18]}=b; {ram[21],ram[20]}='1;
            {cpu.scratch[27],cpu.scratch[26]}=ma ? 64 : a;
            {cpu.scratch[29],cpu.scratch[28]}=mb ? 72 : b;
            {cpu.scratch[31],cpu.scratch[30]}=mem ? 80 : 64'hffffffffffffffff;
            enter('h81e); tick(); enter('h817); cpu.nzvc='hf; cpu.psw_controls={1'b0,fu,2'b00};
            for(n=0;n<350 && address!==stop_at;n=n+1) begin
                if(FP_ARITH) begin
                    if(commit && cpu.fp_selected && cpu.word[19:16]!=0 && !cpu.fp_read)
                        orders=orders+1;
                    if(cpu.fp_read && !cpu.fp_valid) begin
                        waits=waits+1;
                        if(commit || memory_write) $fatal(1,"D FPAWAIT side effect");
                    end
                    if(cpu.fp_read && commit) begin
                        if(cpu.wbus!==(answers ? result[63:32] : result[31:0]))
                            $fatal(1,"D half %d got %h expected %h",answers,cpu.wbus,result);
                        answers=answers+1;
                    end
                end
                if(commit && (address=='h6aa || address=='h6ac)) steps=steps+1;
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"D arithmetic at %h",address);
                if(memory_ready && memory_write) begin
                    if(!mem || memory_address!==(op[0]?80:72)+4*writes || lanes!==15)
                        $fatal(1,"D arithmetic write at %h to %h",address,memory_address);
                    writes=writes+1;
                end
                tick();
            end
            if(FP_ARITH &&
               (orders!=(mb ? 3 : 2) || answers!=(success ? 2 : 0) || (!op[0] && waits==0)))
                $fatal(1,"D orders %d answers %d waits %d",orders,answers,waits);
            if(!FP_ARITH && op[2:1]==3 && success && steps!==((|b[14:7]) ? 58 : 0))
                $fatal(1,"DIVD quotient steps %0d",steps);
            if(address!==stop_at || (success && pc!==(op[0]?10:9)) || writes!==(mem && success ? 2:0) ||
               {cpu.scratch[27],cpu.scratch[26]}!==(ma ? 64 : a) ||
               {cpu.scratch[29],cpu.scratch[28]}!==(postinc ? 80 : mb ? 72 : op[0] || !success ? b : result) ||
               {cpu.scratch[31],cpu.scratch[30]}!==(mem ? 80 : op[0] && success ? result : 64'hffffffffffffffff) ||
               {ram[17],ram[16]}!==a || {ram[19],ram[18]}!==(mem && !op[0] && success ? result : b) ||
               {ram[21],ram[20]}!==(mem && op[0] && success ? result : 64'hffffffffffffffff) ||
               (success && cpu.nzvc!=={result[15],~|result,2'b00}))
                $fatal(1,"D %h expected %h destinations %h %h flags %h PC %h",op,result,
                       mem ? {ram[19],ram[18]} : {cpu.scratch[29],cpu.scratch[28]},
                       mem ? {ram[21],ram[20]} : {cpu.scratch[31],cpu.scratch[30]},cpu.nzvc,pc);
        end
    endtask

    task dadd_pair(input [63:0] a,b,sum,difference);
        for(integer op='h60;op<='h63;op=op+1) begin
            double_case(op,a,b,op[1]?difference:sum,1);
            double_case(op,a,b,op[1]?difference:sum,0);
        end
    endtask

    // Pack the VAX D format from most significant to least significant
    // 16-bit words. The test oracle uses an exact 112-bit unsigned product.
    function automatic [63:0] pack_d(input bit sign,input [7:0] exp,input [54:0] f);
        pack_d={f[15:0],f[31:16],f[47:32],sign,exp,f[54:48]};
    endfunction

    task dmul_pair(input [63:0] a,b,result);
        for(integer op='h64;op<='h65;op=op+1) begin
            double_case(op,a,b,result,0);
            double_case(op,a,b,result,1);
        end
    endtask

    task dmul_fraction(input [54:0] a,b,input bit sa,sb);
        reg [111:0] product;
        reg [56:0] rounded;
        begin
            product={1'b1,a}*{1'b1,b};
            rounded=product[111] ? {1'b0,product[111:56]}+product[55] :
                                   {1'b0,product[110:55]}+product[54];
            dmul_pair(pack_d(sa,129,a),pack_d(sb,129,b),
                      pack_d(sa^sb,129+product[111]+rounded[56],rounded[54:0]));
        end
    endtask

    task ddiv_pair(input [63:0] divisor,dividend,result,input [13:0] stop_at='h310);
        for(integer op='h66;op<='h67;op=op+1) begin
            double_case(op,divisor,dividend,result,0,stop_at);
            double_case(op,divisor,dividend,result,1,stop_at);
        end
    endtask

    // Normalize the ratio to [1,2) and retain one extra bit for rounding.
    task ddiv_fraction(input [54:0] a,b,input bit sa,sb);
        reg [112:0] numerator;
        reg [56:0] quotient,rounded;
        begin
            numerator={1'b1,b,57'b0} >> (b>=a);
            quotient=numerator/{1'b1,a};
            rounded={1'b0,quotient[56:1]}+quotient[0];
            ddiv_pair(pack_d(sa,129,a),pack_d(sb,129,b),
                      pack_d(sa^sb,128+(b>=a)+rounded[56],rounded[54:0]));
        end
    endtask

    task acbd_case(input [63:0] lim,step,idx,result,input bit taken,
                   input bit mem=0,carry=1,input [15:0] displacement=4,input bit fault=0);
        reg [13:0] stop_at;
        integer writes;
        begin
            reset=1; tick(); reset=0; writes=0; stop_at=fault ? 'hff8 : 'h310;
            ram[0]='h44440000; ram[1]=mem ? 'h6664626f : 'h5654526f;
            ram[2]={16'b0,displacement}; ram[3]=0; ram[4]=0;
            {ram[17],ram[16]}=lim; {ram[19],ram[18]}=step; {ram[21],ram[20]}=idx;
            {cpu.scratch[27],cpu.scratch[26]}=mem ? 64 : lim;
            {cpu.scratch[29],cpu.scratch[28]}=mem ? 72 : step;
            {cpu.scratch[31],cpu.scratch[30]}=mem ? 80 : idx;
            enter('h81e); tick(); enter('h817); cpu.nzvc={3'b111,carry};
            for(n=0;n<350 && address!==stop_at;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"ACBD at %h",address);
                if(memory_ready && memory_write) begin
                    if(fault || !mem || memory_address!==80+4*writes || lanes!==15) $fatal(1,"ACBD write %h",memory_address);
                    writes=writes+1;
                end
                tick();
            end
            if(address!==stop_at || writes!==(mem && !fault ? 2 : 0) ||
               {cpu.scratch[27],cpu.scratch[26]}!==(mem ? 64 : lim) ||
               {cpu.scratch[29],cpu.scratch[28]}!==(mem ? 72 : step) ||
               {cpu.scratch[31],cpu.scratch[30]}!==(mem ? 80 : fault ? idx : result) ||
               {ram[17],ram[16]}!==lim || {ram[19],ram[18]}!==step ||
               {ram[21],ram[20]}!==(mem && !fault ? result : idx) ||
               (!fault && (pc!==12+(taken ? {{16{displacement[15]}},displacement} : 0) ||
               cpu.nzvc!=={result[15],~|result,1'b0,carry})))
                $fatal(1,"ACBD expected %h R6 %h memory %h flags %h PC %h",result,
                       {cpu.scratch[31],cpu.scratch[30]},{ram[21],ram[20]},cpu.nzvc,pc);
        end
    endtask


    task automatic shift_packed(input [7:0] count, input [7:0] rounding,
                                input [15:0] source, expected, input [3:0] flags);
        integer j;
        begin
            reset=1; tick(); reset=0;
            // ASHP R6,#3,(R7),R8,#3,(R9)
            ram[0]='h44440000; ram[1]='h670356f8; ram[2]='h00690358; ram[3]=0;
            cpu.scratch[30]={{24{count[7]}},count}; cpu.scratch[31]=128;
            cpu.scratch[32]=rounding; cpu.scratch[33]=160;
            ram[39]='hdeadbeef; ram[41]='hfeedface;
            ram[32]={16'ha5a5,source}; ram[40]='ha5a5a5a5;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(j=0;j<1500 && address!=='h310;j=j+1) begin
                if(unsupported || !cpu.present || parity_error) $fatal(1,"ASHP at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==13 || cpu.fpd!==0 || ram[40]!=={16'ha5a5,expected} ||
               ram[39]!=='hdeadbeef || ram[41]!=='hfeedface || cpu.nzvc!==flags ||
               cpu.scratch[24]!==0 || cpu.scratch[25]!==128 || cpu.scratch[26]!==0 || cpu.scratch[27]!==160)
                $fatal(1,"ASHP count %h at %h PC %h result %h NZVC %h",count,address,pc,ram[40],cpu.nzvc);
        end
    endtask
    task automatic emod_case(input bit dbl, input [31:0] a,b,whole,fraction, input [1:0] mem=0, input [7:0] extension=0, input bit overflow=0);
        integer j;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]={8'h54,8'h5a,8'h52,dbl ? 8'h74 : 8'h54};
            ram[2]={16'b0,mem[1]?8'h68:8'h58,mem[0]?8'h66:8'h56}; ram[3]=0;
            ram[32]=123; ram[40]=234; ram[41]=345; cpu.scratch[34]=extension;
            cpu.scratch[26]=a; cpu.scratch[27]=0;
            cpu.scratch[28]=b; cpu.scratch[29]=0;
            cpu.scratch[30]=mem[0]?128:'h1234; cpu.scratch[32]=mem[1]?160:'h9876; cpu.scratch[33]='h4321;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(j=0;j<1000 && address!=='h310;j=j+1) begin
                if(unsupported || !cpu.present || parity_error) $fatal(1,"EMOD at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==12 || (mem[0]?ram[32]:cpu.scratch[30])!==whole ||
               (mem[1]?ram[40]:cpu.scratch[32])!==fraction || (dbl && (mem[1]?ram[41]:cpu.scratch[33])!==0) ||
               cpu.nzvc!=={fraction[15],fraction==0,overflow,1'b0})
                $fatal(1,"EMOD dbl %b at %h PC %h integer %h fraction %h:%h NZVC %h",dbl,address,pc,cpu.scratch[30],cpu.scratch[32],cpu.scratch[33],cpu.nzvc);
            if ($test$plusargs("vax_vectors"))
                $display("FPVECTOR %h %h %h %h %h %h %h %h %h %h",
                         {ram[2][15:0],ram[1]},a,b,extension,
                         mem[0]?ram[32]:cpu.scratch[30],mem[1]?ram[40]:cpu.scratch[32],
                         dbl ? (mem[1]?ram[41]:cpu.scratch[33]) : 32'b0,32'b0,cpu.nzvc,pc-2);
        end
    endtask
    task automatic poly_case(input bit dbl,input [7:0] degree,input [31:0] value,expected,
                             input [31:0] value_lo=0,expected_lo=0);
        integer j;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]={8'h68,degree,8'h56,dbl ? 8'h75 : 8'h55};
            ram[2]=0; ram[3]=0;
            cpu.scratch[30]=value; cpu.scratch[31]=value_lo; cpu.scratch[32]=128;
            for(j=24;j<28;j=j+1) cpu.scratch[j]='h55550000+j;
            for(j=32;j<=40;j=j+1) ram[j]=0;
            ram[32]='h4080; ram[32+(1<<dbl)]='h4100; ram[32+(2<<dbl)]='h4140;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(j=0;j<2400 && address!=='h310 && address!=='hff8;j=j+1) begin
                if(unsupported || !cpu.present || parity_error) $fatal(1,"POLY at %h",address);
                tick();
            end
            if(degree>31) begin
                if(address!=='hff8 || cpu.fpd || cpu.scratch[24]!=='h55550018) $fatal(1,"POLY degree fault");
            end else if(address!=='h310 || pc!==10 || cpu.fpd!==0 || cpu.scratch[24]!==expected ||
               (dbl && (cpu.scratch[28]!==0 || cpu.scratch[29]!==0)) || cpu.scratch[25]!==expected_lo || cpu.scratch[26]!==0 || cpu.scratch[27]!==128+((degree+1)*(dbl?8:4)) ||
               cpu.nzvc!=={expected[15],expected==0,2'b00})
                $fatal(1,"POLY dbl %b deg %d at %h PC %h R0-3 %h %h %h %h NZVC %h",dbl,degree,address,pc,cpu.scratch[24],cpu.scratch[25],cpu.scratch[26],cpu.scratch[27],cpu.nzvc);
            if ($test$plusargs("vax_vectors") && degree<=31)
                $display("FPVECTOR %h %h %h %h %h %h %h %h %h %h",
                         {16'b0,ram[1]},value,value_lo,8'b0,cpu.scratch[24],cpu.scratch[25],
                         cpu.scratch[26],cpu.scratch[27],cpu.nzvc,pc-2);
        end
    endtask
    task mulf_cases;
        begin
            for(integer j=0;j<2;j=j+1) begin
                for(integer m=0;m<=1;m=m+1) begin
                    float_math_case('h44+j,'h4080,'h4080,'h4080,m);
                    float_math_case('h44+j,'h40c0,'hc100,'hc140,m);
                    float_math_case('h44+j,'hc0c0,'hc100,'h4140,m);
                    float_math_case('h44+j,'h53a36b9d,'h6d5baa4e,'hb903d57d,m);
                    float_math_case('h44+j,'hb581a2e5,'hda231efb,'hfcb18161,m);
                    float_math_case('h44+j,'h0,'h4100,'h0,m);
                    float_math_case('h44+j,'hff2110ff,'h02350011,0,m);
                    float_math_case('h44+j,'h8000,'h0,0,m,'hff8);
                    float_math_case('h44+j,'h0,'h8000,0,m,'hff8);
                    float_math_case('h44+j,'hffff7fff,'h4100,0,m,'hffb);
                    float_math_case('h44+j,'h80,'h4000,0,m);
                    float_math_case('h44+j,'h80,'h4000,0,m,'hffd,1);
                end
            end
            $display("PASS MULF2/3 signed products, rounding, zero, reserved operands and range faults");
        end
    endtask

    task chained_mulf(input bit use_d);
        integer answers, writes;
        begin
            reset=1; tick(); reset=0;
            // MULF3 (R2),R4,(R6) / MULF2 R3,(R6) / MULF3 (R6),R4,R6
            // In D/F/D mode the middle instruction changes the exponent
            // in the first longword only. Preserve the low fraction.
            ram[0]='h44440000;
            ram[1]=use_d ? 'h66546265 : 'h66546245;
            ram[2]=use_d ? 'h65665344 : 'h45665344;
            ram[3]='h00565466; ram[4]=0;
            ram[16]='h40c0; ram[17]='h12345678; ram[18]='hdeadbeef; ram[19]=0;
            cpu.scratch[26]=64; cpu.scratch[27]='h4100;
            cpu.scratch[28]='hc100; cpu.scratch[29]=0; cpu.scratch[30]=72;
            enter('h81e); tick(); enter('h817);
            answers=0; writes=0;
            for(n=0;n<250 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"MULF chain %h",address);
                if(commit && cpu.fp_read) answers=answers+1;
                if(memory_ready && memory_write) begin
                    if(memory_address!==((use_d && writes==1) ? 76 : 72) || lanes!==15 ||
                       payload!==(writes==0 ? 32'hc140 : (use_d && writes==1) ? 32'h12345678 : 32'hc1c0))
                        $fatal(1,"chained MULF write %d %h",writes,payload);
                    writes=writes+1;
                end
                tick();
            end
            if(address!=='h310 || answers!=(use_d ? 5 : 3) || writes!=(use_d ? 3 : 2) ||
               ram[18]!=='hc1c0 || (use_d && (ram[19]!=='h12345678 || cpu.scratch[31]!==ram[19])) ||
               cpu.scratch[30]!=='h4240 || cpu.nzvc!==0 || pc!==17)
                $fatal(1,"MULF chain answers %d writes %d R6 %h PC %h",answers,writes,cpu.scratch[30],pc);
            $display("PASS consecutive FP750 memory and register dependencies D/F/D=%b",use_d);
        end
    endtask

    task dmul_cases;
        begin
            dmul_pair(0,'hc080,0);
            dmul_pair('h4080,0,0);
            dmul_pair('h4100,'h4140,'h41c0);
            dmul_pair('h0080,'h4080,'h0080);
            dmul_pair('h7f80,'hc080,'hff80);
            // Exact, halfway, and near-maximal partial products.
            dmul_fraction(0,0,0,0);
            dmul_fraction(1,1,1,1);
            dmul_fraction(1,55'h40000000000000,0,1);
            dmul_fraction('1,'1,0,0);
            dmul_fraction('1,1,1,0);
            for(integer j=0;j<32;j=j+1)
                dmul_fraction(55'h3985c7a034e03*j,55'h6623a7201ba75*j,j[0],j[1]);
            $display("PASS MULD2/3 168 register and memory products with rounding and cross carries");
        end
    endtask

    task dadd_cases;
        // ADDD2 R2,(R4)+. OS.DMOD must advance R4 a full eight bytes.
        double_case('h60,'h4080,'h4080,'h4100,1,'h310,0,1,0,1);
        begin
            dadd_pair(64'h0000000000004080,64'h0000000000004080,64'h0000000000004100,64'h0000000000000000);
            dadd_pair(64'h0000000000004080,64'h0000000000004100,64'h0000000000004140,64'h0000000000004080);
            dadd_pair(64'h0000000000004100,64'h0000000000004080,64'h0000000000004140,64'h000000000000c080);
            dadd_pair(64'h0001000000004080,64'h0001000000004080,64'h0001000000004100,64'h0000000000000000);
            dadd_pair(64'h0001000000004080,64'h0000000000004080,64'h0001000000004100,64'h000000000000a500);
            dadd_pair(64'h0000000000004080,64'h0000000000002500,64'h0001000000004080,64'hfffeffffffffc07f);
            dadd_pair(64'h0000000000002500,64'h0000000000004080,64'h0001000000004080,64'hfffeffffffff407f);
            dadd_pair(64'h0000000000004080,64'h0000000000000000,64'h0000000000004080,64'h000000000000c080);
            dadd_pair(64'h0000000000000000,64'h0000000000004080,64'h0000000000004080,64'h0000000000004080);
            dadd_pair(64'h000000000000c080,64'h000000000000c080,64'h000000000000c100,64'h0000000000000000);
            dadd_pair(64'h0000000000004080,64'h000000000000c080,64'h0000000000000000,64'h000000000000c100);
            dadd_pair(64'h000000000000c080,64'h0000000000004080,64'h0000000000000000,64'h0000000000004100);
            dadd_pair(64'hcd15075b00004080,64'h74914c8700004100,64'h5b1c503500004140,64'h1c0d91b300004080);
            dadd_pair(64'h0000000000004080,64'h0000000000003080,64'h0000008000004080,64'h0000ff00ffffc07f);
            dadd_pair(64'h0000000000004500,64'h0000000000002500,64'h0000000000004500,64'h000000000000c500);
            dadd_pair(64'h0000000000002500,64'h0000000000004500,64'h0000000000004500,64'h0000000000004500);
            dadd_pair(64'hc34ff8b17616e13d,64'h2cfbca563513e155,64'hf82561835595e1c9,64'h4d608d23f7e6dfbd);
            $display("PASS ADDD2/3 and SUBD2/3, 137 register and memory cases");
        end
    endtask

    task fadd_cases;
        begin
            for(integer j=0;j<4;j=j+1) begin
                for(integer m=0;m<=1;m=m+1) begin
                    float_math_case('h40+j,'h4080,'h4080,j[1] ? 0 : 'h4100,m);
                    float_math_case('h40+j,'h4080,'h4100,j[1] ? 'h4080 : 'h4140,m);
                    float_math_case('h40+j,'h4100,'h4080,j[1] ? 'hc080 : 'h4140,m);
                    float_math_case('h40+j,'hc080,'h4080,j[1] ? 'h4100 : 0,m);
                    float_math_case('h40+j,'h12340020,'hc080,'hc080,m);
                    float_math_case('h40+j,'h4080,'h12340020,j[1] ? 'hc080 : 'h4080,m);
                    float_math_case('h40+j,'h8000,'h4080,0,m,'hff8);
                    float_math_case('h40+j,'h4080,'h8000,0,m,'hff8);
                    float_math_case('h40+j,j[1] ? 'hffff_ffff : 'hffff_7fff,'hffff_7fff,0,m,'hffb);
                    float_math_case('h40+j,j[1] ? 'h0080 : 'h8080,'h00010080,0,m);
                    float_math_case('h40+j,j[1] ? 'h0080 : 'h8080,'h00010080,0,m,'hffd,1);
                end
            end
            // Wide exponent gap, below half an ULP, exact tie, rounding carry.
            float_math_case('h40,'h53a36b9d,'h6d5baa4e,'h53a36b9d);
            float_math_case('h40,'hffff347f,'h4080,'h4080);
            float_math_case('h41,'h3480,'h4080,'h00014080);
            float_math_case('h41,'h3480,'hffff40ff,'h4100);
            float_math_case('h43,'h4080,'h00014080,'h3500);
            $display("PASS ADDF2/3 and SUBF2/3 sign, alignment, rounding, dirty zero and faults");
        end
    endtask

    task ddiv_cases;
        begin
            ddiv_pair('h4080,0,0);
            ddiv_pair('h4100,'h4140,'h40c0);
            ddiv_pair('hc080,'h0080,'h8080);
            ddiv_pair('h4080,'h7f80,'h7f80);
            ddiv_fraction(0,0,0,0);
            ddiv_fraction(1,1,1,1);
            ddiv_fraction(0,'1,1,0);
            ddiv_fraction('1,0,0,1);
            for(integer j=1;j<=32;j=j+1)
                ddiv_fraction(55'h3985c7a034e03*j,55'h6623a7201ba75*j,j[0],j[1]);
            ddiv_pair(0,'h4080,0,'hffc);
            ddiv_pair(0,0,0,'hffc);
            ddiv_pair('h8000,'h4080,0,'hff8);
            ddiv_pair('h4080,'h8000,0,'hff8);
            $display("PASS DIVD2/3 160 rounded quotients and 16 fault cases");
        end
    endtask

    task fdiv_cases;
        begin
            for(integer j=0;j<2;j=j+1) begin
                for(integer m=0;m<=1;m=m+1) begin
                    float_math_case('h46+j,'h4080,'h4080,'h4080,m);
                    float_math_case('h46+j,'h40c0,'hc100,'haaabc0aa,m);
                    float_math_case('h46+j,'hc100,'hc080,'h4000,m);
                    float_math_case('h46+j,'h23853011,'hfe04ed97,'h0b51fe06,m);
                    float_math_case('h46+j,'h4080,'h12340001,0,m);
                    float_math_case('h46+j,'h0,'h4100,0,m,'hffc);
                    float_math_case('h46+j,'h12340001,'h0,0,m,'hffc);
                    float_math_case('h46+j,'h8000,'h4100,0,m,'hff8);
                    float_math_case('h46+j,'h4100,'h8000,0,m,'hff8);
                    float_math_case('h46+j,'h4000,'hffff7fff,0,m,'hffb);
                    float_math_case('h46+j,'h4100,'h80,0,m);
                    float_math_case('h46+j,'h4100,'h80,0,m,'hffd,1);
                end
            end
            $display("PASS DIVF2/3 signed quotient, rounding, zero, reserved operands and range faults");
        end
    endtask

    // A zero specifier means 0.5. Check both input positions against
    // the expanded register encoding, then two successive LITNXT orders.
    task short_double(input [5:0] literal, input integer position);
        integer reads;
        begin
            reset=1; tick(); reset=0; reads=0;
            ram[0]='h44440000;
            ram[1]={8'h58,position==0 ? 8'h52 : {2'b0,literal},
                         position==1 ? 8'h52 : {2'b0,literal},8'h61};
            ram[2]=0; ram[3]=0;
            cpu.scratch[26]=32'h4000+16*literal;
            cpu.scratch[27]=0;
            cpu.scratch[32]='1; cpu.scratch[33]='1;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<180 && address!=='h310;n=n+1) begin
                if(unsupported || !cpu.present || parity_error || memory_write)
                    $fatal(1,"ADDD3 literal %h at %h",literal,address);
                if(commit && cpu.fp_read) reads=reads+1;
                tick();
            end
            if(address!=='h310 || pc!==10 || reads!=2 || cpu.nzvc!==0 ||
               cpu.scratch[32]!==32'h4080+16*literal || cpu.scratch[33]!==0)
                $fatal(1,"ADDD3 literal %h position %d result %h:%h",
                       literal,position,cpu.scratch[33],cpu.scratch[32]);
        end
    endtask

    // Two NOPs put the next specifier in a different XB longword.
    task split_compare(input bit dbl, immediate);
        integer answers;
        begin
            reset=1; tick(); reset=0; answers=0;
            ram[0]='h44440000;
            ram[1]={8'h52,dbl ? 8'h71 : 8'h51,16'h0101};
            ram[2]=immediate ? 'h0041008f : 'h54;
            ram[3]=0; ram[4]=0;
            cpu.scratch[1]='hffff7fff;
            cpu.scratch[26]='h4080; cpu.scratch[27]=0;
            cpu.scratch[28]='h4100; cpu.scratch[29]=0;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<180 && address!=='h310;n=n+1) begin
                if(unsupported || !cpu.present || parity_error || memory_write)
                    $fatal(1,"split compare D %b immediate %b at %h",dbl,immediate,address);
                if(commit && cpu.fp_read) answers=answers+1;
                tick();
            end
            if(address!=='h310 || pc!==11+(immediate ? (dbl ? 8 : 4) : 0) ||
               cpu.nzvc!==8 || answers!=FP_ARITH)
                $fatal(1,"split compare D %b immediate %b PC %h flags %h answers %d",dbl,immediate,pc,cpu.nzvc,answers);
        end
    endtask

    task compare_cases;
        begin
            split_compare(0,0); split_compare(0,1);
            split_compare(1,0); split_compare(1,1);
            compare_double(0,0,4);
            compare_double('h4080,'h4100,8);
            compare_double('h4100,'h4080,0);
            compare_double('hc100,'hc080,8);
            compare_double('hc080,'hc100,0);
            compare_double('h4080,'hc080,0);
            compare_double('hc080,'h4080,8);
            compare_double(64'hffff0000_00004080,64'h00000001_00004080,8);
            compare_double(64'h00000001_0000c080,64'hffff0000_0000c080,8);
            compare_double(64'h80000000_00004080,64'h7fff0000_00004080,0);
            compare_double(64'h01234567_ffffc080,64'h01234567_ffffc080,4);
            compare_double(64'hffeeddcc_ffff0001,64'h11223344_0000007f,4);
            compare_double('h4080,'h8000,15,1);
            compare_double('h8000,'h4080,15,1);
            $display("PASS CMPD signed magnitudes, trailing word order, dirty zeros and reserved operands");
            compare_float('h4080,'h4100,8);
            compare_float('h4100,'h4080,0);
            compare_float('hc100,'hc080,8);
            compare_float('hc080,'hc100,0);
            compare_float('h4080,'hc080,0);
            compare_float('hc080,'h4080,8);
            compare_float('hffff4080,'h4080,0);
            compare_float('h4080,'hffff4080,8);
            compare_float('hffffc080,'hc080,8);
            compare_float('hffffc080,'hffffc080,4);
            compare_float('hff000036,'h07890001,4);
            compare_float('hff000036,'h4080,8);
            compare_float('hff000036,'hc080,0);
            compare_float('h4080,'h8000,15,1);
            compare_float('h8000,'h4080,15,1);
        end
    endtask

    task format_cases;
        begin
            widen_float('h4080,1,0,1); // CVTFD R2,(R4)+ consumes eight bytes
            for(integer m=0;m<4;m=m+1) begin
                widen_float('h12344080,m[1],m[0]);
                widen_float('hffffc000,m[1],m[0]);
                widen_float('hffff007f,m[1],m[0]);
                widen_float('h8000,m[1],m[0]);
                narrow_float(64'hffff7fff_00004080,'h4080,m[0],m[1]);
                narrow_float(64'h00008000_00004080,'h00014080,m[0],m[1]);
                narrow_float(64'h00008000_0000c080,'h0001c080,m[0],m[1]);
                narrow_float(64'hffff8000_ffff40ff,'h4100,m[0],m[1]);
                narrow_float(64'hffffffff_ffff007f,0,m[0],m[1]);
                narrow_float(64'h00000000_00008000,'hbad,m[0],m[1],'hff8);
                narrow_float(64'h00008000_ffff7fff,'hbad,m[0],m[1],'hffb);
            end
            $display("PASS CVTFD and CVTDF register/memory combinations, rounding, reserved and overflow");
        end
    endtask

    task integer_cases;
        integer j;
        begin
            for(j=0;j<8;j=j+1) begin : conversions
                reg [7:0] op;
                integer mode;
                op={2'b01,j[2],3'b010,j[1:0]};
                for(mode=0;mode<4;mode=mode+1) begin
                    float_to_integer(op,'h5000,'h80000000,mode[0],mode[1],j[1] ? 10 : 6,'h310,1);
                    float_to_integer(op,'h4000,j[1:0]==3 ? 1 : 0,mode[0],mode[1],j[1:0]==3 ? 0 : 4,'h310,1);
                    float_to_integer(op,'h40c0,j[1:0]==3 ? 2 : 1,mode[0],mode[1],0);
                    float_to_integer(op,'hc0c0,j[1:0]==3 ? -2 : -1,mode[0],mode[1],8);
                    float_to_integer(op,'h4000,j[1:0]==3 ? 1 : 0,mode[0],mode[1],j[1:0]==3 ? 0 : 4);
                    float_to_integer(op,'hbfff,0,mode[0],mode[1],4);
                    float_to_integer(op,64'hffffffff_ffff007f,0,mode[0],mode[1],4);
                    float_to_integer(op,'h8000,'hbad,mode[0],mode[1],15,'hff8);
                    float_to_integer(op,'h4400,128,mode[0],mode[1],j[1:0]==0 ? 10 : 0);
                    float_to_integer(op,'hc400,-128,mode[0],mode[1],8);
                    float_to_integer(op,'h4800,32768,mode[0],mode[1],j[1:0]==0 ? 6 : j[1:0]==1 ? 10 : 0);
                    float_to_integer(op,'h5000,'h80000000,mode[0],mode[1],j[1] ? 10 : 6);
                    float_to_integer(op,'hd000,'h80000000,mode[0],mode[1],j[1] ? 8 : 6);
                end
            end
            // With exponent 192 the first 32 integer bits have shifted
            // out. The low D fraction still contributes to the stored result.
            float_to_integer('h4a,'h6000,0,0,0,6);
            float_to_integer('h6a,64'h01000000_00006000,65536,1,1,2);
            // Only the second longword distinguishes the two sides of a tie.
            float_to_integer('h6b,64'h00008000_00004c00,8388609,0,0,0);
            float_to_integer('h6b,64'hffff7fff_00004c00,8388608,1,1,0);
            $display("PASS CVTFB/W/L CVTDB/W/L CVTRFL CVTRDL registers, memory, rounding and overflow");
            for(j=0;j<4;j=j+1) begin
                exact_conversion('h4c,'hffff0000,0,j[0],j[1]);
                exact_conversion('h4c,'h12345680,'hc400,j[0],j[1]);
                exact_conversion('h4d,'hffff0101,'h80004480,j[0],j[1]);
                exact_conversion('h4d,'h00008000,'hc800,j[0],j[1]);
                exact_conversion('h6c,'hffffff7f,'h43fe,j[0],j[1]);
                exact_conversion('h6d,'hfffd,'hc140,j[0],j[1]);
                exact_conversion('h6e,0,0,j[0],j[1]);
                exact_conversion('h6e,'h80000000,'hd000,j[0],j[1]);
                exact_conversion('h6e,'h01000001,64'h00008000_00004c80,j[0],j[1]);
                exact_conversion('h6e,-32'sh01000001,64'h00008000_0000cc80,j[0],j[1]);
                exact_conversion('h6e,'h7fffffff,64'h0000fe00_ffff4fff,j[0],j[1]);
            end
            $display("PASS CVTBF CVTWF CVTBD CVTWD CVTLD exact fractions, sign extension, registers and memory");
            convert_float(0,0,0);
            convert_float(1,'h4080,0);
            convert_float(-3,'hc140,1);
            convert_float(257,'h80004480,0);
            convert_float('h01000001,'h00014c80,0); // half ULP rounds away from zero
            convert_float(-32'sh01000001,'h0001cc80,0);
            convert_float('h7fffffff,'h5000,1); // rounding carries into exponent
            convert_float('h80000000,'hd000,0);
            $display("PASS CVTLF signed conversion, half ULP, exponent carry and in-place result");
        end
    endtask
    // A=2, B=8 distinguishes operand reversal for subtraction and division.
    task mixed_arithmetic;
        reg [31:0] answer;
        begin
            for(integer op=0;op<8;op=op+1) begin
                case(op[2:1])
                    0: answer='h4220;
                    1: answer='h41c0;
                    2: answer='h4280;
                    3: answer='h4180;
                endcase
                for(integer dst=0;dst<2;dst=dst+1)
                    for(integer a=0;a<2;a=a+1)
                        for(integer b=0;b<=(op[0]?1:0);b=b+1) begin
                            float_math_case('h40+op,'h4100,'h4200,answer,dst,'h310,0,a,b);
                            double_case('h60+op,'h4100,'h4200,answer,dst,'h310,0,a,b);
                        end
            end
            $display("PASS FP750 all 96 register and register-deferred arithmetic combinations");
        end
    endtask
    // Use 1.0 in all source modes. The same high word represents
    // 1.0 in F and D, with a zero second longword for D.
    task fp_memory_source(input [7:0] op, input integer mode);
        integer bytes,after_base,reads;
        reg [31:0] result;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000; ram[1]=op;
            ram[16]='h4080; ram[32]=64;
            cpu.scratch[26]=64; cpu.scratch[27]=1;
            cpu.scratch[28]=0; cpu.scratch[29]='hfeed;
            bytes=6;
            case(mode)
                0: ram[1][15:8]='h82;
                1: begin ram[1][15:8]='h72; cpu.scratch[26]=op[5] ? 72 : 68; end
                2: begin ram[1][15:8]='h92; cpu.scratch[26]=128; end
                3: begin ram[1][31:8]='h00409f; bytes=10; end
                4: begin ram[1][23:8]='h79bf; bytes=7; end
                5: begin ram[1][23:8]='h40b2; bytes=7; end
                6: begin
                    ram[1][23:8]='h6243; bytes=7;
                    cpu.scratch[26]=op[5] ? 56 : 60;
                end
            endcase
            after_base=mode==0 ? (op[5] ? 72 : 68) : mode==1 ? 64 : mode==2 ? 132 : cpu.scratch[26];
            if(op[4:0]!=19) begin
                ram[bytes/4][8*(bytes%4)+:8]='h54;
                bytes=bytes+1;
            end
            case(op[4:0])
                8,9,10,11: result=1;
                18: result='hc080;
                19: result=0;
                default: result='h4080;
            endcase
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=0;
            reads=0;
            for(n=0;n<220 && address!=='h310;n=n+1) begin
                if(commit && cpu.fp_read) reads=reads+1;
                if(unsupported || !cpu.present || parity_error || memory_write)
                    $fatal(1,"float memory op %h mode %d at %h",op,mode,address);
                tick();
            end
            if(reads!=(FP_ARITH ? (op=='h56 ? 3 : op=='h76 ? 2 : op[4:2]==2 ? 1 : 0) : 0))
                $fatal(1,"float memory op %h mode %d reads %d",op,mode,reads);
            if(address!=='h310 || pc!==bytes+2 || cpu.scratch[26]!==after_base ||
               cpu.scratch[28]!==result || cpu.nzvc!==(op[4:0]==18 ? 8 : 0) ||
               cpu.scratch[29]!==((op=='h70 || op=='h72 || op=='h56) ? 0 : 'hfeed))
                $fatal(1,"float memory op %h mode %d pc %h r2 %h r4 %h r5 %h flags %h",
                        op,mode,pc,cpu.scratch[26],cpu.scratch[28],cpu.scratch[29],cpu.nzvc);
        end
    endtask
    task fp_memory_cases;
        begin
            for(integer m=0;m<7;m++) begin
                for(integer code='h48;code<='h4b;code++) begin
                    fp_memory_source(code,m); fp_memory_source(code+'h20,m);
                end
                fp_memory_source('h50,m); fp_memory_source('h70,m);
                fp_memory_source('h52,m); fp_memory_source('h72,m);
                fp_memory_source('h53,m); fp_memory_source('h73,m);
                fp_memory_source('h56,m); fp_memory_source('h76,m);
            end
            $display("PASS 112 F/D memory source conversions, moves, negates and tests");
        end
    endtask
    task composite_cases;
        integer n;
        begin
            poly_case(0,0,'h4100,'h4080);
            poly_case(0,1,'h4100,'h4180);
            poly_case(0,2,'h4100,'h4230);
            poly_case(1,0,'h4100,'h4080);
            poly_case(1,1,'h4100,'h4180);
            poly_case(1,2,'h4100,'h4230);
            poly_case(0,1,'hc100,0);
            poly_case(1,1,'hc100,0);
            poly_case(0,2,0,'h4140);
            poly_case(1,2,0,'h4140);
            poly_case(0,1,'hc140,'hc080);
            poly_case(1,1,'hc140,'hc080);
            poly_case(0,32,'h4100,0);
            poly_case(1,32,'h4100,0);
            poly_case(1,1,'h4080,'h4140,'h4000,'h2000);
            emod_case(0,'h40c0,'h4080,1,'h4000);
            emod_case(1,'h40c0,'h4080,1,'h4000);
            emod_case(0,'hc0c0,'h4080,-1,'hc000);
            emod_case(1,'h40c0,'h4100,3,0);
            emod_case(0,'h4080,0,0,0);
            emod_case(1,0,'h4080,0,0);
            emod_case(0,'h4080,'h4080,1,'h3480,0,8'h80);
            emod_case(1,'h4080,'h4080,1,'h2480,0,8'h80);
            emod_case(0,'h5000,'h4080,'h80000000,0,0,0,1);
            emod_case(1,'h5000,'h4080,'h80000000,0,0,0,1);
            for(n=1;n<=3;n=n+1) begin
                emod_case(0,'h40c0,'h4080,1,'h4000,n);
                emod_case(1,'h40c0,'h4080,1,'h4000,n);
            end
            $display("PASS POLYF and POLYD degrees, signs, low fraction, reserved operand and EMODF and EMODD split results");
        end
    endtask
    initial if ($test$plusargs("vax_vectors")) begin
        composite_cases();
        // Exercise each extension bit retained by the 32/64-bit product.
        for (n=1;n<=7;n=n+1) begin
            emod_case(0,'h4080,'h4080,1,'h3100+(n<<7),n[1:0],1<<n);
            emod_case(1,'h4080,'h4080,1,'h2100+(n<<7),n[1:0],1<<n);
        end
        $finish;
    end else if(FP_ARITH) begin
        fp_memory_cases();
        for(integer code='h68;code<='h6b;code++) begin
            delayed_destination(code,0); delayed_destination(code,1);
        end
        for(integer src=0;src<13;src++)
            for(integer dst=0;dst<13;dst++) if(dst!=1 && dst!=2)
                for(integer code=0;code<8;code++) begin
                    conversion_modes(code==7 ? 'h56 : 'h48+code,src,dst);
                    conversion_modes(code==7 ? 'h76 : 'h68+code,src,dst);
                end
        $display("PASS 2288 FP750 conversion mode combinations");
        mixed_arithmetic();
        for(integer l=0;l<64;l++)
            for(integer pos=0;pos<3;pos++) short_double(l[5:0],pos);
        $display("PASS 192 FP750 D short literal combinations");
        for(integer op=0;op<4;op=op+1)
            for(integer left=0;left<13;left=left+1)
                for(integer right=0;right<13;right=right+1) begin
                    if(right!=1 && right!=2) begin
                        floating_sources(0,left,right,op,1);
                        floating_sources(1,left,right,op,1);
                    end
                    floating_sources(0,left,right,op);
                    floating_sources(1,left,right,op);
                end
        $display("PASS FP750 and CPU arithmetic across 1352 F/D source pairs and 1144 F/D modify pairs");
        integer_cases();
        format_cases();
        compare_cases();
        compare_double(64'h80,64'h0001000000000080,8);
        compare_double('hff80,'h7f80,8);
        compare_float('hff80,'h7f80,8);
        compare_float('h80,'h10080,8);
        for(integer left=0;left<13;left=left+1)
            for(integer right=0;right<13;right=right+1) begin
                floating_sources(0,left,right);
                floating_sources(1,left,right);
            end
        fdiv_cases();
        ddiv_cases();
        fadd_cases();
        dadd_cases();
        dmul_cases();
        for(integer op='h60;op<='h63;op=op+1) begin
            for(integer m=0;m<2;m=m+1) begin
                double_case(op,'h8000,'h4080,0,m,'hff8);
                double_case(op,'h4080,'h8000,0,m,'hff8);
                double_case(op,op[1] ? 'hff80 : 'h7f80,'h7f80,0,m,'hffb);
                double_case(op,op[1] ? 'h80 : 'h8080,64'h0001000000000080,0,m,'hffd,1);
                double_case(op,op[1] ? 'h80 : 'h8080,64'h0001000000000080,0,m);
            end
        end
        for(integer op='h66;op<='h67;op=op+1) begin
            for(integer m=0;m<2;m=m+1) begin
                double_case(op,'h4000,'h7f80,0,m,'hffb);
                double_case(op,'h4100,'h80,0,m,'hffd,1);
                double_case(op,'h4100,'h80,0,m);
                double_case(op,'h12340001,'h4000,0,m,'hffc);
            end
        end
        for(integer op='h64;op<='h65;op=op+1) begin
            for(integer m=0;m<2;m=m+1) begin
                double_case(op,'h8000,'h4080,0,m,'hff8);
                double_case(op,'h4080,'h8000,0,m,'hff8);
                double_case(op,'h7f80,'h4100,0,m,'hffb);
                double_case(op,'h0080,'h4000,0,m,'hffd,1);
                double_case(op,'h0080,'h4000,0,m);
                for(integer b=0;b<=(op[0]?1:0);b=b+1)
                    for(integer a=0;a<2;a=a+1)
                        double_case(op,64'h34561234abcd4080,'h4100,64'h34561234abcd4100,m,'h310,0,a,b);
            end
        end
        chained_mulf(0);
        chained_mulf(1);
        mulf_cases();
        $display("PASS FP750 CPU F/D add, subtract, multiply and divide FPAWAIT, bus orders and fault suppression");
        $finish;
    end else begin
        composite_cases();
        shift_packed(0,0,16'h3c12,16'h3c12,0);
        shift_packed(1,0,16'h2c01,16'h0c12,0);
        shift_packed(2,0,16'h1d00,16'h0d10,8);
        shift_packed(-1,0,16'h3c12,16'h2c01,0);
        shift_packed(-1,5,16'h7c12,16'h3c01,0);
        shift_packed(-2,0,16'h3c12,16'h1c00,0);
        shift_packed(1,0,16'h3c12,16'h0c23,2);
        shift_packed(-1,5,16'h9d99,16'h0d10,8);
        shift_packed(-3,0,16'h3d12,16'h0c00,4);
        shift_packed(-4,0,16'h3c12,16'h0c00,4);
        shift_packed(3,0,16'h3c12,16'h0c00,6);
        shift_packed(0,0,16'h0d00,16'h0c00,4);
        $display("PASS ASHP signed shifts, rounding, overflow, zero, R0-R3 and destination bounds");
        // Leading sign, either nibble of a pair, zone, last digit,
        // discarded digit and illegal translated sign or digit.
        text_packed_case(3,3,123,12,0,0,"!");
        text_packed_case(3,3,123,12,0,1,8'h3a);
        text_packed_case(3,3,123,12,0,2,8'h3f);
        text_packed_case(3,3,123,12,0,2,"A");
        text_packed_case(3,3,123,12,0,3,8'h3e);
        text_packed_case(3,1,123,12,0,1,8'h3b);
        text_packed_case(3,3,123,12,1,2,8'h39^8'hb6);
        text_packed_case(3,3,123,12,1,2,8'hac^8'hb6);
        for(integer translated=0;translated<2;translated=translated+1) begin
            for(integer len=0;len<=31;len=len+1) begin
                text_packed_case(len,len,0,13,translated);
                text_packed_case(6,len,987600,13,translated);
                if(len>=2) text_packed_case(len,len,80,12,translated);
                text_packed_case(31,len,128'sd1234567890123456789012345678901,13,translated);
                text_packed_case(1,len,7,12,translated);
                text_packed_case(len,31,0,12,translated);
                text_packed_case(len,0,0,13,translated);
                if(len>0) text_packed_case(len,1,5,11,translated);
            end
            for(integer sign_code=10;sign_code<=15;sign_code=sign_code+1) begin
                text_packed_case(5,5,12340,sign_code,translated);
                text_packed_case(5,2,12300,sign_code,translated);
                text_packed_case(4,7,0,sign_code,translated);
            end
            text_packed_case(32,1,0,12,translated);
            text_packed_case(1,32,0,12,translated);
        end
        $display("PASS CVTSP/CVTTP 542 conversions and four invalid lengths");
        for(integer translated=0;translated<2;translated=translated+1) begin
            for(integer len=0;len<=31;len=len+1) begin
                packed_text_case(len,len,0,13,translated);
                packed_text_case(6,len,987600,13,translated);
                if(len>=2) packed_text_case(len,len,80,12,translated);
                packed_text_case(31,len,128'sd1234567890123456789012345678901,13,translated);
                packed_text_case(1,len,7,12,translated);
                packed_text_case(len,31,0,12,translated);
                packed_text_case(len,0,0,13,translated);
                if(len>0) packed_text_case(len,1,5,11,translated);
            end
            for(integer sign_code=10;sign_code<=15;sign_code=sign_code+1) begin
                packed_text_case(5,5,12340,sign_code,translated);
                packed_text_case(5,2,12300,sign_code,translated);
                packed_text_case(4,7,0,sign_code,translated);
            end
            packed_text_case(32,1,0,12,translated);
            packed_text_case(1,32,0,12,translated);
        end
        $display("PASS CVTPS/CVTPT 542 conversions and four invalid lengths");
        ap_case('h25,123,456,3,3,6);
        ap_case('h25,123456789,-987654321,9,9,18);
        ap_case('h25,-123456789,-987654321,9,9,17);
        ap_case('h25,128'sd9999999999999999999999999999999,128'sd9999999999999999999999999999999,31,31,31);
        ap_case('h25,128'sd1234567890123456789012345678901,-128'sd9876543210987654321098765432109,31,31,31);
        ap_case('h25,128'sd10000000000000000,128'sd1000000000000000,17,16,31);
        // Overflow above all four accumulator longwords, with and without
        // a nonzero low product. Keep 62 decimal digits in the reference.
        ap_case('h25,128'sd1000000000000000000000000000000,-100,31,3,31);
        ap_case('h25,128'sd1000000000000000000000000000001,100,31,3,31);
        ap_case('h25,-128'sd10000000000000001,128'sd10000000000000001,17,17,31);
        ap_case('h25,0,-1,0,1,0);
        ap_case('h25,-10,10,2,2,2);
        ap_case('h25,-1,0,1,31,31);
        ap_case('h25,0,0,32,1,1);
        ap_case('h25,0,0,1,32,1);
        ap_case('h25,0,0,1,1,32);
        for(integer len=0;len<=31;len=len+1) begin
            ap_case('h25,-1234567,7654321,7,7,len);
            ap_case('h25,-128'sd1234567890123456789012345678901,1,31,1,len);
            ap_case('h25,1,-128'sd1234567890123456789012345678901,1,31,len);
            ap_case('h25,0,0,len,len,len);
        end
        $display("PASS MULP 140 products and three invalid lengths");
        for(integer op=32;op<36;op=op+1) begin
            for(integer sa=-1;sa<=1;sa=sa+2)
                for(integer sb=-1;sb<=1;sb=sb+2) begin
                    ap_case(op,sa*123,sb*456,3,3,3);
                    ap_case(op,sa*456,sb*123,6,4,5);
                    ap_case(op,sa*456,sb*456,3,3,3);
                    ap_case(op,sa*999,sb,3,3,3);
                    ap_case(op,sa*128'sd9999999999999999999999999999999,sb,31,31,31);
                end
            for(integer len=0;len<=31;len=len+1) begin
                ap_case(op,0,0,len,len,len);
                ap_case(op,-128'sd1234567890123456789012345678901,0,31,len,len);
                ap_case(op,1,0,1,len,len);
            end
            // Six-operand forms use a result length independent of both inputs.
            if(op[0]) begin
                ap_case(op,12345,-12345,5,9,2);
                ap_case(op,999,1,3,1,31);
                ap_case(op,999,1,3,1,0);
                ap_case(op,987654321,123456789,9,12,6);
            end
            ap_case(op,0,0,32,1,1);
            ap_case(op,0,0,1,32,1);
            if(op[0]) ap_case(op,0,0,1,1,32);
        end
        $display("PASS ADDP4/6 SUBP4/6 all destination lengths, signs, carry, borrow and faults");
        cvtlp_case(123456789,9,1);
        for(integer len=0;len<=31;len=len+1) begin
            cvtlp_case(0,len);
            cvtlp_case(123,len);
            cvtlp_case(-123,len);
            cvtlp_case(1000000000,len);
            cvtlp_case(-1000000000,len);
            cvtlp_case(32'h80000000,len);
            cvtlp_case(32'h7fffffff,len);
        end
        cvtlp_case(1,32);
        cvtlp_case(-1,63);
        $display("CVTLP PASS 224 signed conversions and two invalid lengths");
        cvtpl_resume(-123,8);
        cvtpl_resume(0,6);
        cvtpl_case(32,0,0,0);
        cvtpl_case(63,0,0,1);
        cvtpl_case(3,'h3d12,-123,1,0,1);
        cvtpl_value(3,123,12);
        cvtpl_value(3,123,13);
        cvtpl_value(10,104'd2147483647,12);
        cvtpl_value(10,104'd2147483648,13);
        cvtpl_value(10,104'd2147483648,12);
        cvtpl_value(10,104'd2147483649,13);
        cvtpl_value(10,104'd4294967296,12);
        cvtpl_value(31,104'd9999999999999999999999999999999,13);
        cvtpl_value(31,104'd9999999999999999999999999999999,12);
        cvtpl_value(31,0,13);
        cvtpl_value(0,0,12);
        begin : cvtpl_lengths
            integer len,sgn;
            reg [103:0] mag;
            mag=0;
            for(len=0;len<=31;len=len+1) begin
                for(sgn=10;sgn<=15;sgn=sgn+1)
                    cvtpl_value(len,mag,sgn);
                mag=mag*10+(len%9)+1;
            end
        end
        $display("PASS CVTPL 407 results, two invalid lengths and two FPD restarts");
        cmpp_case(0,0,0,32);
        cmpp_case(0,0,0,32,3);
        cmpp_case(0,0,0,3,32);
        cmpp_case(0,0,0,63,63);
        $display("PASS CMPP3/4 invalid lengths fault before register changes");
        begin : compare_lengths
            integer a,b;
            reg [127:0] l,r;
            for(a=0;a<32;a=a+1) begin
                b=31-a;
                l=128'h0c << (8*(a/2));
                r=128'h0d << (8*(b/2));
                cmpp_case(l,r,4,a,b);
                cmpp_case(l,l,4,a,a);
                if(a!=0 && b!=0) begin
                    cmpp_case((128'h1d << (8*(a/2))),128'h1d << (8*(b/2)),4,a,b);
                    cmpp_case(128'h1c << (8*(a/2)),128'h2c << (8*(b/2)),8,a,b);
                end
                if(a>0)
                    cmpp_case(l | (a[0]?128'h10:128'h01),r,0,a,b);
                if(b>0)
                    cmpp_case(l,r | (b[0]?128'h10:128'h01),0,a,b);
            end
            $display("PASS CMPP4 186 equal and mixed-length signed comparisons");
        end
        begin : compare_packed
            integer a,b;
            for(a=-9;a<=9;a=a+1)
                for(b=-9;b<=9;b=b+1)
                    cmpp_case(pack3(a),pack3(b),a<b ? 8 : a==b ? 4 : 0);
            cmpp_case('h0d00,'h0c00,4);
            cmpp_case('h0c00,'h0d00,4);
            cmpp_case('h3b12,'h3d12,4);
            cmpp_case('h3f12,'h3c12,4);
            cmpp_case('h9c09,'h0c10,8);
            cmpp_case('h9d09,'h0d10,0);
            for(a=0;a<=31;a=a+1) begin
                cmpp_case(128'h0c << (8*(a/2)),128'h0d << (8*(a/2)),4,a);
                if(a>0) cmpp_case((128'h0d << (8*(a/2))) | (a[0] ? 128'h10 : 128'h01),
                                   128'h0c << (8*(a/2)),8,a);
                if(a>0) cmpp_case(128'h1c << (8*(a/2)),128'h2c << (8*(a/2)),8,a);
            end
            $display("PASS CMPP3 461 packed comparisons");
        end
        ddiv_cases();
        dmul_cases();

        // 1.0 and its next two representable D values. The least significant
        // fraction bit is bit 48 in VAX word order. A high-half tie must
        // compare the low half unsigned and account for both signs.
        for(integer m=0;m<2;m=m+1) begin
            for(integer c=0;c<2;c=c+1) begin
                acbd_case('h4140,'h4080,'h4080,'h4100,1,m,c,16'hfff6);
                acbd_case('h4080,'h4080,'h4080,'h4100,0,m,c);
                acbd_case('h4100,'hc080,'h4140,'h4100,1,m,c);
                acbd_case('h4140,'hc080,'h4140,'h4100,0,m,c);
                acbd_case(0,'h4080,'hc080,0,1,m,c);
                acbd_case('hc080,'hc080,'h4080,0,1,m,c);
                acbd_case('h4080,0,'h4080,'h4080,1,m,c);
                acbd_case('h4080,'h2500,'h4080,64'h0001_0000_0000_4080,0,m,c);
                acbd_case(64'h0001_0000_0000_4080,'h2500,'h4080,64'h0001_0000_0000_4080,1,m,c);
                acbd_case(64'h0002_0000_0000_4080,'h2500,'h4080,64'h0001_0000_0000_4080,1,m,c);
                acbd_case('hc080,'ha500,'hc080,64'h0001_0000_0000_c080,0,m,c);
                acbd_case(64'h0002_0000_0000_c080,'ha500,'hc080,64'h0001_0000_0000_c080,1,m,c);
                acbd_case(64'h0002_0000_0000_c080,'h2500,64'h0002_0000_0000_c080,64'h0001_0000_0000_c080,0,m,c);
                acbd_case(64'h0002_0000_0000_4080,'ha500,64'h0002_0000_0000_4080,64'h0001_0000_0000_4080,0,m,c);
                acbd_case(64'h0000_8000_0000_4080,0,64'h0000_7fff_0000_4080,64'h0000_7fff_0000_4080,1,m,c);
            end
            acbd_case('h8000,'h4080,'h4080,0,0,m,0,4,1);
            acbd_case('h4080,'h8000,'h4080,0,0,m,0,4,1);
            acbd_case('h4080,'h4080,'h8000,0,0,m,0,4,1);
        end
        $display("PASS ACBD 60 signed and low-fraction comparisons, 6 reserved operand faults");
        dadd_cases();
        for(integer op='h85;op<='hc5;op=op+32)
            for(integer spec='hbc;spec<='hfc;spec=spec+32) begin
                muldiv_deferred(op,spec); muldiv_deferred(op,spec+3);
                muldiv_deferred(op+2,spec); muldiv_deferred(op+2,spec+3);
            end
        $display("PASS MUL3 and DIV3 with deferred AP and PC displacements");
        for(integer dst=0;dst<2;dst=dst+1) begin
            ediv_displaced('hae,dst,64'h1_01234567);
            ediv_displaced('hce,dst,-64'h1_01234567);
            ediv_displaced('hee,dst,123);
            ediv_displaced('haf,dst,-123);
            ediv_displaced('hcf,dst,64'h1_01234567);
            ediv_displaced('hef,dst,-64'h1_01234567);
        end
        $display("PASS EDIV displaced quadword via SP and PC with register and displaced quotient");
        `include "tests/vax_index.svh"
        $display("PASS INDEX result, NZVC, signed bounds, range trap code and writeback");
        movp_case('h3d12,'h3d12,9,1);
        movp_case('h3c12,'h3c12,0,0);
        movp_case('h0c00,'h0c00,5,1);
        movp_case('h0d00,'h0c00,4,0);
        movp_case('h3f12,'h3c12,1,1);
        movp_case('h3b12,'h3d12,8,0);
        acbf_case('h4140,'h4080,'h4080,'h4100,1);
        acbf_case('h4140,'h4080,'h4080,'h4100,1,0,1,0,16'hfff6);
        acbf_case('h4080,'h4080,'h4080,'h4100,0);
        acbf_case('h4100,'h4080,'h4080,'h4100,1);
        acbf_case('h4080,'hc080,'h4140,'h4100,1);
        acbf_case('h4140,'hc080,'h4140,'h4100,0);
        acbf_case('hc140,'hc080,'hc080,'hc100,1);
        acbf_case('hc080,'hc080,'hc080,'hc100,0);
        acbf_case('hc100,'h4080,'hc140,'hc100,1);
        acbf_case('hc140,'h4080,'hc140,'hc100,0);
        acbf_case(0,'h4080,'hc080,0,1);
        acbf_case('hc080,'h4080,'hc080,0,0);
        acbf_case(0,'hc080,'h4080,0,1);
        acbf_case('h4140,'h4080,'h4080,'h4100,1,1,0);
        acbf_case('hc080,'hc080,'hc080,'hc100,0,1,0);
        acbf_case('h4080,0,'h4080,'h4080,1,1,0);
        acbf_case('h4080,'h4080,'h4080,'h4100,0,1,1);
        acbf_case('h4080,'h4080,'hc100,'hc080,1,0,0);
        acbf_case('hc080,'hc080,'h4100,'h4080,1,0,0);
        acbf_case('h8000,'h4080,'h4080,0,0,1,0,1);
        acbf_case('h4080,'h8000,'h4080,0,0,0,1,1);
        acbf_case('h4080,'h4080,'h8000,0,0,1,1,1);
        $display("PASS ACBF signed bounds, equality, carry, zero, memory and reserved operands");
        fadd_cases();
        mulf_cases();
        fdiv_cases();
        probe_range(0,0,0,2,2,0,1,2,0);
        probe_range(0,3,0,4,2,1,1,2,0);
        probe_range(0,0,3,2,4,1,0,1,0);
        probe_range(0,63,1,4,15,0,0,2,0);
        probe_range(1,3,0,4,15,1,0,2,0);
        probe_range(1,1,2,8,8,0,0,2,0);
        probe_range(1,2,0,9,4,1,0,1,0);
        probe_range(0,3,0,4,2,1,1,2,1);
        probe_range(1,3,0,4,15,1,0,2,1);
        probe_range(0,3,0,4,2,1,1,2,2);
        probe_range(1,3,0,4,15,1,0,2,2);
        probe_range(0,3,0,4,2,1,1,2,3);
        probe_range(1,3,0,4,15,1,0,2,3);
        probe_range(0,3,0,4,4,0,0,2,1);
        probe_range(1,3,0,4,4,0,1,2,1);
        $display("PASS PROBER/PROBEW indexed mode, length, address, both endpoints and PSL restore");
        for(j=0;j<4;j=j+1) begin
            floating_source('h50,j); floating_source('h70,j);
            floating_source('h52,j); floating_source('h72,j);
            floating_source('h53,j); floating_source('h73,j);
        end
        $display("PASS FRED/DRED immediate, register deferred, PC-relative and displacement");
        for(j=0;j<4;j=j+1) begin
            floating_register(8'h50+32*j[1]+2*j[0],0);
            floating_register(8'h50+32*j[1]+2*j[0],'hffff007f);
            floating_register(8'h50+32*j[1]+2*j[0],'h12344080);
            floating_register(8'h50+32*j[1]+2*j[0],'h4321c180);
            floating_register(8'h50+32*j[1]+2*j[0],'hffff807f);
        end
        $display("PASS MOVF/D and MNEGF/D registers, signed operands, dirty zero and reserved operand");
        for(integer side=0;side<2;side=side+1) begin
            deferred_cmpd('hbe,side); deferred_cmpd('hde,side);
            deferred_cmpd('hfe,side); deferred_cmpd('hbf,side);
            deferred_cmpd('hdf,side); deferred_cmpd('hff,side);
            deferred_cmpd('h9e,side);
        end
        $display("PASS CMPD deferred SP, PC and stack autoincrement on both operands");
        for(integer op='h68;op<='h6b;op=op+1) begin
            delayed_destination(op,0); delayed_destination(op,1);
        end
        $display("PASS CVTDB/W/L and CVTRDL with stale XB before destination load");
        format_cases();
        compare_cases();
        for(j=0;j<13;j=j+1) for(k=0;k<13;k=k+1) begin
            floating_sources(0,j,k);
            floating_sources(1,j,k);
        end
        $display("PASS CMPF signed magnitudes, fraction ties, dirty zeros and reserved operands");
        for(j=0;j<2;j=j+1) begin
            floating_test(j,0);
            floating_test(j,'hffff007f);
            floating_test(j,'h0080);
            floating_test(j,'hffffc080);
            floating_test(j,'h8000);
            floating_test(j,'h8000,1);
        end
        $display("PASS TSTF and TSTD register, literal, dirty zero and reserved operand");
        integer_cases();
        change_mode(0,0,'h50);
        change_mode(1,0,'h50);
        change_mode(2,0,'h50);
        change_mode(3,0,'h50);
        change_mode(0,1,'h8000);
        change_mode(1,1,'h8000);
        change_mode(2,1,'h8000);
        change_mode(3,1,'h8000);
        change_mode(0,2,'h7fff);
        change_mode(1,2,'h7fff);
        change_mode(2,2,'h7fff);
        change_mode(3,2,'h7fff);
        change_mode(0,3,'hffff);
        change_mode(1,3,'hffff);
        change_mode(1,3,'h7ffe,1);
        change_mode(2,3,'hffff);
        change_mode(3,3,'hffff);
        $display("PASS all 16 CHMx mode combinations, stack probes, signed code and saved PC/PSL");
        indexed_subtract();
        load_context(1,0); load_context(0,0);
        load_context(1,1); load_context(1,2);
        interrupt_return(1); interrupt_return(0);
        save_context(0,0); save_context(0,8); save_context(1,12);
        $display("PASS SVPCTX register image, stack switch, retained KSP and IPL minimum");
        $display("PASS LDPCTX and REI from both stacks, kernel-to-interrupt stack switch");
        fp_memory_cases();
        long_modes('h61,0,0,380,380);
        long_modes('h71,0,0,384,380);
        long_modes('h81,0,0,380,384);
        long_modes('h91,0,0,360,364);
        long_modes('h9f,4,380,0,0);
        long_modes('ha1,1,4,376,376);
        long_modes('hc1,2,4,376,376);
        long_modes('he1,4,4,376,376);
        long_modes('hb1,1,4,356,356);
        long_modes('hd1,2,4,356,356);
        long_modes('hf1,4,4,356,356);
        long_modes('hcf,2,372,0,0);
        long_modes('hef,4,370,0,0);
        long_modes('hdf,2,352,0,0);
        long_modes('hff,4,350,0,0);
        long_modes('h42,1,'h61,372,372);
        $display("PASS 16 longword addressing modes for status, field and arithmetic operations");
        indexed_sources();
        indexed_result('hce,4,32'hedcbfffe); // MNEGL
        indexed_result('h9c,1,12);           // ROTL
        indexed_result('h79,1,12);           // ASHQ
        indexed_result('h7a,4,32'h369c0007); // EMUL
        indexed_result('h3d,2,3);            // ACBW
        patch_cmp(0,'hab,4);
        patch_cmp(0,'hac,9);
        patch_cmp(1,'hffffffab,4);
        patch_cmp(1,'hab,8);
        patch_ashl(0); patch_ashl(1);
        stacked_psl();
        read_psl('hae); read_psl('h51); read_psl('h61); read_psl('h7e);
        $display("PASS software interrupt frame, REI and resumed INCL, MOVPSL register, memory and stack");
        `include "tests/vax_adawi.svh"
        $display("PASS ADAWI register, both word lanes, locked update, NZVC and odd address fault entry");
        for(integer lane_offset=1;lane_offset<=3;lane_offset++) begin
            page_modify(0,0,lane_offset); page_modify(0,1,lane_offset); page_modify(1,0,lane_offset);
        end
        $display("PASS mapped ADDL2 page crossing, TB miss and read-only second page");
        page_write(0,0);
        page_write(1,0);
        page_write(0,1);
        $display("PASS MOVQ page boundary write, denied second page leaves both pages unchanged");
        br5_interrupt('h3fc); br5_interrupt('h150);
        interval_interrupt();
        interrupt_mode(1); interrupt_mode(2); interrupt_mode(3);
        $display("PASS nonkernel software interrupts preserve each process SP and return through REI");
        return_miss(1); return_miss(2); return_miss(3);
        $display("PASS REI executive, supervisor and user SP before target translation miss");
        return_mode(0,2,1); return_mode(0,3,1);
        return_mode(0,1); return_mode(1,2); return_mode(2,3); return_mode(3,3);
        $display("PASS REI kernel, executive, supervisor and user stack selection");
        return_frame('h041c0005,'h310);
        return_frame('h041f0005,'hf6a);
        return_frame('h041c0105,'hf7a);
        indexed_decrement();
        deferred_add();
        $display("PASS interrupt stack REI, illegal IPL and MBZ rejection, indexed MOVAB, deferred ADDL3");
        trace_tests();
        opcode_fault('h03,'h2c); opcode_fault('hfc,'h14);
        opcode_fault('hfe,'h10); opcode_fault('hff,'h10);
        opcode_fault('h57,'h10); opcode_fault('h59,'h10); opcode_fault('h5a,'h10);
        opcode_fault('h5b,'h10); opcode_fault('h77,'h10);
        $display("PASS BPT, XFC, FE/FF and reserved opcode vectors and fault frames");
        for(j=0;j<256;j=j+1) fd_without_wcs(j);
        $display("PASS all FD second bytes enter reserved instruction fault without WCS");
        for(j=0;j<64;j=j+1) begin
            floating_literal('h50,j);
            floating_literal('h70,j);
            floating_literal('h52,j);
            floating_literal('h72,j);
        end
        $display("PASS MOVF/D and MNEGF/D all 64 short literals");
        for(j=0;j<=17;j=j+1) begin
            crc_stream(j,j%4,0);
            crc_stream(j,j%4,32'hffffffff);
        end
        for(j=1;j<=3;j=j+1) crc_stream(8,0,32'h12345678,j);
        $display("PASS CRC restart at stream and both table reads through REI");
        $display("PASS CRC 36 streams including zero length and implicit zero entry");
        for(j=0;j<=9;j=j+1)
            for(k=0;k<4;k=k+1) begin
                edit_digit(j,12,k);
                edit_digit(j,13,k);
            end
        divp_long();
        edit_pattern(0); edit_pattern(1);
        for(k=0;k<4;k=k+1) edit_digit(0,12,k,1);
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
