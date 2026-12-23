// Observation only: register a core-clock snapshot before crossing into the
// related pixel-clock domain. The CPU never consumes the displayed value.
// A running multi-bit display can show a transient mixture; halted values settle.
module mister_video_snapshot #(parameter WIDTH=1)(
 input source_clk,pixel_clk,
 input [WIDTH-1:0] data,
 output [WIDTH-1:0] stable_data
);
reg [WIDTH-1:0] source_snapshot;
(* preserve, altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
reg [WIDTH-1:0] sample_async;
reg [WIDTH-1:0] sample_stable;
always @(posedge source_clk)source_snapshot<=data;
always @(posedge pixel_clk)begin
 sample_async<=source_snapshot;sample_stable<=sample_async;
end
assign stable_data=sample_stable;
endmodule
