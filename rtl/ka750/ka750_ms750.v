// EK-MS750-TD-001 sections 3.6 and 3.19, tables 3-3, 3-4, 3-6, 3-7.
// L0011, zero starting address. Populate 256 KiB boards from slot 11,
// with an optional final half board. Larger controllers need their own map.
module ka750_ms750(
    input wire clk, reset, io_init,
    input wire [24:0] installed_bytes,
    input wire request, writing, ram_write_done,
    input wire [31:0] address, write_data,
    input wire [3:0] lanes,
    output wire selected,
    output wire [31:0] read_data
);
    wire supported = installed_bytes != 0 && installed_bytes <= 25'h200000 &&
                     installed_bytes[16:0] == 0;
    wire [1:0] csr = address[3:2];
    assign selected = supported && address[31:4]==28'h00f2000 && csr!=3;
    reg cold;
    reg [31:0] control;
    wire [31:0] mask = {{8{lanes[3]}},{8{lanes[2]}},{8{lanes[1]}},{8{lanes[0]}}};
    always @(posedge clk) begin
        if(reset) cold <= 1;
        else if(ram_write_done && &lanes) cold <= 0;
        if(reset || io_init) control <= 0;
        else if(request && selected && writing && csr==1)
            control <= (control & ~mask) | (write_data & mask & 32'h1efffe7f);
    end
    // CSR0 remains clear on the error-free DDR path. No ECC injection yet.
    wire [15:0] present = ~(16'hffff << installed_bytes[21:17]);
    assign read_data = csr==2 ? {15'b0,cold,present} : csr==1 ? control : 32'b0;
endmodule
