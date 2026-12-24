// MS750 TD §2.3, §3.19 and Table 3-7: control/status registers and four
// 256-byte bootstrap PROMs in the memory-controller address window.
module ka750_ms750_control #(parameter BOOT_ROM_FILE="rom/ka750_boot.hex")(
    input clk,reset,power_reset,early_rom,
    input [23:0] ram_bytes,
    input full_memory_write,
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
    reg [31:0] csr1=0;
    reg [15:0] memory_present;
    reg [1:0] chip_size;
    wire [31:0] write_mask={{8{byte_enable[3]}},{8{byte_enable[2]}},
                           {8{byte_enable[1]}},{8{byte_enable[0]}}};
    // Original 16K-chip arrays occupy two 128 KB segments when full.
    // Later 64K/256K-chip controllers use the extended slot encodings.
    always_comb begin
        chip_size=0;
        case(ram_bytes)
            24'h020000: memory_present=16'h0001;
            24'h040000: memory_present=16'h0003;
            24'h080000: memory_present=16'h000f;
            24'h100000: memory_present=16'h00ff;
            24'h200000: memory_present=16'hffff;
            24'h400000: begin chip_size=1;memory_present=16'h0055;end
            24'h800000: begin chip_size=1;memory_present=16'h5555;end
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
            seen_request<=0;rom_read<=0;csr1<=0;csr_data<=0;
        end else begin
            if(!request) seen_request<=0;
            else if(access) begin
                seen_request<=1;ready<=1;response_status<=2'b11;
                rom_read<=rom_selected && !write_enable;csr_data<=0;
                if(rom_selected) begin
                    if(write_enable) response_status<=0;
                end else case(physical_address)
                    // ECC error status remains clear until ECC data/check-bit
                    // logic is implemented; CSR1 stores its control fields.
                    24'hf20000: csr_data<=0;
                    24'hf20004: begin
                        if(write_enable) csr1<=(csr1 & ~write_mask) |
                                             (write_data & write_mask & 32'h1efffe7f);
                        else csr_data<=csr1;
                    end
                    24'hf20008: csr_data<={6'b0,chip_size,7'b0,cold_start,memory_present};
                    default: response_status<=0;
                endcase
            end
        end
    end
endmodule
