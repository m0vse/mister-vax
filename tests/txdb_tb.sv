// Enter BO.CHECK_ROM with the DD header at offset 2. End each isolated
// instruction with HALT and inspect architectural state before console entry.
module txdb_tb;
    reg clk=0, reset=1, external_enable=0;
    reg [13:0] external_address;
    wire [13:0] address;
    wire [31:0] pc, memory_address, wbus;
    wire memory_request, memory_write, parity_error, unsupported, commit;
    reg [31:0] ram[0:7];
    reg [1:0] delay_count=0;
    wire memory_ready=memory_request && delay_count==2;
    integer polls;
    wire [31:0] tape_status = polls<2 ? 32'hff40ffff : 32'hffc0ffff;
    ka750_engine #(.IMAGE("build/init.hex")) cpu(.fp_absent(1'b0),
        .clk(clk), .reset(reset), .advance(1'b1), .external_enable(external_enable),
        .external_address(external_address), .boot_device(2'b11), .panel_action(2'b11),
        .panel_locked(1'b0), .panel_halt(1'b0), .aclo(1'b0), .rx_valid(1'b0), .rx_data(8'b0),
        .br_level(2'd1), .br5_vector(10'b0), .br5_grant(),
        .memscr(32'b0), .tu58_data(tape_status), .caer(4'b0), .memory_ready(memory_ready),
        .memory_nxm(1'b0), .memory_fault(1'b0), .memory_read_data(ram[memory_address[4:2]]),
        .memory_request(memory_request), .memory_write(memory_write), .memory_address(memory_address),
        .pc(pc), .address(address), .commit(commit), .parity_error(parity_error),
        .unsupported(unsupported), .wbus(wbus));
    always @(posedge clk) begin
        if(reset || memory_ready) delay_count<=0;
        else if(memory_request) begin
            if(memory_write || memory_address>=32) $fatal(1,"access %h",memory_address);
            delay_count<=delay_count+1'b1;
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task enter(input [13:0] entry);
        begin external_enable=1; external_address=entry; tick(); external_enable=0; #1; end
    endtask
    integer writes,n;
    reg [7:0] expected;
    reg loader=0;
    always @(posedge clk) if(!reset && cpu.console_write) begin
        if(loader) begin
            if(cpu.crar!==(writes==0 ? 2 : 1) || wbus[23:16]!==0 || !cpu.tx_ready)
                $fatal(1,"console status select %h word %h",cpu.crar,wbus);
        end else if(cpu.crar!==0 || wbus[23:16]!==expected || !cpu.tx_ready)
            $fatal(1,"console select %h word %h",cpu.crar,wbus);
        writes=writes+1;
    end
    task execute(input [31:0] first,second,src,result,input integer end_pc,input bit send_byte);
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]=first; ram[2]=second; ram[3]=0;
            cpu.scratch[34]=src; expected=result[7:0]; writes=0;
            enter('h81e); tick(); enter('h817);
            cpu.nzvc=4'hb;
            n=0;
            while(address!=='h310 && n<100) begin
                if ($test$plusargs("trace") && commit)
                    $display("%h pc %h wb %h mdr %h q %h cnt %h",address,pc,wbus,cpu.mdr,cpu.q,cpu.ird_count);
                if (parity_error!==0 || unsupported===1) $fatal(1,"uPC %h PC %h MDR %h Q %h",address,pc,cpu.mdr,cpu.q);
                tick(); n=n+1;
            end
            if(address!=='h310 || pc!==end_pc || cpu.scratch[34]!==result ||
               writes!=send_byte || cpu.nzvc!=={1'b0,result==0,2'b01})
                $fatal(1,"PC %h R10 %h writes %d NZVC %h",pc,cpu.scratch[34],writes,cpu.nzvc);
        end
    endtask
    integer tape_writes;
    always @(posedge clk) if(!reset && cpu.tu58_write) begin
        if(cpu.ir=='hda && cpu.scratch[34]=='hf04) begin
            if(cpu.trar!==3 || wbus!==0) $fatal(1,"cold-start clear");
        end else if(cpu.trar!==0 || wbus[23:16]!==8'h5a)
            $fatal(1,"TU58 select %h word %h",cpu.trar,wbus);
        tape_writes=tape_writes+1;
    end
    // PCSLOD 4CEE. Raise IPL, disable console interrupts, fetch SCBB.
    task setup_loader;
        begin
            reset=1; tick(); reset=0; loader=1;
            ram[0]='h44440000; ram[1]='hda121eda; ram[2]='h00da2000;
            ram[3]='h5311db22; ram[4]='h001157da; ram[5]=0;
            writes=0; tape_writes=0;
            enter('h81e); tick(); enter('h817);
            cpu.scratch[14]='h1fe00; cpu.scratch[31]='hee00;
            n=0;
            while(address!=='h310 && n<160) begin
                if(parity_error!==0 || unsupported===1) $fatal(1,"IPR setup %h",address);
                tick(); n=n+1;
            end
            if(address!=='h310 || cpu.ipl!==30 || cpu.scratch[27]!=='h1fe00 ||
               writes!=2 || tape_writes!=0 || cpu.scbb!=='hee00)
                $fatal(1,"loader IPL %h SCBB %h R3 %h writes %d",cpu.ipl,cpu.scbb,cpu.scratch[27],writes);
            loader=0;
        end
    endtask
    task check_ipr(input [31:0] ipr,value,input bit user_mode,valid_write);
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]='h515ada; ram[2]=0; ram[3]=0;
            cpu.scratch[34]=value; cpu.scratch[25]=ipr;
            writes=0; tape_writes=0;
            enter('h81e); tick(); enter('h817);
            cpu.status.mode=user_mode ? 3 : 0;
            n=0;
            while(address!=='h310 && address!=='h3b0 && address!=='hff8 && !unsupported && n<100) begin
                if(parity_error!==0) $fatal(1,"parity at %h",address);
                tick(); n=n+1;
            end
            if(valid_write) begin
                if(address!=='h310 || tape_writes!=1 || writes!=0) $fatal(1,"CSTD");
            end else begin
                if(address!==(user_mode ? 14'h3b0 : 14'hff8) ||
                   unsupported!==0 || writes!=0 || tape_writes!=0)
                    $fatal(1,"invalid IPR %h at %h",ipr,address);
            end
        end
    endtask
    // DD FA7A–FA84 with the register input and stack relocated for the
    // small RAM. Status is busy twice, then ready. Ignore unrelated bits.
    always @(posedge clk) if(!reset && cpu.tu58_read) begin
        if(cpu.trar!==1) $fatal(1,"CSTS select %h",cpu.trar);
        polls<=polls+1;
    end
    task poll;
        begin
            reset=1; tick(); reset=0;
            polls=0; tape_writes=0; writes=0;
            ram[0]='h44440000; ram[1]='he1511edb; ram[2]='hdaf95107;
            ram[3]='h051f52; ram[4]=0; ram[5]=0; ram[6]=18;
            cpu.scratch[26]='h5a; cpu.scratch[38]=24;
            enter('h81e); tick(); enter('h817);
            n=0;
            while(address!=='h310 && n<350) begin
                if($test$plusargs("trace") && commit)
                    $display("%h pc %h wb %h mdr %h q %h osr %h R1 %h",address,pc,wbus,cpu.mdr,cpu.q,cpu.osr,cpu.scratch[25]);
                if (parity_error!==0 || unsupported===1) $fatal(1,"at %h PC %h",address,pc);
                tick(); n=n+1;
            end
            if(address!=='h310 || pc!==20 || cpu.scratch[38]!==28 ||
               cpu.scratch[25]!=='hc0 || polls!=3 || tape_writes!=1 || writes!=0)
                $fatal(1,"CSTS PC %h polls %d writes %d SP %h",pc,polls,tape_writes,cpu.scratch[38]);
            $display("PASS MFPR CSTS, BBC busy/ready, one CSTD write and RSB");
        end
    endtask
    initial begin
        execute('h5a408f9a,'h235ada,0,'h40,13,1);
        execute('h5aff8f9a,'h235ada,0,'hff,13,1);
        execute('h5a008f9a,'h235ada,0,0,13,1);
        execute('h5a5a9a,0,'hffffffff,'hff,9,0);
        execute('h5a5a3c,0,'hffffffff,'hffff,9,0);
        execute('h80008f3c,'h5a,0,'h8000,11,0);
        $display("PASS MOVZBL, MOVZWL, kernel MTPR TXDB data and NZVC");
        execute('h235ada,0,'hf00,'hf00,9,0);
        execute('h235ada,0,'hf01,'hf01,9,0);
        execute('h235ada,0,'hf03,'hf03,9,0);
        check_ipr('h23,'hf02,1,0);
        reset=1; tick(); reset=0;
        ram[0]='h44440000; ram[1]='h235ada; ram[2]=0; ram[3]=0;
        cpu.scratch[34]='hf02; cpu.scratch[29]='hffffffff;
        writes=0; tape_writes=0;
        enter('h81e); tick(); enter('h817);
        n=0;
        while(address!=='h806 && n<100) begin
            if(parity_error!==0 || unsupported===1) $fatal(1,"TXDB reboot uPC %h",address);
            tick(); n=n+1;
        end
        if(address!=='h806 || cpu.rnum!==0 || cpu.scratch[29]!==0 || writes!=0 || tape_writes!=0)
            $fatal(1,"reboot uPC %h RNUM %h R5 %h",address,cpu.rnum,cpu.scratch[29]);
        tick();
        if(address!=='h80c) $fatal(1,"reboot bypassed verify at %h",address);
        $display("PASS TXDB 0F02 enters BO.BOOT through verify without UART or tape writes");
        tape_writes=0;
        execute('h235ada,0,'hf04,'hf04,9,0);
        if(tape_writes!=1) $fatal(1,"cold-start register write count");
        check_ipr('h23,'hf04,1,0);
        check_ipr('h23,'hf05,0,0);
        check_ipr('h23,'hf03,1,0);
        $display("PASS TXDB ID 0F functions 0,1,3 with no serial output");
        cpu.scratch[45]=0;
        execute('h105ada,0,'h123404,'h123404,9,0);
        if(cpu.scratch[45]!=='h123404) $fatal(1,"PCBB write");
        execute('h5a10db,0,0,'h123404,9,0);
        check_ipr('h10,'h123406,0,0);
        check_ipr('h10,'h123404,1,0);
        $display("PASS PCBB write, read, alignment and privilege");
        setup_loader();
        check_ipr('h11,'h201,0,0);
        check_ipr('h11,'h40000000,0,0);
        check_ipr('h11,'h200,1,0);
        check_ipr('h12,'h1e,1,0);
        check_ipr('h20,'h40,1,0);
        check_ipr('h22,'h40,1,0);
        check_ipr('h20,'h41,1,0);
        check_ipr('h22,'h80,1,0);
        check_ipr('h14,8,1,0);
        check_ipr('h15,1,0,0);
        check_ipr('h15,'h10000,0,0);
        $display("PASS PCSLOD IPL, console interrupt disable and SCBB readback");
        check_ipr('h1f,'h5a,0,1);
        check_ipr('h1f,'h5a,1,0);
        check_ipr('h23,'h5a,1,0);
        check_ipr('h23,'h15a,0,0);
        check_ipr('h123,'h5a,0,0);
        $display("PASS TU58 data write and invalid IPR, mode and function interlocks");
        poll();
        $finish;
    end
endmodule
