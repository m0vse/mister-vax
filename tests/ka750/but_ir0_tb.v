`timescale 1ns/1ps
// DPM16 E57/E66, BUT35: signed-compare branch selects NOT IR0.
module but_ir0_tb;
    reg [7:0] ir=0;
    reg [1:0] ccbr=0;
    reg disable_address=0,long_lit_l=1;
    wire [5:0] next_l;
    but dut(.sac_reset_h(1'b0),.buf_m_clk_l(1'b0),.d_clk_enable_h(1'b0),
        .ccbr_h(ccbr),.but_h(6'h35),.but_1_l(1'b1),.long_lit_l(long_lit_l),
        .gd_sam_h(3'b0),.misc_ctl_h(5'h10),.ld_ir_l(1'b1),.ld_osr_l(1'b1),
        .do_service_l(1'b1),.int_pend_l(1'b1),.tmr_svc_h(1'b0),
        .ir_h(ir),.dis_cs_addr_h(disable_address),.cs_addr_l(next_l));
    integer value;
    initial begin
        for(value=0;value<8;value=value+1) begin
            {ccbr,ir[0]}=value;#2;
            if(next_l!=={3'b111,~ccbr,ir[0]})$fatal(1,"BUT35 row %d got %h",value,next_l);
        end
        disable_address=1;#2;if(next_l!==6'h3f)$fatal(1,"Disabled BUT drives address");
        disable_address=0;long_lit_l=0;#2;if(next_l!==6'h3f)$fatal(1,"Long literal permits BUT");
        $display("PASS: DPM16 NOT IR0 branch and address enables");$finish;
    end
endmodule
