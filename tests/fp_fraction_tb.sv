// Compare the byte slices and both physical carry networks with a
// single wide add or an unsigned magnitude difference.
module fp_fraction_tb;
    reg [66:0] abus;
    reg [63:0] bbus;
    reg [1:0] fine;
    reg bz, subtract, sticky_l, sge64_l;
    wire bt, fs, fov, clean_fov_l, done_next_l;
    wire [7:0] p_l, g_l, ip_l, c_l, ic_l;
    wire [63:0] fpbus;
    ka750_fp_fraction fraction(.*);
    ka750_fp_carry carries(.add_sub(1'b1), .exa_eq_z(1'b0), .ir02(1'b0),
        .ffadif(1'b0), .bcompl(subtract), .alu_cin(subtract),
        .wr_dis_dirty0_l(1'b1), .fpbus_hi(fpbus[63:55]), .*);
    integer n=0;
    task check(input [66:0] a, input [63:0] b, input [1:0] shift,
               input sub, zero_b, exact, within_range);
        reg [63:0] x,y;
        reg [64:0] want;
        reg neg;
        begin
            abus=a; bbus=b; fine=shift; subtract=sub;
            bz=zero_b; sticky_l=exact; sge64_l=within_range;
            x=a>>shift;
            y=zero_b ? 0 : b;
            neg=sub && x<y;
            if(!sub) want={1'b0,x}+{1'b0,y};
            else if(neg) want=y-x-(!(exact && within_range));
            else want=x-y;
            #1;
            if({fs,fov,fpbus}!=={neg,want} || clean_fov_l!==!want[64] ||
               done_next_l!==!(|want[63:55]))
                $fatal(1,"A %h B %h shift %d sub %b BZ %b sticky_l %b SGE64_L %b got %b %b %h want %b %h",
                       a,b,shift,sub,zero_b,exact,within_range,fs,fov,fpbus,neg,want);
            n=n+1;
        end
    endtask
    integer i,j;
    reg [63:0] mask;
    initial begin
        // Every bit position crossing the fine shifter, including
        // bits 64..66, and every length of carry or borrow chain.
        for(i=0;i<67;i=i+1)
            for(j=0;j<4;j=j+1)
                check(67'b1<<i,'1,j,0,1,1,1);
        for(i=0;i<=64;i=i+1) begin
            mask=(65'd1<<i)-1;
            check(mask,1,0,0,0,1,1);
            check(mask,mask,0,1,0,1,1);
            check(0,mask,0,1,0,1,1);
            check(0,mask,0,1,0,0,1);
            check(0,mask,0,1,0,1,0);
            check(0,mask,0,1,1,1,1);
        end
        for(i=0;i<8192;i=i+1)
            check({i[2:0],$urandom,$urandom},{$urandom,$urandom},i[4:3],
                  i[5],i[6],i[7],i[8]);
        $display("PASS %0d FP750 fraction slice and dual CLA checks",n);
        $finish;
    end
endmodule
