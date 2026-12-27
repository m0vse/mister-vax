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
    reg known;
    always @* begin
        sizes = 0;
        known = 1;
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
            8'h4f,8'h40,8'h41,8'h42,8'h43,8'h44,8'h45,8'h46,8'h47: sizes[5:0] = {L,L,L};
            8'h60,8'h61,8'h62,8'h63,8'h64,8'h65,8'h66,8'h67,8'h6f: sizes[5:0] = {Q,Q,Q};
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
            8'h9d: sizes[7:0]={W,B,B,B};
            8'h3d: sizes[7:0]={W,W,W,W};
            8'hf1: sizes[7:0]={W,L,L,L};
            8'hf2,8'hf3: sizes[5:0]={B,L,L};
            8'h5c,8'h5d: sizes[3:0]={Q,B};
            8'h5e,8'h5f: sizes[3:0]={L,Q};
            8'h0f: sizes[3:0]={L,B};
            8'h0e,8'hfa: sizes[3:0]={B,B};
            8'hfb: sizes[3:0]={B,L};
            8'he0,8'he1,8'he2,8'he3,8'he4,8'he5,8'he6,8'he7: sizes[3:0] = {B,L};
            8'hdb,8'hda,8'hd8,8'hd9,8'hde: sizes[3:0] = {L,L};
            8'he8,8'he9,8'hdd,8'hdf,8'hf4,8'hf5: sizes[1:0] = L;
            default: known = 0;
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
                size_known <= known && index < 6;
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
