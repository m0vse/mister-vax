// Physical RAM only. The CPU supplies the cache clear sweep during INIT.
// TD 2.5.5 and ECKAC 015. A local write can populate a tag beyond
// installed memory. A read hit needs no CMI responder. Reject addresses
// wider than the physical bus before allowing any tag comparison.
module ka750_main_memory #(parameter WITH_ECC=0) (
    input wire prefetch,
    output wire array_read, array_write, array_merge,
    output wire [23:0] array_address,
    output wire [31:0] array_data,
    output wire [6:0] array_checks,
    input wire [31:0] checked_data,
    input wire rds_status,
    input wire clk, reset, cpu_reset, external_master,
    input wire [7:0] base_page,
    input wire [24:0] installed_bytes,
    input wire request, writing,
    input wire [31:0] address, write_data,
    input wire [3:0] lanes,
    input wire clear_cache, cache_disabled, cache_write_only, force_parity,
    input wire [23:0] clear_address,
    input wire caer_write,
    input wire [3:0] caer_in,
    output wire [3:0] caer,
    output wire ready, fault, nxm,
    output wire [31:0] read_data,
    output wire DDRAM_CLK,
    input wire DDRAM_BUSY,
    output wire [7:0] DDRAM_BURSTCNT,
    output wire [28:0] DDRAM_ADDR,
    input wire [63:0] DDRAM_DOUT,
    input wire DDRAM_DOUT_READY,
    output wire DDRAM_RD,
    output wire [63:0] DDRAM_DIN,
    output wire [7:0] DDRAM_BE,
    output wire DDRAM_WE
);
    wire cmi_request, cmi_write, cmi_ready, cmi_fault, parity_fault;
    wire [23:0] cmi_address;
    wire [31:0] cmi_read_data, cmi_write_data;
    // ECKAL test 13. Cache tags span all memory addresses, including
    // unpopulated slots. A write still probes the tag before reporting NXM.
    wire hole = address < 32'h00f00000 && {1'b0,address[23:2],2'b11} >= installed_bytes;
    wire local_miss, port_ready;
    wire invalid = |address[1:0] || |address[31:24] ||
        (!cache_write_only && address>=32'h00f00000);
    assign fault = parity_fault || nxm || (WITH_ECC && rds_status);
    // Completing the cache probe does not acknowledge the bus transfer.
    // A read hit can supply data even with no installed backing store.
    wire no_response = hole && !cache_write_only && (writing ? port_ready : local_miss);
    assign nxm = cmi_fault || (request && !reset && !cpu_reset && !clear_cache &&
                              (invalid || no_response));
    assign ready = port_ready && !nxm;
    ka750_cached_port port(.prefetch(prefetch), .external_master(external_master), .clk(clk), .reset(reset || cpu_reset),
        .clear_cache(clear_cache), .clear_address(clear_address),
        .cache_disabled(cache_disabled), .local_miss(local_miss), .cache_write_only(cache_write_only || hole),
        .request(request && !invalid), .writing(writing), .force_parity(force_parity),
        .lanes(lanes), .caer_write(caer_write), .caer_in(caer_in), .caer(caer),
        .address(address[23:0]), .write_data(write_data), .ready(port_ready),
        .parity_fault(parity_fault), .read_data(read_data),
        .cmi_request(cmi_request), .cmi_write(cmi_write), .cmi_address(cmi_address),
        .cmi_write_data(cmi_write_data), .cmi_ready(cmi_ready), .cmi_read_data(cmi_read_data));
    ka750_ddram #(.WITH_ECC(WITH_ECC)) ram(
        .array_read(array_read), .array_write(array_write), .array_merge(array_merge),
        .array_address(array_address), .array_data(array_data), .array_checks(array_checks),
        .checked_data(checked_data), .rds_status(rds_status),
        .clk(clk), .reset(reset), .cpu_reset(cpu_reset),
        .base_page(base_page), .installed_bytes(installed_bytes),
        .request(cmi_request), .writing(cmi_write), .address({8'b0,cmi_address}),
        .write_data(cmi_write_data), .lanes(lanes), .ready(cmi_ready), .fault(cmi_fault),
        .read_data(cmi_read_data), .DDRAM_CLK(DDRAM_CLK), .DDRAM_BUSY(DDRAM_BUSY),
        .DDRAM_BURSTCNT(DDRAM_BURSTCNT), .DDRAM_ADDR(DDRAM_ADDR),
        .DDRAM_DOUT(DDRAM_DOUT), .DDRAM_DOUT_READY(DDRAM_DOUT_READY),
        .DDRAM_RD(DDRAM_RD), .DDRAM_DIN(DDRAM_DIN), .DDRAM_BE(DDRAM_BE), .DDRAM_WE(DDRAM_WE));
endmodule
