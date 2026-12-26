// Physical ROM pin patterns, generated here without DEC PROM images.
module fp_sequencer_tb;
    reg clk=0, b_fall=0, d_clk_enable=0, mem_stall=0, m_clk_l_rise=0;
    reg fpa_ucode_dis_l=1;
    reg [3:0] cs_fpa=0;
    reg [7:0] xbuf=8'h53;
    reg mseq_init_l=0, ird1=0, utrap_l=1, m_clk_enable=1;
    reg expor, exbus9, exb_eq_z, csbus63, fault, nsbus63, signa;
    reg done_next_l, fpa_z_l, exa_eq_z_l, clean_fov_l, res_op;
    reg [5:0] ird_l=6'h3f;
    reg [7:0] butctrl=8'h48;
    reg [79:0] store_data=0;
    reg [5:0] opcode_data=6'h2a;
    wire [5:0] opcode;
    wire fp_clk_l_rise;
    wire [8:0] opcode_addr, store_addr;
    wire opcode_enable, ird_enable, cpu_rd_fpa, ustart, fpa_stall_l, ctr_cout;
    wire [7:0] ird_addr, order_l;
    wire [4:0] butctrl_addr;
    wire [79:0] uword;
    ka750_fp_sequencer dut(.*);
    task tick(input bit m, fp);
        begin
            m_clk_l_rise=m; b_fall=fp;
            #1; clk=1; #1; clk=0; #1;
        end
    endtask
    task address(input [8:0] expected);
        begin
            #1;
            if(store_addr!==expected)
                $fatal(1,"store %h expected %h order %h ctrl %h word %h",
                    store_addr,expected,cs_fpa,butctrl,uword);
        end
    endtask
    integer i,j,k;
    reg [3:0] mask;
    localparam [79:0] INIT_WORD = 80'h123456789abcd8fe603f;
    initial begin
        tick(1,0);
        address(9'h03f);
        // INIT word loads 14 on the following FP edge. Preserve all
        // ten ROM bytes across M-only cycles and idle system clocks.
        store_data=INIT_WORD; // PRR override until data cycles tested
        tick(0,1);
        if(opcode!==6'h2a || uword!==store_data) $fatal(1,"INIT ROM capture");
        // Disable with no clock edge. INIT must retain the address
        // bus, while all ten PROM outputs release immediately.
        fpa_ucode_dis_l=0; address(9'h03f);
        if(uword!=={80{1'b1}} || fpa_stall_l!==1) $fatal(1,"PROM disable");
        store_data=~INIT_WORD; tick(0,1);
        if(uword!=={80{1'b1}}) $fatal(1,"PROM leaked while disabled");
        fpa_ucode_dis_l=1; #1;
        if(uword!==~INIT_WORD || fpa_stall_l!==0) $fatal(1,"hidden PROM capture");
        store_data=INIT_WORD; tick(0,1);
        opcode_data=6'h1b;
        mseq_init_l=1;
        store_data=80'hefedcba987654320c03f;
        store_data[28:25]=4'b1100;
        tick(1,0); tick(0,0);
        if(uword!==INIT_WORD) $fatal(1,"ROM hold");
        tick(0,1);
        if(ctr_cout!==0) $fatal(1,"premature carry");
        store_data=80'h1800803f;
        tick(0,1);
        butctrl=8'hc8;
        address(8);
        tick(0,1); address(8);
        store_data=80'h1800c03f;
        tick(0,1); address(8);
        tick(0,1); address(0);
        if(ctr_cout!==0) $fatal(1,"counter wrap");

        butctrl=8'h48;
        for(i=0;i<512;i=i+1) begin
            store_data=80'h1800a03f ^ i;
            store_data[12:9]=i[3:0];
            tick(0,1);
            address(i);
            if(butctrl_addr!==i[3:0]) $fatal(1,"E37 normal");
        end
        ird1=1;
        for(i=0;i<256;i=i+1) begin
            xbuf=i;
            ird_l=~i;
            address(9'h1c0+i[5:0]);
            if(!ird_enable || ird_addr!==i[7:0] || butctrl_addr!==5'h1f ||
               !opcode_enable || opcode_addr!==i[7:0]) $fatal(1,"IRD dispatch");
        end
        ird1=0;
        for(i=8;i<16;i=i+1) begin
            cs_fpa=i; tick(1,0);
            address(9'h1c0+i[2:0]);
            if(ird_enable || opcode_addr!==9'h1f8+i[2:0]) $fatal(1,"CPU dispatch");
        end
        cs_fpa=4; tick(1,0);
        ird1=1;
        store_data=80'h1800803f;
        tick(0,1); address(0);
        if(!cpu_rd_fpa || fpa_stall_l || ustart) $fatal(1,"read stall");
        store_data=80'h1800a03f;
        tick(0,1); address(9'h1ff);
        utrap_l=0; address(0);
        ird1=0; utrap_l=1;

        // Set one source at a time and exercise every E37 output pattern.
        // Base address includes bit 0 on alternating passes to check OR.
        for(k=0;k<2;k=k+1) begin
            store_data=80'h180f003f ^ k;
            tick(0,1); tick(0,1);
            for(j=0;j<=13;j=j+1) begin
                cs_fpa=j==0 ? 2 : j==8 ? 3 : 0;
                tick(1,0);
                expor=j==1; exbus9=j==2; exb_eq_z=j==3; csbus63=j==4;
                fault=j==5; nsbus63=j==6; signa=j==7;
                done_next_l=j!=9; fpa_z_l=j!=10; exa_eq_z_l=j!=11;
                clean_fov_l=j!=12; res_op=j!=13;
                for(i=0;i<256;i=i+1) begin
                    butctrl=i;
                    mask=0;
                    if(j<8 && (i&15)==j) mask[0]=1;
                    if(j>=8 && j<=11 && ((i>>4)&7)==j-8) mask[1]=1;
                    if((j==12 && ((i>>4)&7)==1) ||
                       (j==13 && ((i>>4)&7)==3)) mask[2]=1;
                    if(i>=128) mask[3]=1;
                    address(mask | k);
                end
            end
        end
        if(opcode!==6'h1b) $fatal(1,"E56 opcode update");
        // Return to FPCLK=1, no override. Check a real stalled data
        // cycle, a normal data cycle and a disabled NOP on the same bus.
        butctrl=8'h48;
        store_data=80'h0200a03f; tick(0,1);
        cs_fpa=1; d_clk_enable=1; mem_stall=1; tick(1,0);
        store_data=80'h0200a030; tick(0,1); address(0);
        mem_stall=0; tick(0,1); address(15);
        cs_fpa=0; tick(1,0);
        store_data=80'h0200a03f; tick(0,1); address(15);
        ird1=1; opcode_data=6'h33; mem_stall=1;
        tick(0,1);
        if(opcode!==6'h33 || uword!==80'h0200a030) $fatal(1,"E56 independent enable");
        mem_stall=0; tick(0,1);
        if(uword!==store_data) $fatal(1,"M start");
        $display("PASS FPA17-19 ROM timing, NEXT, IRD, CPU entry, stall, E38 and branch sources");
        $finish;
    end
endmodule
