module fp_interface_tb;
    reg clk=0, m_clk_l_rise=0;
    reg [3:0] cs_fpa;
    reg [7:0] xbuf;
    reg mseq_init_l,ird1,utrap_l,fpa_stall_l,m_clk_enable;
    wire [3:0] cpufpa;
    wire [7:0] order_l;
    wire cpu_rd_fpa,cpu_wr_sll,ustart,opcode_enable;
    wire [8:0] opcode_addr;
    ka750_fp_interface dut(.*);
    integer op,flags,b;
    reg start_expected;
    task tick;
        begin #1; clk=1; #1; clk=0; end
    endtask
    initial begin
        for(op=0;op<16;op=op+1) begin
            cs_fpa=op; m_clk_l_rise=1; tick();
            cs_fpa=~cs_fpa; m_clk_l_rise=0; tick();
            if(cpufpa!==op[3:0]) $fatal(1,"E27 capture/hold %h",op);
            for(b=0;b<8;b=b+1)
                if(order_l[b] !== (b!=op)) $fatal(1,"E7 op %h pin %d",op,b);
            if(cpu_rd_fpa!==(op==4) || cpu_wr_sll!==(op==2))
                $fatal(1,"E33 order %h",op);
            for(b=0;b<256;b=b+1) begin
                xbuf=b; #1;
                if(opcode_addr !== (op<8 ? b : 256+(b & 248)+(op-8)))
                    $fatal(1,"E31 op %h byte %h",op,b);
            end
            for(flags=0;flags<32;flags=flags+1) begin
                {mseq_init_l,ird1,utrap_l,fpa_stall_l,m_clk_enable}=flags;
                #1;
                start_expected=ird1 && utrap_l;
                if(op==4 && !fpa_stall_l) start_expected=0;
                if(!mseq_init_l || op>=8) start_expected=1;
                if(ustart!==start_expected || opcode_enable!==(start_expected && m_clk_enable))
                    $fatal(1,"FPA17 start op %h flags %b",op,flags);
            end
        end
        $display("PASS FPA17 register, 16 orders, 4096 opcode addresses and 512 start cases");
        $finish;
    end
endmodule
