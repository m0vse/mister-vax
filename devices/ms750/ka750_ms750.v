// EK-MS750-TD-001 sections 3.6 and 3.19, tables 3-3, 3-4, 3-6, 3-7.
// L0011, zero starting address. Populate 256 KiB boards from slot 11,
// with an optional final half board. Larger configurations use ECKAM 3.2
// pp. 7-8 and READ MEMORY CONFIGURATION MAP lines 1788-1814.
module ka750_ms750(
    input wire clk, reset, io_init,
    // CMI completion, downstream of the cache and DMA arbiter.
    input wire array_read, array_write, array_merge,
    input wire [23:0] array_address,
    input wire [31:0] array_data,
    input wire [6:0] array_checks,
    output wire [31:0] checked_data,
    output wire corrected_status, rds_status,
    input wire [24:0] installed_bytes,
    input wire request, writing, ram_write_done,
    input wire [31:0] address, write_data,
    input wire [3:0] lanes,
    output wire selected,
    output wire [31:0] read_data
);
    wire small_map = installed_bytes != 0 && installed_bytes <= 25'h200000 &&
                     installed_bytes[16:0] == 0;
    // CSR2<25:24> identifies L0011, L0016 or L0022. Low slot first.
    // L0016 uses M8750 (10). L0022 puts M7199 (01) ahead of M8750.
    function [17:0] slot_map(input [24:0] bytes);
        case(bytes)
            25'h0400000: slot_map={2'b01,16'h00aa};
            25'h0600000: slot_map={2'b01,16'h0aaa};
            25'h0800000: slot_map={2'b01,16'haaaa};
            25'h0a00000: slot_map={2'b11,16'h00a5};
            25'h0c00000: slot_map={2'b11,16'h0015};
            25'h0e00000: slot_map={2'b11,16'h0295};
            default: slot_map={2'b00,~(16'hffff << bytes[21:17])};
        endcase
    endfunction
    wire [17:0] configuration=slot_map(installed_bytes);
    wire supported = small_map || configuration[16];
    wire [1:0] csr = address[3:2];
    assign selected = supported && address[31:4]==28'h00f2000 && csr!=3;
    reg cold;
    reg [31:0] control;
    wire [31:0] mask = {{8{lanes[3]}},{8{lanes[2]}},{8{lanes[1]}},{8{lanes[0]}}};
    // EK-MS750-TD-001 tables 3-3 and 3-4. Diagnostic check
    // substitution is confined to the selected 512-byte page.
    wire page_match = array_address[23:9]==control[23:9];
    wire off = control[25] && (!control[27] || page_match);
    wire diagnostic = control[26] && control[27];
    wire substitute = diagnostic && page_match;
    wire [6:0] syndrome;
    wire single_error, double_error;
    wire [31:0] repaired;
    ka750_ms750_ecc decoder(.data(array_data),
        .checks(substitute ? control[6:0] : array_checks),
        .syndrome(syndrome),.single_error(single_error),
        .double_error(double_error),.corrected(repaired),.generated());
    assign checked_data = off ? array_data : repaired;
    assign corrected_status = array_read && !array_merge && !off && control[28] && single_error;
    assign rds_status = array_read && !off && double_error;
    reg crd, high_rate, rds;
    // MS750 TD pp. 3-29, 3-31 and ECKAC 07B lines 6317,6340.
    // CPU writes load the MDL byte latches even in unused positions.
    // Only the top three CSR0 bits are write-one-to-clear.
    reg [28:0] error_data;
    wire [31:0] errors = {rds,high_rate,crd,error_data};
    always @(posedge clk) begin
        if(reset || io_init) begin
            crd<=0; high_rate<=0; rds<=0; error_data<=0;
        end else if((corrected_status || rds_status) && (!diagnostic || page_match)) begin
            if(!rds && !high_rate) begin
                error_data<={5'b0,array_address[23:9],2'b0,syndrome};
            end
            if(corrected_status) crd<=1;
            if(rds_status) begin
                rds<=1;
                if(rds) high_rate<=1;
            end
        end else if(request && selected && writing && csr==0) begin
            error_data<=(error_data & ~mask[28:0]) | (write_data[28:0] & mask[28:0]);
            if(lanes[3] && write_data[29]) crd<=0;
            if(lanes[3] && write_data[30]) high_rate<=0;
            if(lanes[3] && write_data[31] && (!high_rate || write_data[30])) rds<=0;
        end
    end
    always @(posedge clk) begin
        if(reset) cold <= 1;
        else if(ram_write_done && &lanes) cold <= 0;
        if(reset || io_init) control <= 0;
        else if(request && selected && writing && csr==1)
            control <= (control & ~mask) | (write_data & mask);
        else if(off && (array_read || array_write)) control[6:0]<=array_checks;
    end
    assign read_data = csr==2 ? {6'b0,configuration[17:16],7'b0,cold,configuration[15:0]} : csr==1 ? control : errors;
endmodule

// EK-MS750-TD-001 Figure 3-18. Rows C4 through C32 have odd
// parity. CT covers the even-weight columns of the other six rows.
module ka750_ms750_ecc(
    input wire [31:0] data,
    input wire [6:0] checks,
    output wire [6:0] generated, syndrome,
    output wire single_error, double_error,
    output wire [31:0] corrected
);
    assign generated = {
         ^(data & 32'h96696969),
        ~^(data & 32'hffffff00),
        ~^(data & 32'hffff00ff),
        ~^(data & 32'hff00ffff),
        ~^(data & 32'hf0f0f0f0),
         ^(data & 32'hcccccccc),
         ^(data & 32'haaaaaaaa)
    };
    assign syndrome = generated ^ checks;
    assign single_error = ^syndrome;
    assign double_error = |syndrome && !single_error;
    // Every data column has odd weight. The seven unit columns
    // represent check-bit errors and leave the data unchanged.
    genvar i;
    generate for(i=0;i<32;i=i+1) begin: column
        localparam [5:0] position = {i>=8, i<8 || i>=16, i<16 || i>=24, i[2:0]};
        localparam [6:0] code = {~^position,position};
        assign corrected[i] = data[i] ^ (syndrome==code);
    end
    endgenerate
endmodule
