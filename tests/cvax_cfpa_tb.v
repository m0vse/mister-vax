// Public, ROM-independent arithmetic checks using VAX memory word order.
`timescale 1ns/1ps
module cvax_cfpa_tb;
    reg clk=0, reset=1, start=0, consume=0;
    reg [8:0] op;
    reg [63:0] a,b,limit=0;
    reg fu=0, poly_init=0;
    wire [31:0] emod_high;
    wire done;
    wire [63:0] value;
    wire [3:0] cc;
    wire [2:0] error;
    cvax_cfpa dut(.clk(clk),.reset(reset),.start(start),.consume(consume),
        .op(op),.a(a),.b(b),.limit(limit),.poly_init(poly_init),.emod_high(emod_high),.fu(fu),.carry(1'b1),
        .done(done),.value(value),.cc(cc),.error(error));
    always #5 clk=~clk;

    task check(input [8:0] opcode, input [63:0] src,dst, input [95:0] expected,
               input [3:0] flags, input [2:0] status);
        integer i;
        begin
            op=opcode; a=src; b=dst; start=1;
            @(negedge clk); start=0;
            for (i=0;i<130 && !done;i=i+1) @(negedge clk);
            repeat (3) begin
                if (!done || error!==status || (!status && ({emod_high,value}!==expected || cc!==flags)))
                    $fatal(1,"op=%h a=%h b=%h got %h expected %h CC=%h error=%h",op,a,b,{emod_high,value},expected,cc,error);
                @(negedge clk);
            end
            consume=1; @(negedge clk); consume=0;
        end
    endtask

    integer fd,fields,pairs=0;
    reg [8:0] operation;
    reg [63:0] lhs,rhs,result;
    reg [2:0] status;
    initial begin
        @(negedge clk); reset=0;
        if ($test$plusargs("fp_pairs")) begin
            fu=1;
            fd=$fopen("build/cvax/pairs.vec","r");
            if (!fd) $fatal(1,"missing FP750 pairs");
            while (!$feof(fd)) begin
                fields=$fscanf(fd,"FPPAIR %h %h %h %h %h\n",operation,lhs,rhs,result,status);
                if (fields!=5 || ^{operation,lhs,rhs,result,status}===1'bx) $fatal(1,"bad pair %0d",pairs);
                check(operation,lhs,rhs,result,{result[15],result==0,2'b00},status);
                pairs=pairs+1;
            end
            $fclose(fd);
            if (pairs<8632) $fatal(1,"missing FP750 coverage %0d",pairs);
            $display("PASS CVAX/FP750 F/D arithmetic %0d pairs",pairs);
            $finish;
        end
        // D extends by eight bits, G by the top eleven bits of a word.
        limit='h80;
        check('h74,'h4080,'h4080,96'h2480_00000001,0,0);
        limit='h8000;
        check('h154,'h4010,'h4010,96'h3cc0_00000001,0,0);
        limit=31;
        check('h154,'h4010,'h4010,1,4,0);
        // One low fraction bit survives cancellation at full precision.
        limit='hc080;
        check('h75,64'h0001000000004080,'h4080,'h2500,0,0);
        limit='hc010;
        check('h155,64'h0001000000004010,'h4010,'h3cd0,0,0);
        // Nontrivial products and Horner steps checked against SIMH VAX.
        limit='h31;
        check('h74,64'hbcf2267485beb97b,64'hd5297438cd943b5d,96'hf1ad1bf9ec71b459_00000000,8,0);
        limit='hc484;
        check('h154,64'hc0d335b57468bf23,64'hea2714d2b9be3feb,96'h97c5779bdb24bf00_00000000,8,0);
        limit=64'h3e619eb985e147f3;
        check('h75,64'h71af566eeb38c517,64'h11d891231bceb983,64'hcc86123085f547f3,0,0);
        limit=64'h9d834c5e8535c044;
        check('h155,64'h838d1df5256d3fb2,64'h5690e4e989e440fd,64'hb86015956e0840a0,0,0);
        limit='h8000;
        check('h75,'h4080,'h4080,0,0,2);
        check('h155,'h4010,'h4010,0,0,2);
        limit=0;
        check('h75,'h7f80,'h4100,0,0,4);
        check('h155,'h7ff0,'h4020,0,0,4);
        fu=1;
        check('h74,'h0080,'h4000,0,0,5);
        check('h154,'h0010,'h4000,0,0,5);
        fu=0;
        poly_init=1;
        limit=31;
        check('h75,'h4080,0,0,4,0);
        check('h155,'h4010,0,0,4,0);
        limit=32;
        check('h75,'h4080,0,0,0,2);
        check('h155,'h4010,0,0,0,2);
        poly_init=0;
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
