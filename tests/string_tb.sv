// CHAR.MIC pp.545–600. Run CMPC3/5, MOVC3/5 and LOCC/SKPC through the normal
// instruction fetch and CMI port with delayed memory responses.
module string_tb;
    reg clk=0, reset=1, external_enable=0;
    reg [13:0] external_address;
    wire [13:0] address;
    wire [31:0] pc, memory_address;
    wire [31:0] payload;
    wire [3:0] lanes;
    reg moving=0;
    integer lane;
    wire memory_request, memory_write, parity_error, unsupported, commit;
    reg [31:0] ram[0:127];
    reg [1:0] delay_count=0;
    // During MOVC unpack, PC temporarily holds the packed R0.
    // Permit only speculative reads of its two XB words.
    wire packed_prefetch = cpu.prefetch && cpu.fpd && !memory_write &&
                           memory_address[31:3]==29'h2000;
    wire memory_ready=memory_request && delay_count==2;
    ka750_engine #(.IMAGE("build/init.hex")) cpu(.fp_absent(1'b0),
        .clk(clk), .reset(reset), .advance(1'b1), .external_enable(external_enable),
        .external_address(external_address), .boot_device(2'b11), .panel_action(2'b11),
        .panel_locked(1'b0), .panel_halt(1'b0), .aclo(1'b0), .rx_valid(1'b0), .rx_data(8'b0),
        .br_level(2'd1), .br5_vector(10'b0), .br5_grant(),
        .memscr(32'b0), .tu58_data(32'b0), .caer(4'b0), .memory_ready(memory_ready),
        .memory_nxm(1'b0), .memory_fault(1'b0), .memory_read_data(packed_prefetch ? 32'b0 : ram[memory_address[8:2]]),
        .memory_request(memory_request), .memory_write(memory_write), .memory_address(memory_address),
        .memory_write_data(payload), .memory_lanes(lanes),
        .pc(pc), .address(address), .commit(commit), .parity_error(parity_error), .unsupported(unsupported));
    always @(posedge clk) begin
        if(memory_ready && memory_write)
            for(lane=0;lane<4;lane=lane+1)
                if(lanes[lane]) ram[memory_address[8:2]][8*lane+:8]<=payload[8*lane+:8];
        if(reset || memory_ready) delay_count<=0;
        else if(memory_request) begin
            if((memory_write && !moving) || (memory_address>=512 && !packed_prefetch)) $fatal(1,"unexpected CMI access %h",memory_address);
            delay_count<=delay_count+1'b1;
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task enter(input [13:0] entry);
        begin external_enable=1; external_address=entry; tick(); external_enable=0; #1; end
    endtask
    // CHAR.MIC pp.590–592. The stopping byte remains in the source.
    task scan(input bit span, mem_mask, input integer length, input [7:0] mask, input integer used,
              input integer fault=0);
        reg [31:0] saved[0:3];
        integer i,n,lookups;
        bit injected;
        begin
            lookups=0; injected=0;
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]={24'h686756,span ? 8'h2b : 8'h2a}; // R6,(R7),(R8),R9 or (R9)
            ram[2]=mem_mask ? 'h69 : 'h59;
            ram[16]='hff000000; ram[17]='h00030201;
            ram[127]='h80000000; ram[64]='h01800200;
            ram[32]=mask;
            cpu.scratch[30]='hffff0000|length; cpu.scratch[31]=67;
            cpu.scratch[32]=256; cpu.scratch[33]=mem_mask ? 128 : 'hffffff00|mask;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<500 && address!=='h310;n=n+1) begin
                // CHAR.MIC pp.591,614–615. Enter IE.PACK at the second
                // source byte or its table read. Only the latter has
                // incremented PC, as indicated by FLAG2.
                if(!injected && lookups==1 && ((fault==1 && address=='hb6b) ||
                   (fault==2 && (address=='haed || address=='haee)))) begin
                    injected=1;
                    cpu.scratch[12]='h200;
                    enter('hfc5);
                    for(i=0;i<80 && address!=='hf52;i=i+1) tick();
                    for(i=0;i<4;i=i+1) saved[i]=cpu.scratch[24+i];
                    if(address!=='hf52 || saved[0][31:8]!=={length[15:0]-16'd1,mask} ||
                       saved[0][2]!==(fault==2) ||
                       saved[1]!==68 || saved[2]!==9 || saved[3]!==256)
                        $fatal(1,"scan pack %h R0..3 %h %h %h %h",address,saved[0],saved[1],saved[2],saved[3]);
                    reset=1; tick(); reset=0;
                    // Resume at a relocated opcode. Only R0..R3 carry
                    // the interrupted state and R2 supplies the exit PC.
                    ram[8]=ram[1]; ram[9]=ram[2]; ram[1]=2;
                    ram[96]=32; ram[97]='h08000004;
                    for(i=0;i<36;i=i+1) cpu.scratch[i]=0;
                    for(i=0;i<4;i=i+1) cpu.scratch[24+i]=saved[i];
                    cpu.scratch[38]=384; cpu.status.ast_level=4;
                    enter('h81e); tick(); enter('h817);
                end
                if(commit && (address=='haed || address=='haee)) begin
                    if(cpu.va!==(lookups==0 ? 511 : 256+lookups))
                        $fatal(1,"scan table lookup %d at %h",lookups,cpu.va);
                    lookups=lookups+1;
                end
                if($test$plusargs("scan") && commit)
                    $display("%h pc %h w %h d %h va %h r %h %h %h %h",address,pc,cpu.wbus,cpu.d,cpu.va,cpu.scratch[24],cpu.scratch[25],cpu.scratch[26],cpu.scratch[27]);
                if(parity_error!==0 || unsupported===1 || !cpu.present) $fatal(1,"SCANC/SPANC at %h",address);
                tick();
            end
            if(injected!==(fault!=0)) $fatal(1,"missed scan fault %d",fault);
            if(lookups!=(used==length ? length : used+1)) $fatal(1,"scan table read count %d",lookups);
            if(address!=='h310 || pc!==11 || cpu.fpd!==0 || cpu.nzvc!==(used==length ? 4 : 0) ||
               cpu.scratch[24]!==length-used || cpu.scratch[25]!==67+used ||
               cpu.scratch[26]!==0 || cpu.scratch[27]!==256)
                $fatal(1,"scan span=%b mask=%h PC %h NZVC %h R0..3 %h %h %h %h",span,mask,pc,cpu.nzvc,cpu.scratch[24],cpu.scratch[25],cpu.scratch[26],cpu.scratch[27]);
        end
    endtask
    // CHAR.MIC p.596. Compare the architecturally visible register
    // results to the first match in the two byte strings.
    task match_strings(input string pattern, text, input integer offset, fault=0);
        reg [31:0] saved[0:3];
        integer i,j,n,found,used,obj,src,compared;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]='h58675639; ram[2]='h69; // MATCHC R6,(R7),R8,(R9)
            obj=64+offset; src=259-offset;
            for(i=0;i<pattern.len();i=i+1) ram[(obj+i)>>2][8*((obj+i)%4)+:8]=pattern[i];
            for(i=0;i<text.len();i=i+1) ram[(src+i)>>2][8*((src+i)%4)+:8]=text[i];
            found=-1;
            for(i=0;i+pattern.len()<=text.len() && found<0;i=i+1) begin
                for(j=0;j<pattern.len() && pattern[j]==text[i+j];j=j+1) begin end
                if(j==pattern.len()) found=i;
            end
            used=found<0 ? text.len() : found+pattern.len();
            cpu.scratch[30]='hffff0000|pattern.len(); cpu.scratch[31]=obj;
            cpu.scratch[32]='hffff0000|text.len(); cpu.scratch[33]=src;
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            if(fault!=0) begin
                // CHAR.MIC pp.609–613,616–620. Fault reading the first pattern
                // byte, scanning the source, or comparing the matched prefix.
                for(n=0;n<200 && !(fault==1 ? address=='hb9f :
                    fault==2 ? address=='hb74 && pc==src+4 :
                    fault==3 ? (address=='ha7b || address=='ha71) && pc==src+4 : address=='ha7a && pc==src+6);n=n+1) tick();
                if(n==200) $fatal(1,"missing MATCHC fault %d",fault);
                cpu.scratch[12]='h200;
                enter(fault>2 ? address+14'd4 : fault==1 ? 'hfc7 : 'hfc6);
                for(n=0;n<80 && address!=='hf52;n=n+1) tick();
                for(i=0;i<4;i=i+1) saved[i]=cpu.scratch[24+i];
                // Compare phase saves the two residual counts in R0,
                // the pattern length in R2<23:8> and both live pointers.
                compared = fault==4 ? 1 : 0;
                if(address!=='hf52 || (fault>2 ?
                   (saved[2]!==('h83000008 | (pattern.len()<<8)) ||
                    saved[0]!==(((text.len()-4)<<16) | (pattern.len()-compared)) ||
                    saved[1]!==src+4+compared || saved[3]!==obj+compared) :
                   (saved[2]!==((fault==1 ? 'h03000000 : 'h43000000) | pattern.len()) ||
                    saved[0]!==(fault==1 ? text.len() : ((pattern[0]<<16) | (text.len()-4))) ||
                    saved[1]!==src+(fault==1 ? 0 : 4) || saved[3]!==obj)))
                    $fatal(1,"MATCHC pack %h R0..3 %h %h %h %h",address,saved[0],saved[1],saved[2],saved[3]);
                reset=1; tick(); reset=0;
                ram[8]=ram[1]; ram[9]=ram[2]; ram[10]=0; ram[1]=2;
                ram[96]=32; ram[97]='h08000004;
                for(i=0;i<36;i=i+1) cpu.scratch[i]=0;
                for(i=0;i<4;i=i+1) cpu.scratch[24+i]=saved[i];
                cpu.scratch[38]=384; cpu.status.ast_level=4;
                enter('h81e); tick(); enter('h817);
            end
            for(n=0;n<4000 && address!=='h310;n=n+1) begin
                if($test$plusargs("match") && commit)
                    $display("%h pc %h w %h q %h d %h va %h r %h %h %h %h",address,pc,cpu.wbus,cpu.q,cpu.d,cpu.va,cpu.scratch[24],cpu.scratch[25],cpu.scratch[26],cpu.scratch[27]);
                if(parity_error!==0 || unsupported===1 || !cpu.present) $fatal(1,"MATCHC at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(fault==0 ? 11 : 39) || cpu.fpd!==0 || cpu.nzvc!==(found<0 ? 0 : 4) ||
               cpu.scratch[24]!==(found<0 ? pattern.len() : 0) ||
               cpu.scratch[25]!==obj+(found<0 ? 0 : pattern.len()) ||
               cpu.scratch[26]!==text.len()-used || cpu.scratch[27]!==src+used)
                $fatal(1,"MATCHC %s / %s at %h PC %h NZVC %h R0..3 %h %h %h %h",pattern,text,address,pc,cpu.nzvc,cpu.scratch[24],cpu.scratch[25],cpu.scratch[26],cpu.scratch[27]);
        end
    endtask
    task check(input integer len,offset,matched,input [7:0] lhs,rhs, input bit five, input integer extra, fault=0, indexed_operand=0);
        reg [31:0] saved[0:3];
        integer consumed;
        reg [13:0] site;
        integer n,i,src,dst;
        reg [3:0] flags;
        reg saw_fpd;
        begin
            reset=1; tick(); reset=0; saw_fpd=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000; ram[1]='h68675629; // CMPC3 R6,(R7),(R8)
            if(five) begin
                // CMPC5 R6,(R7),R9,R10,(R8)
                ram[1]='h5967562d; ram[2]='h685a;
                cpu.scratch[33]=32; cpu.scratch[34]=len+extra;
                if(indexed_operand==1) begin
                    // CMPC5 R6,(R7),(R11)[R1],R10,(R8). R1 must be
                    // read as an index before it becomes a result register.
                    ram[1]='h4167562d; ram[2]='h685a6b;
                    cpu.scratch[25]=3; cpu.scratch[35]=32;
                    ram[8]='h20556677;
                end else if(indexed_operand==2) begin
                    // CMPC5 R6,(R7),R9,(R11)[R1],(R8). The index
                    // scales by two for the second length word.
                    ram[2]='h686b41;
                    cpu.scratch[25]=1; cpu.scratch[35]=32;
                    ram[8]={16'(len+extra),16'hffff};
                end
            end
            src=65; dst=256+offset;
            for(i=0;i<=len+((extra>0)?extra:0);i=i+1) begin
                ram[(src+i)>>2][8*((src+i)%4)+:8]=i==matched ? lhs : i>=len+extra ? 32 : 8'h41+i;
                ram[(dst+i)>>2][8*((dst+i)%4)+:8]=i==matched ? rhs : i>=len ? 32 : 8'h41+i;
            end
            cpu.scratch[30]=len; cpu.scratch[31]=src; cpu.scratch[32]=dst;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            if(fault!=0) begin
                // CHAR.MIC pp.579–583. Inject the bus exception entry
                // before or after the XB fetch, following one comparison.
                consumed=five ? 1 : fault[0] ? 4 : 1;
                site=fault>2 ? (fault[0] ? 'ha81 : 'ha71) :
                               (fault[0] ? 'ha80 : 'ha7a);
                for(n=0;n<300 && !((address==site || (fault==4 && (address=='ha72 || address=='ha7b))) &&
                    pc==src+consumed+(fault>2 ? 0 : fault[0] ? 4 : 1));n=n+1) tick();
                if(n==300) $fatal(1,"CMPC missed fault site %h",site);
                cpu.scratch[12]='h200;
                enter(address+14'd4);
                for(n=0;n<80 && address!=='hf52;n=n+1) tick();
                for(i=0;i<4;i=i+1) saved[i]=cpu.scratch[24+i];
                if(address!=='hf52 || saved[0]!==len-consumed || saved[1]!==src+consumed ||
                   saved[2]!==(five ? 32'h04200102 : 32'h02000100) || saved[3]!==dst+consumed)
                    $fatal(1,"CMPC pack %h R0..3 %h %h %h %h",address,saved[0],saved[1],saved[2],saved[3]);
                // Restore only the four architectural registers. REI
                // resumes at a relocated copy with the FPD bit set.
                reset=1; tick(); reset=0;
                ram[8]=ram[1]; ram[9]=ram[2]; ram[10]=0; ram[1]=2;
                ram[96]=32; ram[97]='h08000004;
                for(i=0;i<36;i=i+1) cpu.scratch[i]=0;
                for(i=0;i<4;i=i+1) cpu.scratch[24+i]=saved[i];
                cpu.scratch[38]=384; cpu.status.ast_level=4;
                enter('h81e); tick(); enter('h817);
            end
            for(n=0;n<2500 && address!=='h310;n=n+1) begin
                if(cpu.fpd) saw_fpd=1;
                if(parity_error!==0 || unsupported===1 || !cpu.present)
                    $fatal(1,"CMPC at %h PC %h",address,pc);
                tick();
            end
            flags=matched==(extra>0 ? len+extra : len) ? 4'h4 : {$signed(lhs)<$signed(rhs),2'b00,lhs<rhs};
            if(!saw_fpd || address!=='h310 || pc!==((five ? 12 : 10)+(indexed_operand!=0)+(fault!=0 ? 28 : 0)) || cpu.nzvc!==flags || cpu.fpd!==0 ||
               cpu.scratch[24]!==(len>matched ? len-matched : 0) || cpu.scratch[26]!==(len+extra>matched ? len+extra-matched : 0) ||
               cpu.scratch[25]!==src+(matched>len ? len : matched) || cpu.scratch[27]!==dst+(matched>len+extra ? len+extra : matched))
                $fatal(1,"len %d offset %d matched %d uPC %h PC %h NZVC %h want %h R0..3 %h %h %h %h",
                       len,offset,matched,address,pc,cpu.nzvc,flags,cpu.scratch[24],cpu.scratch[25],cpu.scratch[26],cpu.scratch[27]);
        end
    endtask
    task restart_translate(input [7:0] op);
        integer n,i;
        begin
            reset=1; tick(); reset=0; moving=1;
            for(i=0;i<128;i=i+1) ram[i]='ha5a5a5a5;
            ram[0]='h44440000; ram[1]=2;
            ram[8]={16'h0066,8'h03,op}; ram[9]='h00680367; ram[10]=0;
            ram[96]=32; ram[97]='h08000004;
            ram[16]='h00030201; ram[60]='h43424100;
            // CHAR.MIC pp.602–605. The translation table read
            // faulted. R0 now holds the table lookup address.
            for(i=0;i<36;i=i+1) cpu.scratch[i]=0;
            cpu.scratch[24]=241; cpu.scratch[25]=64;
            cpu.scratch[26]='h05000000; cpu.scratch[27]=128;
            cpu.scratch[28]='h00030403; cpu.scratch[29]=240;
            cpu.scratch[38]=384; cpu.status.ast_level=4;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<400 && address!=='h310;n=n+1) begin
                if(!cpu.present || unsupported || parity_error) $fatal(1,"translation restart %h",address);
                tick();
            end
            if(address!=='h310 || pc!==41 || cpu.fpd || cpu.nzvc!==4 ||
               cpu.scratch[24]!==0 || cpu.scratch[25]!==67 || cpu.scratch[26]!==0 ||
               cpu.scratch[27]!==240 || cpu.scratch[28]!==0 || cpu.scratch[29]!==131 ||
               ram[32]!=='ha5434241 || ram[60]!=='h43424100)
                $fatal(1,"translation %h PC %h CC %h dst %h R0..5 %h %h %h %h %h %h",op,pc,cpu.nzvc,ram[32],cpu.scratch[24],cpu.scratch[25],cpu.scratch[26],cpu.scratch[27],cpu.scratch[28],cpu.scratch[29]);
            moving=0;
        end
    endtask
    // EVKAB 134.38, CHAR.MIC pp.603–605. Packed backward byte
    // move with VA one byte beyond R3. Resume through a fresh REI.
    task backward_restart;
        integer n,i;
        begin
            reset=1; tick(); reset=0; moving=1;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000; ram[1]=2;
            ram[8]='h66655428;
            ram[96]=32; ram[97]='h08000004;
            ram[31]='h425a5a5a; ram[32]='h5a5a4443;
            for(i=0;i<38;i=i+1) cpu.scratch[i]=0;
            cpu.scratch[24]='h10001; cpu.scratch[25]=129;
            cpu.scratch[26]='h02000002; cpu.scratch[27]=128;
            cpu.scratch[28]='h20200; cpu.scratch[38]=384;
            cpu.status.ast_level=4;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<300 && address!=='h310;n=n+1) begin
                if(!cpu.present || unsupported || parity_error) $fatal(1,"MOVC3 restart at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==38 || cpu.fpd || cpu.nzvc!==4 ||
               cpu.scratch[25]!==129 || cpu.scratch[27]!==130 ||
               ram[31]!=='h425a5a5a || ram[32]!=='h5a5a4342)
                $fatal(1,"MOVC3 backward PC %h NZVC %h R1 %h R3 %h bytes %h %h",
                       pc,cpu.nzvc,cpu.scratch[25],cpu.scratch[27],ram[31],ram[32]);
            moving=0;
        end
    endtask
    task restart_move(input bit source_fault, byte_loop, three);
        integer n,i;
        reg [31:0] packed_regs[0:5];
        begin
            reset=1; tick(); reset=0; moving=1;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000; ram[1]=three ? 'h68675628 : 'h5967562c; ram[2]=three ? 0 : 'h685a;
            ram[16]='h01020304; ram[17]='h11223344; ram[18]='h55667788;
            cpu.scratch[30]=12; cpu.scratch[31]=64; cpu.scratch[32]=byte_loop ? 257 : 256;
            cpu.scratch[33]='ha5; cpu.scratch[34]=16;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<200 && !(address==(byte_loop ? (source_fault ? 'ha51 : 'ha5b) :
                                     (source_fault ? 'ha58 : 'ha78)) && cpu.va==(byte_loop ? 258 : 260));n=n+1) tick();
            if(n==200 || ram[64]!==(byte_loop ? 'h400 : ram[16]) || ram[65]!==0 || !cpu.fpd)
                $fatal(1,"MOVC pre-fault %h VA %h",address,cpu.va);
            // Inject the pack return before the second fetch or store.
            // The disk regression also exercises the MMU and vector.
            cpu.scratch[12]='h200;
            enter(byte_loop ? (source_fault ? 'ha55 : 'ha5f) : (source_fault ? 'ha5c : 'ha7c));
            for(n=0;n<70 && address!=='hf52;n=n+1) begin
                if(!cpu.present || unsupported || parity_error) $fatal(1,"pack at %h",address);
                tick();
            end
            for(i=0;i<6;i=i+1) packed_regs[i]=cpu.scratch[24+i];
            if(address!=='hf52 || packed_regs[0]!==(byte_loop ? 65 : 68) || (three ? packed_regs[2][31:24]!==2 : packed_regs[2]!=='h04a5fffc) ||
               packed_regs[3]!==(byte_loop ? 258 : 260) || packed_regs[4][31:16]!==(byte_loop ? 11 : 8) || ram[65]!==0)
                $fatal(1,"pack PC %h R0 %h R2 %h R3 %h R4 %h",pc,packed_regs[0],packed_regs[2],packed_regs[3],packed_regs[4]);
            // Restart in a fresh CPU with only saved registers and REI.
            // Change the source of the first transfer to detect a replay.
            reset=1; tick(); reset=0;
            ram[8]=ram[1]; ram[9]=ram[2]; ram[1]=2;
            ram[96]=32; ram[97]=three ? 'h08000004 : 'h08000009; ram[16]=byte_loop ? 'h010203ef : 'hdeadbeef;
            for(i=0;i<24;i=i+1) cpu.scratch[i]=0;
            for(i=0;i<6;i=i+1) cpu.scratch[24+i]=packed_regs[i];
            for(i=6;i<12;i=i+1) cpu.scratch[24+i]=0;
            cpu.scratch[38]=384; cpu.status.ast_level=4;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<300 && address!=='h310;n=n+1) begin
                if(!cpu.present || unsupported || parity_error) $fatal(1,"resume at %h",address);
                tick();
            end
            if(address!=='h310 || pc!==(three ? 38 : 40) || cpu.fpd || cpu.scratch[25]!==76 ||
               cpu.scratch[27]!==((byte_loop ? 273 : 272) - (three ? 4 : 0)) || cpu.nzvc!==(three ? 4 : 9) ||
               (byte_loop ? {ram[68][7:0],ram[67],ram[66],ram[65],ram[64]} :
                            {ram[67],ram[66],ram[65],ram[64],8'b0}) !==
               {(three ? 32'b0 : 32'ha5a5a5a5),ram[18],ram[17],32'h01020304,8'b0})
                $fatal(1,"MOVC resume PC %h R1 %h R3 %h CC %h fill %h",pc,cpu.scratch[25],cpu.scratch[27],cpu.nzvc,ram[67]);
            moving=0;
            $display("PASS MOVC%0d resumes through REI without replay, source fault %b byte loop %b",three ? 3 : 5,source_fault,byte_loop);
        end
    endtask
    task move_fill(input integer src_len,dst_len,src,dst);
        integer n,i,copied;
        reg [7:0] expected;
        reg [3:0] flags;
        begin
            reset=1; tick(); reset=0; moving=1;
            for(i=0;i<512;i=i+1) ram[i>>2][8*(i%4)+:8]=i*37+13;
            // MOVC5 R6,(R7),R9,R10,(R8)
            ram[0]='h44440000; ram[1]='h5967562c; ram[2]='h0000685a; ram[3]=0;
            // PC autoincrement points at the byte embedded at address 7.
            if(src==7) begin
                ram[1]='h108f562c; ram[2]='h00685a59;
            end
            cpu.scratch[30]='hffff0000|src_len; cpu.scratch[31]=src; cpu.scratch[32]=dst;
            cpu.scratch[33]='h123456a5; cpu.scratch[34]='hffff0000|dst_len;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            for(n=0;n<2500 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1 || cpu.present!==1)
                    $fatal(1,"MOVC5 at %h PC %h",address,pc);
                tick();
            end
            moving=0;
            copied=src_len<dst_len ? src_len : dst_len;
            flags=src_len<dst_len ? 9 : src_len==dst_len ? 4 : 0;
            if(address!=='h310 || pc!==(src==7 ? 13 : 12) || cpu.nzvc!==flags || cpu.fpd!==0 ||
               cpu.scratch[24]!==src_len-copied || cpu.scratch[25]!==src+copied ||
               cpu.scratch[26]!==0 || cpu.scratch[27]!==dst+dst_len ||
               cpu.scratch[28]!==0 || cpu.scratch[29]!==0)
                $fatal(1,"MOVC5 %d to %d uPC %h PC %h cc %h R0..3 %h %h %h %h",
                       src_len,dst_len,address,pc,cpu.nzvc,cpu.scratch[24],cpu.scratch[25],cpu.scratch[26],cpu.scratch[27]);
            for(i=16;i<512;i=i+1) begin
                expected=i*37+13;
                if(i>=dst && i<dst+dst_len)
                    expected=i<dst+copied ? (src+i-dst)*37+13 : 8'ha5;
                if(ram[i>>2][8*(i%4)+:8]!==expected)
                    $fatal(1,"MOVC5 %d to %d byte %d got %h want %h",src_len,dst_len,i,ram[i>>2][8*(i%4)+:8],expected);
            end
        end
    endtask
    task move_chars(input integer len,src,dst, input bit indexed);
        integer n,i;
        reg [7:0] expected;
        begin
            reset=1; tick(); reset=0; moving=1;
            for(i=0;i<512;i=i+1) ram[i>>2][8*(i%4)+:8]=i*37+13;
            ram[0]='h44440000; ram[1]='h68675628; // MOVC3 R6,(R7),(R8)
            ram[2]=0; ram[3]=0;
            cpu.scratch[30]=len; cpu.scratch[31]=src; cpu.scratch[32]=dst;
            if(indexed) begin
                // MOVC3 R6,(R7),(R11)[R8]
                ram[1][31:24]='h48; ram[2]='h6b;
                cpu.scratch[32]=7; cpu.scratch[35]=dst-7;
            end
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            for(n=0;n<2000 && address!=='h310;n=n+1) begin
                if($test$plusargs("trace") && commit)
                    $display("%h pc %h va %h r0 %h r3 %h wb %h",address,pc,cpu.va,cpu.scratch[24],cpu.scratch[27],cpu.wbus);
                if(parity_error!==0 || unsupported===1 || !cpu.present)
                    $fatal(1,"MOVC3 at %h PC %h len %d src %d dst %d",address,pc,len,src,dst);
                tick();
            end
            moving=0;
            if(address!=='h310 || pc!==10+indexed || cpu.nzvc!==4 || cpu.fpd!==0 ||
               cpu.scratch[24]!==0 || cpu.scratch[25]!==src+len ||
               cpu.scratch[26]!==0 || cpu.scratch[27]!==dst+len ||
               cpu.scratch[28]!==0 || cpu.scratch[29]!==0)
                $fatal(1,"MOVC3 len %d uPC %h PC %h cc %h R0..3 %h %h %h %h",
                       len,address,pc,cpu.nzvc,cpu.scratch[24],cpu.scratch[25],cpu.scratch[26],cpu.scratch[27]);
            for(i=16;i<512;i=i+1) begin
                expected=((i>=dst && i<dst+len) ? src+i-dst : i)*37+13;
                if(ram[i>>2][8*(i%4)+:8]!==expected)
                    $fatal(1,"MOVC3 len %d src %d dst %d byte %d got %h want %h",len,src,dst,i,ram[i>>2][8*(i%4)+:8],expected);
            end
        end
    endtask
    task restart_locate(input bit skip);
        integer n,i;
        reg [31:0] saved0,saved1;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000; ram[1]=skip ? 'h6756553b : 'h6756553a;
            ram[16]=skip ? 'h80808080 : 'hffffffff;
            ram[17]=skip ? 'h8080ff80 : 'hffff80ff;
            cpu.scratch[29]='h80; cpu.scratch[30]=8; cpu.scratch[31]=64;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<100 && !(pc==68 && cpu.scratch[24]==4 && cpu.fpd);n=n+1) tick();
            if(n==100) $fatal(1,"no scan at %h PC %h",address,pc);
            // IANDE.MIC p.959 returns to the pack routine after
            // four bytes. R0 holds delta PC, character and length.
            cpu.scratch[12]='h200;
            enter('hfc6);
            for(n=0;n<70 && address!=='hf52;n=n+1) begin
                if(!cpu.present || unsupported || parity_error) $fatal(1,"locate pack %h",address);
                tick();
            end
            saved0=cpu.scratch[24]; saved1=cpu.scratch[25];
            if(address!=='hf52 || saved0!=='h02800004 || saved1!==68)
                $fatal(1,"locate pack %h R0 %h R1 %h",address,saved0,saved1);
            reset=1; tick(); reset=0;
            ram[8]=ram[1]; ram[1]=2;
            ram[96]=32; ram[97]='h08000004;
            // A replay of the scanned prefix would now stop early.
            ram[16]=~ram[16];
            for(i=0;i<36;i=i+1) cpu.scratch[i]=0;
            cpu.scratch[24]=saved0; cpu.scratch[25]=saved1;
            cpu.scratch[38]=384; cpu.status.ast_level=4;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<300 && address!=='h310;n=n+1) begin
                if(!cpu.present || unsupported || parity_error) $fatal(1,"locate resume %h",address);
                tick();
            end
            if(address!=='h310 || pc!==38 || cpu.fpd || cpu.nzvc!==0 ||
               cpu.scratch[24]!==3 || cpu.scratch[25]!==69)
                $fatal(1,"locate resume %h PC %h CC %h R0 %h R1 %h",address,pc,cpu.nzvc,cpu.scratch[24],cpu.scratch[25]);
        end
    endtask
    task locate(input bit skip, input integer len,offset,matched, input integer indexed=0);
        integer n,i,src;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]=skip ? 'h6756553b : 'h6756553a; // SKPC/LOCC R5,R6,(R7)
            src=64+offset;
            for(i=0;i<=len;i=i+1)
                ram[(src+i)>>2][8*((src+i)%4)+:8]=((i==matched) ^ skip) ? 8'h80 : 8'hff;
            cpu.scratch[29]='hdeadbe80; cpu.scratch[30]='hbbbb0000 | len; cpu.scratch[31]=src;
            cpu.scratch[26]='h55aa;
            if(indexed==1) begin
                // LOCC/SKPC (R2)[R0],R1,(R7). Both R0 and R1 must
                // be sampled before the search writes its results.
                ram[1]=skip ? 'h5162403b : 'h5162403a;
                ram[2]='h67;
                ram[32]='h11802233;
                cpu.scratch[24]=3;
                cpu.scratch[25]=len;
                cpu.scratch[26]=127;
            end else if(indexed==2) begin
                // Length is a word at (R2)[R0], scaled by two.
                ram[1]=skip ? 'h6240553b : 'h6240553a;
                ram[2]='h67;
                ram[33]='hfeed0000 | len;
                cpu.scratch[24]=2;
                cpu.scratch[26]=128;
            end else if(indexed==3) begin
                // String address (R7)[R1] uses an unscaled byte index.
                ram[1]=skip ? 'h4156553b : 'h4156553a;
                ram[2]='h67;
                cpu.scratch[25]=5;
                cpu.scratch[31]=src-5;
            end
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=15;
            for(n=0;n<2500 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1 || !cpu.present)
                    $fatal(1,"LOCC/SKPC at %h PC %h",address,pc);
                tick();
            end
            if(address!=='h310 || pc!==10+(indexed!=0) || cpu.nzvc!==(matched==len ? 4 : 0) || cpu.fpd!==0 ||
               cpu.scratch[24]!==(len>matched ? len-matched : 0) || cpu.scratch[25]!==src+(matched>len ? len : matched) || cpu.scratch[26]!==(indexed==1 ? 127 : indexed==2 ? 128 : 'h55aa))
                $fatal(1,"LOCC/SKPC len %d offset %d matched %d PC %h NZVC %h R0 %h R1 %h",
                       len,offset,matched,pc,cpu.nzvc,cpu.scratch[24],cpu.scratch[25]);
        end
    endtask
    integer i;
    // OS.WRT2 pp.1099,1113. MOVB R0,@(SP)+[R1] reads a
    // longword pointer before applying the byte-scaled index.
    // ROTL #24,R0,@(SP)+[R1] uses OS.WRT1 and a longword index.
    task indexed_store(input rotate);
        integer n;
        begin
            reset=1; tick(); reset=0; moving=1;
            ram[0]='h44440000; ram[1]='h9e415090; ram[2]=0; ram[3]=0;
            if(rotate) begin ram[1]='h4150189c; ram[2]='h9e; end
            ram[34]='hdeadbeef; ram[64]=128; ram[32]='h11223344;
            cpu.scratch[24]='h12345680; cpu.scratch[25]=2;
            cpu.scratch[38]=256;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<150 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported!==0 || cpu.present!==1)
                    $fatal(1,"indexed store at %h",address);
                tick();
            end
            moving=0;
            if(address!=='h310 || pc!==(rotate ? 11 : 10) || cpu.scratch[38]!==260 ||
               ram[64]!==128 || ram[32]!==(rotate ? 'h11223344 : 'h11803344) ||
               ram[34]!==(rotate ? 'h80123456 : 'hdeadbeef) || cpu.scratch[25]!==2)
                $fatal(1,"indexed store PC %h SP %h result %h",pc,cpu.scratch[38],ram[32]);
        end
    endtask
    task movtc(input integer src,dst,src_len,dst_len);
        integer n,i,copied;
        reg [7:0] expected;
        reg [3:0] flags;
        begin
            reset=1; tick(); reset=0; moving=1;
            for(i=0;i<128;i=i+1) ram[i]='ha5a5a5a5;
            ram[0]='h44440000; ram[1]={16'h1266,src_len[7:0],8'h2e};
            ram[2]={16'h0068,dst_len[7:0],8'h67}; ram[3]=0;
            cpu.scratch[30]=src; cpu.scratch[31]=240; cpu.scratch[32]=dst;
            for(i=0;i<src_len;i=i+1) begin
                ram[(src+i)>>2][8*((src+i)%4)+:8]=255-i;
                // A translated fill byte must not stop MOVTC.
                ram[(495-i)>>2][8*((495-i)%4)+:8]=i==2 ? 18 : 128+i;
            end
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<1800 && address!=='h310;n=n+1) begin
                if($test$plusargs("tc") && commit)
                    $display("%h PC %h W %h VA %h R0..3 %h %h %h %h",address,pc,cpu.wbus,cpu.va,cpu.scratch[24],cpu.scratch[25],cpu.scratch[26],cpu.scratch[27]);
                if(parity_error!==0 || unsupported!==0 || cpu.present!==1)
                    $fatal(1,"MOVTC at %h PC %h",address,pc);
                tick();
            end
            moving=0;
            copied=src_len<dst_len ? src_len : dst_len;
            flags=src_len<dst_len ? 9 : src_len==dst_len ? 4 : 0;
            if(address!=='h310 || pc!==13 || cpu.nzvc!==flags || cpu.fpd!==0 ||
               cpu.scratch[24]!==src_len-copied || cpu.scratch[25]!==src+copied ||
               cpu.scratch[26]!==0 || cpu.scratch[27]!==240 ||
               cpu.scratch[28]!==0 || cpu.scratch[29]!==dst+dst_len)
                $fatal(1,"MOVTC %d/%d PC %h CC %h R0..5 %h %h %h %h %h %h",
                       src_len,dst_len,pc,cpu.nzvc,cpu.scratch[24],cpu.scratch[25],
                       cpu.scratch[26],cpu.scratch[27],cpu.scratch[28],cpu.scratch[29]);
            for(i=32;i<224;i=i+1) begin
                expected=i>=src && i<src+src_len ? 255-(i-src) : 165;
                if(i>=dst && i<dst+dst_len)
                    expected=i-dst>=copied || i-dst==2 ? 18 : 128+i-dst;
                if(ram[i>>2][8*(i%4)+:8]!==expected)
                    $fatal(1,"MOVTC byte %d got %h want %h",i,ram[i>>2][8*(i%4)+:8],expected);
            end
        end
    endtask
    task translate(input integer src_len,dst_len,stop);
        integer n,i,copied;
        reg [3:0] flags;
        reg [7:0] expected;
        begin
            reset=1; tick(); reset=0; moving=1;
            for(i=0;i<128;i=i+1) ram[i]='ha5a5a5a5;
            // MOVTUC #length,(R6),#18,(R7),#capacity,(R8)
            ram[0]='h44440000; ram[1]={16'h1266,src_len[7:0],8'h2f};
            ram[2]={16'h0068,dst_len[7:0],8'h67}; ram[3]=0;
            cpu.scratch[30]=65; cpu.scratch[31]=240; cpu.scratch[32]=129;
            for(i=0;i<16;i=i+1) begin
                ram[(65+i)>>2][8*((65+i)%4)+:8]=255-i;
                ram[(495-i)>>2][8*((495-i)%4)+:8]=i==stop ? 18 : 128+i;
            end
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<1500 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported!==0 || cpu.present!==1)
                    $fatal(1,"MOVTUC at %h PC %h",address,pc);
                tick();
            end
            moving=0;
            copied=src_len<dst_len ? src_len : dst_len;
            flags=src_len<dst_len ? 9 : src_len==dst_len ? 4 : 0;
            if(stop<copied) begin flags[1]=1; copied=stop; end
            if(address!=='h310 || pc!==13 || cpu.nzvc!==flags || cpu.fpd!==0 ||
               cpu.scratch[24]!==src_len-copied || cpu.scratch[25]!==65+copied ||
               cpu.scratch[26]!==0 || cpu.scratch[27]!==240 ||
               cpu.scratch[28]!==dst_len-copied || cpu.scratch[29]!==129+copied)
                $fatal(1,"MOVTUC %d/%d escape %d PC %h CC %h R0..5 %h %h %h %h %h %h",
                       src_len,dst_len,stop,pc,cpu.nzvc,cpu.scratch[24],cpu.scratch[25],
                       cpu.scratch[26],cpu.scratch[27],cpu.scratch[28],cpu.scratch[29]);
            for(i=128;i<147;i=i+1) begin
                expected=i>=129 && i<129+copied ? 128+i-129 : 8'ha5;
                if(ram[i>>2][8*(i%4)+:8]!==expected) $fatal(1,"MOVTUC byte %d",i);
            end
        end
    endtask
    // CHAR.MIC 547, OS.ADD 1105-1106. CMPC5 R2,(R3),#0,#1,#0.
    // Place the last specifier at a longword boundary, as at C7B7C.
    task inline_compare(input bit mismatch);
        integer n;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]='h2d010101;
            ram[2]='h01006352; ram[3]='h0000008f; ram[4]=0;
            ram[16]=mismatch;
            cpu.scratch[26]=1; cpu.scratch[27]=64;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<500 && address!=='h310;n=n+1) begin
                if(parity_error || unsupported || !cpu.present)
                    $fatal(1,"inline CMPC5 at %h PC %h",address,pc);
                tick();
            end
            if(address!=='h310 || pc!==16 || cpu.nzvc!==(mismatch ? 0 : 4) ||
               cpu.scratch[24]!=={31'b0,mismatch} || cpu.scratch[26]!=={31'b0,mismatch} ||
               cpu.scratch[25]!==(mismatch ? 64 : 65) || cpu.scratch[27]!==(mismatch ? 13 : 14))
                $fatal(1,"CMPC5 PC %h NZVC %h R0-3 %h %h %h %h",pc,cpu.nzvc,cpu.scratch[24],cpu.scratch[25],cpu.scratch[26],cpu.scratch[27]);
        end
    endtask
    initial begin
        inline_compare(0); inline_compare(1);
        $display("PASS CMPC5 inline second string, equal and mismatch");
        check(12,0,10,1,3,0,0,1);
        check(12,0,12,0,0,0,0,3);
        for(i=0;i<4;i=i+1) begin
            check(3,i,2,1,3,0,0,2);
            check(3,i,3,0,0,0,0,4);
        end
        $display("PASS CMPC3 byte and longword exceptions on both strings and FPD resume");
        // CMPC5 resumes a longword read after one byte aligns the second string.
        check(6,3,6,0,0,1,0,1);
        check(6,3,4,1,3,1,0,1);
        $display("PASS CMPC5 FPD restart after one byte, equality and mismatch");
        check(4,0,8,0,0,1,4,0,1);
        check(8,1,8,0,0,1,-4,0,1);
        check(4,0,8,0,0,1,4,0,2);
        check(8,1,8,0,0,1,-4,0,2);
        $display("PASS CMPC5 indexed fill and length with either string shorter");
        indexed_store(0); indexed_store(1);
        $display("PASS MOVB and ROTL with indexed autoincrement deferred stack pointer");
        movtc(129,65,15,15);
        movtc(65,129,15,15);
        movtc(65,65,15,15);
        movtc(65,69,15,11);
        movtc(69,65,11,15);
        movtc(65,69,11,15);
        movtc(65,129,0,15);
        movtc(129,65,15,0);
        movtc(65,129,0,0);
        $display("PASS MOVTC translation, fill, overlap, truncation, empty strings and NZVC");
        translate(0,4,0);
        translate(4,0,0);
        translate(15,15,16);
        translate(13,15,16);
        translate(15,11,11);
        translate(15,15,0);
        translate(15,11,6);
        translate(11,15,10);
        $display("PASS MOVTUC byte translation, escape, residual counts, registers and NZVC");
        for(i=0;i<4;i=i+1) begin
            match_strings("XYZ","ABCDXYZQ",i,1);
            match_strings("XYZ","ABCDXYZQ",i,2);
            match_strings("XYZ","ABCDXYZQ",i,3);
            match_strings("XYZ","ABCDXYZQ",i,4);
            match_strings("","",i);
            match_strings("A","A",i);
            match_strings("A","XYZAA",i);
            match_strings("ABCA","XXABC",i);
            match_strings("ABCABC","ABCAABCABC",i);
            match_strings("AB","AAAB",i);
            match_strings("abcdefgh","abcdxabcdefghX",i);
            match_strings("","ABC",i);
            match_strings("A","",i);
            match_strings("AB","A",i);
            match_strings("A","BCDE",i);
            match_strings("ABC","ZZABCD",i);
            match_strings("AAAAB","AAAAAAB",i);
            match_strings("ABCD","ABCEABCE",i);
        end
        for(integer site=1;site<=2;site=site+1) begin
            scan(0,0,4,1,3,site); scan(0,1,4,0,4,site);
            scan(1,0,4,130,3,site); scan(1,1,4,255,4,site);
        end
        scan(0,0,0,255,0);
        scan(1,1,0,255,0);
        scan(0,0,4,128,0);
        scan(0,1,4,1,3);
        scan(0,0,4,0,4);
        scan(1,1,4,2,0);
        scan(1,0,4,130,3);
        scan(1,1,4,255,4);
        $display("PASS SCANC/SPANC zero, first, last, exhaustion, masks and source/table restart");
        $display("PASS MATCHC empty strings, mismatches, overlap, four restart sites, R0-R3 and NZVC");
        for(i=0;i<4;i=i+1) begin
            for(integer k=0;k<2;k=k+1) begin
                for(integer operand=1;operand<=3;operand=operand+1) begin
                    locate(k[0],12,i,7,operand);
                    locate(k[0],12,i,12,operand);
                end
                locate(k[0],0,i,0);
                for(integer j=0;j<=12;j=j+1) locate(k[0],12,i,j);
            end
        end
        $display("PASS LOCC/SKPC empty, first, last and absent with high-bit bytes");
        // Pad the shorter string with spaces. Exercise the byte tail,
        // whole longwords and the byte retry after a longword mismatch.
        for(i=1;i<20;i=i+1) check(i,0,i,0,0,1,-i);
        for(i=1;i<20;i=i+1) check(0,0,i,0,0,1,i);
        for(i=0;i<10;i=i+1) begin
            check(12,0,i,8'hff,32,1,-12);
            check(0,0,i,32,8'hff,1,12);
        end
        check(0,0,0,0,1,0,0);
        check(0,0,0,0,1,1,0);
        for(i=0;i<4;i=i+1) begin
            check(8,i,3,1,2,1,5);
            check(8,i,3,1,2,1,-3);
            check(1,i,0,1,2,0,0);
            check(1,i,0,1,2,1,0);
            check(3,i,3,3,0,0,0);
            check(3,i,3,3,0,1,0);
            check(12,i,12,1,2,0,0);
            check(12,i,12,1,2,1,0);
            check(12,i,2,'hff,1,0,0);
            check(12,i,2,'hff,1,1,0);
            check(12,i,8,1,'hff,0,0);
            check(12,i,8,1,'hff,1,0);
            check(12,i,11,7,6,0,0);
            check(12,i,11,7,6,1,0);
        end
        restart_locate(0);
        restart_locate(1);
        $display("PASS LOCC and SKPC pack and REI resume without prefix replay");
        backward_restart();
        restart_move(0,0,0);
        restart_move(1,0,0);
        restart_move(0,1,0);
        restart_move(1,1,0);
        restart_move(0,0,1);
        restart_move(1,0,1);
        restart_move(0,1,1);
        restart_move(1,1,1);
        restart_translate('h2f);
        restart_translate('h2e);
        $display("PASS MOVTUC and MOVTC restart with saved table, source and destination");
        move_fill(1,5,7,96);
        move_fill(0,8,7,96);
        for(i=0;i<4;i=i+1) begin
            move_fill(0,32,64,256+i);
            move_fill(0,i,64,256+i);
            move_fill(9,17,65,256+i);
            move_fill(17,9,65,256+i);
            move_fill(12,12,65,256+i);
            move_fill(13,18,96,97+i);
        end
        $display("PASS MOVC5 fill, truncation, overlap, NZVC and R0-R5");
        move_chars(0,128,64,0);
        for(i=0;i<4;i=i+1) begin
            move_chars(1,129,64+i,0);
            move_chars(7,128,64+i,0);
            move_chars(7,128,64+i,1);
            move_chars(16,65+i,256,0);
            move_chars(19,96,97+i,0);
            move_chars(21,97+i,96,0);
            move_chars(12,80+i,80+i,0);
        end
        $display("PASS MOVC3 aligned, byte, overlapping and identical ranges, NZVC, R0-R5");
        $display("PASS CMPC3/CMPC5 byte and longword loops, mismatches, NZVC, PC and R0-R3");
        $finish;
    end
endmodule
