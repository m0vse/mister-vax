// MS750 TD §2.3, §3.19 and Table 3-7: control/status registers and four
// 256-byte bootstrap PROMs in the memory-controller address window.
module ka750_ms750_control #(parameter BOOT_ROM_FILE="rom/ka750_boot.hex")(
    input clk,reset,power_reset,early_rom,
    input [23:0] ram_bytes,
    input full_memory_write,
    input memory_complete,memory_write,
    input [21:0] memory_address,
    input [31:0] memory_data,memory_write_data,
    input [6:0] memory_checks,
    input [1:0] memory_status,
    output [31:0] checked_memory_data,
    output [1:0] checked_memory_status,
    output disable_ecc,
    input request,write_enable,
    input [21:0] word_address,
    input [31:0] write_data,
    input [3:0] byte_enable,
    output reg ready=0,
    output [31:0] read_data,
    output reg [1:0] response_status=0
);
    wire [23:0] physical_address={word_address,2'b00};
    wire rom_selected=physical_address>=24'hf20400 && physical_address<24'hf20800;
    (* ramstyle="M10K" *) reg [31:0] boot_rom [0:511];
    initial if(BOOT_ROM_FILE!="") $readmemh(BOOT_ROM_FILE,boot_rom);
    reg [31:0] boot_data=0,csr_data=0;
    reg rom_read=0,seen_request=0,cold_start=1;
    wire access=request && !seen_request && !reset;
    reg [31:0] csr0=0;
    reg [31:0] csr1=0;
    wire [14:0] memory_page=memory_address[21:7];
    wire page_match=csr1[23:9]==memory_page;
    assign disable_ecc=csr1[25] && (!csr1[27] || page_match);
    wire diagnostic_checks=csr1[26] && page_match && !disable_ecc;
    wire [6:0] generated_checks,syndrome;
    wire single_error,double_error;
    wire [31:0] corrected_data;
    ka750_ms750_ecc mec(.data(memory_write ? memory_write_data : memory_data),
        .stored_checks(diagnostic_checks ? csr1[6:0] : memory_checks),
        .generated_checks(generated_checks),.syndrome(syndrome),.corrected_data(corrected_data),
        .single_error(single_error),.double_error(double_error));
    assign checked_memory_data=disable_ecc ? memory_data : corrected_data;
    assign checked_memory_status=(disable_ecc || memory_write || memory_status!=2'b11) ? memory_status :
        double_error ? 2'b01 : single_error && csr1[28] ? 2'b10 : 2'b11;
    reg [15:0] memory_present;
    reg [1:0] chip_size;
    wire [31:0] write_mask={{8{byte_enable[3]}},{8{byte_enable[2]}},
                           {8{byte_enable[1]}},{8{byte_enable[0]}}};
    // Original 16K-chip arrays occupy two 128 KB segments when full.
    // MP01404 MU14 E70/E71, ECKAC3 V08 lines 6452–6455 and 6817–6820.
    // A 1 MB array reads 10 on both controllers. Only L0022 repurposes
    // 01 (128 KB on earlier controllers) for a 4 MB array.
    always_comb begin
        chip_size=0;
        case(ram_bytes)
            24'h020000: memory_present=16'h0001;
            24'h040000: memory_present=16'h0003;
            24'h080000: memory_present=16'h000f;
            24'h100000: memory_present=16'h00ff;
            24'h200000: memory_present=16'hffff;
            24'h400000: begin chip_size=1;memory_present=16'h00aa;end
            24'h800000: begin chip_size=1;memory_present=16'haaaa;end
            24'he00000: begin chip_size=2;memory_present=16'haaa5;end
            default: memory_present=0;
        endcase
    end
    assign read_data=rom_read ? boot_data : csr_data;

    always @(posedge clk) begin
        if(access && rom_selected && !write_enable)
            boot_data<=boot_rom[{early_rom,word_address[7:0]}];
        if(power_reset) cold_start<=1;
        else if(full_memory_write) cold_start<=0;

        ready<=0;
        if(reset) begin
            seen_request<=0;rom_read<=0;csr0<=0;csr1<=0;csr_data<=0;
        end else begin
            if(!request) seen_request<=0;
            else if(access) begin
                seen_request<=1;ready<=1;response_status<=2'b11;
                rom_read<=rom_selected && !write_enable;csr_data<=0;
                if(rom_selected) begin
                    if(write_enable) response_status<=0;
                end else case(physical_address)
                    // MS750 TD §3.15 and ECKAC 07B: diagnostic writes
                    // exercise every low 29-bit register cell. CSR0's
                    // high three error flags come from the MEC and are
                    // cleared by writing ones, per TD Table 3-3.
                    24'hf20000: begin
                        if(write_enable) begin
                            csr0[28:0]<=(csr0[28:0] & ~write_mask[28:0]) |
                                        (write_data[28:0] & write_mask[28:0]);
                            if(write_mask[31]) begin
                                csr0[30:29]<=csr0[30:29] & ~write_data[30:29];
                                if(write_data[31] && (!csr0[30] || write_data[30])) csr0[31]<=0;
                            end
                        end else csr_data<=csr0;
                    end
                    24'hf20004: begin
                        if(write_enable) csr1<=(csr1 & ~write_mask) | (write_data & write_mask);
                        else csr_data<=csr1;
                    end
                    24'hf20008: csr_data<={6'b0,chip_size,7'b0,cold_start,memory_present};
                    default: response_status<=0;
                endcase
            end
            // TD Table 3-4: diagnostic mode substitutes CSR1 check bits
            // on reads of one page. ECC disable still generates checks.
            if(memory_complete && memory_status==2'b11) begin
                if(disable_ecc) begin
                    if(full_memory_write) csr1[6:0]<=generated_checks;
                    else csr1[6:0]<=memory_checks;
                end else if(!memory_write && (!csr1[26] || page_match)) begin
                    if(double_error) begin
                        if(csr0[31]) csr0[30]<=1;
                        else begin
                            csr0[31]<=1;
                            csr0[23:9]<=memory_page;csr0[6:0]<=syndrome;
                        end
                    end else if(single_error && csr1[28]) begin
                        csr0[29]<=1;
                        if(!csr0[31]) begin
                            csr0[23:9]<=memory_page;csr0[6:0]<=syndrome;
                        end
                    end
                end
            end
        end
    end
endmodule
