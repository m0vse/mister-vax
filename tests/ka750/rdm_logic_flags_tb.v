`timescale 1ns/1ps
module rdm_logic_flags_tb;
reg[101:0]state=0;
reg[7:0]opcode,byte2,operand;
wire[177:0]out;
__i8085_core__execute_parity_opt dut(.state(state),.opcode(opcode),.byte2(byte2),.byte3(8'h00),
 .mem_read_data(operand),.stack_read_lo(8'h00),.stack_read_hi(8'h00),.io_read_data(8'h00),
 .sid(1'b0),.rst55_level(1'b0),.rst65_level(1'b0),.out(out));
integer a,b,op,form,cases=0;
reg[7:0]expected;
initial begin
 state[9]=1;state[7]=1; // Set incoming AC and CY to exercise clearing.
 for(op=0;op<3;op=op+1)for(form=0;form<3;form=form+1)
 for(a=0;a<256;a=a+1)for(b=0;b<256;b=b+1)begin
  state[53:46]=a;state[101:94]=b;byte2=b;operand=b;
  opcode=(form==0?8'ha0:form==1?8'ha6:8'he6)+(op*8);
  case(op)0:expected=a&b;1:expected=a^b;2:expected=a|b;endcase
  #1;
  if(out[129:122]!==expected || out[87:83]!=={expected[7],(expected==0),(op==0),~(^expected),1'b0})
   $fatal(1,"Logical flags op=%h A=%h B=%h result=%h flags=%b",opcode,a,b,out[129:122],out[87:83]);
  cases=cases+1;
 end
 $display("PASS %0d ANA/XRA/ORA register, memory and immediate byte pairs",cases);$finish;
end
endmodule
