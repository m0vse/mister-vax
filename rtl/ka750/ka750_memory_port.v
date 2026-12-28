// EK-KA750-TD-002 2.5, BUS 10/18 and WCTRL 2E.
// Align the physical CMI beat. References crossing its boundary
// require the unaligned read/write microtraps (0021/0025).
module ka750_memory_port(
    input wire clk, reset, execute, posted, compat,
    input wire [4:0] bus_op,
    input wire [5:0] wctrl,
    input wire [1:0] size,
    input wire [31:0] va, wbus,
    input wire driven,
    output wire retire, unsupported,
    output reg request, writing,
    output reg [3:0] lanes,
    output reg [31:0] location, write_data,
    input wire [31:0] read_data,
    input wire ready
);
    reg complete;
    wire read_op = bus_op == 5'h10;
    wire write_op = bus_op == 5'h18;
    wire transfer = read_op || write_op;
    // EK-KA750-TD-002 fig. 2-63, CMI address bits 31:28.
    wire [3:0] mask = size == 0 ? 4'b0001 : size == 1 ? 4'b0011 : 4'b1111;
    wire crosses = size == 1 ? va[1:0] == 3 : size == 2 && va[1:0] != 0;
    reg [1:0] offset, width_code;
    wire [31:0] aligned = read_data >> {offset,3'b000};
    assign unsupported = transfer && (size == 3 || crosses ||
                         (write_op && (wctrl != 6'h2e || !driven)));
    assign retire = execute && (!transfer || complete);

    always @(posedge clk) begin
        if (reset) begin
            request <= 0;
            complete <= 0;
            writing <= 0;
        end else if (request) begin
            if (ready) begin
                request <= 0;
                // Hold the response until retirement in the idle write buffer.
                if (!writing) write_data <= aligned &
                    {{16{width_code==2}},{8{width_code!=0}},8'hff};
                complete <= !posted;
            end
        end else if (execute) begin
            if (complete) complete <= 0;
            else if (transfer && !unsupported) begin
                request <= 1;
                writing <= write_op;
                location <= {va[31:2],2'b0};
                offset <= va[1:0];
                // KA750 TD 2.5.3, scan 177. MDR clocks all rotated
                // bytes. A CM byte operation can consume a 16-bit
                // deferred pointer before the byte at that address.
                // Keep the full CM word without widening a byte store.
                width_code <= compat && size==0 ? 2'd1 : size;
                lanes <= mask << va[1:0];
                write_data <= wbus << {va[1:0],3'b000};
            end
        end
    end
endmodule
