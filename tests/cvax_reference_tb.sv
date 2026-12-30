// Replay architectural states exported by the checked KA750 arithmetic tests.
// Code starts at 4. The PC, registers and data window
// are seeded. The CVAX executes its own microcode and addressing modes.
module cvax_reference_tb;
    reg clk=0,reset=1,ready=0;
    reg [31:0] code,r2,expected2,expected3,next_pc;
    reg [63:0] initial_mem,expected_mem,mem;
    reg [3:0] initial_cc;
    reg [3:0] cc;
    wire [31:0] pc,psl,va,wdata;
    wire [1:0] size;
    wire request,unsupported,valid,writing;
    wire [47:0] window = {16'b0,code} >> ((pc-4)*8);
    wire [31:0] rdata = (mem >> (va[2:0]*8)) &
                        (size==0 ? 32'hff : size==1 ? 32'hffff : 32'hffffffff);
    cvax_powerup cpu(.clk(clk),.reset(reset),.hold(1'b0),.ready(ready),
        .instruction(window),.mem_ready(1'b1),.mem_parity(1'b0),.mem_rdata(rdata),
        .clock_tick(1'b0),.irq_level(5'd0),.irq_vector(10'd0),.pc(pc),.psl(psl),
        .mem_valid(valid),.mem_write(writing),.mem_size(size),.va(va),
        .mem_wdata(wdata),.request(request),.unsupported(unsupported));
    task tick;
        begin #2 clk=1; #2 clk=0; #1; end
    endtask
    integer fd,n,fields,k,total=0,failures=0;
    reg [255:0] seen=0;
    task replay;
        reg [7:0] reads,writes,lanes,expected_lanes;
        integer offset;
        begin
            reset=1; ready=0; tick(); reset=0;
            for (n=0;n<40 && !request;n=n+1) tick();
            if (!request) $fatal(1,"POWERUP");
            mem=initial_mem;
            reads=0; writes=0;
            // R3 or a PC-relative operand in the eight-byte data window.
            offset=code[4:1]==11 ? code[23:16]-9 : code[31:24]-8;
            expected_lanes=offset<0 ? 0 : ((1<<(1<<code[6:5]))-1)<<offset;
            cpu.rf[15]=4;
            // INTEGER.DIVIDE clears W3 by subtracting it from itself.
            // Four-state simulation needs a known value for that subtraction.
            cpu.rf[35]=~initial_mem[31:0];
            cpu.rf[2]=r2;
            cpu.rf[3]=initial_mem[31:0];
            cpu.rf[43][3:0]=initial_cc;
            ready=1; #1;
            for (n=0;n<300 && !unsupported && ready;n=n+1) begin
                // DEC.NEXT can commit the result on the next opcode fetch.
                if (n>0 && request && cpu.iid && !cpu.load_id) begin ready=0; #1; end
                if (valid) begin
                    if (va<16 || va+(1<<size)>24 || size>2) $fatal(1,"vector %d VA %h",total,va);
                    lanes=((1<<(1<<size))-1)<<(va-16);
                    if (|(lanes & (writing ? writes : reads)))
                        $fatal(1,"duplicate access in vector %0d",total);
                    if (writing) writes=writes | lanes;
                    else reads=reads | lanes;
                    if (writing) for (k=0;k<(1<<size);k=k+1)
                        mem[(va-16+k)*8+:8]=wdata[k*8+:8];
                end
                tick();
            end

            if (reads!==expected_lanes || writes!==((code[4:0]==17 || code[4:0]==19) ? 0 : expected_lanes))
                $fatal(1,"vector %0d read %h wrote %h expected %h",total,reads,writes,expected_lanes);
            if (unsupported!==0 || n==300 || {pc,cpu.rf[2],cpu.rf[3],mem,psl[3:0]} !==
                {next_pc,expected2,expected3,expected_mem,cc}) begin
                failures=failures+1;
                $display("vector %0d code %h CVAX PC %h R2 %h R3 %h RAM %h NZVC %h KA750 %h %h %h %h %h",
                         total,code,pc,cpu.rf[2],cpu.rf[3],mem,psl[3:0],next_pc,expected2,expected3,expected_mem,cc);
            end
            seen[code[7:0]]=1;
        end
    endtask
    initial begin
        fd=$fopen("build/cvax/reference.vec","r");
        if (!fd) $fatal(1,"missing KA750 vectors");
        while (!$feof(fd)) begin
            fields=$fscanf(fd,"VAXVECTOR %h %h %h %h %h %h %h %h %h\n",
                code,r2,initial_mem,initial_cc,expected2,expected3,expected_mem,cc,next_pc);
            if (fields!=9 || ^{code,r2,initial_mem,initial_cc,expected2,expected3,expected_mem,cc,next_pc}===1'bx) $fatal(1,"bad vector %d",total);
            total=total+1;
            replay();
        end
        $fclose(fd);
        if (failures || total<526 || $countones(seen)<43) $fatal(1,"%0d failures in %0d vectors",failures,total);
        $display("PASS CVAX/KA750 architectural comparison: %0d vectors across %0d opcodes",total,$countones(seen));
        $finish;
    end
endmodule
