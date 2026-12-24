// Five conditional shifts normalize a nonzero significand. The zero
// result is handled by the caller and has no meaningful exponent.
module ka750_normalize(input [31:0] value, output [31:0] normalized,
                       output [4:0] distance);
    wire [31:0] stage [0:5];
    assign stage[0]=value;
    genvar i;
    generate for(i=0;i<5;i=i+1) begin : shifts
        localparam integer WIDTH=16>>i;
        assign distance[4-i]=~|stage[i][31 -: WIDTH];
        assign stage[i+1]=distance[4-i] ? stage[i]<<WIDTH : stage[i];
    end endgenerate
    assign normalized=stage[5];
endmodule

// VAX F_floating. The sign and excess-128 exponent are in the low
// word, followed by 23 fraction bits in VAX word order. Round a tie
// away from zero. Arithmetic exceptions are separate from the data.
module ka750_f_add(input clk,
    input [31:0] a,b,input subtract_a,
    output reg [31:0] result,output reg reserved,output reg overflow,underflow
);
    wire [7:0] ea=a[14:7],eb=b[14:7];
    wire [22:0] fa={a[6:0],a[31:16]},fb={b[6:0],b[31:16]};
    wire sa=a[15]^subtract_a,sb=b[15];
    wire reserved_in=(ea==0 && a[15]) || (eb==0 && b[15]);
    wire a_larger={ea,fa}>{eb,fb};
    wire sign_in=a_larger ? sa : sb;
    wire [7:0] hi=a_larger ? ea : eb,lo=a_larger ? eb : ea;
    wire [7:0] distance=hi-lo;
    wire [27:0] big={2'b01,(a_larger ? fa : fb),3'b0};
    wire [27:0] small_mantissa={2'b01,(a_larger ? fb : fa),3'b0};
    // A right shift must preserve whether any discarded bit was set,
    // including for an opposite-sign addition immediately below a tie.
    wire [27:0] shifted=small_mantissa>>distance;
    wire sticky=(shifted<<distance)!=small_mantissa;
    wire [27:0] aligned=lo==0 ? 0 : shifted | {27'b0,sticky};
    // Capture aligned operands before the add/subtract and normalize
    // the registered sum in the next host cycle.
    reg [27:0] large_q,small_q,sum;
    reg same_sign_q,sign_q,reserved_q,sign;
    reg [7:0] hi_q,exponent_base;
    always @(posedge clk) begin
        large_q<=big;
        small_q<=aligned;
        same_sign_q<=sa==sb;
        {reserved_q,sign_q,hi_q}<={reserved_in,sign_in,hi};
        sum<=same_sign_q ? large_q+small_q : large_q-small_q;
        {reserved,sign,exponent_base}<={reserved_q,sign_q,hi_q};
    end
    wire [31:0] left_sum;
    wire [4:0] shift_count;
    ka750_normalize normalize_sum({sum[26:0],5'b0},left_sum,shift_count);
    reg [27:0] normalized;
    reg [24:0] rounded;
    integer exponent;
    always @* begin
        normalized=sum[27] ? sum>>1 : {1'b0,left_sum[31:5]};
        exponent={24'b0,exponent_base}+(sum[27] ? 1 : 0)-(sum[27] ? 0 : {27'b0,shift_count});
        rounded={1'b0,normalized[26:3]}+normalized[2];
        if(rounded[24]) begin
            rounded=rounded>>1;
            exponent=exponent+1;
        end
        result=0;overflow=0;underflow=0;
        if(!reserved && exponent_base!=0 && sum!=0) begin
            overflow=exponent>255;
            underflow=exponent<1;
            if(!overflow && !underflow)
                result={rounded[15:0],sign,exponent[7:0],rounded[22:16]};
        end
    end
endmodule

// Opcodes 48..4B select byte, word, longword or rounded longword.
// Keep one extra low bit so CVTRFL rounds a half away from zero.
// The WBUS supplies the low longword even on signed destination overflow.
module ka750_cvtfi(input [31:0] operand, input [1:0] mode,
    output [31:0] value, output overflow, negative, zero);
    wire [7:0] exp=operand[14:7];
    wire sign=operand[15];
    wire [32:0] significand={9'b0,1'b1,operand[6:0],operand[31:16]};
    wire [32:0] scaled=exp>=151 ? significand<<(exp-8'd151) :
                                  significand>>(8'd151-exp);
    wire increment=mode==3 && scaled[0];
    // -(x+1) = ~x. Combine rounding and two's complement in one adder.
    assign value=(scaled[32:1] ^ {32{sign}}) + {31'b0,sign ^ increment};
    assign overflow=exp>160 || (mode==0 ? scaled[32:1]>(sign ? 128 : 127) :
                    mode==1 ? scaled[32:1]>(sign ? 32768 : 32767) :
                    scaled[32:1]>(sign ? 32'h80000000 : 32'h7fffffff));
    assign negative=mode==0 ? value[7] : mode==1 ? value[15] : value[31];
    assign zero=mode==0 ? value[7:0]==0 : mode==1 ? value[15:0]==0 : value==0;
endmodule

// Both D and F use the same excess-128 exponent. In CVTDF the second
// longword carries the discarded fraction, most significant word first.
module ka750_f_product(input [31:0] a,b,input narrow_d,
    output [31:0] result,output overflow,underflow);
    wire [23:0] ma={1'b1,a[6:0],a[31:16]},mb={1'b1,b[6:0],b[31:16]};
    wire [47:0] product=ma*mb;
    wire [24:0] fraction=narrow_d ? {ma,b[15]} :
                         product[47] ? product[47:23] : product[46:22];
    wire [24:0] rounded={1'b0,fraction[24:1]}+fraction[0];
    wire [9:0] exponent={2'b0,a[14:7]} + rounded[24] +
        (narrow_d ? 10'b0 : {2'b0,b[14:7]}-10'd129+product[47]);
    wire zero=a[14:7]==0 || (!narrow_d && b[14:7]==0);
    wire negative=a[15] ^ (!narrow_d && b[15]);
    assign underflow=!zero && (exponent[9] || exponent==0);
    assign overflow=!zero && !exponent[9] && exponent[8];
    assign result=zero || underflow || overflow ? 0 :
        {rounded[15:0],negative,exponent[7:0],rounded[22:16]};
endmodule

// EMODF. Append the extension byte to the first significand. The
// intermediate fraction is truncated to 32 bits before normalization.
// Split at the binary point before rounding the fractional destination.
module ka750_emodf(input clk,input [31:0] a,b,input [7:0] extension,
    output [31:0] integral,fraction,output overflow,underflow);
    wire [31:0] left={1'b1,a[6:0],a[31:16],extension};
    wire [23:0] right={1'b1,b[6:0],b[31:16]};
    wire [55:0] full=left*right;
    wire [31:0] mantissa_in=(a[14:7]==0 || b[14:7]==0) ? 0 : full[55:24];
    wire negative_in=a[15]^b[15];
    wire signed [9:0] power_in=$signed({2'b0,a[14:7]})+$signed({2'b0,b[14:7]})-10'sd256;
    reg [31:0] product_q;
    reg signed [9:0] power_q,power;
    reg sign_q,negative,nonzero,high_bit;
    reg [63:0] split;
    always @(posedge clk) begin
        {sign_q,power_q,product_q}<={negative_in,power_in,mantissa_in};
        {negative,power,nonzero,high_bit}<={sign_q,power_q,|product_q,product_q[31]};
        split<=power_q<0 ? {32'b0,product_q} :
               power_q>=64 ? 0 : {32'b0,product_q} << power_q[5:0];
    end
    wire [31:0] whole=split[63:32];
    assign integral=negative ? -whole : whole;
    assign overflow=nonzero && (power>33 ||
                    (power==33 && high_bit) ||
                    whole>(negative ? 32'h80000000 : 32'h7fffffff));
    wire [31:0] norm;
    wire [4:0] shift_count;
    ka750_normalize normalize_fraction(split[31:0],norm,shift_count);
    integer exp;
    reg [24:0] rounded;
    always @* begin
        exp=128+(power<0 ? $signed({{22{power[9]}},power}) : 0)-$signed({27'b0,shift_count});
        rounded={1'b0,norm[31:8]}+norm[7];
        if(rounded[24]) begin
            rounded=rounded>>1;
            exp=exp+1;
        end
    end
    assign underflow=norm!=0 && exp<1;
    assign fraction=norm==0 || underflow ? 0 :
                    {rounded[15:0],negative,exp[7:0],rounded[22:16]};
endmodule
