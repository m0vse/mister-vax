// EK-KA750-TD-002 2.5.5 and figure 2-60. CPU references here must be
// translated, aligned, cacheable physical longwords. Never route I/O here.
module ka750_cached_port(
    input wire clk, reset, clear_cache,
    input wire [23:0] clear_address,
    input wire cache_disabled, cache_write_only,
    input wire request, writing,
    input wire [23:0] address,
    input wire [31:0] write_data,
    output wire ready, parity_fault,
    output wire [31:0] read_data,
    output wire cmi_request, cmi_write,
    output wire [23:0] cmi_address,
    output wire [31:0] cmi_write_data,
    input wire cmi_ready,
    input wire [31:0] cmi_read_data
);
    wire lookup_ready, hit, tag_fault;
    reg miss;
    always @(posedge clk) begin
        if (reset || !request || ready) miss <= 0;
        else if (lookup_ready && !hit && !parity_fault) miss <= 1;
    end
    wire [3:0] data_fault;
    wire [31:0] cached;
    wire active = request && !reset && !clear_cache;
    wire lookup = active && !writing && !cache_disabled;
    wire cache_hit = lookup && lookup_ready && hit;
    assign parity_fault = lookup && lookup_ready && (tag_fault || |data_fault);
    wire local_write = writing && cache_write_only;
    assign cmi_request = active && !parity_fault &&
        (writing ? !local_write : cache_disabled || miss || (lookup_ready && !hit));
    assign cmi_write = writing;
    assign cmi_address = address;
    assign cmi_write_data = write_data;
    assign ready = active && !parity_fault &&
        (local_write || cache_hit || (cmi_request && cmi_ready));
    assign read_data = cache_hit ? cached : cmi_read_data;

    // The requester holds address/data through acknowledgement. Stop
    // looking up after the first edge so no previous hit can be reused.
    ka750_cache cache(.clk(clk), .lookup(lookup && !lookup_ready && !miss),
        .fill(ready && !cache_hit), .invalidate(clear_cache),
        .address(clear_cache ? clear_address : address),
        .data_in(writing ? write_data : cmi_read_data), .ready(lookup_ready),
        .hit(hit), .tag_fault(tag_fault), .data_fault(data_fault), .data_out(cached));
endmodule
