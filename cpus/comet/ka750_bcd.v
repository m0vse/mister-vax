// EK-KA750-TD-002 sections 2.6.5.1.6 and 2.6.5.2. Bytes are in
// memory order. The least significant digit is WBUS[27:24], followed
// by WBUS[31:28], WBUS[19:16], ... . The sign is removed in microcode.
module ka750_bcd(
    input wire [31:0] a,b,
    input wire subtract, carry_in,
    output wire [31:0] result,
    output wire carry_out
);
    // Propagate across equal digits for subtract, sums of 9 for add.
    // Use an adder carry chain so the decimal adjustment for one
    // digit is independent of the adjusted output of the previous one.
    wire [7:0] gen_c, prop_c;
    wire [8:0] carries = {1'b0,gen_c} + {1'b0,gen_c | prop_c} + {8'b0,carry_in};
    // Bit i of the sum is P[i] XOR the carry into digit i.
    wire [7:0] incoming = carries[7:0] ^ prop_c;
    assign carry_out = carries[8];
    genvar i;
    generate for(i=0;i<8;i=i+1) begin: digit
        localparam integer LO = (i ^ 6)*4;
        wire [3:0] lhs = a[LO+:4], rhs = b[LO+:4];
        wire [4:0] sum = {1'b0,lhs}+{1'b0,rhs};
        // DC608 tables 3/4 (pp.68–69) define quasi-BCD carry even
        // for non-decimal operands. Generation is suppressed for
        // 4+C, 4+D and 5+C in either order.
        wire hole=(lhs==4 && (rhs==12 || rhs==13)) || (lhs==5 && rhs==12) ||
                  (rhs==4 && (lhs==12 || lhs==13)) || (rhs==5 && lhs==12);
        assign gen_c[i] = subtract ? lhs<rhs : sum>9 && !hole;
        assign prop_c[i] = subtract ? lhs==rhs : sum>=9 && sum[0] && !gen_c[i];
        wire [3:0] inc = {3'b0,incoming[i]};
        wire adjust = gen_c[i] || (prop_c[i] && incoming[i]);
        // The high bit of a corrected decimal digit is asserted
        // only for 8 and 9. ECKAB 4118 also exercises a sum of 21.
        wire [3:0] corrected=sum[3:0]+inc+4'd6;
        wire [3:0] adjusted={corrected[3] && ~|corrected[2:1],corrected[2:0]};
        assign result[LO+:4] = subtract ?
            lhs-rhs-inc+(adjust ? 4'd10 : 4'd0) :
            adjust ? adjusted : lhs+rhs+inc;
    end endgenerate
endmodule
