// Functional CVAX floating point accelerator. The E-box presents operands
// in VAX word order and waits at FPA.DATA. The internal binary point is
// below bit 58, with three extra bits for D-format rounding.
module cvax_cfpa (
    input wire clk,reset,start,consume,
    input wire [8:0] op,
    input wire [63:0] a,b,limit,
    input wire fu,carry,poly_init,
    output reg [31:0] emod_high,
    output wire done,
    output reg [63:0] value,
    output reg [3:0] cc,
    output reg [2:0] error
);
    localparam IDLE=0, NORMAL=1, ROUND=2, DIVIDE=3, RESULT=4, PACK=5, ACB=6, SPLIT=7,
               POLY_ALIGN=8, POLY_SUM=9, EXT_NORMAL=10;
    reg [3:0] state;
    assign done=state==RESULT;
    wire g=op[8] && op[7:0]!=8'h99;
    wire d=!op[8] && op[5];
    wire [4:0] code=op[8] && (op[7:0]==8'h99 || op[7:0]==8'h33) ? 5'h16 : op[4:0];
    wire from_int=code>=12 && code<=14;
    wire acb=code==15;
    wire emod=code==20;
    wire two=emod || acb || code<8 || code==17;
    wire to_int=code>=8 && code<=11;
    wire out_g=op[8] && op[7:0]!=8'h33;
    wire out_d=!op[8] && (code==22 ? !d : d);
    wire [10:0] xa=g ? a[14:4] : {3'b0,a[14:7]};
    wire [10:0] xb=g ? b[14:4] : {3'b0,b[14:7]};
    wire signed [12:0] bias=g ? 13'sd1025 : 13'sd129;
    wire signed [12:0] ea=$signed({2'b0,xa})-bias;
    wire signed [12:0] eb=$signed({2'b0,xb})-bias;
    function automatic [55:0] unpack_frac(input [54:0] v,input is_g,is_d);
        unpack_frac=is_g ? {1'b1,v[3:0],v[22:7],v[38:23],v[54:39],3'b0} :
                           {1'b1,v[6:0],v[22:7],is_d ? {v[38:23],v[54:39]} : 32'b0};
    endfunction
    wire [55:0] ma=xa==0 ? 0 : unpack_frac({a[63:16],a[6:0]},g,d);
    wire [55:0] mb=xb==0 ? 0 : unpack_frac({b[63:16],b[6:0]},g,d);
    wire sa=a[15],sb=b[15];
    wire smaller=xa<xb || (xa==xb && ma<mb);
    wire equal_mag=xa==xb && ma==mb;
    wire neg_a=sa ^ (code==2 || code==3);
    wire [10:0] distance=smaller ? xb-xa : xa-xb;
    wire [59:0] big={1'b0,smaller ? mb : ma,3'b0};
    // Retain a sticky bit so a subtraction just below the halfway point
    // cannot be rounded as an exact tie.
    wire [59:0] minor={1'b0,smaller ? ma : mb,3'b0};
    wire [59:0] aligned=minor >> distance;
    wire sticky=distance>=60 ? |minor : |(minor << (6'd60-distance[5:0]));
    wire [59:0] small_aligned={aligned[59:1],aligned[0] | sticky};
    // The high half of the product retains the EMOD extension and
    // POLY guard bits. G uses the upper eleven bits of the extension word.
    wire [63:0] multiplier = !emod || xa==0 ? {ma,8'b0} :
                             g ? {ma[55:3],limit[15:5]} :
                             d ? {ma,limit[7:0]} : {ma[55:32],limit[7:0],32'b0};
    wire [63:0] product=64'((120'(multiplier)*mb)>>56);
    reg lost_integer, sign_bit;
    wire split_overflow=lost_integer || (value[31] && (!sign_bit || |value[30:0]));
    reg [59:0] frac;
    reg signed [12:0] exponent;
    wire [10:0] xl=g ? limit[14:4] : {3'b0,limit[14:7]};
    // Horner step. Mask the product before normalizing, and the sum
    // before left normalization. Keep guard bits across cancellation.
    reg [63:0] work;
    wire [63:0] coefficient=xl==0 ? 0 : {unpack_frac({limit[63:16],limit[6:0]},g,d),8'b0};
    wire signed [12:0] coeff_exp=$signed({2'b0,xl})-bias;
    wire coeff_larger=work==0 || (coefficient!=0 && (coeff_exp>exponent ||
                       (coeff_exp==exponent && coefficient>work)));
    wire [12:0] poly_distance=coeff_larger ? coeff_exp-exponent : exponent-coeff_exp;
    wire [63:0] poly_minor=coeff_larger ? work : coefficient;
    wire [63:0] poly_major=coeff_larger ? coefficient : work;
    // For subtraction shift the negative term arithmetically, retaining
    // a contribution of -1 even for distances beyond the guard field.
    wire signed [64:0] poly_signed=sign_bit!=limit[15] ?
        -$signed({1'b0,poly_minor}) : $signed({1'b0,poly_minor});
    reg [64:0] term_large,term_small;
    wire [64:0] sum=term_large+term_small;
    wire [63:0] poly_mask=d || g ? 64'hfffffffffffffffe : 64'hfffffffe00000000;
    wire [31:0] int_src=code==12 ? {{24{a[7]}},a[7:0]} :
                        code==13 ? {{16{a[15]}},a[15:0]} : a[31:0];
    wire [31:0] magnitude=int_src[31] ? -int_src : int_src;
    // Keep low bits even on integer overflow. CVTR rounds ties away from zero.
    wire [56:0] scaled=ea < -1 || ea>86 ? 0 :
                       ea<55 ? {ma,1'b0} >> (13'sd55-ea) : {ma,1'b0} << (ea-13'sd55);
    wire [56:0] whole={1'b0,scaled[56:1]}+{56'd0,code==11 && scaled[0]};
    wire [31:0] integer_value=sa ? -whole[31:0] : whole[31:0];
    wire [31:0] int_limit=code==8 ? 128 : code==9 ? 32768 : 32'h80000000;
    wire int_overflow=ea>31 || whole>={25'd0,int_limit}+{56'd0,sa};
    wire [31:0] narrowed=integer_value & (code==8 ? 32'hff : code==9 ? 32'hffff : 32'hffffffff);

    reg [56:0] remainder;
    reg [55:0] divisor;
    reg [5:0] bits_left;
    wire div_bit=remainder>={1'b0,divisor};
    wire [56:0] residue=div_bit ? remainder-{1'b0,divisor} : remainder;
    wire signed [12:0] biased=exponent+(out_g ? 13'sd1025 : 13'sd129);
    wire [54:0] rounded=frac[57:3];
    wire [63:0] encoded=out_g ?
        {rounded[18:3],rounded[34:19],rounded[50:35],sign_bit,biased[10:0],rounded[54:51]} :
        {out_d ? {rounded[15:0],rounded[31:16]} : 32'b0,rounded[47:32],sign_bit,biased[7:0],rounded[54:48]};
    // ACB compares the rounded index with the limit. The microcode tests
    // the temporary V bit, clears it and retains the incoming carry.
    wire [62:0] lm=xl==0 ? 0 : {limit[14:0],limit[31:16],(d || g) ? {limit[47:32],limit[63:48]} : 32'b0};
    wire [62:0] vm={value[14:0],value[31:16],value[47:32],value[63:48]};
    wire less=value[15]!=limit[15] ? value[15] : value[15] ? vm>lm : vm<lm;
    always @(posedge clk) begin
        if (reset) begin state<=IDLE; error<=0; value<=0; cc<=0; end
        else case (state)
            IDLE: if (start) begin
                state<=RESULT;
                error<=0; value<=0; emod_high<=0; cc<=4'b0100;
                if ((acb && xl==0 && limit[15]) || (!from_int && sa && xa==0) || (two && sb && xb==0)) error<=2;
                else if (code==21) begin
                    if (poly_init) begin
                        if (limit[15:0]>31) error<=2;
                    end else if (limit[15] && xl==0) error<=2;
                    else begin
                        work<=product & poly_mask;
                        exponent<=ea+eb+13'sd1;
                        sign_bit<=sa^sb; state<=POLY_ALIGN;
                    end
                end else if (from_int) begin
                    sign_bit<=int_src[31]; frac<={1'b0,magnitude,27'd0}; exponent<=31; state<=NORMAL;
                end else if (to_int) begin
                    value<={32'b0,integer_value};
                    cc<={|(narrowed & int_limit),narrowed==0,int_overflow,1'b0};
                end else if (code==17 || code==19) begin
                    cc<=code==19 ? {sa,xa==0,2'b00} :
                        {sa!=sb ? sa : (sa ? !smaller && !equal_mag : smaller),equal_mag && sa==sb,2'b00};
                end else if (code<4 || acb) begin
                    frac<=neg_a==sb ? big+small_aligned : big-small_aligned;
                    exponent<=smaller ? eb : ea; sign_bit<=smaller ? sb : neg_a; state<=NORMAL;
                end else if (emod) begin
                    work<=d || g ? product : {product[63:32],32'b0};
                    exponent<=ea+eb+13'sd2;
                    sign_bit<=sa^sb; lost_integer<=0; state<=SPLIT;
                end else if (code<6) begin
                    frac<=product[63:4]; exponent<=ea+eb; sign_bit<=sa^sb; state<=NORMAL;
                end else if (code<8) begin
                    if (xa==0) error<=3;
                    else begin
                        exponent<=eb-ea; sign_bit<=sa^sb;
                        remainder<={1'b0,mb}; divisor<=ma; frac<=0; bits_left<=59; state<=DIVIDE;
                    end
                end else begin
                    frac<={1'b0,ma,3'b0}; exponent<=ea; sign_bit<=sa^(code==18); state<=NORMAL;
                end
            end
            POLY_ALIGN: begin
                if (!work[63] && |work) begin
                    work<=work<<1; exponent<=exponent-1'b1;
                end else begin
                    term_large<={1'b0,poly_major};
                    term_small<=poly_signed >>> poly_distance;
                    if (coeff_larger) begin exponent<=coeff_exp; sign_bit<=limit[15]; end
                    state<=POLY_SUM;
                end
            end
            POLY_SUM: begin
                work<=(sum[64] ? sum[64:1] : sum[63:0]) & poly_mask;
                if (sum[64]) exponent<=exponent+1'b1;
                state<=EXT_NORMAL;
            end
            SPLIT: begin
                if (exponent>0 && (|work || |value[31:0])) begin
                    lost_integer<=lost_integer || value[31];
                    value[31:0]<={value[30:0],work[63]};
                    work<=work<<1; exponent<=exponent-1'b1;
                end else begin
                    value[31:0]<=sign_bit ? -value[31:0] : value[31:0];
                    cc[1]<=split_overflow;
                    exponent<=exponent-1'b1;
                    state<=EXT_NORMAL;
                end
            end
            EXT_NORMAL: begin
                if (work==0) state<=RESULT;
                else if (!work[63]) begin work<=work<<1; exponent<=exponent-1'b1; end
                else begin
                    frac<={1'b0,work[63:5]};
                    state<=emod && !d && !g ? PACK : ROUND;
                end
            end
            DIVIDE: begin
                remainder<=residue<<1; frac<={frac[58:0],div_bit};
                bits_left<=bits_left-1'b1;
                if (bits_left==1) state<=NORMAL;
            end
            NORMAL: begin
                if (frac==0) begin cc<={3'b010,code==16 && carry}; state<=acb ? ACB : RESULT; end
                else if (frac[59]) begin frac<=frac>>1; exponent<=exponent+1'b1; end
                else if (!frac[58]) begin frac<=frac<<1; exponent<=exponent-1'b1; end
                else state<=ROUND;
            end
            ROUND: begin
                frac<=frac+(out_d ? 60'd4 : out_g ? 60'd32 : (60'd1<<34));
                state<=PACK;
            end
            PACK: begin
                if (frac[59]) begin frac<=frac>>1; exponent<=exponent+1'b1; end
                else begin
                    state<=acb ? ACB : RESULT;
                    if (biased>(out_g ? 2047 : 255)) error<=4;
                    else if (biased<=0) begin if (fu) error<=5; end
                    else if (emod) begin
                        value[63:32]<=encoded[31:0];
                        emod_high<=encoded[63:32];
                        cc[3:2]<={sign_bit,1'b0};
                    end else begin value<=encoded; cc<={sign_bit,2'b00,code==16 && carry}; end
                end
            end
            ACB: begin
                cc[1:0]<={(vm==lm && value[15]==limit[15]) || (less!=sa), carry};
                state<=RESULT;
            end
            default: if (consume) state<=IDLE;
        endcase
    end
endmodule
