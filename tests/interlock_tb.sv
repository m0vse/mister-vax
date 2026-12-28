module interlock_tb;
    reg clk=0, reset=1, external_enable=0;
    reg [13:0] external_address;
    wire [13:0] address;
    wire [31:0] pc, memory_address, wbus;
    wire [3:0] lanes;
    wire [31:0] payload;
    wire memory_request, memory_write, parity_error, unsupported, commit;
    reg [31:0] data;
    reg [1:0] delay_count=0;
    wire memory_ready=memory_request && delay_count==2;
    ka750_engine #(.IMAGE("build/init.hex")) cpu(.fp_absent(1'b0),
        .clk(clk), .reset(reset), .advance(1'b1), .external_enable(external_enable),
        .external_address(external_address), .boot_device(2'b11), .panel_action(2'b11),
        .panel_locked(1'b0), .panel_halt(1'b0), .aclo(1'b0), .rx_valid(1'b0), .rx_data(8'b0),
        .br_level(2'd1), .br5_vector(10'b0), .br5_grant(),
        .memscr(32'b0), .tu58_data(32'b0), .caer(4'b0), .memory_ready(memory_ready),
        .memory_nxm(1'b0), .memory_fault(1'b0), .memory_read_data(data),
        .memory_request(memory_request), .memory_write(memory_write), .memory_address(memory_address),
        .memory_lanes(lanes), .memory_write_data(payload),
        .pc(pc), .address(address), .commit(commit), .parity_error(parity_error),
        .unsupported(unsupported), .wbus(wbus));

    reg [31:0] ram[0:127];
    always @* data=ram[memory_address[8:2]];
    reg held;
    integer writes;
    integer locks;
    always @(posedge clk) begin
        if(reset || memory_ready) delay_count<=0;
        else if(memory_request) delay_count<=delay_count+1'b1;
        if(reset) begin held<=0; locks<=0; writes<=0; end
        else if(memory_ready && !cpu.prefetch) begin
            if(memory_address>=512 || memory_address[1:0]!=0) $fatal(1,"bad queue address %h",memory_address);
            if(cpu.memory_read_lock) begin
                if(held || memory_address!=128 || memory_write) $fatal(1,"bad lock");
                held<=1; locks<=locks+1;
            end
            if(cpu.memory_write_unlock) begin
                if(!held || memory_address!=128 || !memory_write) $fatal(1,"bad unlock");
                held<=0;
            end
            if(memory_write) begin
                writes<=writes+1;
                if(lanes!=15 || (memory_address==128 && !cpu.memory_write_unlock))
                    $fatal(1,"bad queue store");
                ram[memory_address[8:2]]<=payload;
            end
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task enter(input [13:0] entry);
        begin external_enable=1; external_address=entry; tick(); external_enable=0; #1; end
    endtask
    task operation(input [7:0] op,input integer count,input bit mem=0,busy=0);
        integer i,n,first,last,removed;
        reg [3:0] flags;
        begin
            reset=1; tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]={8'b0,op[1] && !mem ? 8'h51 : 8'h61,8'h60,op};
            cpu.scratch[24]=op[1] ? 128 : 256;
            cpu.scratch[25]=op[1] ? 320 : 128;
            first=count==0 ? 128 : 192;
            last=count<2 ? first : 64;
            ram[32]=first-128+busy; ram[33]=last-128;
            if(count!=0) begin ram[48]=(count==1 ? 128 : 64)-192; ram[49]=128-192; end
            if(count==2) begin ram[16]=128-64; ram[17]=192-64; end
            enter('h81e); tick(); enter('h817); cpu.nzvc=15;
            for(n=0;n<350 && address!=='h310;n=n+1) begin
                if($test$plusargs("trace") && (commit || n==349))
                    $display("%h W %h Q %h D %h VA %h MDR %h T1 %h T2 %h",address,wbus,cpu.q,cpu.d,cpu.va,cpu.mdr,cpu.scratch[1],cpu.scratch[2]);
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"interlocked queue %h at %h",op,address);
                tick();
            end
            flags=busy ? (op[1] ? 3 : 1) : op[1] ? (count==0 ? 6 : count==1 ? 4 : 0) : count==0 ? 4 : 0;
            if(address!=='h310 || pc!==9 || cpu.fpd!==0 || cpu.nzvc!==flags || held || locks!=(busy ? 1 : 2))
                $fatal(1,"op %h count %d busy %b PC %h NZVC %h FPD %b locks %d",op,count,busy,pc,cpu.nzvc,cpu.fpd,locks);
            if(busy && (writes!=1 || cpu.scratch[25]!==(op[1] ? 320 : 128)))
                $fatal(1,"busy header changed destination or links");
            if(!busy && op[1]) begin
                removed=op[0] ? last : first;
                if(cpu.scratch[25]!==(mem ? 320 : removed) || ram[80]!==(mem ? removed : 0))
                    $fatal(1,"result R1 %h memory %h",cpu.scratch[25],ram[80]);
                if(count<2) begin first=128; last=128; end
                else if(op[0]) last=first;
                else first=last;
            end else if(!busy) begin
                if(ram[64]!==((op[0] ? 128 : first)-256) || ram[65]!==((op[0] ? last : 128)-256))
                    $fatal(1,"inserted links %h %h",ram[64],ram[65]);
                if(count!=0 && (op[0] ? ram[last/4]!==256-last : ram[first/4+1]!==256-first))
                    $fatal(1,"old neighbour does not point at inserted entry");
                if(!op[0] || count==0) first=256;
                if(op[0] || count==0) last=256;
            end
            if(ram[32]!==first-128+busy || ram[33]!==last-128 ||
               (first!=128 && ram[first/4+1]!==128-first) || (last!=128 && ram[last/4]!==128-last))
                $fatal(1,"op %h count %d header %h %h",op,count,ram[32],ram[33]);
        end
    endtask
    // MISQUE.MIC p.531 rejects an unaligned header and an aliased
    // entry/destination before taking the hardware lock.
    task invalid_queue(input [7:0] op,input bit alias_header);
        integer n;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]={24'h006160,op}; ram[2]=0;
            cpu.scratch[24]=alias_header ? 128 : op[1] ? 132 : 256;
            cpu.scratch[25]=alias_header ? 128 : op[1] ? 320 : 132;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<80 && address!=='hff8;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"invalid queue stalled at %h",address);
                tick();
            end
            if(address!=='hff8 || locks!=0 || writes!=0) $fatal(1,"invalid queue side effect %h",op);
        end
    endtask
    // Enter the FPD exception packer after a queue fault with the
    // software lock set and no register side effects to roll back.
    task recover_queue(input [31:0] link);
        integer n;
        begin
            reset=1; tick(); reset=0;
            ram[32]=link | 1;
            ram[33]='h60;
            cpu.scratch[4]=128;
            cpu.scratch[1]=link | 1;
            cpu.scratch[47]='h12345678;
            cpu.fpd=1;
            enter('hfd3);
            for(n=0;n<80 && address!=='hfe2;n=n+1) begin
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"queue recovery stalled at %h",address);
                tick();
            end
            if(address!=='hfe2 || locks!=1 || held || writes!=1 || ram[32]!==link ||
                ram[33]!=='h60 || cpu.fpd!==0 || cpu.scratch[47]!=='h12345678)
                $fatal(1,"queue recovery %h locks %d writes %d header %h FPD %b fault %h",
                       address,locks,writes,ram[32],cpu.fpd,cpu.scratch[47]);
        end
    endtask
    integer k;
    initial begin
        recover_queue(0); recover_queue('h80); recover_queue('hffffffc0);
        $display("PASS interlocked queue fault rollback and header unlock");
        for(k=0;k<=2;k=k+1) begin
            operation('h5e,k); operation('h5f,k);
            operation('h5e,k,1); operation('h5f,k,1);
            operation('h5c,k); operation('h5d,k);
        end
        for(k='h5c;k<='h5f;k=k+1) begin
            operation(k[7:0],1,0,1);
            invalid_queue(k[7:0],0);
            invalid_queue(k[7:0],1);
        end
        $display("PASS interlocked queue insert and remove, both ends, empty, busy, one and two entries");
        $finish;
    end
endmodule
