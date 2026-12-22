`timescale 1ns/1ps
// MIC board-level CMI wired-AND resolution: CMK bits31:25, MDP bits31:0.
module mic_cmi_bus_tb;
    reg [31:0] mdp=32'hffffffff;
    reg [6:0] cmk=7'h7f;
    wire [31:0] out;
    reg [31:0] expected;
    integer bit_number,command;
    ka750_mic dut(.cmi_data_out_h(out));
    initial begin
        force dut._mdp_cmi_h=mdp;
        force dut._cmk_cmi_h=cmk;
        #2;
        if(out!==32'hffffffff) $fatal(1,"CMI released bus must be all ones");
        for(command=0;command<128;command=command+1) begin
            cmk=command;
            for(bit_number=0;bit_number<32;bit_number=bit_number+1) begin
                mdp=32'hffffffff ^ (32'b1<<bit_number);#2;
                expected=mdp;
                expected[31:25]=mdp[31:25] & cmk;
                if(out!==expected) $fatal(1,"CMI resolution bit=%0d command=%h got=%h expected=%h",bit_number,command,out,expected);
            end
        end
        $display("PASS: MIC CMI driver resolution, released bus and 4096 command/data combinations");
        $finish;
    end
    initial begin #10000;$fatal(1,"MIC CMI bus timeout");end
endmodule
