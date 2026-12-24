// EK-MS750-TD-001 Figure 3-18. Checks 1, 2 and T are even;
// checks 4, 8, 16 and 32 are odd. The lower three syndrome bits
// select the bit within a byte and the next three select the byte.
module ka750_ms750_ecc(
    input [31:0] data,
    input [6:0] stored_checks,
    output [6:0] generated_checks,syndrome,
    output single_error,double_error,
    output [31:0] corrected_data
);
    assign generated_checks[0]= ^(data & 32'haaaaaaaa);
    assign generated_checks[1]= ^(data & 32'hcccccccc);
    assign generated_checks[2]=~^(data & 32'hf0f0f0f0);
    assign generated_checks[3]=~^(data & 32'hff00ffff);
    assign generated_checks[4]=~^(data & 32'hffff00ff);
    assign generated_checks[5]=~^(data & 32'hffffff00);
    assign generated_checks[6]= ^(data & 32'h96696969);
    assign syndrome=stored_checks ^ generated_checks;
    assign single_error=^syndrome;
    assign double_error=(|syndrome) && !single_error;

    reg [31:0] error_bit;
    always_comb begin
        case(syndrome[5:3])
            3'b011: error_bit=32'b1 << {2'd0,syndrome[2:0]};
            3'b101: error_bit=32'b1 << {2'd1,syndrome[2:0]};
            3'b110: error_bit=32'b1 << {2'd2,syndrome[2:0]};
            3'b111: error_bit=32'b1 << {2'd3,syndrome[2:0]};
            default: error_bit=0; // A check bit error leaves the data intact.
        endcase
    end
    assign corrected_data=data ^ (single_error ? error_bit : 32'b0);
endmodule
