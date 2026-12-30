// Exact F/D reference. Use a full integer product or integer quotient
// and remainder, independent of the fraction slices and trial subtracts.
module fp_muldiv_tb;
    reg clk=0, reset, advance, commit, precision_d, high_half, divide;
    reg [3:0] order;
    reg [31:0] mbus,wbus;
    wire valid,reserved,divzero,overflow,underflow;
    wire [31:0] result;
    ka750_fp_arithmetic dut(.emod_f(1'b0),.add_sub(1'b0),.subtract(1'b0),.to_int(1'b0),
        .int_overflow(),.from_int(1'b0),.int_size(2'b0),.convert(1'b0),
        .compare(1'b0),.compare_zero(),.*);

    task tick;
        begin #1;clk=1;#1;clk=0;#1;end
    endtask
    function automatic [63:0] pack(input bit sign,input [7:0] e,input [55:0] f);
        pack={f[15:0],f[31:16],f[47:32],sign,e,f[54:48]};
    endfunction
    integer count=0;
    task automatic check(input bit sa,sb,input [7:0] ea,eb,input [54:0] fa,fb);
        reg [55:0] a,b;
        reg [63:0] x,y,expected;
        reg [31:0] low_result;
        reg [112:0] numerator,denominator,magnitude;
        integer exponent,cycles,width;
        bit ov,uf,ro,dz;
        begin
            a={1'b1,fa}; b={1'b1,fb};
            width=precision_d ? 56 : 24;
            if(!precision_d) begin a[31:0]=0; b[31:0]=0; end
            x=pack(sa,ea,a); y=pack(sb,eb,b);
            if(divide) begin
                numerator={57'b0,b} << (width-(b>=a));
                denominator=a;
                exponent=128+eb-ea+(b>=a);
            end else begin
                numerator=a*b;
                denominator=113'd1 << (111-width+numerator[111]);
                exponent=ea+eb-129+numerator[111];
            end
            magnitude=numerator/denominator;
            if((numerator%denominator)*2>=denominator) magnitude=magnitude+1;
            if(magnitude[width]) begin magnitude=magnitude>>1; exponent=exponent+1; end
            ro=(ea==0 && sa) || (eb==0 && sb);
            dz=divide && ea==0 && !ro;
            ov=exponent>255 && ea!=0 && eb!=0;
            uf=exponent<=0 && ea!=0 && eb!=0;
            expected=ov || uf || !ea || !eb ? 0 : pack(sa^sb,exponent,magnitude<<(56-width));

            reset=1; commit=0; high_half=0; advance=1; tick(); reset=0;
            commit=1;
            if(precision_d) begin order=1; mbus=x[31:0]; tick(); end
            if(count%2) begin
                order=3; mbus=precision_d ? x[63:32] : x[31:0]; wbus=y[31:0]; tick();
                if(precision_d) begin order=6; wbus=y[63:32]; tick(); end
            end else begin
                order=1; mbus=precision_d ? x[63:32] : x[31:0]; tick();
                mbus=y[31:0]; tick();
                if(precision_d) begin mbus=y[63:32]; tick(); end
            end
            order=0; commit=0;
            for(cycles=0;cycles<90 && !valid;cycles=cycles+1) begin
                advance=cycles%4!=0;
                tick();
            end
            if({valid,reserved,divzero,overflow,underflow}!=={1'b1,ro,dz,ov,uf} ||
               result!==expected[31:0])
                $fatal(1,"D=%b div=%b A=%h B=%h got %h status %b expected %h %b",
                    precision_d,divide,x,y,result,{valid,reserved,divzero,overflow,underflow},expected,{ro,dz,ov,uf});
            low_result=result;
            high_half=1; #1;
            if(precision_d && result!==expected[63:32])
                $fatal(1,"D div=%b A=%h B=%h got high %h expected %h",divide,x,y,result,expected);
            if ($test$plusargs("vax_vectors"))
                $display("FPPAIR %h %h %h %h %h",8'h45+2*divide+32*precision_d,
                         x,y,{precision_d ? result : 32'b0,low_result},
                         reserved ? 2 : divzero ? 3 : overflow ? 4 : underflow ? 5 : 0);
            count=count+1;
        end
    endtask
    integer mode,e;
    initial begin
        for(mode=0;mode<4;mode=mode+1) begin
            {precision_d,divide}=mode;
            for(e=1;e<=255;e=e+1) begin
                check(0,0,e,129,0,0);
                check(1,1,128,e,'1,'1);
                check(e[0],e[1],e,256-e,{$urandom,$urandom},{$urandom,$urandom});
                check(e[2],e[3],e,e,{$urandom,$urandom},{$urandom,$urandom});
            end
            check(0,0,0,129,'1,0);
            check(0,1,129,0,0,0);
            check(0,1,0,0,0,0);
            check(0,0,129,0,0,'1);
        end
        $display("PASS FP750 F/D multiply and divide %0d exact integer comparisons with stalls",count);
        $finish;
    end
endmodule
