// Experimental MULF subset of L0001. FLOAT.MIC p.400 issues FPA_M
// twice or FPA_M and FPA_WB together, then FPAWAIT and FPA read.
// Use decoded multiply controls until the E15..24 ROMs are recovered.
module ka750_fp_mulf(
    input wire clk, reset, advance, commit,
    input wire [3:0] order,
    input wire [31:0] mbus, wbus,
    output wire valid, reserved, overflow, underflow,
    output wire [31:0] result
);
    reg [31:0] first, second;
    reg have_first, launch;
    wire pair = order==3;
    wire single = order==1;
    always @(posedge clk) begin
        if(reset) begin
            have_first<=0;
            launch<=0;
        end else if(advance) begin
            launch<=commit && (pair || (single && have_first));
            if(commit && pair) begin
                first<=mbus; second<=wbus; have_first<=0;
            end else if(commit && single) begin
                if(have_first) second<=mbus;
                else first<=mbus;
                have_first<=!have_first;
            end
        end
    end

    // Unpack the hidden bit and the two PDP-11 words. Zero and
    // reserved operands are qualified by the exponent at packing.
    wire [63:0] nsbus={1'b1,first[6:0],first[31:16],40'b0};
    wire [63:0] csbus={1'b1,second[6:0],second[31:16],40'b0};
    wire [63:0] fpbus, ppr, packed_words;
    wire [7:0] mier,p_l,g_l,ip_l,c_l,ic_l;
    wire busy,bt,fs;
    wire [111:0] product;
    ka750_fp_multiplier digits(.clk(clk),.mseq_init_l(!reset),.fp_clk_l_rise(advance),
        .multiply_start(launch),.multiply_single(1'b1),.ldppr(busy),.ppoen(busy),
        .csbus(csbus),.fpbus(fpbus),.mier(mier),.multiply_busy(busy),
        .multiply_valid(valid),.fraction_product(product));
    ka750_fp_product partials(.clk(clk),.fp_clk_l_rise(advance),.ldppr(busy),.ppoen(busy),
        .nsbus(nsbus[63:8]),.mier(mier),.ppr(ppr),.bbus_oe());
    ka750_fp_fraction slices(.abus({11'b0,product[111:56]}),.bbus(ppr),.fine(2'b0),.bz(1'b0),.*);
    ka750_fp_carry carries(.add_sub(1'b0),.exa_eq_z(1'b0),.ir02(1'b0),.ffadif(1'b0),
        .bcompl(1'b0),.alu_cin(1'b0),.sticky_l(1'b1),.sge64_l(1'b1),.wr_dis_dirty0_l(1'b1),
        .fpbus_hi(fpbus[63:55]),.fov(),.clean_fov_l(),.done_next_l(),.*);
    ka750_fp_multiply_result packer(.clk(clk),.fp_clk_l_rise(advance),
        .multiply_start(launch),.multiply_busy(busy),.multiply_single(1'b1),
        .signa(first[15]),.signb(second[15]),.lit_mbus_l(~first[14:7]),.wbus(second[15:7]),
        .fraction_product(product),.multiply_result(packed_words),.multiply_reserved(reserved),
        .multiply_underflow(underflow),.multiply_overflow(overflow));
    assign result=packed_words[31:0];
endmodule
