module mapping_tb;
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
    ka750_engine #(.IMAGE("build/init.hex")) cpu(
        .clk(clk), .reset(reset), .advance(1'b1), .external_enable(external_enable),
        .external_address(external_address), .boot_device(2'b11), .panel_action(2'b11),
        .panel_locked(1'b0), .panel_halt(1'b0), .aclo(1'b0), .rx_valid(1'b0), .rx_data(8'b0),
        .memscr(32'b0), .tu58_data(32'b0), .caer(4'b0), .memory_ready(memory_ready),
        .memory_nxm(1'b0), .memory_fault(1'b0), .memory_read_data(data),
        .memory_request(memory_request), .memory_write(memory_write), .memory_address(memory_address),
        .memory_lanes(lanes), .memory_write_data(payload),
        .pc(pc), .address(address), .commit(commit), .parity_error(parity_error),
        .unsupported(unsupported), .wbus(wbus));
    // The physical instruction stream contains no JMP at PC 7.
    // After MAPEN the byte there must come from a different frame.
    integer stores, n, walks, fills, fetches, misses;
    reg [31:0] held;
    always @* case(memory_address)
        0: data='h44440000;
        4: data='hff3801da;
        8: data='hffffffff;
        'h1008: data='h90000020; // SPTE for P0BR = 80000400
        'h4000: data='h90000030; // P0 page zero
        // JMP @#80000A01, then MOVL (R0),R1 and HALT in a system frame.
        'h6004: data='h17ffffff;
        'h6008: data='h000a019f;
        'h600c: data='hffffff80;
        'h1014: data='h98000040;
        'h8000: data='h5160d0ff;
        'h8004: data='h006251d0; // MOVL R1,(R2) and HALT
        'h8008: data=0;
        'h1010: data='h90000060;
        'hc004: data=0;
        'h100c: data='h90000050;
        'ha024: data='h12345678;
        default: data='hx;
    endcase
    always @(posedge clk) if(!reset) begin
        if(cpu.trap) begin
            if(cpu.vector_bits!==(misses==3 ? 11 : misses==2 ? 10 : 9)) $fatal(1,"unexpected microtrap %h",cpu.vector_bits);
            misses<=misses+1;
        end
        if(cpu.tb_write) fills<=fills+1;
        if(memory_request) begin
            if((^data)===1'bx || (delay_count!=0 && held!==memory_address))
                $fatal(1,"bad transfer %h at %h",memory_address,address);
            held<=memory_address;
            delay_count<=memory_ready ? 0 : delay_count+1'b1;
            if(memory_ready && memory_write) begin
                if(lanes!==15 || memory_address!==(stores==0 ? 'h1010 : 'hc004) ||
                   payload!==(stores==0 ? 'h94000060 : 'h12345678))
                    $fatal(1,"store %d address %h data %h",stores,memory_address,payload);
                stores<=stores+1;
            end else if(memory_ready && !cpu.prefetch) begin
                if(memory_address!==(walks==0 ? 'h1008 : walks==1 ? 'h4000 : walks==2 ? 'h1014 : walks==3 ? 'h100c : walks==4 ? 'ha024 : 'h1010))
                    $fatal(1,"wrong page walk address %h",memory_address);
                walks<=walks+1;
            end
            if(memory_ready && cpu.translated_fetch && cpu.prefetch) begin
                // The data miss handler flushes XB at PC 80000A03.
                // The retried instruction must refetch the same longword.
                if(memory_address!==(fetches<3 ? 'h6004+fetches*4 :
                                    fetches<5 ? 'h8000 : fetches[0] ? 'h8004 : 'h8008))
                    $fatal(1,"mapped fetch %h",memory_address);
                fetches<=fetches+1;
            end
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task enter(input [13:0] entry);
        begin external_enable=1; external_address=entry; tick(); external_enable=0; #1; end
    endtask
    initial begin
        stores=0; walks=0; fills=0; fetches=0; misses=0;
        tick(); reset=0;
        for(n=0;n<256;n=n+1) begin
            cpu.translations.bank[0].ram[n]=40'h8000700000;
            cpu.translations.bank[1].ram[n]=40'h8000700000;
        end
        cpu.scratch[26]='h80000804;
        cpu.scratch[24]='h80000624;
        cpu.scratch[48]='h80000400; cpu.scratch[49]=1;
        cpu.scratch[52]='h1000; cpu.scratch[53]=6;
        enter('h81e); tick(); enter('h817);
        for(n=0;n<300 && address!=='h310;n=n+1) begin
            if($test$plusargs("trace")) $display("%h pc %h va %h wb %h tb %b hit %b m %b",address,pc,cpu.va,wbus,cpu.tb_ready,cpu.hits,cpu.mme);
            if(parity_error!==0 || unsupported!==0 || cpu.present!==1)
                $fatal(1,"mapping stopped at %h PC %h",address,pc);
            tick();
        end
        if(address!=='h310 || pc!=='h80000a09 || cpu.mme!==1 || misses!=4 || fills!=5 ||
           stores!=2 || walks!=6 || fetches!=9 || cpu.depth!==0 || cpu.scratch[25]!=='h12345678)
            $fatal(1,"map %h PC %h miss %d fills %d walk %d fetch %d depth %d MDR %h",
                   address,pc,misses,fills,walks,fetches,cpu.depth,cpu.mdr);
        $display("PASS MAPEN, BUT XB miss, system and process PTE reads, translated JMP and MOVL read/write retries with M update");
        $finish;
    end
endmodule
