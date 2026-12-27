// DC610 tables 2-6, EK-GA750-RM-001 pp.91-106. For combinations
// outside the published tables, ECKAB pp.761-804 constrain individual
// pins. Retain stored bits where the source is not established.
module ka750_cc_mux(
    input wire [7:0] opcode,
    input wire compat,second,
    input wire [3:0] old_flags,
    input wire [31:0] bus,
    input wire negative,zero,overflow,carry,
    output reg [3:0] flags
);
    always @* begin
        flags={negative,zero,overflow,old_flags[0]};
        if(compat) begin
            if(opcode[6:4]==2) begin
                if(second) begin
                    flags[3]=negative ^ (overflow && ~|opcode[2:1]);
                    flags[2]=~|bus;
                    flags[1]=opcode[2] ? old_flags[3] ^ (|bus[31:16]) : overflow && !opcode[3];
                    flags[0]=!carry;
                end else flags[0]=!carry ^ opcode[7] ^ opcode[1];
            end else if(second) begin
                if(opcode[6:0]==4) flags[1]=bus[31];
                else if(!opcode[7] && opcode[6] && !opcode[4]) flags[1]=!carry;
            end else case(opcode[6:0])
                2,4: flags[0]=!carry;
                6,70: flags[0]=carry;
                default: flags[0]=old_flags[0];
            endcase
        end else if(second) begin
            case(opcode)
                8'h41,8'h61: flags[3]=!(|bus[15:0]) && !carry;
                8'h4c,8'h4d,8'h4e,8'h6c,8'h6d,8'h6e,8'h53,8'h73,8'h74,
                8'h50,8'h70,8'h4f,8'h6f: flags[3]=bus[15];
                8'h11,8'h0e,8'h5c,8'he4,8'he5,8'hf7,
                8'h48,8'h49,8'h68,8'h69,8'h84,8'h85,8'ha4,8'ha5,8'hc4,8'hc5,
                8'hf6,8'h33,8'h0f: flags[3:2]=old_flags[3:2];
                8'h76: flags[3]=old_flags[3];
                8'h28,8'h2a,8'h2b: flags[3]=0;
                default: flags[3]=negative;
            endcase
            case(opcode)
                8'h08,8'h09,8'h0e,8'h00,8'h78: flags[2]=~|bus;
                8'h44,8'h45,8'h46,8'h47,8'h4c,8'h4d,8'h4e,
                8'h64,8'h65,8'h66,8'h67,8'h6c,8'h6d,8'h6e: flags[2]=~|bus[15:0];
                default: ;
            endcase
            case(opcode)
                0,6,7: flags[1]=zero;
                8'h44,8'h45,8'h64,8'h65,8'hf6,8'hf7,8'h33,
                8'h84,8'h85,8'ha4,8'ha5,8'hc4,8'hc5,8'h48,8'h49,8'h68,8'h69: flags[1]=|bus;
                8'h18,8'h19,8'hf0: flags[1]=overflow;
                default: flags[1]=0;
            endcase
        end else begin
            case(opcode)
                8'h91,8'hb1,8'hd1,8'hec,8'hed,8'h8f,8'haf,8'hcf,
                8'h29,8'h2c,8'h2d,8'h2e,8'h2f,8'h0e,8'hee,8'hef,8'hf0: flags[3]=negative ^ overflow;
                8'h30,8'h71: flags[3]=!carry;
                8'h31: flags[3]=overflow;
                8'h10,8'h11,8'h1b: flags[3]=old_flags[3];
                8'heb: flags[3]=0;
                // DC610 floating sign path, ECKAB 091 iteration 2.
                8'h4c,8'h4d,8'h4e,8'h6c,8'h6d,8'h6e,
                8'h4f,8'h6f,8'h51,8'h60,8'h72,8'h74: flags[3]=bus[15];
                default: flags[3]=negative;
            endcase
            case(opcode)
                8'h9e,8'h3e,8'hde,8'h59,8'he4,8'h91,8'hb1,8'hd1,
                8'h97,8'hb7,8'hd7,8'h8f,8'haf,8'hcf: flags[0]=!carry;
                0,8'h90,8'hb0,8'hd0: flags[0]=1;
                8'h80,8'h81,8'ha0,8'ha1,8'hc0,8'hc1,8'hd8,8'h96,8'hb6,8'hd6: flags[0]=carry;
                default: flags[0]=0;
            endcase
        end
    end
endmodule

// DC610 section 2.4, gate-array manual pp.92–93. Neither class
// applies in compatibility mode, which the caller qualifies.
module ka750_overflow_decode(input wire [7:0] ir, output reg dv_op,iv_op);
    always @* begin
        // These PLA terms overlap. Each matching product drives
        // the same output, with no priority between products.
        dv_op = (ir & 8'hcc)==8'h08 || (ir & 8'hec)==8'he8 ||
                (ir & 8'hf8)==8'h20;
        iv_op = (ir & 8'hdc)==8'h48 || (ir & 8'h90)==8'h80 ||
                (ir & 8'h1b)==8'h10 || (ir & 8'h6f)==8'h48 ||
                (ir & 8'ha0)==8'h80 || (ir & 8'h58)==8'h10 ||
                (ir & 8'he8)==8'he0 || (ir & 8'hbc)==8'h3c ||
                (ir & 8'hf8)==8'h78;
    end
endmodule
