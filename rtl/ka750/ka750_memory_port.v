// EK-KA750-TD-002 2.5, BUS 10/18 and WCTRL 2E.
// This is the interface before CMI arbitration. Aligned, untranslated
// longwords only. Hold unsupported references for later trap handling.
module ka750_memory_port(
    input wire clk, reset, execute,
    input wire [4:0] bus_op,
    input wire [5:0] wctrl,
    input wire [1:0] size,
    input wire [31:0] va, wbus,
    input wire driven, cache_write_only,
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
    // Sub-longword cache-only writes merge on a hit. The CMI port
    // still requires full beats. Only offset zero is supported here.
    wire narrow = write_op && cache_write_only && size < 2;
    assign unsupported = transfer && ((size != 2 && !narrow) || va[1:0] != 0 ||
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
                if (!writing) write_data <= read_data;
                complete <= 1;
            end
        end else if (execute) begin
            if (complete) complete <= 0;
            else if (transfer && !unsupported) begin
                request <= 1;
                writing <= write_op;
                location <= va;
                lanes <= size == 0 ? 4'b0001 : size == 1 ? 4'b0011 : 4'b1111;
                write_data <= wbus;
            end
        end
    end
endmodule
