// Isolate BO.CHECK_ROM at an arbitrary base PC of 2. The fixture
// supplies a header only at the selected offset and poisons the rest.
module boot_device_tb;
    reg clk=0, reset=1, external_enable=0;
    reg [13:0] external_address;
    reg [1:0] boot_device;
    reg [15:0] header;
    wire [31:0] base = {22'b0,~boot_device,8'b0};
    wire [31:0] pc, memory_address, fpd_offset, wbus;
    wire [13:0] address;
    wire memory_request, memory_write, commit, parity_error, cache_disabled, prefetch;
    wire [31:0] va;
    integer beats=0, delay_count=0;
    reg searching=0, walking=0, corrupt=0;
    integer writes=0, checks=0;
    reg [31:0] stored;
    // One walks left. The zero starts at bit 0 and rotates right.
    wire [4:0] zero_bit = 5'd2 - writes[4:0];
    wire [31:0] expected = writes==0 ? 0 : writes==1 ? 32'hffffffff :
        writes<34 ? 32'd1 << (writes-2) : ~(32'd1 << zero_bit);
    wire [31:0] result = corrupt && checks==8 ? stored ^ 32'h40 : stored;
    reg inject_nxm=0;
    wire fault=inject_nxm && prefetch;
    wire ready = !fault && memory_request && (!searching || delay_count==2);
    always @(posedge clk) if(searching && memory_request) begin
        if(walking) begin
            if (memory_address!=='hfffc || prefetch!==0 || cache_disabled!==1 || commit!==0 ||
                memory_write!==(writes==checks))
                $fatal(1,"walk cycle %h writes %d reads %d",address,writes,checks);
            if (memory_write && cpu.memory_write_data!==expected)
                $fatal(1,"walk data %d %h expected %h",writes,cpu.memory_write_data,expected);
            if(ready && memory_write) begin
                stored <= cpu.memory_write_data;
                writes <= writes+1;
            end else if(ready) checks <= checks+1;
        end else if(memory_write !== 0 || prefetch !== 0 || memory_address !== beats*4 ||
           cache_disabled !== 1 || commit !== 0)
            $fatal(1,"boot read %d address %h uPC %h",beats,memory_address,address);
        if(ready && !walking) beats <= beats+1;
        delay_count <= ready ? 0 : delay_count+1;
    end
    ka750_engine #(.IMAGE("build/walk.hex")) cpu(.fp_absent(1'b0),
        .clk(clk), .reset(reset), .advance(1'b1), .external_enable(external_enable),
        .external_address(external_address), .boot_device(boot_device), .panel_action(2'b11),
        .panel_locked(1'b0), .panel_halt(1'b0), .aclo(1'b0), .rx_valid(1'b0), .rx_data(8'b0),
        .br_level(2'd1), .br5_vector(10'b0), .br5_grant(),
        .memscr(32'b0), .tu58_data(32'b0), .caer(4'b0),
        .va(va), .prefetch(prefetch), .cache_disabled(cache_disabled),
        .memory_ready(ready), .memory_nxm(fault), .memory_fault(fault),
        .memory_read_data(walking ? result : memory_address==base ? {header,16'h1234} : 32'hfeedface),
        .memory_request(memory_request), .memory_write(memory_write), .memory_address(memory_address),
        .pc(pc), .address(address), .fpd_offset(fpd_offset), .commit(commit),
        .parity_error(parity_error), .wbus(wbus));
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task enter(input [13:0] entry);
        begin external_enable=1; external_address=entry; tick(); external_enable=0; #1; end
    endtask
    integer i,j,n;
    initial begin
        for(i=0;i<4;i=i+1) for(j=0;j<3;j=j+1) begin
            boot_device=i[1:0]; header=j==0 ? 16'hffff : j==1 ? 16'hfffe : 16'h0001;
            reset=1; tick(); reset=0;
            enter('h81e); tick();
            if(pc!==2) $fatal(1,"base PC");
            enter('h80e); repeat(3) tick();
            if(address!=='h82b || cpu.scratch[25]!=='hf28000) $fatal(1,"MBA %h",cpu.scratch[25]);
            // Resume after BO.BOOT_SUB. Its RAM search and bus setup are separate.
            enter('h82f); repeat(3) tick();
            if(cpu.scratch[26]!=='hffe000) $fatal(1,"Unibus %h",cpu.scratch[26]);
            if(address!=='h814+i) $fatal(1,"selector %d uPC %h",i,address);
            if(i!=3) tick();
            n=0;
            while(address=='h817 && !commit && n<16) begin tick(); n=n+1; end
            if (address!=='h817 || pc!==base+2 || commit!==1 || parity_error!==0 ||
                wbus!==~{{16{header[15]}},header})
                $fatal(1,"header %h uPC %h PC %h result %h",header,address,pc,wbus);
            tick();
            if(address!==(j==0 ? 'h830 : 'h831) || pc!==base+4)
                $fatal(1,"boot dispatch %d uPC %h PC %h",i,address,pc);
            tick();
            if(j==0 && (address!==1 || fpd_offset!=='h14)) $fatal(1,"missing ROM %h %h",address,fpd_offset);
            if(j!=0 && (address!=='h81a || fpd_offset!==0)) $fatal(1,"ROM present");
        end
        $display("PASS FPS2 devices A-D, boot offsets, missing ROM code 14 and IRD1 handoff");
        // EK-KA750-TD-002 p.227. A failed fetch traps through
        // MSRC XB or BUT XB only when that buffer is actually used.
        inject_nxm=1;
        for(i=0;i<2;i=i+1) begin
            reset=1; tick(); reset=0;
            enter('h81e); tick();
            enter(i==0 ? 'h817 : 'h722);
            for(n=0;n<12 && !cpu.trap;n=n+1) tick();
            if(cpu.trap!==1 || cpu.requests!==(i==0 ? 22'h8 : 22'h80000) ||
               cpu.vector_bits!==8 || commit!==0 || pc!==2)
                $fatal(1,"XB NXM %h requests %h PC %h",address,cpu.requests,pc);
            tick();
            if(address!=='h28 || cpu.nxm!==1 || cpu.bus_error!==1 || (i==1 && cpu.pcback!==4))
                $fatal(1,"XB fault handoff %h PCBACK %h",address,cpu.pcback);
        end
        $display("PASS demanded ROM NXM via MSRC and BUT XB bus error microtraps");
        inject_nxm=0;
        reset=1; tick(); reset=0; searching=1;
        enter('h80e);
        n=0;
        while(address!=='h82c && n<105000) begin
            if(parity_error!==0) $fatal(1,"unexpected scan uPC %h",address);
            tick(); n=n+1;
        end
        if(address!=='h82c || beats!=16384 || va!=='hfffc ||
           cpu.scratch[1]!==0 || fpd_offset!=='h80000002)
            $fatal(1,"scan %h reads %d VA %h count %h FPD %h",address,beats,va,cpu.scratch[1],fpd_offset);
        $display("PASS BO.BOOT_SUB cache disable and 16,384 delayed reads of first 64 KiB");
        // Simulation-only readback routine. The caller words are from p.140.
        for(j=0;j<2;j=j+1) begin
            walking=1; corrupt=j[0]; writes=0; checks=0;
            if(corrupt) enter('h82c);
            n=0;
            while(address!=='h83e && address!=='h1435 && n<1200) begin
                if(parity_error!==0) $fatal(1,"unexpected walk uPC %h",address);
                tick(); n=n+1;
            end
            if(address!==(corrupt ? 'h1435 : 'h83e) || writes!=(corrupt ? 9 : 66) || checks!=writes)
                $fatal(1,"walk exit %h writes %d reads %d",address,writes,checks);
        end
        $display("PASS bootstrap write patterns with synthetic readback and injected mismatch");
        $finish;
    end
endmodule
