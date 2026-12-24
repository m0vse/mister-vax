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
module ka750_f_add(
    input [31:0] a,b,input subtract_a,
    output reg [31:0] result,output reserved,output reg overflow,underflow
);
    wire [7:0] ea=a[14:7],eb=b[14:7];
    wire [22:0] fa={a[6:0],a[31:16]},fb={b[6:0],b[31:16]};
    wire sa=a[15]^subtract_a,sb=b[15];
    assign reserved=(ea==0 && a[15]) || (eb==0 && b[15]);
    wire a_larger={ea,fa}>{eb,fb};
    wire sign=a_larger ? sa : sb;
    wire [7:0] hi=a_larger ? ea : eb,lo=a_larger ? eb : ea;
    wire [7:0] distance=hi-lo;
    wire [27:0] big={2'b01,(a_larger ? fa : fb),3'b0};
    wire [27:0] small_mantissa={2'b01,(a_larger ? fb : fa),3'b0};
    // A right shift must preserve whether any discarded bit was set,
    // including for an opposite-sign addition immediately below a tie.
    wire [27:0] shifted=small_mantissa>>distance;
    wire sticky=(shifted<<distance)!=small_mantissa;
    wire [27:0] aligned=lo==0 ? 0 : shifted | {27'b0,sticky};
    wire [27:0] sum=sa==sb ? big+aligned : big-aligned;
    wire [31:0] left_sum;
    wire [4:0] shift_count;
    ka750_normalize normalize_sum({sum[26:0],5'b0},left_sum,shift_count);
    reg [27:0] normalized;
    reg [24:0] rounded;
    integer exponent;
    always @* begin
        normalized=sum[27] ? sum>>1 : {1'b0,left_sum[31:5]};
        exponent={24'b0,hi}+(sum[27] ? 1 : 0)-(sum[27] ? 0 : {27'b0,shift_count});
        rounded={1'b0,normalized[26:3]}+normalized[2];
        if(rounded[24]) begin
            rounded=rounded>>1;
            exponent=exponent+1;
        end
        result=0;overflow=0;underflow=0;
        if(!reserved && hi!=0 && sum!=0) begin
            overflow=exponent>255;
            underflow=exponent<1;
            if(!overflow && !underflow)
                result={rounded[15:0],sign,exponent[7:0],rounded[22:16]};
        end
    end
endmodule

// CVTFB truncates toward zero. Retain the unmasked low longword for
// WBUS while computing V against the signed byte destination.
module ka750_cvtfb(input [31:0] operand, output [31:0] value, output overflow);
    wire [7:0] exp=operand[14:7];
    wire [31:0] significand={8'b0,1'b1,operand[6:0],operand[31:16]};
    wire [31:0] magnitude=exp>=152 ? significand<<(exp-8'd152) :
                                      significand>>(8'd152-exp);
    assign value=operand[15] ? -magnitude : magnitude;
    assign overflow=exp>136 || magnitude>(operand[15] ? 128 : 127);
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
module ka750_emodf(input [31:0] a,b,input [7:0] extension,
    output [31:0] integral,fraction,output overflow,underflow);
    wire [31:0] left={1'b1,a[6:0],a[31:16],extension};
    wire [23:0] right={1'b1,b[6:0],b[31:16]};
    wire [55:0] full=left*right;
    wire [31:0] mantissa=(a[14:7]==0 || b[14:7]==0) ? 0 : full[55:24];
    wire negative=a[15]^b[15];
    wire signed [9:0] power=$signed({2'b0,a[14:7]})+$signed({2'b0,b[14:7]})-10'sd256;
    wire [63:0] split=power<0 ? {32'b0,mantissa} :
                      power>=64 ? 0 : {32'b0,mantissa} << power[5:0];
    wire [31:0] whole=split[63:32];
    assign integral=negative ? -whole : whole;
    assign overflow=mantissa!=0 && (power>33 ||
                    (power==33 && mantissa[31]) ||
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
