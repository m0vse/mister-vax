// KA750 execution buffer and prefetch. EK-KA750-TD-002 sections
// 2.5.3.3 (table 2-32) and 2.5.9.4. Aligned physical longword port.
// Once issued, a read stays asserted to completion even across a PC load.
module ka750_xb(
    input wire clk, reset, permit, load_pc, consume,
    input wire [31:0] new_pc,
    input wire [2:0] bytes,
    output reg [31:0] pc,
    output wire [31:0] stream,
    output wire available,
    output reg request,
    output wire [31:0] candidate,
    output reg [31:0] location,
    input wire ready,
    input wire [31:0] read_data
);
    reg [31:0] xb0, xb1;
    reg active, sel, discard;
    reg [1:0] valid;
    wire [63:0] pair = sel ? {xb1,xb0} : {xb0,xb1};
    assign stream = pair[{1'b0,pc[1:0],3'b000} +: 32];
    wire [2:0] end_offset = {1'b0,pc[1:0]} + bytes;
    assign available = valid[sel] && (end_offset <= 4 || valid[!sel]);
    wire [31:0] base = {pc[31:2],2'b00};
    assign candidate = valid[sel] ? base + 4 : base;
    reg destination;
    always @(posedge clk) begin
        if (reset) begin
            pc <= 0;
            active <= 0;
            sel <= 0;
            valid <= 0;
            request <= 0;
            discard <= 0;
        end else begin
            if (request && ready) begin
                request <= 0;
                if (!discard && !load_pc) begin
                    if (destination) xb0 <= read_data;
                    else xb1 <= read_data;
                    valid[destination] <= 1;
                end
            end
            if (load_pc) begin
                active <= 1;
                pc <= new_pc;
                sel <= 0;
                valid <= 0;
                discard <= request && !ready;
            end else begin
                if (consume && available) begin
                    pc <= pc + {29'b0,bytes};
                    if (end_offset >= 4) begin
                        sel <= !sel;
                        valid[sel] <= 0;
                    end
                end
                if (active && permit && !request && !(&valid)) begin
                    request <= 1;
                    discard <= 0;
                    location <= candidate;
                    destination <= valid[sel] ? !sel : sel;
                end
            end
        end
    end
endmodule
