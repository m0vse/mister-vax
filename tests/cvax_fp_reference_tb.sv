// Execute the checked KA750 EMOD and POLY cases with CVAX microcode.
module cvax_fp_reference_tb;
    reg clk=0,reset=1,ready=0;
    reg [47:0] code;
    reg [55:0] stream;
    reg [31:0] a,b,r0,r1,r2,r3,next_pc;
    reg [7:0] extension;
    reg [3:0] cc;
    reg [31:0] ram[0:63];
    wire [31:0] pc,psl,va,wdata;
    wire [1:0] size;
    wire request,unsupported,valid,writing;
    wire [47:0] window=stream >> ((pc-4)*8);
    wire poly=code[0], dbl=code[5];
    wire mem_int=code[37], mem_frac=code[45];
    cvax_powerup cpu(.clk(clk),.reset(reset),.hold(1'b0),.ready(ready),
        .instruction(window),.mem_ready(1'b1),.mem_parity(1'b0),.mem_rdata(ram[va[7:2]]),
        .clock_tick(1'b0),.irq_level(5'd0),.irq_vector(10'd0),.pc(pc),.psl(psl),
        .mem_valid(valid),.mem_write(writing),.mem_size(size),.va(va),
        .mem_wdata(wdata),.request(request),.unsupported(unsupported));
    task tick;
        begin #2 clk=1; #2 clk=0; #1; end
    endtask
    integer fd,n,fields,total=0;
    task replay;
        reg [2:0] writes;
        begin
            reset=1; ready=0; tick(); reset=0;
            for (n=0;n<40 && !request;n=n+1) tick();
            if (!request) $fatal(1,"POWERUP");
            stream={8'h57,code};
            if (poly) stream[39:32]=8'h57;
            cpu.rf[15]=4;
            cpu.rf[43][3:0]=15;
            for(n=0;n<6;n=n+1) cpu.rf[n]='h55550018+n;
            if (poly) begin
                cpu.rf[6]=a; cpu.rf[7]=b; cpu.rf[8]=128;
                for(n=32;n<=40;n=n+1) ram[n]=0;
                ram[32]='h4080; ram[32+(1<<dbl)]='h4100; ram[32+(2<<dbl)]='h4140;
            end else begin
                cpu.rf[2]=a; cpu.rf[3]=0; cpu.rf[4]=b; cpu.rf[5]=0;
                cpu.rf[6]=mem_int ? 128 : 'h1234;
                cpu.rf[8]=mem_frac ? 160 : 'h9876;
                cpu.rf[9]='h4321; cpu.rf[10]=extension;
                ram[32]=123; ram[40]=234; ram[41]=345;
            end
            writes=0; ready=1; #1;
            for(n=0;n<1000 && !unsupported;n=n+1) begin
                if (valid) begin
                    if (size!==2 || va[1:0] || va<128 || va>164) $fatal(1,"bad FP address %h",va);
                    if (writing) begin
                        if (poly || (va!=128 && va!=160 && va!=164)) $fatal(1,"FP store %h",va);
                        writes=writes+1;
                        ram[va[7:2]]=wdata;
                    end
                end
                tick();
            end
            if (n==1000 || cpu.upc!=='h7fe || pc!==next_pc || psl[3:0]!==cc)
                $fatal(1,"FP vector %0d %h uPC %h PC %h CC %h expected %h",total,code,cpu.upc,pc,psl[3:0],cc);
            if (poly) begin
                if ({cpu.rf[0],cpu.rf[1],cpu.rf[2],cpu.rf[3]}!=={r0,r1,r2,r3} ||
                    (dbl && {cpu.rf[4],cpu.rf[5]}!==0))
                    $fatal(1,"POLY %0d %h R0-R3 %h %h %h %h",total,code,cpu.rf[0],cpu.rf[1],cpu.rf[2],cpu.rf[3]);
            end else if ((mem_int ? ram[32] : cpu.rf[6])!==r0 ||
                         (mem_frac ? ram[40] : cpu.rf[8])!==r1 ||
                         (dbl && (mem_frac ? ram[41] : cpu.rf[9])!==r2) ||
                         writes!==mem_int+mem_frac*(1+dbl))
                $fatal(1,"EMOD %0d %h destinations",total,code);
        end
    endtask
    initial begin
        fd=$fopen("build/cvax/decimal.vec","r");
        if (!fd) $fatal(1,"missing KA750 decimal vectors");
        while (!$feof(fd)) begin
            fields=$fscanf(fd,"FPVECTOR %h %h %h %h %h %h %h %h %h %h\n",
                code,a,b,extension,r0,r1,r2,r3,cc,next_pc);
            if (fields!=10 || ^{code,a,b,extension,r0,r1,r2,r3,cc,next_pc}===1'bx)
                $fatal(1,"bad vector %0d",total);
            total=total+1;
            replay();
        end
        $fclose(fd);
        if (total<43) $fatal(1,"missing FP vectors");
        $display("PASS CVAX/KA750 EMODF/D and POLYF/D %0d vectors",total);
        $finish;
    end
endmodule
