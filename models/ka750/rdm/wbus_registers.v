// KC750 WBUS maintenance subset, not a complete RDM.
// ECKAA 8.7 pp.39-41,171-172; ECKAB test 003 pp.67-68.
// F81D: bit3 WB->WH strobe, bit4 WD->WB enable. F82C..2F: WD;
// F830..33: WH, low byte first. See docs/rdm-wbus.md for evidence and
// the unresolved RDM circuit-level capture timing (functional model only).
module rdm_wbus_registers(
    input clk, reset,
    input write,
    input [15:0] address,
    input [7:0] write_data,
    output reg [7:0] read_data,
    output reg read_valid,
    output wire write_valid,
    input [31:0] wbus_in,
    output [31:0] wbus_data,
    output wbus_enable,
    output [7:0] maintenance_control
);
    reg [31:0] wd, wh;
    reg [7:0] maint;
    assign maintenance_control = maint;
    assign wbus_enable = maint[4];
    assign wbus_data = wd;
    assign write_valid = address == 16'hf81d ||
                         (address >= 16'hf82c && address <= 16'hf82f);
    always @* begin
        read_data = 8'hxx;
        read_valid = 1'b1;
        case (address)
            16'hf830: read_data = wh[7:0];
            16'hf831: read_data = wh[15:8];
            16'hf832: read_data = wh[23:16];
            16'hf833: read_data = wh[31:24];
            default: read_valid = 1'b0;
        endcase
    end
    // Host transaction clock abstracts the RDM processor's byte write cycle.
    // Keep WH independent of WD: only the external WBUS can supply its data.
    always @(posedge clk) begin
        if (reset) begin
            wd <= 0;
            wh <= 0;
            maint <= 0;
        end else if (write) begin
            case (address)
                16'hf81d: begin
                    maint <= write_data;
                    if (write_data[3] && !maint[3]) wh <= wbus_in;
                end
                16'hf82c: wd[7:0] <= write_data;
                16'hf82d: wd[15:8] <= write_data;
                16'hf82e: wd[23:16] <= write_data;
                16'hf82f: wd[31:24] <= write_data;
                default: ; // Caller must check write_valid before a write.
            endcase
        end
    end
endmodule
