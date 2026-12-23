// DC610 CCC Table 2, pp.95–98. dz_psw_h[0] is the ALUC L pin
// (complement of CRY); the incoming architectural C is cc_h[0].
// Unsupported operations deliberately remain X.
cc_op1_h=4'bxxxx;
cc_op2_h=4'bxxxx;
if (!comp_h) begin
    case (ir_h)
        // MOV/MOVA, CLR, MCOM, MOVZ, PUSHL/PUSHA, BIT, BIS, BIC, XOR, ROTL.
        8'h90,8'hb0,8'hd0,8'h9e,8'h3e,8'hde,8'h94,8'hb4,8'hd4,
        8'h92,8'hb2,8'hd2,8'h9a,8'h9b,8'h3c,8'hdd,8'h9f,8'h3f,8'hdf,
        8'h93,8'hb3,8'hd3,8'h88,8'h89,8'ha8,8'ha9,8'hc8,8'hc9,
        8'h8a,8'h8b,8'haa,8'hab,8'hca,8'hcb,
        8'h8c,8'h8d,8'hac,8'had,8'hcc,8'hcd,8'h9c:
            cc_op2_h={dz_psw_h[3:2],1'b0,cc_h[0]};
        // ADD and add with carry: CRY, not the active-low ALUC pin.
        8'h80,8'h81,8'ha0,8'ha1,8'hc0,8'hc1,8'hd8,8'h96,8'hb6,8'hd6:
            cc_op1_h={dz_psw_h[3:1],~dz_psw_h[0]};
        // SUB uses CCOP2; negative carry denotes unsigned borrow.
        8'h82,8'h83,8'ha2,8'ha3,8'hc2,8'hc3:
            cc_op2_h=dz_psw_h;
        // Negate / subtract with carry use CCOP1.
        8'h8e,8'hae,8'hce,8'hd9,8'h97,8'hb7,8'hd7:
            cc_op1_h=dz_psw_h;
        // CMP's N is SIGN xor OV, V is cleared, C is borrow.
        8'h91,8'hb1,8'hd1:
            cc_op1_h={dz_psw_h[3]^dz_psw_h[1],dz_psw_h[2],1'b0,dz_psw_h[0]};
        8'h95,8'hb5,8'hd5,8'h98,8'h99,8'h32:
            cc_op1_h={dz_psw_h[3:2],2'b00};
        // Narrowing CVT: second operation sets V from the upper residue.
        8'hf6,8'hf7,8'h33:begin
            cc_op1_h={dz_psw_h[3:2],2'b00};
            cc_op2_h={cc_h[3:2],~dz_psw_h[2],1'b0};
        end
        // Quadword N/Z accumulate across the two original micro-operations.
        8'h7d:begin
            cc_op1_h={dz_psw_h[3:1],cc_h[0]};
            cc_op2_h={dz_psw_h[3],dz_psw_h[2]&cc_h[2],1'b0,cc_h[0]};
        end
        8'h7c,8'h7e,8'h7f:cc_op1_h={dz_psw_h[3:1],cc_h[0]};
    endcase
end
