// DC610 CCC Tables 2–5, pp.95–103. dz_psw_h[0] is the ALUC L pin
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
        8'h8c,8'h8d,8'hac,8'had,8'hcc,8'hcd,8'h9c,
        8'hee,8'hef,8'h0b,8'h0c,8'h0d,8'hda,8'hdb:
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
        8'h91,8'hb1,8'hd1,8'hec,8'hed,8'h8f,8'haf,8'hcf,
        8'h29,8'h2c,8'h2d,8'h2e,8'h2f,8'h0e:
            cc_op1_h={dz_psw_h[3]^dz_psw_h[1],dz_psw_h[2],1'b0,dz_psw_h[0]};
        8'h95,8'hb5,8'hd5,8'h98,8'h99,8'h32,
        8'h86,8'h87,8'ha6,8'ha7,8'hc6,8'hc7,8'h7b,8'h78,
        8'h4a,8'h4b,8'h6a,8'h6b,8'h36,8'hf9:
            cc_op1_h={dz_psw_h[3:2],2'b00};
        // Narrowing CVT: second operation sets V from the upper residue.
        8'hf6,8'hf7,8'h33,8'h84,8'h85,8'ha4,8'ha5,8'hc4,8'hc5,
        8'h48,8'h49,8'h68,8'h69:begin
            cc_op1_h={dz_psw_h[3:2],2'b00};
            cc_op2_h={cc_h[3:2],~(&wmuxz_h),cc_h[0]};
        end
        // Quadword N/Z accumulate across the two original micro-operations.
        8'h7d:begin
            cc_op1_h={dz_psw_h[3:1],cc_h[0]};
            cc_op2_h={dz_psw_h[3],dz_psw_h[2]&cc_h[2],1'b0,cc_h[0]};
        end
        8'h7c:cc_op1_h={dz_psw_h[3:1],cc_h[0]};
        8'h7e,8'h7f:cc_op1_h={dz_psw_h[3:2],1'b0,cc_h[0]};
        8'h79,8'h7a:begin // ASHQ, EMUL
            cc_op1_h={dz_psw_h[3:2],2'b00};
            cc_op2_h={dz_psw_h[3],dz_psw_h[2]&cc_h[2],1'b0,cc_h[0]};
        end
        // Floating results use WBUS15 independently of the integer size.
        8'h50,8'h70,8'h4f,8'h6f:cc_op2_h={wbus_15_h,dz_psw_h[2],1'b0,cc_h[0]};
        8'h40,8'h41,8'h42,8'h43,8'h44,8'h45,8'h46,8'h47,
        8'h4c,8'h4d,8'h4e,8'h52,8'h53,8'h54,8'h55,8'h56,
        8'h60,8'h61,8'h62,8'h63,8'h64,8'h65,8'h66,8'h67,
        8'h6c,8'h6d,8'h6e,8'h72,8'h73,8'h74,8'h75,8'h76:
            cc_op1_h={wbus_15_h,dz_psw_h[2],2'b00};
        8'h51,8'h71:begin // CMPF, CMPD: FP CMP N, DC610 p.95
            cc_op1_h={(ir_h==8'h51 ? wbus_15_h : dz_psw_h[0]),dz_psw_h[2],2'b00};
            cc_op2_h={wbus_15_h|(((&wmuxz_h[1:0]))&~dz_psw_h[0]),dz_psw_h[2],2'b00};
        end
        // Field, loop and processor-control instructions (Table 4).
        8'hea,8'heb,8'h39,8'h3a,8'h3b:cc_op1_h={1'b0,dz_psw_h[2],2'b00};
        8'h9d,8'h3d:cc_op1_h={dz_psw_h[3:1],cc_h[0]};
        8'hf0,8'hf1,8'hf2,8'hf3,8'hf4,8'hf5:cc_op2_h={dz_psw_h[3:1],cc_h[0]};
        8'h58:cc_op2_h={dz_psw_h[3:1],~dz_psw_h[0]};
        8'h28,8'h2a,8'h2b:cc_op2_h={1'b0,dz_psw_h[2],2'b00};
        8'h0a:cc_op2_h={dz_psw_h[3:2],2'b00};
        8'h0f:begin // REMQUE
            cc_op1_h={dz_psw_h[3]^dz_psw_h[1],dz_psw_h[2],1'b0,dz_psw_h[0]};
            cc_op2_h={cc_h[3:2],(&wmuxz_h),cc_h[0]};
        end
        default: begin end
    endcase
    // Partial CCOP1 decode inferred from ECKAB 091 (listing pp.770–773).
    // DC610 p.91 leaves these combinations unspecified. Only N is observed.
    case (ir_h)
        8'h90,8'hb0,8'hd0,8'hfa,8'hfb,8'he0,8'he1,8'he2,8'he3,
        8'he4,8'he5,8'he6,8'he7,8'h59,8'h5c,8'h9a,8'hb3,8'hd3,
        8'h58,8'h04,8'h20,8'h88,8'h89,8'ha8,8'ha9,8'hc8,8'hc9:
            cc_op1_h[3]=dz_psw_h[3];
        // The field comparison path extends to the adjacent extract codes.
        8'hee,8'hef,8'hf0,8'h0e: cc_op1_h[3]=dz_psw_h[3]^dz_psw_h[1];
        8'h4f,8'h6f: cc_op1_h[3]=wbus_15_h;
        8'h30: cc_op1_h[3]=dz_psw_h[0];
        8'h31: cc_op1_h[3]=dz_psw_h[1];
        8'h10,8'h11,8'h1b: cc_op1_h[3]=cc_h[3];
        default: begin end
    endcase
    // ECKAB 093, lines 1153–1179. The floating sign/exponent occupies
    // the low word. The string and queue paths test the full result.
    case (ir_h)
        8'h08,8'h09,8'h0e,8'h00,8'h78: cc_op2_h[2]=&wmuxz_h;
        8'h44,8'h45,8'h46,8'h47,
        8'h4c,8'h4d,8'h4e,8'h64,
        8'h65,8'h66,8'h67,8'h6c,8'h6d,8'h6e: cc_op2_h[2]=&wmuxz_h[1:0];
        8'h40,8'h41,8'h42,8'h43,8'h60,8'h61,8'h62,8'h63,
        8'he8,8'he9,8'h86,8'h87,8'ha6,8'ha7,8'hc6,8'hc7,
        8'h0a,8'h0c,8'h76,8'h96,8'h97,8'hb6,8'hb7,8'hd6,8'hd7:
            cc_op2_h[2]=dz_psw_h[2];
        default: begin end
    endcase
    // DC610 p.91 leaves unused CCOP2 combinations unspecified. ECKAB
    // 08F (pp.761–764) exercises the shared N inputs separately from ZVC.
    // Use the normal sized sign on the integer ALU and field paths.
    case (ir_h)
        8'h80,8'h81,8'ha0,8'ha1,8'hc0,8'hc1,8'hd8,8'h0c,8'h10,
        8'h0b,8'h3f,8'h78,8'h96,8'h98: cc_op2_h[3]=dz_psw_h[3];
        // Floating sign is bit 15 even for byte and longword operations.
        8'h4c,8'h4d,8'h4e,8'h6c,8'h6d,8'h6e,8'h53,8'h73,8'h74:
            cc_op2_h[3]=wbus_15_h;
        // Vectors 2,4,8,F,10,15,17,1B isolate the low-word zero and
        // active-low carry inputs of the compare path (DC610 p.95).
        8'h41,8'h61: cc_op2_h[3]=(&wmuxz_h[1:0]) & dz_psw_h[0];
        8'h11,8'h0e,8'h5c,8'he4,8'he5,8'hf7,8'h76: cc_op2_h[3]=cc_h[3];
        default: begin end
    endcase
    // DC610 pp.97–99 distinguish sized overflow, the nonzero residue
    // and the size-selected zero input. ECKAB 095 (pp.788–790) probes
    // these additional CCOP2 selects, including data in unused lanes.
    case (ir_h)
        8'h00,8'h06,8'h07: cc_op2_h[1]=dz_psw_h[2];
        8'h44,8'h45,8'h64,8'h65: cc_op2_h[1]=~(&wmuxz_h);
        8'h18,8'h19: cc_op2_h[1]=dz_psw_h[1];
        8'h08,8'h12,8'h1c,8'h1e,8'h46,8'h4c,8'h60,8'h74,
        8'h86,8'hd8: cc_op2_h[1]=1'b0;
        default: begin end
    endcase
    // ECKAB 097 (pp.797–800) probes the otherwise unused CCOP1
    // carry selects. MOV uses CCOP2 for architectural C retention.
    // Make the observed clear paths explicit even in four-state RTL.
    case (ir_h)
        8'h9e,8'h3e,8'hde,8'h59,8'he4: cc_op1_h[0]=dz_psw_h[0];
        8'h00,8'h90,8'hb0,8'hd0: cc_op1_h[0]=1'b1;
        8'h08,8'h10,8'h1f,8'h58,8'h83,8'hcd,8'he0,8'hf0,
        8'hf4,8'hfb: cc_op1_h[0]=1'b0;
        default: begin end
    endcase
    // DC610 pp.91–92: hardware FPA supplies Z and V for floating ops.
    if (!fpa_present_l && fpa_op_h) begin
        cc_op1_h[2:1]={~fpa_z_l,~fpa_v_l};
        cc_op2_h[2:1]={~fpa_z_l,~fpa_v_l};
    end
end else begin
    // ECKAB 092, lines 888–891 and 955–958: the compatibility CCOP1
    // sign input also operates outside the MOV/CLR/TST opcode classes.
    cc_op1_h[3]=dz_psw_h[3];
    // ECKAB 094 exercises compatibility CCOP2 with byte, word and long
    // results in the control instruction group.
    cc_op2_h[2]=dz_psw_h[2];
    // ECKAB 098, listing pp.802–804, exercises CCOP1 on forms whose
    // normal execution uses CCOP2. DC610 pp.104–105 distinguishes CRY
    // from the ALUC L pin. Decode only the extra carry input here.
    // ECKAB 096 (pp.793–795) also exercises the secondary overflow
    // mux. DC610 Table 6 pp.105–106 gives the shift inputs. IR 84
    // distinguishes WBUS31 from the sized sign with a byte result.
    cc_op2_h[1]=dz_psw_h[1];
    casez (ir_h[6:0])
        7'b1?0????: if (!ir_h[7]) cc_op2_h[1]=dz_psw_h[0];
        7'h04: cc_op2_h[1]=wbus_31_h;
        default: begin end
    endcase
    case (ir_h[6:0])
        7'h02,7'h04: cc_op1_h[0]=dz_psw_h[0];
        7'h06,7'h46: cc_op1_h[0]=~dz_psw_h[0];
        default: begin end
    endcase
    // DC610 Table 6 p.104. PDP-11 byte and word forms share IR[6:0].
    casez (ir_h[6:0])
        // DC610 Table 6 pp.104–105. MOV and logical operations
        // retain C and clear V. ECKAB 098 vector 09 selects BITB (B3).
        7'b001????,                         // MOV, MOVB
        7'b011????,7'b100????,7'b101????:   // BIT, BIC, BIS (word or byte)
            cc_op1_h={dz_psw_h[3:2],1'b0,cc_h[0]};
        7'b111100?: if (!ir_h[7])          // XOR 074Rdd
            cc_op1_h={dz_psw_h[3:2],1'b0,cc_h[0]};
        // Inferred N path from ECKAB 090, lines 391–399 and 502–510.
        // IR 20 uses signed correction. IR 22 and 24 select plain sign
        // even on overflow. DC610 p.91 leaves unlisted operations undefined.
        7'b010????: begin
            cc_op2_h=dz_psw_h;
            // ROL word overflow uses the incoming N and the upper word.
            // Vectors 08 and 11 have opposite long and upper-word flags.
            cc_op2_h[1]=ir_h[2] ? (cc_h[3] ^ ~(&wmuxz_h[3:2])) :
                                  dz_psw_h[1] & ~ir_h[3];
            // Word and byte compares in 098 select opposite carry
            // polarities. IR 22 and A0 select CRY, A6 and 20 select ALUC L.
            cc_op1_h[0]=dz_psw_h[0]^ir_h[7]^ir_h[1];
            if (~|ir_h[2:1])
                cc_op2_h[3]=dz_psw_h[3]^dz_psw_h[1];
            // ECKAB 094 vectors 1, 5 and 7 distinguish the full zero
            // result from the selected low byte in the compare group.
            cc_op2_h[2]=&wmuxz_h;
        end
        7'h00: cc_op2_h[3]=dz_psw_h[3]; // Compatibility branch group
        7'h0a,7'h0b: begin
            cc_op1_h={dz_psw_h[3:2],2'b00}; // CLR, TST
            cc_op2_h=dz_psw_h; // COM, NEG
        end
        default: begin end
    endcase
end
