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
    task setup(input integer a,b,c,offset);
        reg fault;
        begin
            reset=1; fault=a>31 || b>31 || c>31;
            tick(); reset=0;
            for(i=0;i<128;i=i+1) ram[i]=0;
            ram[0]='h44440000;
            ram[1]='h58675627; ram[2]='h006b5a69;
            ram[16]='habab_abab; ram[16][8*offset+:8]='h3c; ram[24]='h3c;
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
                if(a==1) begin
                    cpu.scratch[0]='hdeadbeef;
                    for(n=0;n<100 && address!=='h108a;n=n+1) begin
                        if(unsupported || !cpu.present || parity_error) $fatal(1,"read at %h",address);
                        tick();
                    end
                    if(address!=='h108a || cpu.scratch[0]!=='h3c000000)
                        $fatal(1,"DIVP byte read %h at %h",cpu.scratch[0],address);
                end
            end
        end
    endtask
    integer j;
    initial begin
        for(j=0;j<4;j=j+1) setup(1,1,1,j);
        for(j=0;j<32;j=j+1) setup(j,31-j,(j*7)%32,0);
        for(j=32;j<65536;j=j*2) begin
            setup(j,1,1,0); setup(1,j,1,0); setup(1,1,j,0);
        end
        $display("PASS DIVP six specifiers, length faults, restart setup and divisor byte reads");
        $finish;
    end
endmodule
