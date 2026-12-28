// Native specifier decode. EK-KA750-TD-002 tables 2-7 and 2-13.
// The caller supplies the current stream bytes. Only a retired decode
// or load can change the latched state.
module ka750_operand(
    input wire clk, reset, commit, disable_osr,
    input wire [5:0] but_code,
    input wire [15:0] stream,
    output reg [7:0] ir, osr,
    output reg [2:0] count,
    output reg [1:0] size,
    output reg size_known,
    output reg [3:0] offset
);
    wire first = but_code == 4 || but_code == 5;
    wire increment = but_code == 6 || (but_code == 1 && count < 2);
    wire load = increment || but_code == 7;
    wire [7:0] specifier = first ? stream[15:8] : load ? stream[7:0] : osr;
    wire pc_reg = specifier[3:0] == 15;
    always @* begin
        case (specifier[7:4])
            0,1,2,3: offset = 3;
            4: offset = pc_reg ? 12 : 13;
            5: offset = 0;
            6: offset = 8;
            7: offset = 4;
            8: offset = pc_reg ? 2 : 1;
            9: offset = pc_reg ? 7 : 11;
            10,12,14: offset = pc_reg ? 5 : 6;
            default: offset = pc_reg ? 9 : 10;
        endcase
    end

    // CMT098 INTLOG.MIC pp.256-257, DEFIN.MIC OS1..OS6, UVERFY.MIC
    // MV.DSIZE.TEST. Fields run from the first operand at the low end.
    localparam [1:0] B=0, W=1, L=2, Q=3;
    wire [7:0] opcode = first ? stream[7:0] : ir;
    wire [2:0] index = first ? 0 : count + 3'd1;
    wire [1:0] width_code = opcode[6:5];
    reg [11:0] sizes;
    // DPM19 E7 has a row even for reserved instructions. A size
    // output does not imply that IRD will accept the opcode.
    always @* begin
        sizes = 0;
        if (opcode[7] && width_code != 3 && opcode[4:0] <= 5'h0e) begin
            // Two- and three-operand arithmetic, logical and MNEG.
            sizes[3:0] = {width_code,width_code};
            if (opcode[0]) sizes[5:4] = width_code;
        end else if (opcode[7] && width_code != 3 &&
                     opcode[4:0] >= 16 && opcode[4:0] <= 23) begin
            sizes[1:0] = width_code;
            if (!opcode[2]) sizes[3:2] = width_code;
        end else case (opcode)
            8'h8f,8'haf,8'hcf: sizes[5:0]={3{width_code}};
            8'h10,8'h11,8'h12,8'h13,8'h14,8'h15,8'h18,8'h19,
            8'h16,8'h17,8'h1a,8'h1b,8'h1c,8'h1d,8'h1e,8'h1f: sizes[1:0] = B;
            8'h00: sizes = {L,W,Q,L,W,B};
            8'h0a: sizes = {6{L}};
            8'h0b: sizes[7:0]={B,W,L,B};
            8'h21,8'h23,8'h25,8'h27: sizes={B,W,B,W,B,W};
            8'hf8: sizes={B,W,B,B,W,B};
            8'hf9: sizes[5:0]={B,W,L};
            8'h36: sizes[5:0]={L,B,W};
            8'h24,8'h26: sizes[9:0]={B,W,B,B,W};
            8'h08,8'h09,8'h20,8'h22,8'h37: sizes[7:0]={B,W,B,W};
            8'h34,8'h35: sizes[5:0]={B,B,W};
            8'h38: sizes[7:0]={B,B,B,W};
            8'h2a,8'h2b: sizes[7:0]={B,B,B,W};
            8'h39: sizes[7:0]={B,W,B,W};
            8'h0c,8'h0d,8'h3a,8'h3b: sizes[5:0] = {B,W,B};
            8'h2e,8'h2f: sizes={B,W,B,B,B,W};
            8'h2c,8'h2d: sizes[9:0]={B,W,B,B,W};
            8'h28,8'h29: sizes[5:0]={B,B,W};
            8'h30,8'h31,8'hba,8'hbb: sizes[1:0] = W;
            8'h58: sizes[3:0] = {W,W};
            8'h78,8'h9c: sizes[5:0] = {L,L,B};
            8'h79: sizes[5:0] = {Q,Q,B};
            8'h7a: sizes[7:0] = {Q,L,L,L};
            8'h7b: sizes[7:0] = {L,L,Q,L};
            8'hb8,8'hb9: sizes[1:0] = W;
            8'hdc: sizes[1:0] = L;
            8'h7c,8'h7f: sizes[1:0] = Q;
            8'h48,8'h49,8'h4a,8'h4b,8'h68,8'h69,8'h6a,8'h6b:
                sizes[3:0] = {opcode[1] ? L : opcode[1:0],opcode[5] ? Q : L};
            8'h40,8'h42,8'h44,8'h46: sizes[3:0] = {L,L};
            8'h4f,8'h41,8'h43,8'h45,8'h47: sizes[5:0] = {L,L,L};
            8'h60,8'h62,8'h64,8'h66: sizes[3:0] = {Q,Q};
            8'h61,8'h63,8'h65,8'h67,8'h6f: sizes[5:0] = {Q,Q,Q};
            8'h55: sizes[5:0]={B,W,L};
            8'h75: sizes[5:0]={B,W,Q};
            8'h54: sizes[9:0]={L,L,L,B,L};
            8'h74: sizes[9:0]={Q,L,Q,B,Q};
            8'h53: sizes[1:0] = L;
            8'h73: sizes[1:0] = Q;
            8'h4c, 8'h4d, 8'h6c, 8'h6d, 8'h6e:
                sizes[3:0] = {opcode[5] ? Q : L,opcode[1:0]};
            8'h4e, 8'h50, 8'h51, 8'h52: sizes[3:0] = {L,L};
            8'h56: sizes[3:0] = {Q,L};
            8'h70, 8'h71, 8'h72, 8'h7d: sizes[3:0] = {Q,Q};
            8'h76,8'h7e: sizes[3:0] = {L,Q};
            8'h33: sizes[3:0] = {B,W};
            8'hf6: sizes[3:0] = {B,L};
            8'hf7: sizes[3:0] = {W,L};
            8'h32,8'h3c,8'h3e: sizes[3:0] = {L,W};
            8'h3f,8'hbc,8'hbd,8'hbe,8'hbf: sizes[1:0] = W;
            8'h98,8'h9a,8'h9e: sizes[3:0] = {L,B};
            8'h99,8'h9b: sizes[3:0] = {W,B};
            8'h9f: sizes[1:0] = B;
            8'hf0: sizes[7:0] = {B,B,L,L};
            8'hea,8'heb,8'hec,8'hed,8'hee,8'hef: sizes[7:0] = {L,B,B,L};
            // ACB displacement is read with explicit D-Type.
            8'h9d: sizes[5:0]={B,B,B};
            8'h3d: sizes[5:0]={W,W,W};
            8'hf1: sizes[5:0]={L,L,L};
            8'hf2,8'hf3: sizes[5:0]={B,L,L};
            8'h5c,8'h5d: sizes[3:0]={Q,B};
            8'h5e,8'h5f: sizes[3:0]={L,Q};
            8'h0f: sizes[3:0]={L,B};
            8'h0e,8'hfa: sizes[3:0]={B,B};
            8'hfb: sizes[3:0]={B,L};
            8'he0,8'he1,8'he2,8'he3,8'he4,8'he5,8'he6,8'he7: sizes[3:0] = {B,L};
            8'hdb,8'hda,8'hd8,8'hd9,8'hde: sizes[3:0] = {L,L};
            8'he8,8'he9,8'hdd,8'hdf,8'hf4,8'hf5: sizes[1:0] = L;
            8'h05: sizes[1:0]=L;
            8'hfc: sizes={6{L}};
            8'hfd: sizes={6{Q}};
            default: sizes=0;
        endcase
    end

    always @(posedge clk) begin
        if (reset) begin
            ir <= 0;
            osr <= 0;
            count <= 0;
            size <= 0;
            size_known <= 0;
        end else if (commit) begin
            if (first) ir <= opcode;
            if ((first && !disable_osr) || load) osr <= specifier;
            if (first || increment) begin
                count <= index;
                size_known <= index < 6;
                size <= index < 6 ? sizes[{index,1'b0} +: 2] : 0;
            end
        end
    end
endmodule

// DPM18 native IRDX PROMs. ECKAB V09.01 lines 5635-5645,
// CMT098 OSR.MIC. Each row packs eight {inhibit OSR, address}
// outputs. Pin order (low slice first) is CNT, FPA ENABLED L,
// REG MODE H. The addressing-mode offset is added downstream.
module ka750_irdx_prom(
    input wire [7:0] opcode,
    input wire count, fp_enabled, register_mode,
    output wire inhibit,
    output wire [10:0] address
);
    reg [95:0] row;
    wire [2:0] index = {count,!fp_enabled,register_mode};
    assign {inhibit,address} = row[index*12 +: 12];
    always @* begin
        case (opcode)
            8'h00,8'h01,8'h02,8'h03,8'h04,8'h05,8'h06,8'h07,8'h10,8'h11,8'h12,8'h13,8'h14,8'h15,8'h18,8'h19,8'h1a,8'h1b,8'h1c,8'h1d,8'h1e,8'h1f,8'h30,8'h31,8'h57,8'h59,8'h5a,8'h5b,8'h77,8'hfe,8'hff: row = 96'hbf8_bf8_bf8_bf8_bf8_bf8_bf8_bf8;
            8'h08: row = 96'haa4_aa4_aa4_aa4_bbe_bbe_bbe_bbe;
            8'h09: row = 96'haa8_aa8_aa8_aa8_bbf_bbf_bbf_bbf;
            8'h0a: row = 96'hb18_b18_b18_b18_100_100_100_100;
            8'h0b: row = 96'ha24_a24_a24_a24_b81_b81_b81_b81;
            8'h0c: row = 96'hb2a_b2a_b2a_b2a_100_100_100_100;
            8'h0d: row = 96'hb32_b32_b32_b32_100_100_100_100;
            8'h0e: row = 96'hbaa_baa_baa_baa_120_120_120_120;
            8'h0f: row = 96'haa2_aa2_aa2_aa2_3ab_150_3ab_150;
            8'h16: row = 96'hbf8_bf8_bf8_bf8_ba4_ba4_ba4_ba4;
            8'h17: row = 96'hbf8_bf8_bf8_bf8_b96_b96_b96_b96;
            8'h20,8'h22,8'h37: row = 96'ha7c_a7c_a7c_a7c_bb9_bb9_bb9_bb9;
            8'h21,8'h23,8'h25,8'h27: row = 96'ha94_a94_a94_a94_a88_a88_a88_a88;
            8'h24: row = 96'hb60_b60_b60_b60_bbc_bbc_bbc_bbc;
            8'h26: row = 96'hb68_b68_b68_b68_bbd_bbd_bbd_bbd;
            8'h28,8'h29: row = 96'hb02_b02_b02_b02_bae_bae_bae_bae;
            8'h2a,8'h2b: row = 96'ha74_a74_a74_a74_bb4_bb4_bb4_bb4;
            8'h2c,8'h2d: row = 96'hbb1_bb1_bb1_bb1_baf_baf_baf_baf;
            8'h2e,8'h2f: row = 96'hbb3_bb3_bb3_bb3_bb2_bb2_bb2_bb2;
            8'h32,8'h98,8'h99: row = 96'h851_851_851_851_8e5_8e5_8e5_8e5;
            8'h33,8'hf6,8'hf7: row = 96'h8ae_8ae_8ae_8ae_0ce_150_0ce_150;
            8'h34,8'h35: row = 96'hb12_b12_b12_b12_bb7_bb7_bb7_bb7;
            8'h36: row = 96'hbbb_bbb_bbb_bbb_bba_bba_bba_bba;
            8'h38: row = 96'habc_abc_abc_abc_bc1_bc1_bc1_bc1;
            8'h39: row = 96'hb20_b20_b20_b20_bb6_bb6_bb6_bb6;
            8'h3a,8'h3b: row = 96'hb0a_b0a_b0a_b0a_bb5_bb5_bb5_bb5;
            8'h3c,8'h9a,8'h9b: row = 96'h8ee_8ee_8ee_8ee_9de_9de_9de_9de;
            8'h3d,8'h9d,8'hf1: row = 96'h39f_28f_39f_28f_100_100_100_100;
            8'h3e,8'h90,8'h9e,8'hb0,8'hd0,8'hde: row = 96'h8ee_8ee_8ee_8ee_0f1_150_0f1_150;
            8'h3f,8'h9f,8'hdd,8'hdf: row = 96'hbf8_bf8_bf8_bf8_a06_a06_a06_a06;
            8'h40: row = 96'h888_888_b5d_b5d_110_110_35c_110;
            8'h41: row = 96'h888_888_8e6_8e6_160_160_0dc_100;
            8'h42: row = 96'hb51_b51_b5d_b5d_b45_b45_35c_110;
            8'h43: row = 96'hb51_b51_8e6_8e6_b49_b49_0dc_100;
            8'h44: row = 96'h881_881_b5d_b5d_110_110_35c_110;
            8'h45: row = 96'h881_881_8e6_8e6_160_160_0dc_100;
            8'h46: row = 96'h895_895_b5d_b5d_110_110_35c_110;
            8'h47: row = 96'h895_895_8e6_8e6_160_160_0dc_100;
            8'h48,8'h49,8'h4a: row = 96'h8c6_8c6_8e7_8e7_150_150_8e6_8e6;
            8'h4b: row = 96'h8cc_8cc_8e7_8e7_150_150_8e6_8e6;
            8'h4c,8'h4d: row = 96'hb39_b39_8e7_8e7_8b2_8b2_8e6_8e6;
            8'h4e: row = 96'h8bc_8bc_8e7_8e7_150_150_8e6_8e6;
            8'h4f: row = 96'h8e0_8e0_8e0_8e0_160_160_160_160;
            8'h50: row = 96'hb0d_b0d_b0d_b0d_311_150_311_150;
            8'h51: row = 96'h8a6_8a6_b6c_b6c_160_160_36b_100;
            8'h52: row = 96'hb1d_b1d_b1d_b1d_325_150_325_150;
            8'h53: row = 96'hbf8_bf8_bf8_bf8_b29_b29_b29_b29;
            8'h54: row = 96'h9d2_9d2_8f4_8f4_100_100_100_100;
            8'h55: row = 96'h9e1_9e1_a22_a22_100_100_100_100;
            8'h56: row = 96'h8ad_8ad_9ec_9ec_01f_01f_b6d_b6d;
            8'h58: row = 96'ha4e_a4e_a4e_a4e_247_150_247_150;
            8'h5c: row = 96'haac_aac_aac_aac_120_120_120_120;
            8'h5d: row = 96'hab2_ab2_ab2_ab2_120_120_120_120;
            8'h5e: row = 96'haba_aba_aba_aba_3ac_150_3ac_150;
            8'h5f: row = 96'haca_aca_aca_aca_3ad_150_3ad_150;
            8'h60: row = 96'h8a2_8a2_b5e_b5e_8a8_8a8_0ec_1c8;
            8'h61: row = 96'h8a2_8a2_9da_9da_8b4_8b4_367_1b8;
            8'h62: row = 96'h8a2_8a2_b5e_b5e_b56_b56_0ec_1c8;
            8'h63: row = 96'h8a2_8a2_9da_9da_b57_b57_367_1b8;
            8'h64: row = 96'h8c0_8c0_b5e_b5e_8b8_8b8_0ec_1c8;
            8'h65: row = 96'h8c0_8c0_9da_9da_8c8_8c8_367_1b8;
            8'h66: row = 96'h8e8_8e8_b5e_b5e_8d4_8d4_0ec_1c8;
            8'h67: row = 96'h8e8_8e8_9da_9da_8d8_8d8_367_1b8;
            8'h68,8'h69,8'h6a: row = 96'hb3d_b3d_8e7_8e7_868_868_8e6_8e6;
            8'h6b: row = 96'hb3d_b3d_8e7_8e7_874_874_8e6_8e6;
            8'h6c,8'h6d,8'h6e: row = 96'hb39_b39_9db_9db_8b2_8b2_9da_9da;
            8'h6f: row = 96'h8a0_8a0_8a0_8a0_b59_b59_b59_b59;
            8'h70: row = 96'hb15_b15_b15_b15_060_150_060_150;
            8'h71: row = 96'hb35_b35_b6c_b6c_b31_b31_1e6_1b8;
            8'h72: row = 96'hb15_b15_b15_b15_062_150_062_150;
            8'h73: row = 96'hbf8_bf8_bf8_bf8_b2d_b2d_b2d_b2d;
            8'h74: row = 96'hac0_ac0_8f8_8f8_8d2_8d2_100_100;
            8'h75: row = 96'hb5b_b5b_a2c_a2c_b5a_b5a_a52_a52;
            8'h76: row = 96'hb41_b41_b6e_b6e_150_150_b6d_b6d;
            8'h78: row = 96'h892_892_892_892_100_100_100_100;
            8'h79: row = 96'h892_892_892_892_170_170_170_170;
            8'h7a: row = 96'h804_804_818_818_100_100_100_100;
            8'h7b: row = 96'h864_864_864_864_170_170_170_170;
            8'h7c: row = 96'hbf8_bf8_bf8_bf8_a2a_a2a_a2a_a2a;
            8'h7d: row = 96'h9e5_9e5_9e5_9e5_1e5_150_1e5_150;
            8'h7e: row = 96'h9ee_9ee_9ee_9ee_1f1_150_1f1_150;
            8'h7f: row = 96'hbf8_bf8_bf8_bf8_a0d_a0d_a0d_a0d;
            8'h80,8'ha0,8'hc0: row = 96'ha3d_a3d_a3d_a3d_237_110_237_110;
            8'h81,8'ha1,8'hc1: row = 96'h23d_04f_23d_04f_100_100_100_100;
            8'h82,8'ha2,8'hc2: row = 96'ha5b_a5b_a5b_a5b_251_110_251_110;
            8'h83,8'ha3,8'hc3: row = 96'h25b_06f_25b_06f_100_100_100_100;
            8'h84,8'ha4,8'hc4: row = 96'ha97_a97_aa7_aa7_110_110_110_110;
            8'h85,8'ha5,8'hc5: row = 96'h840_840_81c_81c_100_100_100_100;
            8'h86: row = 96'hb09_b09_b09_b09_ab9_ab9_ab9_ab9;
            8'h87: row = 96'h88c_88c_88c_88c_acd_acd_acd_acd;
            8'h88,8'ha8,8'hc8: row = 96'ha8b_a8b_a8b_a8b_27f_110_27f_110;
            8'h89,8'ha9,8'hc9: row = 96'h28b_0af_28b_0af_100_100_100_100;
            8'h8a,8'haa,8'hca: row = 96'ha91_a91_a91_a91_28e_110_28e_110;
            8'h8b,8'hab,8'hcb: row = 96'h291_0cf_291_0cf_100_100_100_100;
            8'h8c,8'hac,8'hcc: row = 96'ha79_a79_a79_a79_277_110_277_110;
            8'h8d,8'had,8'hcd: row = 96'h279_08f_279_08f_100_100_100_100;
            8'h8e,8'hae,8'hce: row = 96'h9cf_9cf_9cf_9cf_1d0_150_1d0_150;
            8'h8f,8'haf,8'hcf: row = 96'h3a3_2af_3a3_2af_100_100_100_100;
            8'h91,8'hb1,8'hd1: row = 96'h852_852_852_852_06e_100_06e_100;
            8'h92,8'hb2,8'hd2: row = 96'h9af_9af_9af_9af_1bf_150_1bf_150;
            8'h93,8'hb3,8'hd3: row = 96'h80a_80a_80a_80a_04e_100_04e_100;
            8'h94,8'hb4,8'hd4: row = 96'hbf8_bf8_bf8_bf8_a21_a21_a21_a21;
            8'h95,8'hb5,8'hd5: row = 96'hbf8_bf8_bf8_bf8_88e_88e_88e_88e;
            8'h96,8'hb6,8'hd6: row = 96'hbf8_bf8_bf8_bf8_a43_a43_a43_a43;
            8'h97,8'hb7,8'hd7: row = 96'hbf8_bf8_bf8_bf8_a65_a65_a65_a65;
            8'h9c: row = 96'h211_00f_211_00f_100_100_100_100;
            8'ha6: row = 96'hb09_b09_b09_b09_abf_abf_abf_abf;
            8'ha7: row = 96'h88c_88c_88c_88c_b01_b01_b01_b01;
            8'hb8: row = 96'hbf8_bf8_bf8_bf8_a92_a92_a92_a92;
            8'hb9: row = 96'hbf8_bf8_bf8_bf8_a9e_a9e_a9e_a9e;
            8'hba: row = 96'hbf8_bf8_bf8_bf8_ba7_ba7_ba7_ba7;
            8'hbb: row = 96'hbf8_bf8_bf8_bf8_ba6_ba6_ba6_ba6;
            8'hbc: row = 96'hbf8_bf8_bf8_bf8_bc6_bc6_bc6_bc6;
            8'hbd: row = 96'hbf8_bf8_bf8_bf8_bc7_bc7_bc7_bc7;
            8'hbe: row = 96'hbf8_bf8_bf8_bf8_bc8_bc8_bc8_bc8;
            8'hbf: row = 96'hbf8_bf8_bf8_bf8_bc9_bc9_bc9_bc9;
            8'hc6: row = 96'hb09_b09_b09_b09_ac9_ac9_ac9_ac9;
            8'hc7: row = 96'h88c_88c_88c_88c_b05_b05_b05_b05;
            8'hd8: row = 96'ha31_a31_a31_a31_22e_110_22e_110;
            8'hd9: row = 96'ha71_a71_a71_a71_26e_110_26e_110;
            8'hda: row = 96'hb90_b90_b90_b90_100_100_100_100;
            8'hdb: row = 96'h8ee_8ee_8ee_8ee_b98_b98_bc5_bc5;
            8'hdc: row = 96'hbf8_bf8_bf8_bf8_ba9_ba9_ba9_ba9;
            8'he0,8'he1: row = 96'ha87_a87_a87_a87_397_0bf_397_0bf;
            8'he2,8'he3,8'he4,8'he5: row = 96'ha87_a87_a87_a87_397_0df_397_0df;
            8'he6,8'he7: row = 96'ha87_a87_a87_a87_397_0ff_397_0ff;
            8'he8: row = 96'hbf8_bf8_bf8_bf8_b9d_b9d_b9d_b9d;
            8'he9: row = 96'hbf8_bf8_bf8_bf8_b9e_b9e_b9e_b9e;
            8'hea: row = 96'h0ef_0ef_0ef_0ef_100_100_100_100;
            8'heb: row = 96'h1ef_1ef_1ef_1ef_100_100_100_100;
            8'hec: row = 96'h26f_26f_26f_26f_100_100_100_100;
            8'hed: row = 96'h24f_24f_24f_24f_100_100_100_100;
            8'hee: row = 96'h22f_22f_22f_22f_100_100_100_100;
            8'hef: row = 96'h20f_20f_20f_20f_100_100_100_100;
            8'hf0: row = 96'ha80_a80_a80_a80_100_100_100_100;
            8'hf2,8'hf3: row = 96'hba1_ba1_ba1_ba1_3a1_110_3a1_110;
            8'hf4,8'hf5: row = 96'hbf8_bf8_bf8_bf8_ba2_ba2_ba2_ba2;
            8'hf8: row = 96'hab4_ab4_ab4_ab4_b26_b26_b26_b26;
            8'hf9: row = 96'hb1e_b1e_b1e_b1e_100_100_100_100;
            8'hfa,8'hfb: row = 96'hba5_ba5_ba5_ba5_120_120_120_120;
            8'hfc,8'hfd: row = 96'hf76_f76_f76_f76_f76_f76_f76_f76;
            default: row = 96'bx;
        endcase
    end
endmodule

// DC622 Table 2, Charts 1B and 3. In compatibility mode the PDP-11
// instruction supplies both specifiers. IRD1 classifies all sixteen
// bits before loading IR. A subsequent IRDX uses the saved instruction.
module ka750_cm_decode(
    input wire [15:0] instruction,
    input wire first, count,
    output reg [7:0] opcode,
    output wire [5:0] specifier,
    output wire [3:0] offset,
    output wire [10:0] address,
    output reg known
);
    wire [15:0] op=instruction;
    wire b1=op[14:12]!=0 && op[14:12]!=7;
    wire b2=op[14:12]==7;
    wire class_c=op[14:11]==0 && (op[15] || |op[10:8]);
    wire d1=op[15:6]==0;
    always @* begin
        if(op[14:11]==1) opcode={2'b10,op[8:7],op[15],op[10:9],op[6]};
        else if(b1) opcode={3'b010,op[7],op[15],op[14:12]};
        else if(b2) opcode={3'b011,op[7],op[15],op[10:9],op[11]};
        else if(class_c) opcode={4'h1,op[15],op[10:8]};
        else if(d1) opcode={4'hc,op[15],op[2:0]};
        else opcode={3'b111,op[7],op[15],op[4],op[5],op[6]};
    end
    wire source=b1 || (b2 && (op[11:9]==4 || op[11:9]==7));
    // KA750 TD Table 2-6 class B2 and CMODE.MIC CM.ASH.
    // MUL/DIV/ASH/ASHC take SS first, then the register in bits 8:6.
    // JSR evaluates dst before selecting its link register (VARM p.321).
    wire second_register=!first && ((b2 && !op[11]) || op[15:9]==7'o04);
    assign specifier=second_register ? {3'b000,op[8:6]} :
                     first && source ? op[11:6] : op[5:0];
    wire [2:0] mode=specifier[5:3];
    wire pc=specifier[2:0]==7;
    wire auto_mode=mode==2 || mode==4;
    wire no_operand=first && (class_c || d1);
    wire reg_mode=!no_operand && mode==0;
    assign offset=no_operand || mode==7 ? 4'd14 : mode==5 ? 4'd10 :
                  auto_mode && pc ? (mode==2 ? 4'd15 : 4'd11) :
                  {mode,pc || (auto_mode && specifier[2:0]==6)};
    wire [2:0] pins=first ? {2'b11,reg_mode} : count ? 3'b010 : {2'b00,reg_mode};
    wire add_offset=first || (!count && (b1 || (b2 && op[11:9]==4)));
    reg [10:0] base;
    assign address=base | {7'b0,add_offset ? offset : 4'b0};
    // DPM18 wired OR. ECKAB V09.01 D6-DB constrain 689 PROM
    // locations. For CM exceptions the mode-1 diagnostic masks
    // bit 1. Recover it from the paired register entry and the
    // exception stubs 10F/11F/12F/14F. Clearing it selects a native
    // indexed operand routine instead (EVKAD, IR 86).
    always @* begin
        known=1;
        case ({opcode,pins})
            11'h61e: base=11'h000;
            11'h626: base=11'h010;
            11'h417,11'h457: base=11'h013;
            11'h49f,11'h4df: base=11'h017;
            11'h497,11'h4d7: base=11'h01b;
            11'h517,11'h557: base=11'h061;
            11'h59f,11'h5df: base=11'h067;
            11'h41f,11'h45f: base=11'h06b;
            11'h4a7,11'h4e7: base=11'h071;
            11'h4af,11'h4ef: base=11'h077;
            11'h51f,11'h55f: base=11'h08b;
            11'h597,11'h5d7: base=11'h091;
            11'h42f,11'h46f: base=11'h0a5;
            11'h427: base=11'h0ab;
            11'h467: base=11'h0b1;
            11'h78f: base=11'h0bb;
            11'h209,11'h289: base=11'h0c5;
            11'h70f: base=11'h0d1;
            11'h52f,11'h56f: base=11'h0d7;
            11'h37e,11'h3fe,11'h606,11'h60e,11'h62e,11'h63e: base=11'h101;
            11'h32e,11'h34e,11'h39e,11'h3ae,11'h3ce: base=11'h107;
            11'h7a6: base=11'h10b;
            11'h346,11'h356,11'h35e,11'h36e,11'h376,11'h3c6,11'h3d6,11'h3de,
            11'h3ee,11'h3f6,11'h436,11'h43e,11'h476,11'h47e,11'h4b6,11'h4be,
            11'h4f6,11'h4fe,11'h526,11'h536,11'h53e,11'h566,11'h576,11'h57e,
            11'h5b6,11'h5be,11'h5ee,11'h5f6,11'h5fe: base=11'h10f;
            11'h31e,11'h31f,11'h347,11'h357,11'h35f,11'h367,11'h36f,11'h377,
            11'h3c7,11'h3d7,11'h3df,11'h3e7,11'h3ef,11'h3f7,11'h437,11'h43f,
            11'h477,11'h47f,11'h4b7,11'h4bf,11'h4f7,11'h4ff,11'h527,11'h537,
            11'h53f,11'h567,11'h577,11'h57f,11'h5b7,11'h5bf,11'h5ef,11'h5f7,
            11'h5ff: base=11'h10f;
            11'h446,11'h44e,11'h4c6,11'h4ce: base=11'h11f;
            11'h447,11'h44f,11'h4c7,11'h4cf: base=11'h11f;
            11'h546,11'h54e,11'h5c6,11'h5ce: base=11'h12f;
            11'h547,11'h54f,11'h5c7,11'h5cf: base=11'h12f;
            11'h30e,11'h38e: base=11'h137;
            11'h08e: base=11'h140;
            11'h786: base=11'h14f;
            11'h787: base=11'h14f;
            11'h096,11'h09e,11'h0a6,11'h0ae,11'h0b6,11'h0be,11'h0c6,11'h0ce,
            11'h0d6,11'h0de,11'h0e6,11'h0ee,11'h0f6,11'h0fe: base=11'h150;
            11'h33e,11'h3be: base=11'h151;
            11'h7b6: base=11'h163;
            11'h796: base=11'h167;
            11'h616,11'h636: base=11'h171;
            11'h20e,11'h20f,11'h210,11'h216,11'h217,11'h218,11'h21e,11'h21f,
            11'h226,11'h227,11'h22e,11'h22f,11'h236,11'h237,11'h24e,11'h24f,
            11'h250,11'h256,11'h257,11'h258,11'h25e,11'h25f,11'h266,11'h267,
            11'h26e,11'h26f,11'h276,11'h277,11'h28e,11'h28f,11'h290,11'h296,
            11'h297,11'h298,11'h29e,11'h29f,11'h2a6,11'h2a7,11'h2ae,11'h2af,
            11'h2b6,11'h2b7,11'h2ce,11'h2cf,11'h2d0,11'h2d6,11'h2d7,11'h2d8,
            11'h2de,11'h2df,11'h2e6,11'h2e7,11'h2ee,11'h2ef,11'h2f6,11'h2f7,
            11'h306,11'h307,11'h316,11'h317,11'h326,11'h327,11'h336,11'h337,
            11'h386,11'h387,11'h396,11'h397,11'h3a6,11'h3a7,11'h3b6,11'h3b7,
            11'h52e,11'h56e,11'h59e,11'h5de: base=11'h2d0;
            11'h220,11'h228,11'h230,11'h260,11'h268,11'h270,11'h2a0,11'h2a8,
            11'h2b0,11'h2e0,11'h2e8,11'h2f0,11'h308,11'h309,11'h388,11'h389,
            11'h41e,11'h426,11'h42e,11'h45e,11'h466,11'h46e,11'h496,11'h49e,
            11'h4a6,11'h4ae,11'h4d6,11'h4de,11'h4e6,11'h4ee,11'h516,11'h51e,
            11'h556,11'h55e,11'h596,11'h5d6,11'h78e,11'h79e,11'h7ae,11'h7be: base=11'h2e0;
            11'h208,11'h248,11'h288,11'h2c8,11'h406,11'h407,11'h40e,11'h40f,
            11'h416,11'h456,11'h486,11'h487,11'h48e,11'h48f,11'h506,11'h507,
            11'h50e,11'h50f,11'h586,11'h587,11'h58e,11'h58f,11'h5a6,11'h5ae,
            11'h5e6,11'h70e,11'h71e,11'h72e,11'h73e: base=11'h2f0;
            11'h249,11'h2c9: base=11'h33a;
            11'h231,11'h2b1: base=11'h342;
            11'h271,11'h2f1: base=11'h34a;
            11'h211,11'h251,11'h291,11'h2d1: base=11'h34c;
            11'h229,11'h269,11'h2a9,11'h2e9: base=11'h34e;
            11'h219,11'h259,11'h299,11'h2d9: base=11'h352;
            11'h221,11'h261,11'h2a1,11'h2e1: base=11'h354;
            11'h410,11'h450: base=11'h3ca;
            11'h498,11'h4d8: base=11'h3cb;
            11'h490,11'h4d0: base=11'h3cc;
            11'h510,11'h550: base=11'h3cd;
            11'h598,11'h5d8: base=11'h3ce;
            11'h418,11'h458: base=11'h3cf;
            11'h4a0,11'h4e0: base=11'h3d0;
            11'h4a8,11'h4e8: base=11'h3d1;
            11'h320,11'h321,11'h3a0,11'h3a1: base=11'h3d3;
            11'h330,11'h331,11'h3b0,11'h3b1: base=11'h3d4;
            11'h518,11'h558: base=11'h3d5;
            11'h590,11'h5d0: base=11'h3d6;
            11'h5a8,11'h5af: base=11'h3d7;
            11'h428,11'h468: base=11'h3d8;
            11'h420: base=11'h3d9;
            11'h460: base=11'h3da;
            11'h788,11'h798,11'h7a8,11'h7b8: base=11'h3db;
            11'h20a,11'h24a,11'h28a,11'h2ca: base=11'h3dc;
            11'h232,11'h2b2: base=11'h3dd;
            11'h272,11'h2f2: base=11'h3de;
            11'h212,11'h252,11'h292,11'h2d2: base=11'h3df;
            11'h300,11'h301,11'h380,11'h381: base=11'h3e0;
            11'h310,11'h311,11'h390,11'h391: base=11'h3e1;
            11'h30a,11'h38a: base=11'h3e2;
            11'h22a,11'h26a,11'h2aa,11'h2ea: base=11'h3e3;
            11'h21a,11'h25a,11'h29a,11'h2da: base=11'h3e4;
            11'h222,11'h262,11'h2a2,11'h2e2: base=11'h3e5;
            11'h400,11'h401,11'h408,11'h409,11'h480,11'h481,11'h488,11'h489,
            11'h500,11'h501,11'h508,11'h509,11'h580,11'h581,11'h588,11'h589: base=11'h3e6;
            11'h708,11'h718,11'h728,11'h738: base=11'h3e7;
            11'h528,11'h568: base=11'h3e8;
            11'h5a0,11'h5a7,11'h5e0,11'h5e7: base=11'h3e9;
            11'h089,11'h08a,11'h091,11'h092,11'h099,11'h09a,11'h0a1,11'h0a2,
            11'h0a9,11'h0aa,11'h0b1,11'h0b2,11'h0b9,11'h0ba,11'h0c1,11'h0c2,
            11'h0c9,11'h0ca,11'h0d1,11'h0d2,11'h0d9,11'h0da,11'h0e1,11'h0e2,
            11'h0e9,11'h0ea,11'h0f1,11'h0f2,11'h0f9,11'h0fa,11'h302,11'h312,
            11'h318,11'h319,11'h31a,11'h322,11'h328,11'h32a,11'h332,11'h339,
            11'h33a,11'h340,11'h341,11'h342,11'h348,11'h349,11'h34a,11'h350,
            11'h351,11'h352,11'h358,11'h359,11'h35a,11'h361,11'h362,11'h368,
            11'h369,11'h36a,11'h370,11'h371,11'h372,11'h379,11'h37a,11'h382,
            11'h392,11'h398,11'h39a,11'h3a2,11'h3a8,11'h3aa,11'h3b2,11'h3b9,
            11'h3ba,11'h3c0,11'h3c1,11'h3c2,11'h3c8,11'h3c9,11'h3ca,11'h3d0,
            11'h3d1,11'h3d2,11'h3d8,11'h3d9,11'h3da,11'h3e1,11'h3e2,11'h3e8,
            11'h3e9,11'h3ea,11'h3f0,11'h3f1,11'h3f2,11'h3f9,11'h3fa,11'h402,
            11'h40a,11'h411,11'h412,11'h419,11'h41a,11'h421,11'h422,11'h429,
            11'h42a,11'h430,11'h431,11'h432,11'h438,11'h439,11'h43a,11'h440,
            11'h441,11'h442,11'h448,11'h449,11'h44a,11'h451,11'h452,11'h459,
            11'h45a,11'h461,11'h462,11'h469,11'h46a,11'h470,11'h471,11'h472,
            11'h478,11'h479,11'h47a,11'h482,11'h48a,11'h491,11'h492,11'h499,
            11'h49a,11'h4a1,11'h4a2,11'h4a9,11'h4aa,11'h4b0,11'h4b1,11'h4b2,
            11'h4b8,11'h4b9,11'h4ba,11'h4c0,11'h4c1,11'h4c2,11'h4c8,11'h4c9,
            11'h4ca,11'h4d1,11'h4d2,11'h4d9,11'h4da,11'h4e1,11'h4e2,11'h4e9,
            11'h4ea,11'h4f0,11'h4f1,11'h4f2,11'h4f8,11'h4f9,11'h4fa,11'h502,
            11'h50a,11'h511,11'h512,11'h519,11'h51a,11'h520,11'h521,11'h522,
            11'h529,11'h52a,11'h530,11'h531,11'h532,11'h538,11'h539,11'h53a,
            11'h540,11'h541,11'h542,11'h548,11'h549,11'h54a,11'h551,11'h552,
            11'h559,11'h55a,11'h560,11'h561,11'h562,11'h569,11'h56a,11'h570,
            11'h571,11'h572,11'h578,11'h579,11'h57a,11'h582,11'h58a,11'h591,
            11'h592,11'h599,11'h59a,11'h5a1,11'h5a2,11'h5a9,11'h5aa,11'h5b0,
            11'h5b1,11'h5b2,11'h5b8,11'h5b9,11'h5ba,11'h5c0,11'h5c1,11'h5c2,
            11'h5c8,11'h5c9,11'h5ca,11'h5d1,11'h5d2,11'h5d9,11'h5da,11'h5e1,
            11'h5e2,11'h5e8,11'h5e9,11'h5ea,11'h5f0,11'h5f1,11'h5f2,11'h5f8,
            11'h5f9,11'h5fa,11'h601,11'h602,11'h609,11'h60a,11'h611,11'h612,
            11'h619,11'h61a,11'h621,11'h622,11'h629,11'h62a,11'h631,11'h632,
            11'h639,11'h63a,11'h709,11'h70a,11'h71a,11'h72a,11'h73a,11'h780,
            11'h781,11'h782,11'h789,11'h78a,11'h790,11'h792,11'h79a,11'h7a0,
            11'h7a2,11'h7aa,11'h7b0,11'h7b2,11'h7ba: base=11'h3f8;
            default: begin known=0; base=0; end
        endcase
    end
endmodule
