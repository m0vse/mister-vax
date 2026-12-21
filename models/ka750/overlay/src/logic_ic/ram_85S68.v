// DM85S68: National 1987 RAM Databook, p. 2-20 (PDF p.49).
// KA750 DPM13/DPM14 (1985 print set): E36-E39 microstack.
// Disabled outputs use 1, matching upstream's wired-AND bus convention.
module ram_85S68 (
    input [3:0] A, D,
    output [3:0] Q,
    input nOS, nWE, OD, clk
);
    reg [3:0] memory [0:15];
    reg [3:0] held;
    // No invented power-up contents: register file and output latch start X.
    always @(posedge clk)
        if (!nWE) memory[A] <= D;
    // nOS is the upstream port name: high reads, low holds (active-low store).
    always @* if (nOS) held <= memory[A];
    assign Q = OD ? 4'hf : held;
endmodule
