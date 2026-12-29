// Absolute and interlocked queue operations with a stalled single-master RAM bus.
`timescale 1ns/1ps
module cvax_queue_tb;
    reg clk=0, reset=1, ready=0, mem_ready=1;
    reg [23:0] code;
    wire [31:0] pc, va, psl, wdata;
    wire [10:0] upc;
    wire request, unsupported, valid, writing, locked, retired;
    wire [1:0] size;
    reg [31:0] ram [0:15];
    wire [47:0] window = {24'h000003,code} >> (8*pc[2:0]);
    cvax_powerup cpu(.clk(clk),.reset(reset),.hold(1'b0),.ready(ready),
        .instruction(window),.mem_ready(mem_ready),.mem_parity(1'b0),.mem_rdata(ram[va[5:2]]),
        .clock_tick(1'b0),.irq_level(5'd0),.irq_vector(10'd0),.pc(pc),.psl(psl),.upc(upc),
        .mem_valid(valid),.mem_write(writing),.mem_size(size),.va(va),
        .mem_wdata(wdata),.mem_lock(locked),.request(request),
        .unsupported(unsupported),.retired(retired));
    task tick;
        begin
            #2 clk=1;
            #2 clk=0;
        end
    endtask
    task execute(input [7:0] op, input [31:0] entry, input [3:0] cc,
                 input [31:0] dest);
        integer n, acquisitions, releases;
        reg [31:0] saved;
        reg interlocked, removing;
        begin
            interlocked=op>=8'h5c;
            removing=interlocked ? op[1] : op[0];
            if (removing) code={8'h52,interlocked ? 8'h61 : 8'h60,op};
            else code={16'h6160,op};
            reset=1; ready=0; mem_ready=1;
            acquisitions=0; releases=0;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            cpu.rf[0]=entry;
            cpu.rf[1]='h1000;
            cpu.rf[2]='hface0000;
            ready=1;
            #1;
            for(n=0;n<160 && !unsupported;n=n+1) begin
                if (acquisitions != releases && !locked) $fatal(1,"lost interlock");
                if (valid) begin
                    if (size !== 2 || va[31:6] !== 'h40 || va[1:0] !== 0)
                        $fatal(1,"queue address %h size=%h",va,size);
                    if (locked) begin
                        if (va !== 'h1000 || writing !== (acquisitions != releases))
                            $fatal(1,"interlock sequence");
                        mem_ready=0;
                        saved=wdata;
                        tick();
                        if (retired || !locked || !valid || va !== 'h1000 || saved !== wdata)
                            $fatal(1,"unstable interlock");
                        mem_ready=1;
                        if (writing) releases=releases+1;
                        else acquisitions=acquisitions+1;
                    end else if (interlocked && va == 'h1000) $fatal(1,"unlocked header");
                    if (writing) ram[va[5:2]]=wdata;
                end
                tick();
            end
            if (pc !== 'h20040003 || upc !== 'h7fe || psl[3:0] !== cc || locked ||
                acquisitions != releases || acquisitions != (interlocked ? (cc[0] ? 1 : 2) : 0) ||
                (removing && cpu.rf[2] !== dest))
                $fatal(1,"op=%h uPC=%h PC=%h CC=%h locks=%d R2=%h",op,upc,pc,psl[3:0],acquisitions,cpu.rf[2]);
        end
    endtask
    initial begin
        ram[0]='h1000; ram[1]='h1000;
        execute('h0e,'h1010,4,0);
        if (ram[0]!=='h1010 || ram[1]!=='h1010 || ram[4]!=='h1000 || ram[5]!=='h1000)
            $fatal(1,"INSQUE absolute links");
        execute('h0f,'h1010,4,'h1010);
        if (ram[0]!=='h1000 || ram[1]!=='h1000) $fatal(1,"REMQUE absolute links");
        ram[0]=0; ram[1]=0;
        execute('h5c,'h1010,4,0);
        if (ram[0] !== 16 || ram[1] !== 16 || ram[4] !== -16 || ram[5] !== -16)
            $fatal(1,"insert head");
        execute('h5d,'h1020,0,0);
        if (ram[0] !== 16 || ram[1] !== 32 || ram[4] !== 16 || ram[5] !== -16 ||
            ram[8] !== -32 || ram[9] !== -16) $fatal(1,"insert tail");
        execute('h5e,0,0,'h1010);
        if (ram[0] !== 32 || ram[1] !== 32 || ram[9] !== -32) $fatal(1,"remove head");
        execute('h5f,0,4,'h1020);
        if (ram[0] !== 0 || ram[1] !== 0) $fatal(1,"remove tail");
        execute('h5e,0,6,'h1000);
        ram[0]=1;
        execute('h5c,'h1010,1,0);
        execute('h5f,0,3,'hface0000);
        if (ram[0] !== 1 || ram[1] !== 0) $fatal(1,"busy header modified");
        $display("PASS CVAX absolute and interlocked queues, stalls, empty and busy headers");
        $finish;
    end
endmodule
