module fp_carry_tb;
    reg add_sub, exa_eq_z, ir02, ffadif, bcompl, alu_cin;
    reg sticky_l, sge64_l, wr_dis_dirty0_l;
    reg [7:0] p_l, g_l, ip_l;
    reg [63:55] fpbus_hi;
    wire [7:0] c_l, ic_l;
    wire bt, fs, fov, clean_fov_l, done_next_l;
    ka750_fp_carry dut(.*);
    integer i, k;
    reg [8:0] expected;
    reg subtract, cin;
    initial begin
        // P and G may overlap. Independent bit sums P|G and G
        // give a carry whenever G is set, otherwise propagate P.
        add_sub=1; exa_eq_z=0; ffadif=0; bcompl=0; ir02=0;
        sticky_l=1; sge64_l=1; wr_dis_dirty0_l=1; fpbus_hi=0; ip_l=0;
        for(i=0;i<131072;i=i+1) begin
            {alu_cin,p_l,g_l}=i;
            #1;
            for(k=0;k<=8;k=k+1)
                expected[k]=((((~p_l | ~g_l) & ((1<<k)-1)) +
                               ((~g_l) & ((1<<k)-1)) + alu_cin) >> k) & 1;
            if({fov,~c_l}!==expected) $fatal(1,"E90 carries %h",i);
        end
        for(i=0;i<1024;i=i+1) begin
            {add_sub,exa_eq_z,ffadif,bcompl,alu_cin,g_l[7],wr_dis_dirty0_l,
             sticky_l,sge64_l,ir02}=i;
            p_l='1; fpbus_hi=0;
            subtract=add_sub && !exa_eq_z ? bcompl : ffadif;
            cin=add_sub && !exa_eq_z ? alu_cin : ffadif;
            #1;
            if(bt!==!subtract || c_l[0]!==!cin || fs!==(subtract && g_l[7]) ||
               fov!==(!subtract && !g_l[7]) || clean_fov_l!==!(fov && wr_dis_dirty0_l))
                $fatal(1,"FPA06 flags %h",i);
            if(ic_l[0]!==!(add_sub && fs && sticky_l && sge64_l))
                $fatal(1,"E49 %h",i);
            if(done_next_l!==1) $fatal(1,"zero result");
            fpbus_hi=9'b1<<(i%9); #1;
            if(done_next_l!==(!wr_dis_dirty0_l && (ir02 || exa_eq_z)))
                $fatal(1,"E141/E59 %h",i);
        end
        add_sub=1; exa_eq_z=0; bcompl=1; sticky_l=1; sge64_l=1;
        for(i=0;i<512;i=i+1) begin
            {g_l[7],ip_l}=i; #1;
            // Incrementing a run of ones flips every bit that gets a carry.
            if(~ic_l!==((~ip_l + g_l[7]) ^ ~ip_l)) $fatal(1,"E120 %h",i);
        end
        $display("PASS FPA06/07 binary carry, fraction sign, overflow, increment and DONE NEXT");
        $finish;
    end
endmodule
