`timescale 1ns/1ps
// Independent DC622 native chart1A, pp.164-171 of EK-GA750-RM-001.
module ird_native_tb;
    reg [15:0] xb=0;
    reg clk=0,ldir=1,ldosr=1;
    reg [1:0] ctl=0,sel=2;
    wire [7:0] ir,readback;
    wire [3:0] branch,rnum;
    wire [1:0] size;
    wire dst,regmode;
    dc622_ird dut(.xbuf_h(xb),.xbuf_out_h(readback),.psl_cm_h(1'b0),
        .mclk_l(clk),.ld_ir_l(ldir),.ld_osr_l(ldosr),.ctl_h(ctl),.sel_h(sel),
        .ir_h(ir),.cs_addr_l(branch),.rnum_h(rnum),.isize_h(size),
        .dst_rmode_h(dst),.reg_mode_h(regmode));
    // Chart entries in mode order, with a separate PC column.
    reg [63:0] ordinary=64'h5959594eb7f2cccc;
    reg [63:0] pc=64'h6a6a6a8db7f3cccc;
    reg [3:0] want;
    integer i;
    task tick;begin #2;clk=1;#2;clk=0;#2;end endtask
    initial begin
        for(i=0;i<256;i=i+1) begin
            xb={i[7:0],8'hd0};ldir=0;ctl=1;ldosr=0;#2;
            want=i%16==15 ? (pc>>(4*(i/16))) : (ordinary>>(4*(i/16)));
            if(ir!==8'hd0 || branch!==want || rnum!==i[3:0])
                $fatal(1,"Live first operand %h branch=%h expected=%h",i,branch,want);
            tick;ldir=1;ldosr=1;ctl=2;xb=16'h0050;#2;
            if(ir!==8'hd0 || branch!==want || dst!==(i/16==5))
                $fatal(1,"Latched native operand %h",i);
            if(size!==(i/16<10 ? 2'd0 : i/16<12 ? 2'd1 : i/16<14 ? 2'd2 : 2'd3))
                $fatal(1,"Displacement size %h",i);
            if(regmode!==1 || rnum!==0)$fatal(1,"Live subsequent specifier");
            sel=0;#2;if(readback!==8'hd0)$fatal(1,"IR readback");
            sel=1;#2;if(readback!==i[7:0])$fatal(1,"OSR readback");
            sel=2;#2;if(readback!==8'hff)$fatal(1,"Disabled readback must release");
            ctl=0;#2;if(branch!==15)$fatal(1,"Disabled branch must release");
        end
        ldir=0;ldosr=0;xb=16'h5103;#2;tick;
        ldir=1;ldosr=1;xb=16'h62ff;ctl=3;#2;
        if(branch!==4'hc || ir!==3)$fatal(1,"IR bits2:0 branch/hold");
        tick;if(ir!==3 || dst!==1)$fatal(1,"Disabled register loads changed state");
        $display("PASS: DC622 all256 native specifiers, IR/OSR timing, branch and readback");$finish;
    end
endmodule
