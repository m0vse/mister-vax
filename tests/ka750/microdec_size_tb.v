`timescale 1ns/1ps
// DPM19 E34/E45: changing the DSIZE latch must change the IDEP mux output
// even when microinstruction DTYPE and all select inputs remain constant.
module microdec_size_tb;
    reg [1:0] latched=0;
    wire [1:0] size;
    microdec dut(.wctrl_h(6'h02),.cc_h(2'b0),.dtype_h(2'b11),.lit_h(2'b0),
        .istrm_h(1'b0),.long_lit_l(1'b1),.msrc_xb_h(1'b0),
        .dsize_lat_h(latched),.disp_isize_h(2'b00),.dsize_h(size));
    integer i;
    initial begin
        for(i=0;i<8;i=i+1) begin
            latched=i%4;#2;if(size!==latched)$fatal(1,"Stale IDEP size got=%h expected=%h",size,latched);
        end
        $display("PASS: combinational IDEP size follows DSIZE latch");$finish;
    end
endmodule
