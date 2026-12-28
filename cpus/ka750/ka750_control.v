// KA750 CCS and MSQ, EK-KA750-TD-002 sections 2.3.1 through 2.3.5.
// One enabled edge represents the next microinstruction latch event.
// IMAGE is the prefix for three $readmemh files from tools/split_store.py.
module ka750_control #(parameter IMAGE = "", parameter WITH_PCS = 0) (
`ifdef KA750_RDM
    input wire ccs_scan,
    input wire [13:0] scan_address,
    output wire [79:0] scan_word,
    output wire scan_error,
    input wire dcs_execute,
    input wire [79:0] diagnostic_word,
    output wire [13:0] cpu_next,
    output wire vector_atcr_read, vector_fptcr_read,
`endif
    input wire clk, reset, advance,
    input wire external_enable,
    input wire patch_redirect,
    input wire [79:0] patch_slices,
    output wire [12:0] patch_lookup,
    input wire [13:0] external_address,
    // Already selected by the branch hardware and IRD ROMs respectively.
    input wire [13:0] branch_mask,
    input wire [10:0] ird_address,
    input wire [2:0] ird_count,
    // Active-high equivalents of ENABLE UVECT and DO SRVC, table 2-2.
    input wire enable_uvect, do_service,
    input wire [3:0] vector_bits,
    output reg [13:0] address,
    output reg [79:0] word,
    output wire present,
    output wire parity_error,
    output wire [5:0] but_code,
    output reg [3:0] stack_pointer
);
    // Three equal banks divide exactly into Cyclone V 2048 x 5 blocks.
    // The registered address selects the same cycle as the ROM outputs.
    reg [79:0] bank0 [0:2047], bank1 [0:2047], bank2 [0:2047];
    reg [79:0] q0, q1, q2;
    initial if (IMAGE != "") begin
        $readmemh({IMAGE,".0"}, bank0);
        $readmemh({IMAGE,".1"}, bank1);
        $readmemh({IMAGE,".2"}, bank2);
    end
    // MP01390 PCS01, PCS13–18. PCS18 outputs NEXT<13:6> active low.
    // Bits 5:0, the control fields and both parity bits are positive logic.
    reg [13:0] selected;
    wire from_patch = WITH_PCS && address[13:10]==4'ha;
`ifdef KA750_RDM
    // DPM14 MSQ, ECKAB 523-553. The DCS replaces the control
    // store word, but PUSH still saves the preceding CS address.
    // Preserve the suspended base ROM fetch separately.
    reg [13:0] diagnostic_address;
    always @(posedge clk)
        if(reset) diagnostic_address<=0;
        else if(advance && dcs_execute) diagnostic_address<=selected;
    wire diagnostic=dcs_execute;
    wire [79:0] dcs_word=diagnostic_word;
    assign cpu_next=selected;
`else
    wire diagnostic=0;
    wire [13:0] diagnostic_address=0;
    wire [79:0] dcs_word=0;
`endif
    always @* if(diagnostic) word=dcs_word;
    else if(from_patch) word = patch_slices ^ 80'h3fc0;
    else case (address[13:11])
        0: word = q0;
        1: word = q1;
        2: word = q2;
        default: word = 0;
    endcase
    // CMT098 DEFIN.MIC PAR1 (even) and PAR2 (odd).
    assign present = address < 14'h1800 || from_patch;
    wire par1 = ^{word[78], word[70:34], word[32:31]};
    wire par2 = ^{word[79], word[77:71], word[33], word[30:0]};
    assign parity_error = present && (par1 || !par2);

    wire [13:0] target = word[13:0];
    wire push = word[14];
    assign but_code = word[77:76] == 3 ? 6'd0 : word[47:42];
    wire irdx = but_code == 1;
    wire decode_ir = but_code == 4 || (irdx && ird_count < 2);
    wire returning = !push && (but_code == 2 || but_code == 3 ||
                               (irdx && ird_count >= 2));
    wire service = enable_uvect || do_service;
    // KA750 TD pp.111,115 describes the 13-bit base stack.
    // A PCS memory operation can itself take a TB miss. Preserve
    // its store selection alongside the base address for the retry.
    reg [13:0] stack [0:15];
    wire [13:0] saved = stack[stack_pointer];
    wire [5:0] offset_sum = saved[5:0] + target[5:0];
    // PCS01 E140/E148 and EK-KA750-TD-002 p.126. The flag
    // qualifies NEXT, never a service vector, IR decode or stack return.
    // Use the low ten bits after applying the microbranch mask.
    wire redirect = WITH_PCS && patch_redirect && !address[13] &&
                    !external_enable && !service && !decode_ir && !returning;
    wire [13:0] fetch = reset ? 14'b0 : redirect ? {4'ha,selected[9:0]} : selected;
    assign patch_lookup = reset || advance ? fetch[12:0] : address[12:0];
    always @* begin
        selected = target;
        if (external_enable)
            selected = external_address;
        else if (enable_uvect && do_service)
            selected = {11'h007, vector_bits[2:0]};
        else if (enable_uvect)
            selected = {10'h002, vector_bits};
        else if (do_service)
            selected = {10'h001, vector_bits};
        else if (decode_ir)
            selected = {3'b000, ird_address};
        else if (returning)
            selected = {saved[13:6], offset_sum};
        else if (but_code >= 6)
            selected = target | branch_mask;

    end

    // The service vector selects CCS bank zero even when the RDM
    // stops the clock on departure. Decode the read phase without
    // retiring that order. Restore the suspended address afterwards.
`ifdef KA750_RDM
    // TD 2.3. CCS uses the same three physical PROM banks on a
    // maintenance scan. No microinstruction retires during DC LOW.
    reg scan_phase;
    reg [1:0] scan_bank;
    always @(posedge clk) begin
        scan_phase<=!reset && ccs_scan;
        scan_bank<=scan_address[12:11];
    end
    wire [79:0] scanned=scan_bank==0 ? q0 : scan_bank==1 ? q1 : q2;
    assign scan_word=scanned;
    assign scan_error=(^{scanned[78],scanned[70:34],scanned[32:31]}) ||
                      (~^{scanned[79],scanned[77:71],scanned[33],scanned[30:0]});
    reg vector_phase;
    wire vector_fetch = diagnostic && advance && service && !external_enable;
    always @(posedge clk) vector_phase <= !reset && vector_fetch;
    assign vector_fptcr_read = vector_phase && !q0[76] && q0[30:25]==6'h03;
    assign vector_atcr_read = vector_phase && !q0[76] && q0[32:25]==8'h07;
`else
    wire vector_fetch=0, vector_phase=0,scan_phase=0,ccs_scan=0;
    wire [13:0] scan_address=0;
`endif
    wire base_fetch = reset || (advance && !diagnostic);
    wire [10:0] rom_index = base_fetch || vector_fetch ? fetch[10:0] :
                           ccs_scan ? scan_address[10:0] : address[10:0];
    always @(posedge clk) begin
        if(base_fetch) address <= fetch;
        if(base_fetch || vector_fetch || vector_phase || ccs_scan || scan_phase) begin
            q0 <= bank0[rom_index];
            q1 <= bank1[rom_index];
            q2 <= bank2[rom_index];
        end
        if (reset)
            stack_pointer <= 0;
        else if (advance && !external_enable && present) begin
            if (service || push) begin
                stack[stack_pointer + 4'd1] <= diagnostic ? diagnostic_address : {from_patch,address[12:0]};
                stack_pointer <= stack_pointer + 4'd1;
            end else if (returning)
                stack_pointer <= stack_pointer - 4'd1;
        end
    end
endmodule
