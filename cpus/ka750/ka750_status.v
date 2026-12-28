// KA750, DC630 register slice. EK-GA750-RM-001 pp.150-153.
// Commit is a single system-clock enable at the end of the D phase.
// Bus values are positive logic. The mask identifies the pins driven.
module ka750_status(
    input clk, cold_reset, commit,
    input [5:0] operation,
    input [31:0] bus,
    output reg [31:0] value, mask,
    output reg [4:0] ipl, software_level,
    output reg [2:0] ast_level,
    output reg interrupt_stack,
    output reg [1:0] mode, prior_mode,
    output [1:0] rei
);
    // Processor initialize resets interrupt sources separately. INIT.MIC
    // programs these registers *before* issuing that bus operation.
    always @(posedge clk) begin
        if (cold_reset) begin
            ipl <= 0;
            software_level <= 0;
            ast_level <= 0;
            interrupt_stack <= 0;
            mode <= 0;
            prior_mode <= 0;
        end else if (commit) begin
            case (operation)
                6'h00: {interrupt_stack,mode,prior_mode,ipl} <= {bus[26:22],bus[20:16]};
                6'h31: prior_mode <= bus[23:22];
                6'h35: {interrupt_stack,mode,prior_mode} <= {bus[26:24],mode};
                6'h38: ast_level <= bus[26:24];
                6'h3c: software_level <= bus[20:16];
                6'h3d: ipl <= bus[20:16];
                default: ;
            endcase
        end
    end

    always @* begin
        mask = 0;
        value = 0;
        case (operation)
            6'h04: begin
                mask = 32'h07df0000;
                {value[26:22],value[20:16]} = {interrupt_stack,mode,prior_mode,ipl};
            end
            6'h3a: begin
                mask = 32'h07000000;
                value[26:24] = ast_level;
            end
            default: ;
        endcase
    end

    // The saved PSL is present on WBUS during the return check.
    wire [1:0] target = bus[25:24];
    wire [4:0] level = bus[20:16];
    wire privilege_error = target < mode || bus[23:22] < target;
    wire stack_error = bus[26] && (!interrupt_stack || target != 0 || level == 0);
    wire level_error = level > ipl || (target != 0 && level != 0);
    assign rei[1] = privilege_error || stack_error || level_error;
    assign rei[0] = !bus[26] && {1'b0,target} >= ast_level;
endmodule
