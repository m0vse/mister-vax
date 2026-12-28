// Enter BO.CHECK_ROM with the DD header at offset 2. End each isolated
// instruction with HALT and inspect architectural state before console entry.
module pushr_tb;
    reg clk=0, reset=1, external_enable=0;
    reg [13:0] external_address;
    wire [13:0] address;
    wire [31:0] pc, memory_write_data, memory_address, wbus;
    wire memory_request, memory_write, parity_error, unsupported, commit;
    reg [31:0] ram[0:7];
    reg testing_call=0, general_call=0;
    reg [31:0] frame[0:15], above;
    reg [1:0] residue=0;
    reg [1:0] delay_count=0;
    wire memory_ready=memory_request && delay_count==2;
    ka750_engine #(.IMAGE("build/init.hex")) cpu(.fp_absent(1'b0),
        .clk(clk), .reset(reset), .advance(1'b1), .external_enable(external_enable),
        .external_address(external_address), .boot_device(2'b11), .panel_action(2'b11),
        .panel_locked(1'b0), .panel_halt(1'b0), .aclo(1'b0), .rx_valid(1'b0), .rx_data(8'b0),
        .br_level(2'd1), .br5_vector(10'b0), .br5_grant(),
        .memscr(32'b0), .tu58_data(32'b0), .caer(4'b0), .memory_ready(memory_ready),
        .memory_nxm(1'b0), .memory_fault(1'b0), .memory_read_data(testing_call && memory_address=='hfa00 ? above :
            testing_call && memory_address[31:6]==('hf9c0>>6) ?
            frame[15-memory_address[5:2]+general_call] : ram[memory_address[4:2]]),
        .memory_request(memory_request), .memory_write(memory_write), .memory_address(memory_address),
        .memory_write_data(memory_write_data), .pc(pc), .address(address), .commit(commit), .parity_error(parity_error),
        .unsupported(unsupported), .wbus(wbus));
    integer index, sp;
    reg [15:0] mask;
    reg [31:0] return_pc;
    integer saves;
    always @(posedge clk) begin
        if(reset || memory_ready) delay_count<=0;
        else if(memory_request) delay_count<=delay_count+1'b1;
        if(memory_ready && memory_write && testing_call) begin
            if(memory_address=='hfa00 && !general_call && residue!=0 && saves==1) begin
                for(integer b=0;b<4;b=b+1)
                    if(cpu.memory_lanes[b]) above[b*8+:8]=memory_write_data[b*8+:8];
            end else begin
                if(memory_address!==32'hf9fc-4*(saves-general_call)) $fatal(1,"CALLS write %h",memory_address);
                for(integer b=0;b<4;b=b+1)
                    if(cpu.memory_lanes[b]) frame[saves][b*8+:8]=memory_write_data[b*8+:8];
                saves=saves+1;
            end
        end else if(memory_ready && memory_write && return_pc!=0) begin
            if(memory_address!=='hf9fc || memory_write_data!==return_pc)
                $fatal(1,"return PC %h at %h",memory_write_data,memory_address);
            saves=saves+1;
        end else if(memory_ready && memory_write) begin
            while(index>=0 && !mask[index]) index=index-1;
            sp=sp-4;
            if(index<0 || memory_address!==sp ||
               memory_write_data!==(index==14 ? 'hfa00 : 'hdead0000+index))
                $fatal(1,"mask %h R%0d at %h data %h",mask,index,memory_address,memory_write_data);
            index=index-1;
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task enter(input [13:0] entry);
        begin external_enable=1; external_address=entry; tick(); external_enable=0; #1; end
    endtask
    reg exact_probe=0, retried=0, deny_exact=0;
    task check(input [15:0] bits, input [7:0] spec);
        integer n,i;
        begin
            reset=1; tick(); reset=0;
            return_pc=0; mask=bits; index=14; sp='hfa00;
            ram[0]='h44440000;
            ram[1]={spec==8'h8f ? bits : 16'b0,spec,8'hbb};
            ram[2]=0; ram[3]=0;
            for(i=0;i<14;i=i+1) cpu.scratch[24+i]='hdead0000+i;
            if(spec==8'h50) cpu.scratch[24]={16'hdead,bits};
            cpu.scratch[38]=sp;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=4'hb;
            n=0;
            while(address!=='h310 && n<500) begin
                if ($test$plusargs("trace") && commit)
                    $display("uPC %h PC %h wb %h mdr %h mask %h",address,pc,wbus,cpu.mdr,cpu.branch_mask);
                if (parity_error!==0 || unsupported===1) $fatal(1,"uPC %h PC %h",address,pc);
                // Supply a no-access response to the conservative probe only.
                if(exact_probe && address=='hca8) force cpu.branch_mask=14'h2;
                if(exact_probe && address=='h179a) begin
                    if(cpu.va!=='hf9f4) $fatal(1,"PUSHR exact probe %h",cpu.va);
                    retried=1;
                    if(deny_exact) force cpu.branch_mask=14'h2;
                end
                if(deny_exact && address=='h16be) begin
                    if(cpu.va!=='hf9f4 || memory_write || !commit)
                        $fatal(1,"denied probe VA %h",cpu.va);
                    tick();
                    if(address!=='hf5d || cpu.scratch[47]!=='hf9f4 ||
                       cpu.scratch[38]!=='hfa00 || sp!=='hfa00)
                        $fatal(1,"write probe ACV at %h saved VA %h",address,cpu.scratch[47]);
                    $display("PASS denied exact PUSHR probe saves VA before ACV without a write");
                    disable check;
                end
                tick(); n=n+1;
                release cpu.branch_mask;
                #1;
            end
            if(deny_exact) $fatal(1,"missing PUSHR probe denial");
            while(index>=0 && !mask[index]) index=index-1;
            if (index>=0 || address!=='h310 || pc!==(spec==8'h8f ? 10 : 8) ||
                cpu.nzvc!==4'hb || cpu.scratch[38]!==sp)
                $fatal(1,"mask %h SP %h NZVC %h PC %h at %h",bits,cpu.scratch[38],cpu.nzvc,pc,address);
        end
    endtask
    task restore(input [15:0] bits);
        integer n,i,next_word;
        reg [31:0] expected;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000;
            ram[1]={bits,16'h8fba};
            ram[2]=0; ram[3]=0;
            for(i=0;i<4;i=i+1) ram[4+i]='h12340000+i;
            for(i=0;i<14;i=i+1) cpu.scratch[24+i]='hdead0000+i;
            cpu.scratch[38]=16;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=4'hb;
            n=0;
            while(address!=='h310 && n<200) begin
                if (parity_error!==0 || unsupported===1 || memory_write)
                    $fatal(1,"POPR mask %h at %h",bits,address);
                tick(); n=n+1;
            end
            next_word=0;
            for(i=0;i<15;i=i+1) begin
                expected=i==14 ? 16+4*next_word : 'hdead0000+i;
                if(bits[i]) begin
                    expected='h12340000+next_word;
                    next_word=next_word+1;
                end
                if(cpu.scratch[24+i]!==expected)
                    $fatal(1,"POPR %h R%d got %h expected %h",bits,i,cpu.scratch[24+i],expected);
            end
            if(address!=='h310 || pc!==10 || cpu.nzvc!==4'hb)
                $fatal(1,"POPR %h PC %h NZVC %h",bits,pc,cpu.nzvc);
        end
    endtask
    task branch(input [7:0] op, input [15:0] displacement, input [31:0] target);
        integer n;
        begin
            reset=1; tick(); reset=0;
            saves=0;
            return_pc=op==8'h10 ? 6 : 7;
            ram[0]='h44440000;
            ram[1]={8'h00,displacement,op};
            for(n=2;n<8;n=n+1) ram[n]=0;
            cpu.scratch[38]='hfa00;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=4'h9;
            n=0;
            while(address!=='h310 && n<100) begin
                if (parity_error!==0 || unsupported===1) $fatal(1,"BSB at %h",address);
                tick(); n=n+1;
            end
            if (address!=='h310 || pc!==target+2 || cpu.nzvc!==9 ||
                cpu.scratch[38]!=='hf9fc || saves!=1)
                $fatal(1,"BSB %h %h PC %h saves %d",op,displacement,pc,saves);
        end
    endtask
    task calls(input bit do_return, input [1:0] enables, input [1:0] retry_probe);
        integer n, probes;
        begin
            reset=1; tick(); reset=0; testing_call=1; saves=0; probes=0;
            // CALLG (R0),10 or CALLS #3,10 with entry mask R2 through R11.
            ram[0]='h44440000; ram[1]=general_call ? 'h01cf60fa : 'h01cf03fb;
            ram[2]={enables,30'h0ffc0000}; ram[3]=do_return ? 4 : 0; ram[4]=0;
            for(n=0;n<14;n=n+1) cpu.scratch[24+n]='hdead0000+n;
            cpu.scratch[38]='hfa00+residue;
            above='1; frame[0]='1; saves=general_call ? 1 : 0;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<500 && address!=='h310;n=n+1) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"CALLS at %h",address);
                if(commit && address=='hc53 && wbus!=={enables,30'h0ffc0000})
                    $fatal(1,"CALLS entry mask %h",wbus);
                if(retry_probe && address=='hc8a && commit) begin
                    probes=probes+1;
                    if(probes==1) begin
                        // Inject a failed maximum probe at the return from MM.PRB.
                        if(cpu.va!=='hfa08 || cpu.step_count!==14)
                            $fatal(1,"RET maximum VA %h step %d",cpu.va,cpu.step_count);
                        tick(); enter(retry_probe==2 ? 'hc5e : 'hc5d);
                    end else if(cpu.va!=='hfa00 || cpu.step_count!==2)
                        $fatal(1,"RET precise VA %h step %d",cpu.va,cpu.step_count);
                end
                if(do_return && cpu.native && commit && pc==12)
                    for(integer r=2;r<12;r=r+1) cpu.scratch[24+r]=0;
                tick();
            end
            if(retry_probe && probes!=2) $fatal(1,"RET probes %d",probes);
            if(!do_return && cpu.psw_controls!=={enables[1],1'b0,enables[0],1'b0})
                $fatal(1,"CALLS mask %b PSW %h",enables,cpu.psw_controls);
            if(do_return) begin
                if(address!=='h310 || pc!==11 || cpu.scratch[38]!==(general_call ? 'hfa00 : 'hfa0c)+residue)
                    $fatal(1,"RET PC %h SP %h",pc,cpu.scratch[38]);
                for(n=2;n<14;n=n+1)
                    if(cpu.scratch[24+n]!=='hdead0000+n) $fatal(1,"RET R%d %h",n,cpu.scratch[24+n]);
            end else if(address!=='h310 || pc!==14 || saves!=16 ||
               {above,frame[0]}!==(general_call ? 64'hffffffffffffffff :
                  (~(64'hffffffff<<(8*residue)) | (64'd3<<(8*residue)))) ||
               frame[11]!==9 || frame[12]!=='hdead000d || frame[13]!=='hdead000c ||
               frame[14][31:16]!=={residue,!general_call,13'h0ffc} || frame[15]!==0 ||
               cpu.scratch[36]!==(general_call ? 'hdead0000 : 'hf9fc+residue) || cpu.scratch[37]!==('hf9c0+4*general_call) || cpu.scratch[38]!==('hf9c0+4*general_call))
                $fatal(1,"CALLS PC %h saves %d AP %h FP %h SP %h mask %h",pc,saves,cpu.scratch[36],cpu.scratch[37],cpu.scratch[38],frame[14]);
            for(n=1;n<=10;n=n+1)
                if(frame[n]!=='hdead0000+12-n) $fatal(1,"CALLS save %d",n);
        end
    endtask
    initial begin
        exact_probe=1;
        deny_exact=1; check('h106,'h8f); deny_exact=0;
        retried=0; check('h106,'h8f); exact_probe=0;
        if(!retried) $fatal(1,"missing exact PUSHR probe");
        check('h3f,'h3f); check(0,0); check('h106,'h8f); check('h4000,'h8f);
        check('h7fff,'h8f); check('h8000,'h8f); check('h2284,'h50);
        $display("PASS PUSHR masks, write order, saved SP and NZVC");
        restore(0); restore('h36); restore('h8000); restore('hc201); restore('h3003);
        $display("PASS POPR sparse masks, ignored PC, restored SP and NZVC");
        branch('h10,6,12); branch('h10,'hfa,0);
        branch('h30,9,16); branch('h30,'hfff9,0);
        $display("PASS BSBB and BSBW forward and backward branches and return PCs");
        for(integer e=0;e<4;e=e+1) calls(0,e[1:0],0);
        calls(1,0,0); calls(1,0,1); calls(1,0,2);
        for(integer a=1;a<4;a=a+1) begin
            residue=a[1:0]; calls(0,0,0); calls(1,0,0);
        end
        general_call=1;
        for(integer a=0;a<4;a=a+1) begin
            residue=a[1:0]; calls(0,0,0); calls(1,0,0);
        end
        $display("PASS CALLG, CALLS and RET at all four stack alignments");
        $display("PASS RET corrects the maximum probe for ten saved registers");
        $display("PASS RET restores R2-R11, AP, FP, PC and discards three arguments");
        $display("PASS CALLS argument count, register mask, frame, AP, FP and SP");
        $finish;
    end
endmodule
