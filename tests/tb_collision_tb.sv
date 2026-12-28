// P0 code and data share a TB row. Their page-table pages alias in
// the system half as well. With fill-only alternation both user entries
// get the same group, repeatedly trapping at 010E (XB, data, XB...).
module tb_collision_tb;
    reg clk=0, reset=1, external_enable=0;
    reg [13:0] external_address;
    wire [13:0] address;
    wire [31:0] pc, memory_address, wbus;
    wire [3:0] lanes;
    wire [31:0] payload;
    wire memory_request, memory_write, parity_error, unsupported, commit;
    reg [31:0] data;
    integer delay_count=0, latency=2, reads=0;
    bit moval, mixed;
    initial moval = $test$plusargs("moval");
    initial mixed = $test$plusargs("mixed");
    // Independently vary the response time of each physical region.
    wire memory_ready=memory_request && delay_count==
        (mixed ? 1+latency[memory_address[15:12]] : latency);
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
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task enter(input [13:0] entry);
        begin external_enable=1; external_address=entry; tick(); external_enable=0; #1; end
    endtask
    integer n;
    // Enable MAPEN, then MOVL (R0),R1 at PC 7 followed by HALT.
    always @* case(memory_address)
        0: data='h44440000;
        4: data='hff3801da;
        8: data='hffffffff;
        'h1008: data='h98000020;
        'h1208: data='h98000021;
        'h4000: data='h90000030;
        'h4200: data='h90000040;
        // Two NOPs align the MOVAL @0(R0),R1 destination specifier
        // with a new XB longword. READ.SAV.EXIT (04D2) needs both
        // translations. Previously a fixed delay could repeat forever.
        'h6004: data=moval ? 'h01ffffff : 'hd0ffffff;
        'h6008: data=moval ? 'h00b0de01 : 'h00005160;
        'h600c: data='h00000051;
        'h8000: data='h12345678;
        default: data='x;
    endcase
    always @(posedge clk) begin
        if(memory_request) delay_count<=memory_ready ? 0 : delay_count+1'b1;
        if(!reset && memory_ready) begin
            if(memory_write || (^data)===1'bx) $fatal(1,"unexpected CMI access %h",memory_address);
            if(memory_address=='h8000) reads<=reads+1;
        end
    end
    initial begin
        if (!$value$plusargs("lat=%d",latency)) latency=2;
        tick(); reset=0;
        for(n=0;n<256;n=n+1) begin
            cpu.translations.bank[0].ram[n]=40'h8000700000;
            cpu.translations.bank[1].ram[n]=40'h8000700000;
        end
        cpu.scratch[24]='h800000;
        cpu.scratch[48]='h80000400; cpu.scratch[49]='h4001;
        cpu.scratch[52]='h1000; cpu.scratch[53]='h83;
        cpu.scratch[14]='h200; cpu.scratch[12]=0;
        enter('h81e);tick();enter('h817);
        for(n=0;n<4000 && address!=='h310;n=n+1) tick();
        if(address!=='h310 || pc!==(moval ? 15 : 12) || cpu.scratch[25]!=='h12345678 ||
           reads!=1 || cpu.depth!==0)
            $fatal(1,"TB collision PC %h uPC %h R1 %h reads %d",pc,address,cpu.scratch[25],reads);
        $display("PASS %s with colliding P0 and system translations, mixed=%b delay=%0d",moval ? "MOVAL" : "MOVL",mixed,latency);
        $finish;
    end
endmodule
