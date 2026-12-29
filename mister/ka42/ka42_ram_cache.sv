// Direct-mapped physical RAM cache, one 64-bit DDR beat per line.
// The bridge's startup sweep writes all RAM before allowing a fetch.
module ka42_ram_cache(
    input wire clk,enabled,
    input wire [21:0] lookup,address,
    input wire fill,invalidate,
    input wire [63:0] data,
    output wire hit,
    output wire [63:0] cached
);
    reg [72:0] lines[0:8191];
    reg [72:0] line;
    reg [12:0] index;
    always @(posedge clk) begin
        index<=lookup[12:0];
        line<=lines[lookup[12:0]];
        if (!address[21] && (invalidate || (enabled && fill)))
            lines[address[12:0]]<={!invalidate,address[20:13],data};
    end
    assign hit=enabled && !address[21] && index==address[12:0] &&
               line[72:64]=={1'b1,address[20:13]};
    assign cached=line[63:0];
endmodule
