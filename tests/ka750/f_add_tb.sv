module f_add_tb;
    reg clk=0;
    task advance;
        repeat(2) begin #1; clk=1; #1; clk=0; end
    endtask
    reg [31:0] a,b;
    reg subtract_a;
    wire [31:0] result;
    wire reserved,overflow,underflow;
    ka750_f_add dut(.*);
    task check(input [31:0] x,y,input sub,input [31:0] expected,input [2:0] flags);
        begin
            a=x;b=y;subtract_a=sub;advance();
            if({reserved,overflow,underflow,result}!=={flags,expected})
                $fatal(1,"a=%h b=%h sub=%b result=%h flags=%b",a,b,sub,result,{reserved,overflow,underflow});
        end
    endtask
    wire [31:0] value;
    wire byte_overflow;
    reg [1:0] mode=0;
    wire negative,zero;
    ka750_cvtfi convert(.operand(a),.mode(mode),.value(value),.overflow(byte_overflow),
                        .negative(negative),.zero(zero));
    task check_integer(input [1:0] kind,input [31:0] x,expected,input [2:0] nzv);
        begin
            mode=kind;a=x;#1;
            if({negative,zero,byte_overflow,value}!=={nzv,expected})
                $fatal(1,"CVTFI %d %h got %h NZV=%b",kind,a,value,{negative,zero,byte_overflow});
        end
    endtask
    task check_byte(input [31:0] x,expected,input ov);
        begin
            mode=0;a=x;#1;
            if({byte_overflow,value}!=={ov,expected})
                $fatal(1,"CVTFB %h got %h V=%b",a,value,byte_overflow);
        end
    endtask
    reg narrow_d;
    wire [31:0] product;
    wire product_overflow,product_underflow;
    ka750_f_product mul(.a(a),.b(b),.narrow_d(narrow_d),.result(product),
                        .overflow(product_overflow),.underflow(product_underflow));
    task check_product(input [31:0] x,y,input narrow,input [31:0] expected,input [1:0] flags);
        begin
            a=x;b=y;narrow_d=narrow;#1;
            if({product_overflow,product_underflow,product}!=={flags,expected})
                $fatal(1,"MULF/CVTDF %h %h narrow=%b result=%h flags=%b",a,b,narrow,product,{product_overflow,product_underflow});
        end
    endtask
    reg [7:0] extension;
    wire [31:0] integral,fraction;
    wire emod_v,emod_u;
    ka750_emodf emod(.clk(clk),.a(a),.b(b),.extension(extension),.integral(integral),
        .fraction(fraction),.overflow(emod_v),.underflow(emod_u));
    task check_emod(input [31:0] x,y,input [7:0] ext,input [31:0] whole,frac,input [1:0] flags);
        begin
            a=x;b=y;extension=ext;advance();
            if({integral,fraction,emod_v,emod_u}!=={whole,frac,flags})
                $fatal(1,"EMODF %h %h %h got %h %h %b",x,ext,y,integral,fraction,{emod_v,emod_u});
        end
    endtask
    reg [31:0] significand;
    wire [31:0] normalized;
    wire [4:0] distance;
    ka750_normalize normalize(significand,normalized,distance);
    initial begin
        for(integer i=0;i<32;i=i+1) begin
            significand=32'hffffffff>>i;
            #1;
            if(distance!==i[4:0] || normalized!==(significand<<i))
                $fatal(1,"normalize input=%h shift=%d result=%h",significand,distance,normalized);
        end
`ifdef EMOD_VECTORS
        `include "emod_vectors.vh"
`endif
        check('h4080,'h4080,0,'h4100,0);
        check('h4080,'h4080,1,0,0);
        check('h4100,'h4080,1,'hc080,0);
        check('h4080,'h3480,0,'h00014080,0);
        check('h4080,'hffff347f,0,'h4080,0);
        check('h4080,'h00014080,1,'h3500,0);
        check('h8000,0,0,0,4);
        check('hffff7fff,'hffff7fff,0,0,2);
        check('h0080,'h00010080,1,0,1);
        check('hffff007f,'h4080,0,'h4080,0);
        check('haaaaaaaa,'haaaaaaaa,0,'haaaaab2a,0);
        check('h55555555,'h55555555,0,'h555555d5,0);
        check_byte('h4080,1,0);
        check_byte('hffff407f,0,0);
        check_byte('hffff43ff,127,0);
        check_byte('h4400,128,1);
        check_byte('hc400,-128,0);
        check_byte('hc401,-129,1);
        check_byte('h4480,256,1);
        check_byte('h7fff,0,1);
        check_integer(1,'hffff47ff,32767,0);
        check_integer(1,'h4800,32768,5);
        check_integer(1,'hc800,-32768,4);
        check_integer(1,'h4880,65536,3);
        check_integer(2,'h40c0,1,0);
        check_integer(2,'hc0c0,-1,4);
        check_integer(2,'h5000,32'h80000000,5);
        check_integer(2,'hd000,32'h80000000,4);
        check_integer(2,'h5080,0,3);
        check_integer(3,'hffff3fff,0,2);
        check_integer(3,'h4000,1,0);
        check_integer(3,'hc000,-1,4);
        check_integer(3,'h40c0,2,0);
        check_integer(3,'hc0c0,-2,4);
        check_integer(3,'h7fff,0,3);
        check_product('h4080,'hc080,0,'hc080,0);
        check_product('h40c0,'h40c0,0,'h4110,0);
        check_product('h0080,'h4080,0,'h0080,0);
        check_product('h0080,'h0080,0,0,1);
        check_product('hffff7fff,'h4100,0,0,2);
        check_product(0,'hffff7fff,0,0,0);
        check_product('hc080,0,1,'hc080,0);
        check_product('h4080,'h8000,1,'h00014080,0);
        check_product('hffff40ff,'h8000,1,'h4100,0);
        check_product('hffff7fff,'h8000,1,0,2);
        check_emod('h40c0,'h40c0,0,2,'h3f80,0); // 1.5 * 1.5
        check_emod('hc0c0,'h40c0,0,-2,'hbf80,0);
        check_emod('h4080,'h4080,128,1,'h3480,0); // extension adds 2^-24
        check_emod('h4080,'h4080,1,1,0,0); // discarded before normalization
        check_emod(0,'h7fff,255,0,0,0);
        check_emod('h5000,'h4080,0,'h80000000,0,2);
        check_emod('hd000,'h4080,0,'h80000000,0,0);
        check_emod('h0080,'h0080,0,0,0,1);
        check_emod('h7fff,'h7fff,0,0,0,2);
        $display("PASS EMODF, VAX F add, subtract, multiply, rounding, CVTFB through CVTRFL, CVTDF and exceptions");
        $finish;
    end
endmodule
