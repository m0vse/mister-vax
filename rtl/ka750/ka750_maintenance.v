// KC750 manual WBUS path. ECKAA equates, scans 39-41.
// F81D selects the WD driver and strobes the shared WH register.
// Capture the resolved processor bus, even when WD is not driving it.
module ka750_maintenance(
    input wire clk, reset, write,
    input wire [15:0] address,
    input wire [7:0] data,
    input wire [31:0] wbus,
    output reg [31:0] wd,
    output wire drive,
    output wire [7:0] read_byte
);
    reg [7:0] maintenance;
    reg [31:0] wh;
    wire [4:0] shift = {address[1:0],3'b0};
    assign drive = maintenance[4];
    assign read_byte = wh[shift +: 8];
    always @(posedge clk) begin
        if(reset) begin
            maintenance <= 0;
            wd <= 0;
            wh <= 0;
        end else if(write) begin
            if(address[15:2]==14'h3e0b) wd[shift +: 8] <= data;
            if(address==16'hf81d) begin
                maintenance <= data;
                if(data[3] && !maintenance[3]) wh <= wbus;
            end
        end
    end
endmodule
