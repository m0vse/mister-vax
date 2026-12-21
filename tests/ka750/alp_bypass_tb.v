`timescale 1ns/1ps
// DEC D-BD-L0002-0-27: BCD rows 1/5, odd-numbered columns, DQ=3.
// These operations send BMUX directly to WBUS, independent of the ALU flags.
module alp_bypass_tb;
    reg [9:0] opcode=0;
    reg [3:0] rbus=0, sbus=0;
    reg carry=0;
    wire [3:0] wbus;
    dc608_alp dut(.qdck_l(1'b0),.lck_l(1'b0),
        .wbus_h_out(wbus),.rbus_l(~rbus),.mbus_l(4'hf),
        .sbus_h({3'b000,sbus}),.opc_h(opcode),.shf_l(2'b11),
        .cyin_l(~carry),.ext_l(1'b1),.mbxe_l(1'b1),
        .a_si0_l(1'b1),.a_si3_l(1'b1),.q_si0_l(1'b1),.q_si3_l(1'b1));
    reg [3:0] alu=1;
    reg pg=0;
    wire [4:0] select;
    alpaludec ordinary_bcd(.alu_h(alu),.pg_in_h(pg),.dmove_h(1'b0),
        .pass_a_h(1'b0),.wmux_onehot_h(select));
    integer mux, operation, r, s, c, count=0;
    reg [3:0] expected;
    initial begin
        for(mux=0;mux<16;mux=mux+1)
            if(mux % 2 == 1)
                for(operation=1;operation<=5;operation=operation+4)
                    for(r=0;r<16;r=r+1)
                        for(s=0;s<16;s=s+1)
                            for(c=0;c<2;c=c+1) begin
                                opcode=(mux<<6)|(operation<<2)|3;
                                rbus=r; sbus=s; carry=c;
                                expected=(mux==3 || mux==11) ? 0 :
                                    (mux==1 || mux==5 || mux==9) ? r : s;
                                #2;
                                if(dut.alp.alu.wmux_onehot_h !== 5'b01000 ||
                                   wbus !== expected)
                                    $fatal(1,"ALP BMUX bypass mismatch opcode=%h R=%h S=%h carry=%b select=%b W=%h expected=%h",
                                        opcode,rbus,sbus,carry,dut.alp.alu.wmux_onehot_h,wbus,expected);
                                count=count+1;
                            end
        // BCD adjustment still operates when BMUX bypass is not requested.
        alu=1; pg=0; #2;
        if(select !== 5'b10000) $fatal(1,"SUB BCD adjustment missing");
        pg=1; #2;
        if(select !== 5'b00001) $fatal(1,"SUB BCD unadjusted result missing");
        alu=5; pg=0; #2;
        if(select !== 5'b00001) $fatal(1,"ADD BCD unadjusted result missing");
        pg=1; #2;
        if(select !== 5'b10000) $fatal(1,"ADD BCD adjustment missing");
        $display("PASS: ALP BMUX bypass %0d cases and four ordinary BCD selects",count);
        $finish;
    end
endmodule
