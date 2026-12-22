`timescale 1ns/1ps
// DC623 pp.120-121: retain request function and D-SIZE-derived write mask.
module cmk_memory_command_tb;
    reg [4:0] bus=5'h18;
    reg [1:0] size=0,mad=0;
    reg are=0;
    wire [31:25] command;
    reg [3:0] mask;
    dc623_cmk dut(.cmi_out_h(command),.mad_h(mad));
    initial begin
        force dut.add_reg_ena_h=are;
        force dut.latched_bus_h=bus;
        force dut.latched_dsize_h=size;
        force dut.prefetch_cycle_h=0;
        force dut.ena_func_h=1;
        for(integer width=0;width<3;width=width+1)
            for(integer lane=0;lane<4;lane=lane+1) begin
                are=0;bus=5'h18;size=width;mad=lane;#3;
                are=1;#3;
                mask=(width==0 ? 4'b0001 : width==1 ? 4'b0011 : 4'b1111)<<lane;
                if(command!=={mask,3'b100}) $fatal(1,"CMI write mask/function %b expected %b",command,{mask,3'b100});
                are=0;#2;bus=5'h07;mad=0;size=0;#3;
                if(command!=={mask,3'b100}) $fatal(1,"CMI command followed next live microinstruction");
            end
        $display("PASS: CMK retained command and byte/word/longword masks");$finish;
    end
endmodule
