// Small programs executed from POWERUP against the assembled control store.
// The unsupported opcode FF is a sentinel, never an instruction under test.
`timescale 1ns/1ps
module cvax_instruction_tb;
    reg clk=0, reset=1, ready=0, mem_ready=1;
    reg [95:0] stream;
    wire [31:0] pc, psl, va;
    wire [10:0] upc;
    wire request, unsupported, mem_valid, mem_write, retired;
    wire [1:0] mem_size;
    wire [47:0] instruction = stream >> (pc[3:0]*8);
    reg [31:0] left_data, right_data;
    integer reads;
    cvax_powerup dut(.clk(clk),.reset(reset),.hold(1'b0),.ready(ready),
        .instruction(instruction),.mem_ready(mem_ready),.mem_rdata(reads ? right_data : left_data),
        .irq_level(5'd0),.irq_vector(10'd0),.pc(pc),.psl(psl),.upc(upc),
        .mem_valid(mem_valid),.mem_write(mem_write),.mem_size(mem_size),.va(va),
        .request(request),.unsupported(unsupported),.retired(retired));
    task tick;
        begin
            #2 clk=1;
            #2 clk=0;
        end
    endtask
    task run(input [31:0] code, input integer bytes, input [31:0] r0,r1);
        integer n;
        begin
            stream={64'hffffffffffffffff,code};
            reset=1; ready=0; mem_ready=1; reads=0;
            tick();
            reset=0;
            for(n=0;n<40 && !request;n=n+1) tick();
            if (!request || pc !== 'h20040000) $fatal(1,"POWERUP");
            dut.rf[0]=r0;
            dut.rf[1]=r1;
            dut.rf[2]='hface0000;
            ready=1;
            #1;
            for(n=0;n<200 && !unsupported;n=n+1) begin
                if (mem_valid) begin
                    if (mem_write || mem_size !== 2 || va !== (reads ? r1 : r0))
                        $fatal(1,"read %0d VA=%h",reads,va);
                    mem_ready=0;
                    tick();
                    if (retired || !mem_valid || va !== (reads ? r1 : r0))
                        $fatal(1,"lost read during wait");
                    mem_ready=1;
                    tick();
                    reads=reads+1;
                end else tick();
            end
            if (pc !== 'h20040000+bytes || upc !== 'h7fe || unsupported !== 1)
                $fatal(1,"code=%h PC=%h uPC=%h",code,pc,upc);
        end
    endtask
    task compare(input [31:0] x,y, input [3:0] cc);
        begin
            left_data=x; right_data=y;
            run('hff6160d1,3,'h1000,'h1004);
            if (reads != 2 || psl[3:0] !== cc)
                $fatal(1,"CMPL %h %h reads=%d CC=%h",x,y,reads,psl[3:0]);
        end
    endtask
    task multiply(input signed [31:0] x,y);
        reg signed [63:0] product;
        begin
            product=x*y;
            run('h525150c5,4,x,y);
            if (dut.rf[2] !== product[31:0] || dut.rf[33] !== product[63:32] ||
                psl[1] !== (product[63:32] != {32{product[31]}}))
                $fatal(1,"MULL3 %h %h result=%h%h PSL=%h",x,y,dut.rf[33],dut.rf[2],psl);
        end
    endtask
    initial begin
        compare(5,5,4);
        compare(1,2,9);
        compare(-1,2,8);
        compare('h7fffffff,'h80000000,1);
        compare('h80000000,'h7fffffff,8);
        multiply(0,3);
        multiply(37,1234);
        multiply(-7,9);
        multiply(9,-7);
        multiply(-7,-9);
        multiply('h80000000,-1);
        multiply('h7fffffff,'h7fffffff);
        $display("PASS CVAX deferred compares with wait states and signed MULL3");
        $finish;
    end
endmodule
