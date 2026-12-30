// Compare F/D add and subtract against exact signed integers. Scale
// every D significand by 2**exponent, retaining even the lowest bit
// of the smaller operand across the entire exponent range.
module fp_add_tb;
    reg clk=0, reset=0, advance=1, commit=0, precision_d, high_half, subtract;
    reg [3:0] order;
    reg [31:0] mbus,wbus;
    wire valid,reserved,overflow,underflow;
    wire [31:0] result;
    ka750_fp_arithmetic dut(.emod_f(1'b0),.add_sub(1'b1),.divide(1'b0),.to_int(1'b0),.int_overflow(),.from_int(1'b0),.int_size(2'b0),.convert(1'b0),.compare(1'b0),.compare_zero(),.divzero(),.*);

    task tick;
        begin #1;clk=1;#1;clk=0;#1;end
    endtask
    function automatic [63:0] pack(input bit sign,input [7:0] e,input [55:0] f);
        pack={f[15:0],f[31:16],f[47:32],sign,e,f[54:48]};
    endfunction
    integer count=0;
    task check(input bit sa,sb,input [7:0] ea,eb,input [54:0] fa,fb);
        reg [55:0] a,b;
        reg [63:0] x,y,expected;
        reg [31:0] low_result;
        reg signed [312:0] ax,bx,total;
        reg [312:0] magnitude;
        reg [56:0] rounded;
        integer exponent,cycles,align_cycles,norm_cycles;
        bit ov,uf;
        begin
            a={1'b1,fa}; b={1'b1,fb};
            if(!precision_d) begin a[31:0]=0; b[31:0]=0; end
            x=pack(sa,ea,a); y=pack(sb,eb,b);
            ax=ea==0 ? 0 : ({257'b0,a})<<ea;
            bx=eb==0 ? 0 : ({257'b0,b})<<eb;
            total=((sa^subtract) ? -ax : ax)+(sb ? -bx : bx);
            magnitude=total<0 ? -total : total;
            exponent=256;
            while(exponent>0 && !magnitude[55+exponent]) exponent=exponent-1;
            // Round the exact magnitude once at the destination precision.
            if(exponent>0)
                magnitude=magnitude+(313'd1<<(exponent+(precision_d ? 0 : 32)-1));
            rounded=magnitude>>exponent;
            if(rounded[56]) begin rounded=rounded>>1; exponent=exponent+1; end
            if(!precision_d) rounded[31:0]=0;
            ov=exponent>255;
            uf=exponent==0 && total!=0;
            expected=ov || uf || total==0 ? 0 : pack(total<0,exponent,rounded);

            reset=1; commit=0; high_half=0; advance=1; tick(); reset=0;
            commit=1;
            if(precision_d) begin order=1; mbus=x[31:0]; tick(); end
            order=3; mbus=precision_d ? x[63:32] : x[31:0]; wbus=y[31:0]; tick();
            if(precision_d) begin order=6; wbus=y[63:32]; tick(); end
            order=0; commit=0;
            align_cycles=0; norm_cycles=0;
            for(cycles=0;cycles<40 && !valid;cycles=cycles+1) begin
                advance=cycles%4!=0;
                if(advance && dut.adder.state==dut.adder.NORMALIZE) norm_cycles=norm_cycles+1;
                if(advance && dut.adder.state==dut.adder.ALIGN) align_cycles=align_cycles+1;
                tick();
            end
            if(norm_cycles<1 || norm_cycles>8)
                $fatal(1,"unexpected enabled normalization clocks %d",norm_cycles);
            if(align_cycles!=1) $fatal(1,"expected one enabled alignment clock, got %d",align_cycles);
            if(valid!==1 || reserved!==0 || overflow!==ov || underflow!==uf || result!==expected[31:0])
                $fatal(1,"D=%b sub=%b A=%h B=%h got %h status %b expected %h %b",
                       precision_d,subtract,x,y,result,{valid,reserved,overflow,underflow},expected,{ov,uf});
            low_result=result;
            high_half=1; #1;
            if(precision_d && result!==expected[63:32])
                $fatal(1,"D sub=%b A=%h B=%h got high %h expected %h",subtract,x,y,result,expected);
            if ($test$plusargs("vax_vectors"))
                $display("FPPAIR %h %h %h %h %h",8'h41+2*subtract+32*precision_d,
                         x,y,{precision_d ? result : 32'b0,low_result},
                         overflow ? 4 : underflow ? 5 : 0);
            count=count+1;
        end
    endtask
    integer mode,gap;
    initial begin
        for(mode=0;mode<4;mode=mode+1) begin
            {precision_d,subtract}=mode;
            for(gap=0;gap<255;gap=gap+1) begin
                check(0,0,255,255-gap,0,0);
                check(1,0,255-gap,255,'1,0);
                check(gap[0],gap[1],255,255-gap,{$urandom,$urandom},{$urandom,$urandom});
                check(gap[2],gap[3],255-gap,255,{$urandom,$urandom},{$urandom,$urandom});
            end
            // Force cancellation at every retained fraction position.
            for(gap=0;gap<55;gap=gap+1) begin
                check(0,!subtract,129,129,55'd1<<gap,0);
                check(0,!subtract,129,129,0,55'd1<<gap);
            end
            check(0,!subtract,1,1,1,0);
            check(0,!subtract,129,129,0,'1);
            check(0,!subtract,130,129,0,'1);
            check(0,0,0,0,'1,'1);
        end
        $display("PASS FP750 F/D add and subtract %0d exact integer comparisons with stalls",count);
        $finish;
    end
endmodule
