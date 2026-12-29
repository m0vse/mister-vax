// KA42 Ethernet station address ROM, low byte of each longword.
module ka42_nar #(
    parameter [47:0] MAC = 48'h020000004201
) (
    input wire [2:0] index,
    output wire [7:0] data
);
    // Rotate the previous sum and add the next big-endian pair with
    // end-around carry. All three stages are elaboration-time constants.
    function [15:0] add_pair(input [15:0] prev, pair);
        reg [16:0] total;
        begin
            total = {1'b0,prev[14:0],prev[15]} + {1'b0,pair};
            add_pair = total[15:0] + {15'b0,total[16]};
        end
    endfunction
    localparam [15:0] CHECK = add_pair(add_pair(MAC[47:32],MAC[31:16]),MAC[15:0]);
    localparam [63:0] CONTENT = {MAC,CHECK};
    assign data = CONTENT[{~index,3'b000} +: 8];
endmodule
