// Observation-only CDC. The CPU never consumes either register's output.
// Multi-bit buses may show a transient mixed value while running; after HALT
// they settle through both stages. This is not an atomic diagnostic read.
module mister_status_capture #(parameter WIDTH=122)(
    input clk,
    input [WIDTH-1:0] asynchronous_data,
    output [WIDTH-1:0] stable_data
);
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [WIDTH-1:0] sample_async;
    reg [WIDTH-1:0] sample_stable;
    always @(posedge clk) begin
        sample_async<=asynchronous_data;
        sample_stable<=sample_async;
    end
    assign stable_data=sample_stable;
endmodule
