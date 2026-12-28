// CVAX control store. One rising edge from microaddress to MIB.
module cvax_store #(
    parameter IMAGE = "build/cvax/cvax2.hex"
) (
    input wire clk,
    input wire [10:0] address,
    output wire [40:0] mib
);
    reg [40:0] rom [0:1599];
    initial $readmemh(IMAGE, rom);

    // The final 32 words are selected at 7E0..7FF. Keep the ROM index
    // in range even when the decoder selects no physical word line.
    wire high_bank = address >= 11'h620;
    wire [10:0] index = high_bank ? {6'b110001, address[4:0]} : address;
    reg [40:0] data;
    reg selected;
    always @(posedge clk) begin
        data <= rom[index];
        selected <= !high_bank || address >= 11'h7e0;
    end
    assign mib = selected ? data : 41'b0;
endmodule
