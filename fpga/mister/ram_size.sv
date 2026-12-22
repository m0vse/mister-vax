// Installed MS750 capacity. Selection zero preserves the original 2 MB default.
// L0011: 128/256 KB arrays, maximum 2 MB. L0016: maximum 8 MB.
// L0022: two 4 MB arrays plus six 1 MB arrays, maximum 14 MB.
module vax750_ram_size(input [2:0] selection, output reg [23:0] bytes);
    always_comb case(selection)
        0: bytes=24'h200000;
        1: bytes=24'h020000;
        2: bytes=24'h040000;
        3: bytes=24'h080000;
        4: bytes=24'h100000;
        5: bytes=24'h400000;
        6: bytes=24'h800000;
        7: bytes=24'he00000;
    endcase
endmodule
