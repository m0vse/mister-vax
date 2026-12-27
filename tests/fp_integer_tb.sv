// Reference conversion uses a 128-bit integer with one extra fractional bit.
// Exercise every F/D exponent, all four output modes and stalls during FIX.
module fp_integer_tb;
    reg clk=0, from_int=0, high_half=0, reset, advance, commit, precision_d;
    reg [1:0] int_size;
    reg [3:0] order;
    reg [31:0] mbus;
    wire valid,reserved,overflow,underflow,int_overflow;
    wire [31:0] result;
    ka750_fp_arithmetic dut(.emod_f(1'b0),.to_int(!from_int),.convert(1'b0),
        .add_sub(1'b1),.subtract(1'b0),.divide(1'b0),.compare(1'b0),
        .compare_zero(),.wbus(32'b0),.divzero(),.*);
    task tick;
        begin #1;clk=1;#1;clk=0;#1;end
    endtask
    integer count=0;
    task automatic check(input bit neg,input [7:0] e,input [54:0] fraction);
        reg [55:0] sig;
        reg [127:0] twice,absolute;
        reg [31:0] expected;
        integer width,cycles;
        bit ov;
        begin
            sig={1'b1,fraction};
            if(!precision_d) sig[31:0]=0;
            // VAX fraction = sig/2^56, exponent bias = 128.
            twice=e>=183 ? {72'b0,sig}<<(e-183) : {72'b0,sig}>>(183-e);
            absolute=(twice>>1)+(int_size==3 && twice[0]);
            width=int_size==0 ? 8 : int_size==1 ? 16 : 32;
            ov=absolute>((128'd1<<(width-1))-(neg ? 0 : 1));
            expected=neg ? -absolute[31:0] : absolute[31:0];
            reset=1;advance=1;commit=0;order=0;tick();reset=0;
            order=1;commit=1;mbus={sig[47:32],neg,e,sig[54:48]};tick();
            if(precision_d) begin
                mbus={sig[15:0],sig[31:16]};
                advance=0;tick();advance=1;tick();
            end
            commit=0;order=4;
            for(cycles=0;cycles<40 && !valid;cycles=cycles+1) begin
                advance=cycles%3!=0;
                tick();
            end
            if(valid!==1 || overflow!==0 || underflow!==0 || reserved!==(e==0 && neg) ||
               (e!=0 || !neg) && (int_overflow!==ov || result!==expected))
                $fatal(1,"D=%b size=%d neg=%b e=%d sig=%h got %h V=%b expected %h V=%b",
                       precision_d,int_size,neg,e,sig,result,int_overflow,expected,ov);
            count=count+1;
        end
    endtask
    // Encode the exact magnitude at D precision. Round to F once,
    // including carry into the exponent at the top of a binade.
    task automatic encode(input [31:0] raw);
        reg signed [31:0] source;
        reg [31:0] magnitude;
        reg [56:0] sig;
        reg [63:0] expected;
        integer bits,cycles;
        reg [7:0] e;
        begin
            case(int_size)
                0: source=$signed(raw[7:0]);
                1: source=$signed(raw[15:0]);
                default: source=raw;
            endcase
            magnitude=source<0 ? -source : source;
            bits=0;
            while((magnitude>>bits)!=0) bits=bits+1;
            e=128+bits;
            sig={25'b0,magnitude}<<(56-bits);
            if(!precision_d) begin
                sig=sig+57'h80000000;
                if(sig[56]) begin sig=sig>>1; e=e+1; end
                sig[31:0]=0;
            end
            expected=magnitude==0 ? 0 :
                {sig[15:0],sig[31:16],sig[47:32],source[31],e,sig[54:48]};
            reset=1;advance=1;commit=0;order=0;high_half=0;tick();reset=0;
            order=1;commit=1;mbus=raw;tick();
            commit=0;order=4;
            for(cycles=0;cycles<40 && !valid;cycles=cycles+1) begin
                advance=cycles%3!=0;
                tick();
            end
            if(valid!==1 || overflow!==0 || underflow!==0 || reserved!==0 || result!==expected[31:0])
                $fatal(1,"D=%b size=%d input=%h got %h expected %h",precision_d,int_size,raw,result,expected);
            high_half=1;#1;
            if(precision_d && result!==expected[63:32])
                $fatal(1,"input=%h high=%h expected %h",raw,result,expected[63:32]);
            count=count+1;
        end
    endtask
    integer mode,exponent;
    initial begin
        for(mode=0;mode<8;mode=mode+1) begin
            {precision_d,int_size}=mode[2:0];
            for(exponent=0;exponent<256;exponent=exponent+1) begin
                check(0,exponent,0);
                check(1,exponent,0);
                check(0,exponent,'1);
                check(1,exponent,'1);
                check(exponent[0],exponent,{$urandom,$urandom});
            end
        end
        $display("PASS FP750 F/D to signed integers %0d comparisons with stalls",count);
        count=0;
        from_int=1;
        for(mode=0;mode<8;mode=mode+1) if(mode[1:0]!=3) begin
            {precision_d,int_size}=mode[2:0];
            for(exponent=0;exponent<32;exponent=exponent+1) begin
                encode(1<<exponent);
                encode(-(1<<exponent));
                encode((1<<exponent)-1);
                encode(-(1<<exponent)+1);
            end
            repeat(1024) encode($urandom);
        end
        $display("PASS FP750 signed integers to F/D %0d comparisons with stalls",count);
        $finish;
    end
endmodule
