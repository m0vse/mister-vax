module fp_bus_tb;
    reg clk=0,b_fall=0,m_clk_enable=0;
    reg [5:0] cs_wctrl=0;
    reg [2:0] wctrl_data=0;
    reg cpu_rd_fpa=0,fault=0,res_op=0,exa_eq_z=0,exb_eq_z=0,add_sub=0;
    reg wr_wbus=0,sll=0,ld_emod=0;
    reg [4:0] unpack_ctl=0;
    reg [31:0] mbus_l=0;
    reg [63:0] ppr=64'hf002,nsbus=64'hbeef;
    reg bbus_oe=0;
    reg [7:0] csbus_lo=0;
    reg [5:2] coarse=0;
    reg [3:0] fcs_sticky_l=15;
    reg sbrom_l=1;
    wire [8:0] sticky_addr;
    wire sticky_l,m_clk_l_rise;
    wire [7:0] wctrl_addr;
    wire wr_fpaena_l,ldpsl_l,rftc_l,fp_res_op_l;
    wire [63:0] bbus;
    wire wr_dis_dirty0_l,sext_l;
    wire [4:0] nop_unpack;
    wire [6:4] lit_frac_l;
    wire [15:8] emod_frac_l;
    ka750_fp_bus dut(.*);
    task tick;
        begin #1;clk=1;#1;clk=0;#1; end
    endtask
    integer i;
    reg inhibit;
    reg [4:0] expected;
    initial begin
        for(i=0;i<64;i=i+1) begin
            cs_wctrl=i; wctrl_data=i; b_fall=1; m_clk_enable=1; tick();
            cs_wctrl=~i; m_clk_enable=0; tick();
            b_fall=0; m_clk_enable=1; tick();
            if(wctrl_addr!==i[5:0] || {wr_fpaena_l,ldpsl_l,rftc_l}!==i[2:0])
                $fatal(1,"WCTRL %h",i);
        end
        for(i=0;i<4096;i=i+1) begin
            {fault,res_op,cpu_rd_fpa,wr_wbus,add_sub,exa_eq_z,exb_eq_z,unpack_ctl}=i;
            {coarse,csbus_lo}=i;
            {fcs_sticky_l,sbrom_l}=i;
            bbus_oe=i[2]; #1;
            inhibit=wr_wbus && !cpu_rd_fpa;
            if(add_sub && exb_eq_z) inhibit=1;
            expected=inhibit ? (add_sub && exa_eq_z ? 1 : 0) : unpack_ctl;
            if(nop_unpack!==expected || wr_dis_dirty0_l!==!inhibit) $fatal(1,"E43/E66 %h",i);
            if(fp_res_op_l!==!(cpu_rd_fpa && (fault || res_op))) $fatal(1,"E36/E50");
            if(sticky_addr!=={i[11:8],i[7:4]==0,i[3:0]} || sticky_l!==(i[4:0]==31))
                $fatal(1,"E143 %h",i);
            if(bbus!==(i[2]?ppr:nsbus)) $fatal(1,"BBUS");
        end
        for(i=0;i<512;i=i+1) begin
            mbus_l=$urandom;
            {ld_emod,sll,unpack_ctl}=i; #1;
            if(lit_frac_l!==(sll?mbus_l[2:0]:mbus_l[6:4]) ||
               emod_frac_l!==(ld_emod?mbus_l[7:0]:mbus_l[15:8])) $fatal(1,"fraction");
            case({unpack_ctl[4],unpack_ctl[0]})
                0: if(sext_l!==mbus_l[31]) $fatal(1,"long");
                1: if(sext_l!==mbus_l[15]) $fatal(1,"word");
                2: if(sext_l!==mbus_l[7]) $fatal(1,"byte");
                3: if(sext_l!==1) $fatal(1,"open");
            endcase
        end
        $display("PASS FPA01-05/21 WCTRL, dirty zero, read qualification, fraction and sticky bus");
        $finish;
    end
endmodule
