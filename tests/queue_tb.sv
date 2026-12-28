module queue_tb;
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

    // MTPR #1,MAPEN followed at PC 7 by INSQUE (R0),(R1) and HALT.
    // Entry, predecessor and successor occupy separate system pages.
    localparam ENTRY=32'h80000400, PRED=32'h80000600;
    reg removing=0, memory_dest, missing_entry=0;
    reg [31:0] succ, prior_node;
    integer reads, stores, probes;
    reg [63:0] expected[0:4];
    always @* case(memory_address)
        0: data='h44440000;
        4: data=removing ? {8'b0,memory_dest ? 8'h61 : 8'h51,16'h600f} : 32'hff3801da;
        'h40: data=succ;
        'h44: data=prior_node;
        8: data='hffffffff;
        'h6004: data='h0effffff;
        'h6008: data='h00006160;
        'h1008: data=missing_entry ? 'h30000040 : 'hb0000040;
        'ha000: data=succ;
        default: data='hx;
    endcase
    always @(posedge clk) begin
        if(reset || memory_ready) delay_count<=0;
        else if(memory_request) delay_count<=delay_count+1'b1;
        if(!reset && commit && address=='h1798) begin
            if(removing && cpu.va!==((memory_dest && probes==0) ? 'h90 : succ+4))
                $fatal(1,"bad removal probe %h",cpu.va);
            if(!removing && cpu.va!==(probes==0 ? ENTRY+4 : probes==1 ? PRED : succ+4))
                $fatal(1,"bad probe %d VA %h",probes,cpu.va);
            probes<=probes+1;
        end
        if(!reset && memory_ready && !cpu.prefetch) begin
            if(memory_write) begin
                if(missing_entry) $fatal(1,"INSQUE wrote %h before TNV",memory_address);
                if(stores>=5 || lanes!==15 || {memory_address,payload}!==expected[stores])
                    $fatal(1,"write %d at %h data %h",stores,memory_address,payload);
                if(removing && probes!=1+memory_dest) $fatal(1,"early link write");
                if(!removing && stores>0 && probes!=3) $fatal(1,"queue changed before final probe");
                stores<=stores+1;
            end else begin
                if(reads>=2 || memory_address!==(removing ? 'h40+4*reads : reads==0 ? 'h1008 : 'ha000))
                    $fatal(1,"unexpected read %h",memory_address);
                reads<=reads+1;
            end
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task enter(input [13:0] entry);
        begin external_enable=1; external_address=entry; tick(); external_enable=0; #1; end
    endtask
    function automatic [39:0] line(input [14:0] frame, input [3:0] protection);
        reg [19:0] attr;
        begin
            attr={frame,protection,1'b1};
            line={1'b0,16'h8000,~^attr[19:14],~^attr[13:7],~^attr[6:0],attr};
        end
    endfunction
    task insert_node(input [31:0] successor,input deny,input [3:0] flags);
        integer n;
        begin
            reset=1; tick(); reset=0;
            probes=0; stores=0; reads=0; succ=successor;
            for(n=0;n<256;n=n+1) begin
                cpu.translations.bank[0].ram[n]=40'h8000700000;
                cpu.translations.bank[1].ram[n]=40'h8000700000;
            end
            cpu.translations.bank[0].ram[0]=line('h30,2);
            cpu.translations.bank[1].ram['h83]=line('h50,2);
            cpu.translations.bank[0].ram['h84]=line('h60,deny ? 3 : 2);
            cpu.translations.bank[0].ram['h81]=line('h70,2);
            cpu.scratch[52]='h1000; cpu.scratch[53]=5;
            cpu.scratch[14]='h200;
            cpu.scratch[24]=ENTRY; cpu.scratch[25]=PRED;
            expected[0]={32'h1008,32'hb4000040}; // M bit, before modifying links
            expected[1]={32'h8000,succ};
            expected[2]={32'h8004,PRED};
            expected[3]={succ==PRED ? 32'ha004 : succ<PRED ? 32'he004 : 32'hc004,ENTRY};
            expected[4]={32'ha000,ENTRY};
            enter('h81e); tick(); enter('h817);
            for(n=0;n<250 && address!=='h310 && address!=='h16a6 && address!=='hecd;n=n+1) begin
                if($test$plusargs("trace")) $display("%h %h va %h m %h w %h",address,pc,cpu.va,cpu.mdr,wbus);
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"INSQUE stopped %h PC %h",address,pc);
                tick();
            end
            if(missing_entry) begin
                if(address!=='hecd || cpu.va!=='h224 || cpu.scratch[6]!==ENTRY+4 ||
                   cpu.scratch[11]!==4 || cpu.mdr!==PRED || cpu.pcback!==9 || stores!=0 || reads!=1 || probes!=1)
                    $fatal(1,"INSQUE TNV at %h vector %h fault %h code %h PCBACK %h",address,
                           cpu.va,cpu.scratch[6],cpu.scratch[11],cpu.pcback);
            end else begin
                if(reads!=2 || probes!=3 || stores!=(deny ? 1 : 5))
                    $fatal(1,"INSQUE reads %d probes %d writes %d",reads,probes,stores);
                if(deny) begin
                    if(address!=='h16a6) $fatal(1,"expected write access failure");
                end else if(address!=='h310 || cpu.depth!==0 || cpu.nzvc!==flags || pc!==12)
                    $fatal(1,"INSQUE PC %h depth %d NZVC %h",pc,cpu.depth,cpu.nzvc);
            end
        end
    endtask
    task remove_node(input [31:0] successor, predecessor, input mem, input [3:0] flags);
        integer n;
        begin
            reset=1; tick(); reset=0;
            removing=1; memory_dest=mem;
            probes=0; stores=0; reads=0; succ=successor; prior_node=predecessor;
            cpu.scratch[24]='h40; cpu.scratch[25]='h90;
            expected[0]={predecessor,successor};
            expected[1]={successor+32'd4,predecessor};
            expected[2]={32'h90,32'h40};
            enter('h81e); tick(); enter('h817);
            for(n=0;n<120 && address!=='h310;n=n+1) begin
                if($test$plusargs("trace")) $display("%h %h va %h m %h w %h",address,pc,cpu.va,cpu.mdr,wbus);
                if(unsupported!==0 || parity_error!==0 || cpu.present!==1)
                    $fatal(1,"REMQUE stopped %h PC %h",address,pc);
                tick();
            end
            if(address!=='h310 || cpu.depth!==0 || cpu.nzvc!==flags || pc!==9 ||
               reads!=2 || probes!=1+mem || stores!=2+mem || cpu.scratch[25]!==(mem ? 'h90 : 'h40))
                $fatal(1,"REMQUE PC %h R1 %h NZVC %h stores %d",pc,cpu.scratch[25],cpu.nzvc,stores);
        end
    endtask
    initial begin
        missing_entry=1;
        insert_node(PRED,0,4);
        missing_entry=0;
        $display("PASS INSQUE write probe TNV before any link or PTE write");
        insert_node(PRED,0,4);
        insert_node('h80000800,0,0);
        insert_node('h80000200,0,9);
        insert_node('h80000800,1,0);
        $display("PASS mapped INSQUE links, NZVC, PTE refill and denied successor probe");
        remove_node('h40,'h40,0,6); // self-linked empty head
        remove_node('h58,'h58,1,4); // last entry
        remove_node('h60,'h50,0,0);
        remove_node('h50,'h60,1,9);
        $display("PASS REMQUE links, register and memory destinations and empty queue V");
        $finish;
    end
endmodule
