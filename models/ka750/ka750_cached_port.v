// EK-KA750-TD-002 2.5.5 and figure 2-60. CPU references here must be
// translated, aligned, cacheable physical longwords. Never route I/O here.
module ka750_cached_port(
    output wire local_miss,
    input wire clk, reset, clear_cache, external_master, prefetch,
    input wire [23:0] clear_address,
    input wire cache_disabled, cache_write_only,
    input wire request, writing, force_parity,
    input wire [3:0] lanes,
    input wire caer_write,
    input wire [3:0] caer_in,
    output reg [3:0] caer,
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
    reg pending;
    // A speculative miss can return during INIT invalidation. Keep the
    // accepted bus cycle alive and forward its response. The clear owns
    // the cache RAM port on that edge, so this response cannot fill it.
    always @(posedge clk) begin
        if (reset) pending <= 0;
        else pending <= cmi_request && !cmi_ready;
    end
    wire [3:0] data_fault;
    wire [31:0] cached;
    wire active = request && !reset && !clear_cache;
    // DC628 section 2.6.5, DISABLE CMI REG H. ECKAC 015-017
    // probe conflicting tags without allocating a line on a miss.
    wire local_write = writing && cache_write_only;
    wire local_read = !writing && cache_write_only;
    // A partial write does not allocate on a miss. On a hit the
    // synchronous data output stays stable until the CMI acknowledgement.
    // ECKAC4 lines 6761-6763, SNAPSHOT CMI. An external write
    // probes the tag and invalidates a match. It never allocates
    // a line, evicts a different tag or updates the CPU's CAER.
    wire snoop=external_master && active && writing && !pending;
    wire merge = !external_master && writing && !(&lanes);
    reg merge_hit;
    always @(posedge clk) begin
        if (reset || clear_cache) merge_hit <= 0;
        else if (!pending) merge_hit <= merge && lookup_ready && hit;
    end
    wire lookup = !external_master && active && !pending && ((!writing && !cache_disabled) || merge);
    wire cache_hit = !writing && lookup && lookup_ready && hit;
    assign local_miss = local_read && (cache_disabled || (lookup_ready && !hit));
    // ECKAC 5157-5187. FORCE.CACHE on a read exercises the
    // data checker. A forced write stores inverted tag and data parity.
    wire bad_data = (|data_fault) || (!writing && force_parity && hit);
    assign parity_fault = lookup && lookup_ready && (tag_fault || bad_data);
    // EK-KA750-TD-002 §2.5.6. Preserve errors until a MEMSCR write.
    // Record each completed lookup once even if CMI stalls on a miss.
    always @(posedge clk) begin
        if (reset) caer <= 0;
        else if (caer_write) caer <= caer_in;
        else if (lookup && lookup_ready) begin
            if (!prefetch) caer[0] <= hit;
            if (parity_fault) begin
                caer[3] <= caer[3] | tag_fault;
                caer[2] <= caer[2] | bad_data;
                caer[1] <= caer[1] | (|caer[3:2]);
            end
        end
    end
    wire [31:0] mask = {{8{lanes[3]}},{8{lanes[2]}},{8{lanes[1]}},{8{lanes[0]}}};
    wire [31:0] merged = (write_data & mask) | (cached & ~mask);
    assign cmi_request = !reset && (pending || (active && !parity_fault &&
        (writing ? (!local_write && (!(merge || snoop) || lookup_ready)) : !local_read && (cache_disabled || (lookup_ready && !hit)))));
    assign cmi_write = writing;
    assign cmi_address = address;
    assign cmi_write_data = write_data;
    assign ready = (cmi_request && cmi_ready) || (active && !parity_fault &&
        ((local_write && (!(merge || snoop) || lookup_ready)) || cache_hit ||
         (local_read && (cache_disabled || lookup_ready))));
    assign read_data = cache_hit ? cached : cmi_read_data;

    // The requester holds address/data through acknowledgement. Stop
    // looking up after the first edge so no previous hit can be reused.
    ka750_cache cache(.clk(clk), .lookup((lookup || snoop) && !lookup_ready),
        .fill(!external_master && ready && !local_read && !clear_cache && (merge ? (pending ? merge_hit : hit) : !cache_hit)), .invalidate(clear_cache || (snoop && hit)),
        .force_parity(force_parity && writing),
        .address(clear_cache ? clear_address : address),
        .data_in(merge ? merged : writing ? write_data : cmi_read_data), .ready(lookup_ready),
        .hit(hit), .tag_fault(tag_fault), .data_fault(data_fault), .data_out(cached));
endmodule
