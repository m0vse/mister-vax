// Public, ROM-independent arithmetic checks using VAX memory word order.
`timescale 1ns/1ps
module cvax_cfpa_tb;
    reg clk=0, reset=1, start=0, consume=0;
    reg [8:0] op;
    reg [63:0] a,b,limit=0;
    wire done;
    wire [63:0] value;
    wire [3:0] cc;
    wire [2:0] error;
    cvax_cfpa dut(.clk(clk),.reset(reset),.start(start),.consume(consume),
        .op(op),.a(a),.b(b),.limit(limit),.fu(1'b0),.carry(1'b1),
        .done(done),.value(value),.cc(cc),.error(error));
    always #5 clk=~clk;

    task check(input [8:0] opcode, input [63:0] src,dst,expected,
               input [3:0] flags, input [2:0] status);
        integer i;
        begin
            op=opcode; a=src; b=dst; start=1;
            @(negedge clk); start=0;
            for (i=0;i<130 && !done;i=i+1) @(negedge clk);
            repeat (3) begin
                if (!done || error!==status || (!status && (value!==expected || cc!==flags)))
                    $fatal(1,"op=%h a=%h b=%h got %h CC=%h error=%h",op,a,b,value,cc,error);
                @(negedge clk);
            end
            consume=1; @(negedge clk); consume=0;
        end
    endtask

    initial begin
        @(negedge clk); reset=0;
        // EMODF uses a 32-bit intermediate, truncates the fraction and
        // returns low integer bits even when V is set.
        limit='hb5;
        check('h54,'hbbb5433b,'hb55b43d5,64'h88003db2_00001397,0,0);
        check('h54,'hf1e4485b,'h2315ca94,64'h00000000_17407560,6,0);
        limit=0;
        check('h54,'hc880,'h4800,'h80000000,4,0);
        check('h54,'h4080,'h8000,0,0,2);
        check('h50,'hffff0001,0,0,5,0); // dirty zero, MOV preserves C
        check('h52,'h8000,0,0,0,2);
        check('h41,'h4080,'hc080,0,4,0);
        check('h43,'h4080,0,'hc080,8,0);
        check('h45,'h0080,'h4000,0,4,0); // FU clear
        check('h45,'h7f80,'h4100,0,0,4);
        check('h47,0,'h4080,0,0,3);
        check('h47,'h4140,'h4080,'haaab3faa,0,0); // 1/3
        check('h61,64'h5999f24f49aae294,64'h5999f24f49aa4694,64'h5998f24f49aae294,8,0);
        check('h67,'h4140,'h4080,64'haaabaaaaaaaa3faa,0,0);
        check('h147,'h4018,'h4000,64'h5555555555553ff5,0,0);
        check('h4b,'hc000,0,'hffffffff,8,0);
        check('h48,'h4400,0,'h80,10,0);
        check('h4e,'h01000001,0,'h00014c80,0,0); // halfway rounds up
        check('h6e,'h80000000,0,'hd000,8,0);
        check('h76,64'h00008000_00004080,0,'h00014080,0,0);
        check('h199,'h4080,0,'h4010,0,0);
        check('h133,'h4010,0,'h4080,0,0);
        $display("PASS CVAX floating-point formats, exceptions, rounding and stalls");
        $finish;
    end
endmodule
