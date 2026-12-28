// DC610 native BRATST. EK-GA750-RM-001 p.94, with 14/15 per
// VAX MACRO and Instruction Set Reference Manual, B (condition).
module ka750_branch(
    input wire [7:0] opcode,
    input wire [3:0] nzvc,
    output wire conditional,
    output wire taken
);
    wire n = nzvc[3], z = nzvc[2], v = nzvc[1], c = nzvc[0];
    // Each opcode pair tests a condition and its complement.
    wire [7:0] terms = {c,v,c|z,n,1'b0,n|z,z,1'b0};
    assign conditional = opcode[7:4] == 1 && opcode[3:1] != 0 && opcode[3:1] != 3;
    assign taken = conditional && terms[opcode[3:1]] == opcode[0];
endmodule
