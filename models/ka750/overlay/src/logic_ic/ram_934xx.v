// Fairchild bipolar SRAMs; see docs/rtl-build.md for source references.
// Zero-delay functional models. Disabled outputs use upstream's wired-AND 1.
// Storage deliberately starts unknown. All write inputs are level sensitive.
module ram_93425(input [9:0] A, input D, output Q, input nCS, nWE);
    reg memory [0:1023];
    always @(A or D or nCS or nWE)
        if (!nCS && !nWE) memory[A] <= D;
    assign Q = (!nCS && nWE) ? memory[A] : 1'b1;
endmodule

module ram_93422(input [7:0] A, input [3:0] D, output [3:0] Q,
                 input nOE, nCS, CS, nWE);
    reg [3:0] memory [0:255];
    always @(A or D or nCS or CS or nWE)
        if (!nCS && CS && !nWE) memory[A] <= D;
    assign Q = (!nCS && CS && !nOE && nWE) ? memory[A] : 4'hf;
endmodule

module ram_93421(input [7:0] A, input D, output nQ, input [2:0] nCS, input nWE);
    reg memory [0:255];
    always @(A or D or nCS or nWE)
        if (nCS == 3'b000 && !nWE) memory[A] <= D;
    assign nQ = (nCS == 3'b000 && nWE) ? ~memory[A] : 1'b1;
endmodule
