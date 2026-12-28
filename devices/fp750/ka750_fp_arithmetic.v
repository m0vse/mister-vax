// Experimental F/D arithmetic interface. FLOAT.MIC pp.400-404 send FPA_M
// and FPA_WB separately or together, then one or two FPA reads.
// Use decoded arithmetic controls until the E15..24 ROMs are recovered.
module ka750_fp_arithmetic(
    input wire clk, reset, advance, commit, emod_f, precision_d, high_half, add_sub, subtract, divide, compare, convert, from_int, to_int,
    output wire int_overflow,
    input wire [1:0] int_size,
    input wire [3:0] order,
    input wire [31:0] mbus, wbus,
    output wire valid, compare_zero, reserved, divzero, overflow, underflow,
    output wire [31:0] result
);
    reg [31:0] first, second, first_hi, second_hi;
    reg [1:0] received;
    reg launch, converted, literal_next;
    // CMT098 OS.FIDRED 01B3 and MP01269 FPA15. LITNXT sends
    // the previous MDR and marks the next MBUS operand as a
    // six-bit short literal. It occupies both halves of a D value.
    wire [31:0] short_value = {16'b0,1'b0,5'b10000,mbus[5:0],4'b0};
    // Count accepted longwords only. The paired order carries the
    // last word of A on MBUS and the first word of B on WBUS.
    always @(posedge clk) begin
        if(reset) begin
            received<=0;
            literal_next<=0;
            converted<=0;
            launch<=0;
        end else if(advance) begin
            launch<=0;
            if(commit && (order==1 || order==2 || order==3))
                literal_next<=order==2;
            // FLOAT.MIC pp.405-406. Multiplier, extension byte,
            // multiplicand on MBUS, then integer and fraction on WBUS.
            if(emod_f && commit && order==1) begin
                case(received)
                    0: first<=mbus;
                    1: first_hi<=mbus;
                    2: second<=mbus;
                    default: ;
                endcase
                launch<=received==2;
                received<=received+1'b1;
            end else if(precision_d && commit && literal_next && (order==1 || order==2 || order==3)) begin
                if(received==0) begin
                    first<=short_value;
                    first_hi<=0;
                    launch<=to_int;
                    converted<=convert;
                    if(order==3) second<=wbus;
                    received<=order==3 ? 3 : 2;
                end else begin
                    second<=short_value;
                    second_hi<=0;
                    launch<=1;
                    received<=0;
                end
            end else if(precision_d && commit && order==2) begin
                // A literal in operand two follows a normal first
                // operand. At instruction entry MDR is still stale.
                if(received==1) begin
                    first_hi<=mbus;
                    received<=2;
                end
            end else if(to_int && commit && order==1) begin
                if(received==0) first<=mbus;
                else first_hi<=mbus;
                launch<=!precision_d || received==1;
                received<=received+1'b1;
            end else if(from_int && commit && order==1) begin
                case(int_size)
                    0: first<={{24{mbus[7]}},mbus[7:0]};
                    1: first<={{16{mbus[15]}},mbus[15:0]};
                    default: first<=mbus;
                endcase
                launch<=1;
            end else if(convert && commit && order==1) begin
                // OS.FIDRED supplies the first D word. FI.CVTDFD
                // supplies the second D word or the only F word.
                if(received==0) first<=mbus;
                else first_hi<=mbus;
                converted<=!precision_d || received==1;
                received<=received+1'b1;
            end else if(commit && order==3) begin
                if(precision_d) first_hi<=mbus;
                else first<=mbus;
                second<=wbus;
                received<=3;
                launch<=!precision_d;
            end else if(commit && (order==1 || order==6)) begin
                case(received)
                    0: first<=mbus;
                    1: first_hi<=mbus;
                    2: second<=mbus;
                    3: second_hi<=order==6 ? wbus : mbus;
                endcase
                received<=precision_d ? received+1'b1 : 2'd2;
                launch<=received==(precision_d ? 3 : 2);
            end
        end
    end

    // Each longword is two PDP-11 words, low word first.
    wire [63:0] nsbus={1'b1,first[6:0],first[31:16],
                       precision_d ? {first_hi[15:0],first_hi[31:16]} :
                       emod_f ? {first_hi[7:0],24'b0} : 32'b0,8'b0};
    wire [63:0] csbus={1'b1,second[6:0],second[31:16],
                       precision_d ? {second_hi[15:0],second_hi[31:16]} : 32'b0,8'b0};
    wire [63:0] fpbus, ppr, big, small_frac;
    wire [7:0] mier,p_l,g_l,ip_l,c_l,ic_l;
    wire busy,bt,fs,fov,difference,sticky;
    wire [111:0] product;
    wire mul_valid,add_valid,div_valid,add_negative,add_zero;
    wire signed [9:0] add_exp,div_exp;
    wire [56:0] add_norm,div_norm,remainder;
    wire [31:0] integer_result;
    wire cvt_overflow;
    wire mul_start=launch && !to_int && !add_sub && !divide;
    ka750_fp_divide divider(.clk(clk),.reset(reset),.advance(advance),.start(launch && divide),
        .precision_d(precision_d),.first(first[15:7]),.second(second[15:7]),
        .nsbus(nsbus),.csbus(csbus),.fpbus(fpbus),.fs(fs),.remainder(remainder),
        .valid(div_valid),.exponent(div_exp),.norm(div_norm));
    ka750_fp_multiplier digits(.clk(clk),.mseq_init_l(!reset),.fp_clk_l_rise(advance),
        .multiply_start(mul_start),.multiply_single(!precision_d),.ldppr(busy),.ppoen(busy),
        .csbus(csbus),.fpbus(fpbus),.mier(mier),.multiply_busy(busy),
        .multiply_valid(mul_valid),.fraction_product(product));
    ka750_fp_product partials(.clk(clk),.fp_clk_l_rise(advance),.ldppr(busy),.ppoen(busy),
        .nsbus(nsbus[63:8]),.mier(mier),.ppr(ppr),.bbus_oe());
    ka750_fp_add adder(.clk(clk),.reset(reset),.advance(advance),.start(launch && (add_sub || to_int)),
        .to_int(to_int),.int_size(int_size),.int_overflow(cvt_overflow),.integer_result(integer_result),
        .from_int(from_int),.integer_data(first),.subtract(subtract),.first(first[15:7]),.second(second[15:7]),
        .nsbus(nsbus),.csbus(csbus),.fpbus(fpbus),.fs(fs),.fov(fov),
        .big(big),.small_frac(small_frac),.difference(difference),.sticky(sticky),
        .valid(add_valid),.negative(add_negative),.zero(add_zero),
        .exponent(add_exp),.norm(add_norm));
    ka750_fp_fraction slices(.abus(divide ? {10'b0,remainder} : add_sub ? {3'b0,big} : {11'b0,product[111:56]}),
        .bbus(divide ? {8'b0,nsbus[63:8]} : add_sub ? small_frac : ppr),.fine(2'b0),.bz(1'b0),.*);
    ka750_fp_carry carries(.add_sub(add_sub),.exa_eq_z(1'b0),.ir02(1'b0),.ffadif(divide),
        .bcompl(difference),.alu_cin(difference && !sticky),.sticky_l(!sticky),
        .sge64_l(1'b1),.wr_dis_dirty0_l(1'b1),
        .fpbus_hi(fpbus[63:55]),.clean_fov_l(),.done_next_l(),.*);
    // CPU orders hold both inputs until the final WBUS read. Share
    // the rounder and exponent checks across all four operations.
    wire [7:0] ea=first[14:7], eb=second[14:7];
    wire [56:0] mul_norm=product[111] ? product[111:55] : product[110:54];
    wire signed [9:0] mul_exp=$signed({2'b0,ea})+$signed({2'b0,eb})-
                              10'sd129+$signed({9'b0,product[111]});
    assign reserved=!from_int && ((first[15] && ea==0) || (!convert && !to_int && second[15] && eb==0));
    assign divzero=divide && ea==0 && !reserved;
    // FPA09-13 supply the full 32 by 24 bit product including the
    // extension. Shift out the integer bits before normalizing the
    // remainder. Keep the low 32 bits even on integer overflow.
    reg splitting, split_done, fraction_read, lost_integer;
    reg [55:0] remainder_f;
    reg [31:0] whole;
    reg signed [9:0] shift_f;
    wire sign_f=first[15]^second[15];
    wire [7:0] exp_f=shift_f[7:0]+8'd128;
    wire [31:0] fraction_f=(!(|remainder_f) || shift_f<=-128) ? 0 :
                           {remainder_f[47:32],sign_f,exp_f,remainder_f[54:48]};
    always @(posedge clk) begin
        if(reset || !emod_f) begin
            splitting<=0;
            split_done<=0;
            fraction_read<=0;
        end else if(advance) begin
            if(mul_valid && !splitting && !split_done) begin
                splitting<=1;
                whole<=0;
                lost_integer<=0;
                remainder_f<=ea==0 || eb==0 ? 0 : product[111:56];
                shift_f<=$signed({2'b0,ea})+$signed({2'b0,eb})-10'sd256;
            end else if(splitting) begin
                if(shift_f>0 || (|remainder_f && !remainder_f[55])) begin
                    if(shift_f>0) begin
                        lost_integer<=lost_integer || whole[31];
                        whole<={whole[30:0],remainder_f[55]};
                    end
                    remainder_f<={remainder_f[54:0],1'b0};
                    shift_f<=shift_f-1'b1;
                end else begin
                    splitting<=0;
                    split_done<=1;
                end
            end else if(commit && order==4 && split_done) fraction_read<=1;
        end
    end
    assign int_overflow=emod_f ? lost_integer || (whole[31] && (!sign_f || |whole[30:0])) : cvt_overflow;
    assign valid=emod_f ? split_done : convert ? converted : divide ? div_valid : (add_sub || to_int) ? add_valid : mul_valid;
    wire [63:0] packed_words;
    wire pack_overflow, pack_underflow;
    assign overflow=!emod_f && !to_int && pack_overflow;
    assign underflow=emod_f ? |remainder_f && shift_f<=-128 : !to_int && pack_underflow;
    ka750_fp_round packer(.norm(convert ? nsbus[63:7] : divide ? div_norm : add_sub ? add_norm : mul_norm),
        .base_exp(convert ? $signed({2'b0,ea}) : divide ? div_exp : add_sub ? add_exp : mul_exp),
        .negative(convert ? first[15] : add_sub ? add_negative : first[15]^second[15]),
        .zero(convert ? ea==0 : add_sub ? add_zero : (ea==0 || eb==0)),.single_precision(convert ? precision_d : !precision_d),
        .result(packed_words),.overflow(pack_overflow),.underflow(pack_underflow));
    // FI.CMPD.100 samples WBUS15 and FPA Z. SUB computes B-A,
    // so a positive, nonzero difference means A<B. Compare before
    // packing: tiny differences and sums beyond the exponent range
    // still order the operands without arithmetic traps.
    assign compare_zero=add_zero;
    wire [3:0] convert_cc={packed_words[15],~|packed_words[14:7],2'b00};
    assign result=emod_f ? (fraction_read ? fraction_f : sign_f ? -whole : whole) :
                  to_int ? integer_result : compare ? {16'b0,!add_negative && !add_zero,15'b0} :
                  convert && order==5 ? {28'b0,convert_cc} :
                  high_half ? packed_words[63:32] : packed_words[31:0];
endmodule
