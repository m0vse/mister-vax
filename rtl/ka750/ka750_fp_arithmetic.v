// Experimental F/D arithmetic interface. FLOAT.MIC pp.400-402 send FPA_M
// and FPA_WB separately or together, then one or two FPA reads.
// Use decoded arithmetic controls until the E15..24 ROMs are recovered.
module ka750_fp_arithmetic(
    input wire clk, reset, advance, commit, precision_d, high_half, add_sub, subtract, divide, compare,
    input wire [3:0] order,
    input wire [31:0] mbus, wbus,
    output wire valid, compare_zero, reserved, divzero, overflow, underflow,
    output wire [31:0] result
);
    reg [31:0] first, second, first_hi, second_hi;
    reg [1:0] received;
    reg launch;
    // Count accepted longwords only. The paired order carries the
    // last word of A on MBUS and the first word of B on WBUS.
    always @(posedge clk) begin
        if(reset) begin
            received<=0;
            launch<=0;
        end else if(advance) begin
            launch<=0;
            if(commit && order==3) begin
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
                       precision_d ? {first_hi[15:0],first_hi[31:16]} : 32'b0,8'b0};
    wire [63:0] csbus={1'b1,second[6:0],second[31:16],
                       precision_d ? {second_hi[15:0],second_hi[31:16]} : 32'b0,8'b0};
    wire [63:0] fpbus, ppr, big, small_frac;
    wire [7:0] mier,p_l,g_l,ip_l,c_l,ic_l;
    wire busy,bt,fs,fov,difference,sticky;
    wire [111:0] product;
    wire mul_valid,add_valid,div_valid,add_negative,add_zero;
    wire signed [9:0] add_exp,div_exp;
    wire [56:0] add_norm,div_norm,remainder;
    wire mul_start=launch && !add_sub && !divide;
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
    ka750_fp_add adder(.clk(clk),.reset(reset),.advance(advance),.start(launch && add_sub),
        .subtract(subtract),.first(first[15:7]),.second(second[15:7]),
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
    assign reserved=(first[15] && ea==0) || (second[15] && eb==0);
    assign divzero=divide && ea==0 && !reserved;
    assign valid=divide ? div_valid : add_sub ? add_valid : mul_valid;
    wire [63:0] packed_words;
    ka750_fp_round packer(.norm(divide ? div_norm : add_sub ? add_norm : mul_norm),
        .base_exp(divide ? div_exp : add_sub ? add_exp : mul_exp),
        .negative(add_sub ? add_negative : first[15]^second[15]),
        .zero(add_sub ? add_zero : (ea==0 || eb==0)),.single_precision(!precision_d),
        .result(packed_words),.overflow(overflow),.underflow(underflow));
    // FI.CMPD.100 samples WBUS15 and FPA Z. SUB computes B-A,
    // so a positive, nonzero difference means A<B. Compare before
    // packing: tiny differences and sums beyond the exponent range
    // still order the operands without arithmetic traps.
    assign compare_zero=add_zero;
    assign result=compare ? {16'b0,!add_negative && !add_zero,15'b0} : precision_d && high_half ? packed_words[63:32] : packed_words[31:0];
endmodule
