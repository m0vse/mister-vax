`timescale 1ns/1ps
`include "chipmacros.vh"
// Also instantiated in the full Verilator monitor test: Icarus alone does
// not reproduce the old explicit-sensitivity time-zero failure.
module tristate_startup_probe(output reg done=0);
reg oe=0;
reg [7:0] data=0,out,drain;
`TRISTATE_DRV(oe,8,out,data)
`OPENDRAIN_DRV(oe,8,drain,data)
initial begin
 #1;if(out!==8'hff || drain!==8'hff)$fatal(1,"Disabled tristate did not release bus at startup");
 oe=1;#1;if(out!==0 || drain!==0)$fatal(1,"Enabled zero driver");
 data=8'ha5;#1;if(out!==8'ha5 || drain!==8'ha5)$fatal(1,"Tristate data change");
 oe=0;#1;if(out!==8'hff || drain!==8'hff)$fatal(1,"Tristate release after data change");
 done=1;$display("PASS combinational tristate startup, data and release");
end
endmodule
module tristate_startup_tb;
wire done;
tristate_startup_probe probe(done);
initial begin wait(done);$finish;end
endmodule
