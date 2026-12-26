// Experimental F/D multiply interface. FLOAT.MIC pp.400-402 send FPA_M
// and FPA_WB separately or together, then one or two FPA reads.
// Use decoded multiply controls until the E15..24 ROMs are recovered.
module ka750_fp_mulf(
    input wire clk, reset, advance, commit, precision_d, high_half,
    input wire [3:0] order,
    input wire [31:0] mbus, wbus,
    output wire valid, reserved, overflow, underflow,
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
    wire [63:0] fpbus, ppr, packed_words;
    wire [7:0] mier,p_l,g_l,ip_l,c_l,ic_l;
    wire busy,bt,fs;
    wire [111:0] product;
    ka750_fp_multiplier digits(.clk(clk),.mseq_init_l(!reset),.fp_clk_l_rise(advance),
        .multiply_start(launch),.multiply_single(!precision_d),.ldppr(busy),.ppoen(busy),
        .csbus(csbus),.fpbus(fpbus),.mier(mier),.multiply_busy(busy),
        .multiply_valid(valid),.fraction_product(product));
    ka750_fp_product partials(.clk(clk),.fp_clk_l_rise(advance),.ldppr(busy),.ppoen(busy),
        .nsbus(nsbus[63:8]),.mier(mier),.ppr(ppr),.bbus_oe());
    ka750_fp_fraction slices(.abus({11'b0,product[111:56]}),.bbus(ppr),.fine(2'b0),.bz(1'b0),.*);
    ka750_fp_carry carries(.add_sub(1'b0),.exa_eq_z(1'b0),.ir02(1'b0),.ffadif(1'b0),
        .bcompl(1'b0),.alu_cin(1'b0),.sticky_l(1'b1),.sge64_l(1'b1),.wr_dis_dirty0_l(1'b1),
        .fpbus_hi(fpbus[63:55]),.fov(),.clean_fov_l(),.done_next_l(),.*);
    ka750_fp_multiply_result packer(.clk(clk),.fp_clk_l_rise(advance),
        .multiply_start(launch),.multiply_busy(busy),.multiply_single(!precision_d),
        .signa(first[15]),.signb(second[15]),.lit_mbus_l(~first[14:7]),.wbus(second[15:7]),
        .fraction_product(product),.multiply_result(packed_words),.multiply_reserved(reserved),
        .multiply_underflow(underflow),.multiply_overflow(overflow));
    assign result=precision_d && high_half ? packed_words[63:32] : packed_words[31:0];
endmodule
