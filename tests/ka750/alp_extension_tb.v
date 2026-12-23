`timescale 1ns/1ps
// DC608 p.64: M' selected for mux5/6/7 only with MB EXTEND EN L=0.
module alp_extension_tb;
    reg mbxe=1,ext_l=1;
    reg [9:0] opcode=0;
    reg [3:0] memory=0;
    dc608_alp dut(.qdck_l(1'b1),.lck_l(1'b0),.mbus_l(~memory),.rbus_l(4'hf),
        .sbus_h(7'b0),.opc_h(opcode),.shf_l(2'b11),.cyin_l(1'b1),
        .ext_l(ext_l),.mbxe_l(mbxe),.a_si0_l(1'b1),.a_si3_l(1'b1),
        .q_si0_l(1'b1),.q_si3_l(1'b1));
    integer mux,en,sign,n;
    reg [3:0] want;
    initial begin
        for(mux=0;mux<8;mux=mux+1) for(en=0;en<2;en=en+1)
        for(sign=0;sign<2;sign=sign+1) for(n=0;n<16;n=n+1) begin
            opcode=mux<<6;mbxe=en;ext_l=!sign;memory=n;#2;
            want=(!en && mux>=5) ? {4{sign[0]}} : memory;
            if(dut.alp.dp.amux_h!==want)$fatal(1,"ALP extension mux=%h MBXE_L=%b",mux,mbxe);
        end
        $display("PASS: 512 ALP extend/bypass vectors, both sign values and all M nibbles");$finish;
    end
endmodule
