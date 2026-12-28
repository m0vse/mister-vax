// DEC EK-KA750-TD-002, section 2.5.4.1, figures 2-49 through 2-52.
// The caller supplies the rotated PTE and selects the group(s) for a write.
// Initialize through the write port, just as the console must do at power-up.
module ka750_tb_store(
    input clk, advance, lookup, force_parity,
    input [1:0] disabled,
    input [31:0] address,
    input [1:0] update,
    input [23:0] rotated_pte,
    output reg ready,
    output [1:0] hits,
    output [23:0] physical,
    output [3:0] protection,
    output modified,
    output [1:0] tag_fault,
    output [2:0] data_fault
);
    wire [7:0] row = {address[31],address[15:9]};
    wire [15:0] key = {rotated_pte[8],address[30:16]};
    wire [19:0] attributes = {rotated_pte[23:9],rotated_pte[7:3]};

    // Store odd parity internally. The grouping follows the three PAD
    // partitions on printed page 2-122. No parity pins cross this interface.
    function [2:0] checks(input [19:0] d);
        checks = {~^d[19:14],~^d[13:7],~^d[6:0]};
    endfunction
    wire [39:0] entry = {(~^key) ^ force_parity,key,
                         checks(attributes) ^ {3{force_parity}},attributes};
    reg [14:0] query_tag;
    reg [8:0] offset;
    wire [22:0] fields [0:1];
    always @(posedge clk) begin
        // Keep the registered reply until the CPU can consume it.
        if (advance || |update) ready <= lookup && update==0;
        if (lookup) begin
            query_tag <= address[30:16];
            offset <= address[8:0];
        end
    end
    genvar g;
    generate for(g=0;g<2;g=g+1) begin: bank
        reg [39:0] ram [0:255];
        reg [39:0] line;
        always @(posedge clk) begin
            if(update[g]) ram[row] <= entry;
            if(lookup) line <= ram[row];
        end
        assign hits[g] = ready && !disabled[g] && line[38] && line[37:23]==query_tag;
        assign tag_fault[g] = ready && !disabled[g] && !(^line[39:23]);
        assign fields[g] = line[22:0];
    end endgenerate

    // The board mux uses group 1 on HIT 1. A miss can leave the group 0
    // frame on the bus. A consumer must qualify it before using it.
    wire [22:0] selected = hits[1] ? fields[1] : fields[0];
    assign physical = {selected[19:5],offset};
    assign protection = selected[4:1];
    assign modified = selected[0];
    // KA750 TD MISC 1E, ECKAC lines 6541–6545. FORCE.TB also
    // inverts the data parity check on a read, leaving the tag and
    // stored translation intact. Group selection qualifies the result.
    assign data_fault = ready ? selected[22:20] ^ checks(selected[19:0]) ^
                                {3{force_parity}} : 0;
endmodule
