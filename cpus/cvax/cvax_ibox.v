// Partial CVAX IPLA and specifier counter. Window starts at the current PC.
// DEC.NEXT consumes opcode + first specifier, then successive specifiers,
// then dispatches execution without consuming another byte.
module cvax_ibox #(parameter bit CFPA=0) (
    input wire clk, reset, advance, ready, load_id, fpd,
    input wire [47:0] window,
    output wire need_bytes, bad, iid,
    output reg [10:0] imab,
    output reg [2:0] consumed,
    output reg [7:0] opcode,
    output reg extended_fp,
    output reg [7:0] specifier,
    output reg [5:0] wsn,
    output reg [3:0] rn,
    output reg register_dest, previous_reg,
    output reg [3:0] old_rn,
    output reg [1:0] access_type, data_length,
    output reg [31:0] mid
);

    localparam IID=0, SECOND=1, THIRD=2, FOURTH=3, FIFTH=4, SIXTH=5, EXEC=6, INDEX_BASE=7, FP_FIRST=8;
    localparam [1:0] A=0, V=1, R=2, M=3; // address, variable, read, modify
    localparam [1:0] B=0, W=1, L=2, Q=3;
    reg [3:0] phase, next_phase, after_index;
    assign iid = phase == IID;
    assign need_bytes = phase != EXEC;
    wire [7:0] op = iid ? window[7:0] : opcode;
    wire [7:0] spec = iid ? window[15:8] : window[7:0];
    wire [31:0] extra = iid ? window[47:16] : window[39:8];
    wire [3:0] mode = spec[7:4];
    wire pc_mode = spec[3:0] == 15;
    wire word_disp = op == 8'h30 || op == 8'h31;
    wire branch = word_disp || op == 8'h10 || op == 8'h11 ||
                  (op >= 8'h12 && op <= 8'h15) || (op >= 8'h18 && op <= 8'h1f);
    // CVAX design spec, IPLA bit 22. Without a CFPA, fault before
    // evaluating any F/D/G specifier. The integer "warm" functions remain.
    wire fp_short = (op >= 8'h40 && op <= 8'h56) ||
                    (op >= 8'h60 && op <= 8'h76);
    wire fp_extended = op == 8'hfd &&
                       ((spec >= 8'h40 && spec <= 8'h55) ||
                        spec == 8'h33 || spec == 8'h99);
    wire acb_disp = iid && (opcode == 8'h4f || opcode == 8'h6f || opcode == 8'hf1 || opcode == 8'h9d || opcode == 8'h3d);
    wire byte_disp = iid && ((opcode >= 8'he0 && opcode <= 8'he7) ||
                            opcode == 8'he8 || opcode == 8'he9 ||
                            (opcode >= 8'hf2 && opcode <= 8'hf5));

    // IPLA subset. Each ordered operand encodes access and data length.
    // Memory and register execution entries differ by bit 1 where indicated.
    reg [2:0] count;
    reg [10:0] entry;
    reg [3:0] first, second, third, fourth, fifth;
    reg split;
    wire fp_g = !iid && extended_fp;
    wire fp_wide = fp_g || op[5];
    wire [1:0] fp_len = fp_wide ? Q : L;
    wire [3:0] operand = (iid || phase==FP_FIRST) ? first : phase == SECOND ? second :
                         phase == THIRD ? third : phase == FOURTH ? fourth :
                         phase == FIFTH ? fifth : op==8'h0a ? {V,L} : {A,B};
    wire [1:0] len = op[6] ? L : op[5] ? W : B;
    always @* begin
        count = 0;
        entry = 11'h7fe;
        split = 0;
        first = {R,L};
        second = {R,L};
        third = {R,L};
        fourth = {R,L};
        fifth = {R,L};
        if (CFPA && (fp_short || fp_g)) begin
            split=1;
            first={R,fp_len}; second={V,fp_len};
            count=2;
            // CVTGF and CVTFG are outside the regular G opcode block.
            // FD 33 shares its low five bits with the one-operand TSTG.
            if (fp_g && (op==8'h99 || op==8'h33)) begin
                first={R,op==8'h99 ? L : Q}; second={V,op==8'h99 ? Q : L};
                entry=op==8'h99 ? 11'h464 : 11'h460;
            end else case (op[4:0])
                0,2,4,6: begin second={M,fp_len}; entry=fp_wide ? 11'h4d4 : 11'h4d0; end
                1,3,5,7: begin
                    second={R,fp_len}; third={V,fp_len};
                    count=3; entry=fp_wide ? 11'h464 : 11'h460;
                end
                8,9,10,11: begin
                    second={V,op[1:0]==0 ? B : op[1:0]==1 ? W : L};
                    entry=11'h460;
                end
                12,13,14: begin
                    first={R,op[1:0]==0 ? B : op[1:0]==1 ? W : L};
                    entry=fp_wide ? 11'h464 : 11'h460;
                end
                15: begin
                    second={R,fp_len}; third={M,fp_len};
                    count=3; entry=fp_wide ? 11'h4e4 : 11'h4e0;
                end
                16: entry=fp_wide ? 11'h594 : 11'h590;
                17: begin second={R,fp_len}; entry=fp_wide ? 11'h4dc : 11'h4d8; end
                18: entry=fp_wide ? 11'h464 : 11'h460;
                19: begin split=0; count=1; entry=fp_wide ? 11'h518 : 11'h528; end
                20: begin // EMOD: extension is a word only for G
                    count=5; entry=11'h4f4;
                    second={R,fp_g ? W : B}; third={R,fp_len};
                    fourth={V,L}; fifth={V,fp_len};
                end
                21: begin // POLY
                    count=3; entry=fp_wide ? 11'h4ec : 11'h4e8;
                    second={R,W}; third={A,B};
                end
                22: begin second={V,fp_wide ? L : Q}; entry=fp_wide ? 11'h460 : 11'h464; end
                default: entry=11'h282;
            endcase
        end else case (op)
            8'h86,8'ha6,8'hc6: begin // DIVx2
                count = 2; entry = 11'h468; split = 1;
                first = {R,len}; second = {M,len};
            end
            8'h87,8'ha7,8'hc7: begin // DIVx3
                count = 3; entry = 11'h46c; split = 1;
                first = {R,len}; second = {R,len}; third = {V,len};
            end
            8'h84,8'ha4,8'hc4: begin // MULx2
                count = 2; entry = 11'h510; split = 1;
                first = {R,len}; second = {M,len};
            end
            8'h85,8'ha5,8'hc5: begin // MULx3
                count = 3; entry = 11'h514; split = 1;
                first = {R,len}; second = {R,len}; third = {V,len};
            end
            8'hd8,8'hd9: begin // ADWC, SBWC
                count = 2; entry = op[0] ? 11'h424 : 11'h420; split = 1;
                second = {M,L};
            end
            8'hdc: begin // MOVPSL
                count = 1; entry = 11'h58c;
                first = {V,L};
            end
            8'h33,8'hf6,8'hf7: begin // CVTWB, CVTLB, CVTLW
                count = 2; entry = 11'h598; split = 1;
                first = {R,op == 8'h33 ? W : L};
                second = {V,op == 8'hf7 ? W : B};
            end
            8'h00: entry = 11'h180; // HALT checks mode in microcode
            8'h01: begin // NOP
                count = 0; entry = 11'h182;
            end
            8'h06: entry = 11'h18c; // LDPCTX
            8'h07: entry = 11'h18e; // SVPCTX
            8'h02: begin // REI
                count = 0; entry = 11'h184;
            end
            8'h03: entry = 11'h186; // BPT
            8'hfc: entry = 11'h198; // XFC
            8'h0a: begin // INDEX, five longword reads then destination
                count = 6; entry = 11'h49c; split = 1;
            end
            8'h04: entry = 11'h188; // RET
            8'hfa,8'hfb: begin // CALLG, CALLS
                count = 2; entry = 11'h498; split = 1;
                first = op[0] ? {R,L} : {A,B};
                second = {A,B};
            end
            8'h05: begin // RSB
                count = 0; entry = 11'h18a;
            end
            8'h16: begin // JSB
                count = 1; entry = 11'h484;
                first = {A,B};
            end
            8'h17: begin // JMP
                count = 1; entry = 11'h480;
                first = {A,B};
            end
            8'h0c,8'h0d: begin // PROBER, PROBEW
                count = 3; entry = 11'h4c8; split = 1;
                first = {R,B}; second = {R,W}; third = {A,B};
            end
            8'h0e,8'h0f: begin // INSQUE, REMQUE
                count = 2; entry = op[0] ? 11'h4ac : 11'h4a8; split = 1;
                first = {A,B}; second = op[0] ? {V,L} : {A,B};
            end
            8'h5c,8'h5d: begin // INSQHI, INSQTI
                count = 2; entry = 11'h4cc; split = 1;
                first = {A,B}; second = {A,Q};
            end
            8'h5e,8'h5f: begin // REMQHI, REMQTI
                count = 2; entry = 11'h4f8; split = 1;
                first = {A,Q}; second = {V,L};
            end
            // DEC EMULAT: the guest handler receives the parsed operands
            // via the emulated-instruction SCB vector. Operand six is .ab.
            8'h38: begin // EDITPC
                count = 4; entry = 11'h474; split = 1;
                first = {R,W}; second = {A,B}; third = {A,B}; fourth = {A,B};
            end
            8'h0b: begin // CRC
                count = 4; entry = 11'h474; split = 1;
                first = {A,B}; second = {R,L}; third = {R,W}; fourth = {A,B};
            end
            8'hf9: begin // CVTLP
                count = 3; entry = 11'h474; split = 1;
                first = {R,L}; second = {R,W}; third = {A,B};
            end
            8'h36: begin // CVTPL
                count = 3; entry = 11'h478; split = 1;
                first = {R,W}; second = {A,B}; third = {V,L};
            end
            8'h24,8'h26: begin // CVTPT, CVTTP
                count = 5; entry = 11'h474; split = 1;
                first = {R,W}; second = {A,B}; third = {A,B}; fourth = {R,W}; fifth = {A,B};
            end
            8'h2e,8'h2f: begin // MOVTC, MOVTUC
                count = 6; entry = 11'h474; split = 1;
                first = {R,W}; second = {A,B}; third = {R,B}; fourth = {A,B}; fifth = {R,W};
            end
            8'hf8: begin // ASHP
                count = 6; entry = 11'h474; split = 1;
                first = {R,B}; second = {R,W}; third = {A,B}; fourth = {R,B}; fifth = {R,W};
            end
            8'h21,8'h23,8'h25,8'h27: begin // ADDP6, SUBP6, MULP, DIVP
                count = 6; entry = 11'h474; split = 1;
                first = {R,W}; second = {A,B}; third = {R,W}; fourth = {A,B}; fifth = {R,W};
            end
            8'h08,8'h09,8'h20,8'h22,8'h37,8'h39: begin // CVTPS, CVTSP, ADDP4, SUBP4, CMPP4, MATCHC
                count = 4; entry = 11'h474; split = 1;
                first = {R,W}; second = {A,B}; third = {R,W}; fourth = {A,B};
            end
            8'h34,8'h35: begin // MOVP, CMPP3
                count = 3; entry = 11'h474; split = 1;
                first = {R,W}; second = {A,B}; third = {A,B};
            end
            8'h28,8'h29: begin // MOVC3, CMPC3
                count = 3; entry = op[0] ? 11'h4f0 : 11'h524; split = 1;
                first = {R,W}; second = {A,B}; third = {A,B};
            end
            8'h2a,8'h2b: begin // SCANC, SPANC
                count = 4; entry = 11'h47c; split = 1;
                first = {R,W}; second = {A,B}; third = {A,B}; fourth = {R,B};
            end
            8'h2c,8'h2d: begin // MOVC5, CMPC5
                count = 5; entry = op[0] ? 11'h4f0 : 11'h524; split = 1;
                first = {R,W}; second = {A,B}; third = {R,B}; fourth = {R,W}; fifth = {A,B};
            end
            8'h3c: begin // MOVZWL
                count = 2; entry = 11'h59c; split = 1;
                first = {R,W}; second = {V,L};
            end
            8'h78,8'h79: begin // ASHL, ASHQ
                count = 3; entry = 11'h45c; split = 1;
                first = {R,B}; second = {R,op[0] ? Q : L}; third = {V,op[0] ? Q : L};
            end
            8'h3a,8'h3b: begin // LOCC, SKPC
                count = 3; entry = 11'h454; split = 1;
                first = {R,B}; second = {R,W}; third = {A,B};
            end
            8'h7a: begin // EMUL
                count = 4; entry = 11'h514; split = 1;
                fourth = {V,Q};
            end
            8'h7b: begin // EDIV
                count = 4; entry = 11'h51c; split = 1;
                second = {R,Q}; third = {V,L}; fourth = {V,L};
            end
            8'h7c: begin // CLRQ
                count = 1; entry = 11'h588;
                first = {V,Q};
            end
            8'h7d: begin // MOVQ
                count = 2; entry = 11'h59c; split = 1;
                first = {R,Q}; second = {V,Q};
            end
            8'h98,8'h99,8'h32: begin // CVTBL, CVTBW, CVTWL
                count = 2; entry = op == 8'h32 ? 11'h450 : 11'h44c; split = 1;
                first = {R,op == 8'h32 ? W : B};
                second = {V,op == 8'h99 ? W : L};
            end
            8'h9a: begin // MOVZBL
                count = 2; entry = 11'h59c; split = 1;
                first = {R,B}; second = {V,L};
            end
            8'h9b: begin // MOVZBW
                count = 2; entry = 11'h59c; split = 1;
                first = {R,B}; second = {V,W};
            end
            8'h9c: begin // ROTL
                count = 3; entry = 11'h458; split = 1;
                first = {R,B}; third = {V,L};
            end
            8'h9e: begin // MOVAB
                count = 2; entry = 11'h59c; split = 1;
                first = {A,B}; second = {V,L};
            end
            8'h3e: begin // MOVAW
                count = 2; entry = 11'h59c; split = 1;
                first = {A,W}; second = {V,L};
            end
            8'h7e: begin // MOVAQ
                count = 2; entry = 11'h59c; split = 1;
                first = {A,Q}; second = {V,L};
            end
            8'hde: begin // MOVAL
                count = 2; entry = 11'h59c; split = 1;
                first = {A,L}; second = {V,L};
            end
            8'h9f: begin // PUSHAB
                count = 1; entry = 11'h444;
                first = {A,B};
            end
            8'h3f: begin // PUSHAW
                count = 1; entry = 11'h444;
                first = {A,W};
            end
            8'h7f: begin // PUSHAQ
                count = 1; entry = 11'h444;
                first = {A,Q};
            end
            8'hdf: begin // PUSHAL
                count = 1; entry = 11'h444;
                first = {A,L};
            end
            8'hb8,8'hb9: begin // BISPSW, BICPSW
                count = 1; entry = 11'h520;
                first = {R,W};
            end
            8'hba: begin // POPR
                count = 1; entry = 11'h4a0;
                first = {R,W};
            end
            8'hbb: begin // PUSHR
                count = 1; entry = 11'h4a4;
                first = {R,W};
            end
            8'hbc,8'hbd,8'hbe,8'hbf: begin // CHMK, CHME, CHMS, CHMU
                count = 1; entry = 11'h4b8 + {7'b0,op[1:0],2'b0};
                first = {R,W};
            end
            8'hda: begin // MTPR
                count = 2; entry = 11'h4b0;
            end
            8'hdb: begin // MFPR
                count = 2; entry = 11'h4b4; split = 1;
                second = {V,L};
            end
            8'hdd: begin // PUSHL
                count = 1; entry = 11'h444;
            end
            8'he0, 8'he1, 8'he2, 8'he3, 8'he4, 8'he5, 8'he6, 8'he7: begin // BBx
                count = 2; entry = 11'h490; split = 1;
                second = {V,B};
            end
            8'he8, 8'he9: begin // BLBx
                count = 1; entry = 11'h500;
            end
            8'hea, 8'heb, 8'hee, 8'hef: begin // FIELDX
                count = 4; entry = 11'h508; split = 1;
                second = {R,B}; third = {V,B}; fourth = {V,L};
            end
            8'hec, 8'hed: begin // CMPxV
                count = 4; entry = 11'h508; split = 1;
                second = {R,B}; third = {V,B};
            end
            8'hf0: begin // INSV
                count = 4; entry = 11'h470; split = 1;
                third = {R,B}; fourth = {V,B};
            end
            8'h9d,8'h3d: begin // ACBB, ACBW
                count = 3; entry = 11'h48c; split = 1;
                first = {R,op[7] ? B : W};
                second = first;
                third = {M,op[7] ? B : W};
            end
            8'hf1: begin // ACBL
                count = 3; entry = 11'h48c; split = 1;
                third = {M,L};
            end
            8'hf2, 8'hf3: begin // AOBx
                count = 2; entry = 11'h488; split = 1;
                second = {M,L};
            end
            8'hf4, 8'hf5: begin // SOBx
                count = 1; entry = 11'h504;
                first = {M,L};
            end
            8'h58: begin // ADAWI takes the address, then acquires the lock.
                count = 2; entry = 11'h448; split = 1;
                first = {R,W}; second = {V,W};
            end
            8'h80, 8'ha0, 8'hc0: begin // ADDx2
                count = 2; entry = 11'h40c; split = 1;
                first = {R,len}; second = {M,len};
            end
            8'h81, 8'ha1, 8'hc1: begin // ADDx3
                count = 3; entry = 11'h430; split = 1;
                first = {R,len}; second = {R,len}; third = {V,len};
            end
            8'h82, 8'ha2, 8'hc2: begin // SUBx2
                count = 2; entry = 11'h410; split = 1;
                first = {R,len}; second = {M,len};
            end
            8'h83, 8'ha3, 8'hc3: begin // SUBx3
                count = 3; entry = 11'h434; split = 1;
                first = {R,len}; second = {R,len}; third = {V,len};
            end
            8'h88, 8'ha8, 8'hc8: begin // BISx2
                count = 2; entry = 11'h414; split = 1;
                first = {R,len}; second = {M,len};
            end
            8'h89, 8'ha9, 8'hc9: begin // BISx3
                count = 3; entry = 11'h438; split = 1;
                first = {R,len}; second = {R,len}; third = {V,len};
            end
            8'h8a, 8'haa, 8'hca: begin // BICx2
                count = 2; entry = 11'h418; split = 1;
                first = {R,len}; second = {M,len};
            end
            8'h8b, 8'hab, 8'hcb: begin // BICx3
                count = 3; entry = 11'h43c; split = 1;
                first = {R,len}; second = {R,len}; third = {V,len};
            end
            8'h8c, 8'hac, 8'hcc: begin // XORx2
                count = 2; entry = 11'h41c; split = 1;
                first = {R,len}; second = {M,len};
            end
            8'h8d, 8'had, 8'hcd: begin // XORx3
                count = 3; entry = 11'h440; split = 1;
                first = {R,len}; second = {R,len}; third = {V,len};
            end
            8'h8e, 8'hae, 8'hce: begin // MNEGx
                count = 2; entry = 11'h42c; split = 1;
                first = {R,len}; second = {V,len};
            end
            8'h8f, 8'haf, 8'hcf: begin // CASEx
                count = 3; entry = 11'h494; split = 1;
                first = {R,len}; second = {R,len}; third = {R,len};
            end
            8'h90, 8'hb0, 8'hd0: begin // MOVx
                count = 2; entry = 11'h59c; split = 1;
                first = {R,len}; second = {V,len};
            end
            8'h91, 8'hb1, 8'hd1: begin // CMPx
                count = 2; entry = 11'h404; split = 1;
                first = {R,len}; second = {R,len};
            end
            8'h92, 8'hb2, 8'hd2: begin // MCOMx
                count = 2; entry = 11'h428; split = 1;
                first = {R,len}; second = {V,len};
            end
            8'h93, 8'hb3, 8'hd3: begin // BITx
                count = 2; entry = 11'h408; split = 1;
                first = {R,len}; second = {R,len};
            end
            8'h94, 8'hb4, 8'hd4: begin // CLRx
                count = 1; entry = 11'h588;
                first = {V,len};
            end
            8'h95, 8'hb5, 8'hd5: begin // TSTx
                count = 1; entry = 11'h400;
                first = {R,len};
            end
            8'h96, 8'hb6, 8'hd6: begin // INCx
                count = 1; entry = 11'h580;
                first = {M,len};
            end
            8'h97, 8'hb7, 8'hd7: begin // DECx
                count = 1; entry = 11'h584;
                first = {M,len};
            end

            default: entry = 11'h7fe;
        endcase
    end

    wire [3:0] following = phase==FP_FIRST ? (count==1 ? EXEC : SECOND) :
                           phase+4'd1 == {1'b0,count} ? EXEC : phase+4'd1;
    wire indexed = phase == INDEX_BASE;
    wire [2:0] spec_bytes = iid ? 2 : 1;
    reg invalid;
    assign bad = invalid && (!need_bytes || ready);
    always @* begin
        consumed = 0;
        imab = 11'h7fe;
        next_phase = IID;
        invalid = 0;
        if (load_id) begin
            consumed = acb_disp ? 2 : byte_disp || data_length == B ? 1 :
                       data_length == W ? 2 : 4;
        end else if (phase == EXEC) begin
            imab = entry | (split && register_dest ? 11'd2 : 11'd0);
        end else if (ready) begin
            if (iid && fpd) begin
                // Restart from registers, without fetching the specifiers again.
                imab = 11'h380;
                consumed = 1;
            end else if (iid && CFPA && fp_extended) begin
                // Consume the FD prefix separately so a long displacement
                // still fits in the six-byte instruction window.
                imab=11'h182;
                consumed=2;
                next_phase=FP_FIRST;
            end else if (iid && ((fp_short && (!CFPA || entry==11'h282)) || fp_extended)) begin
                imab = 11'h282;
                consumed = fp_extended ? 2 : 1;
            end else if (iid && (op==8'hff || op==8'hfd)) begin
                // Reserved FF encodings (including BUGW and BUGL) and
                // remaining FD opcodes fault at the prefix. Leave the
                // message or operands for the OS. INTEXC.MIC RSRV.INST.FLT.
                imab = 11'h282;
                consumed = 2;
            end else if (iid && branch) begin
                imab = op == 8'h10 || op == 8'h30 ? 11'h190 :
                       op == 8'h11 || op == 8'h31 ? 11'h192 : 11'h19e;
                consumed = word_disp ? 3 : 2;
            end else if (count == 0) begin
                invalid = entry == 11'h7fe;
                imab = entry;
                consumed = 1;
            end else begin
                next_phase = indexed ? after_index : following;
                consumed = spec_bytes;
                case (mode)
                    0,1,2,3: begin
                        invalid = indexed || operand[3:2] != R;
                        imab = 11'h080;
                    end
                    4: begin
                        invalid = indexed || pc_mode;
                        imab = 11'h082;
                        next_phase = INDEX_BASE;
                    end
                    5: begin
                        invalid = indexed || pc_mode || operand[3:2] == A;
                        imab = 11'h084;
                    end
                    6: begin
                        invalid = pc_mode;
                        imab = indexed ? 11'h0c6 : 11'h086;
                    end
                    7: begin
                        invalid = pc_mode;
                        imab = indexed ? 11'h0c8 : 11'h088;
                    end
                    8: begin
                        invalid = pc_mode && (indexed || operand[3:2] == M);
                        imab = pc_mode ? 11'h08e : indexed ? 11'h0cc : 11'h08c;
                    end
                    9: begin
                        if (pc_mode) consumed = spec_bytes + 4;
                        imab = pc_mode ? (indexed ? 11'h0d2 : 11'h092) :
                                         (indexed ? 11'h0d0 : 11'h090);
                    end
                    default: begin
                        imab = (indexed ? 11'h0d4 : 11'h094) | (mode[0] ? 11'd2 : 11'd0);
                        consumed = spec_bytes + (mode[2:1] == 1 ? 1 : mode[2:1] == 2 ? 2 : 4);
                    end
                endcase
            end
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            phase <= IID;
            opcode <= 0;
            extended_fp <= 0;
            access_type <= A;
            data_length <= L;
            wsn <= 32;
            mid <= 0;
            specifier <= 0;
            rn <= 0;
            old_rn <= 0;
            previous_reg <= 0;
            register_dest <= 0;
            after_index <= IID;
        end else if (advance && (ready || !need_bytes)) begin
            if (load_id)
                mid <= byte_disp ? {{24{window[7]}},window[7:0]} :
                       acb_disp ? {{16{window[15]}},window[15:0]} :
                       data_length == B ? {24'b0,window[7:0]} :
                       data_length == W ? {16'b0,window[15:0]} : window[31:0];
            else begin
                phase <= next_phase;
                if (iid) begin
                    extended_fp <= next_phase==FP_FIRST;
                    opcode <= next_phase==FP_FIRST ? spec : op;
                end
                if (phase==EXEC && (entry==11'h518 || entry==11'h528)) wsn<=34;
                if (iid && branch)
                    mid <= word_disp ? {{16{window[23]}},window[23:8]} :
                                       {{24{window[15]}},window[15:8]};
                else if (need_bytes && count != 0) begin
                    specifier <= spec;
                    // The index and its base form one operand. FIELDX
                    // needs the register preceding the entire pair.
                    if (!indexed) begin
                        old_rn <= rn;
                        previous_reg <= register_dest;
                    end
                    rn <= spec[3:0];
                    register_dest <= mode == 5;
                    if (spec == 8'h9f || mode >= 14) mid <= extra;
                    else if (mode >= 12) mid <= {{16{extra[15]}},extra[15:0]};
                    else if (mode >= 10) mid <= {{24{extra[7]}},extra[7:0]};
                    if (!indexed) begin
                        if (mode == 4) after_index <= following;
                        {access_type,data_length} <= operand;
                        case (phase)
                            IID, FP_FIRST: wsn <= 32;
                            SECOND: wsn <= 34;
                            THIRD:  wsn <= 36;
                            FOURTH: wsn <= 39;
                            FIFTH:  wsn <= 35;
                            SIXTH:  wsn <= 33;
                            default: wsn <= 32;
                        endcase
                    end
                end
            end
        end
    end
endmodule
