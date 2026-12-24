// EK-KA750-TD-002 2.5, BUS 10/18 and WCTRL 2E.
// This is the interface before CMI arbitration. Aligned, untranslated
// longwords only. Hold unsupported references for later trap handling.
module ka750_memory_port(
    input wire clk, reset, execute,
    input wire [4:0] bus_op,
    input wire [5:0] wctrl,
    input wire [1:0] size,
    input wire [31:0] va, wbus,
    input wire driven,
    output wire retire, unsupported,
    output reg request, writing,
    output reg [31:0] location, write_data,
    input wire ready
);
    reg complete;
    wire read_op = bus_op == 5'h10;
    wire write_op = bus_op == 5'h18;
    wire transfer = read_op || write_op;
    assign unsupported = transfer && (size != 2 || va[1:0] != 0 ||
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
                complete <= 1;
            end
        end else if (execute) begin
            if (complete) complete <= 0;
            else if (transfer && !unsupported) begin
                request <= 1;
                writing <= write_op;
                location <= va;
                write_data <= wbus;
            end
        end
    end
endmodule
