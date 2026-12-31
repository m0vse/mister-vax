// Host DDR window starts at byte address 0x30000000. All transfers are
// single beats. A crossing word is completed before releasing the CPU.
module ka42_ddr(
    input wire clk,reset,cache_enabled,
    input wire [2:0] memory_code,
    input wire download,loader_wr,
    input wire [26:0] loader_addr,
    input wire [7:0] loader_data,
    output wire loader_wait,
    output reg loaded,
    input wire fetch_needed,flush_fetch,
    output wire instruction_lookup,instruction_fill,
    output wire [22:0] instruction_tag,
    output wire [63:0] instruction_line,
    input wire primary_hit,
    input wire [63:0] primary_data,
    input wire [25:0] fetch_address,
    output wire [47:0] instruction,
    input wire access,writing,
    input wire [25:0] address,
    input wire [31:0] wdata,
    input wire [1:0] size,
    output wire [31:0] rdata,
    output wire [63:0] ram_line,
    output wire complete,
    input wire advance,
    input wire busy,valid,
    input wire [63:0] dout,
    output wire rd,we,
    output wire [28:0] addr,
    output wire [63:0] din,
    output wire [7:0] be
);
    localparam [3:0] START=0, ZERO=1, FETCH=2, ISSUE=3, WAIT_READ=4,
                     DONE=5, LOAD=6;
    reg [3:0] state;
    reg [22:0] location, tag0,tag1;
    reg [63:0] word0,word1,first,second;
    reg hit0,hit1,fetching,high,store;
    reg [7:0] lanes;
    reg [63:0] payload;
`ifdef KA42_SPX_DDR
    localparam [19:0] ROM_BYTES=20'h80000;
`elsif KA42_GPX
    localparam [19:0] ROM_BYTES=20'h70000;
`else
    localparam [19:0] ROM_BYTES=20'h60000;
`endif
    reg [19:0] supplied;
    reg old_download,invalid_image;
    wire [22:0] base=fetch_address[25:3];
    wire [22:0] next_word=base+1'b1;
    wire first_hit=base[0] ? hit1 && tag1==base : hit0 && tag0==base;
    wire next_hit=base[0] ? hit0 && tag0==next_word : hit1 && tag1==next_word;
    wire [127:0] line=base[0] ? {word0,word1} : {word1,word0};
    assign instruction=48'(line >> {fetch_address[2:0],3'b0});
    wire [2:0] offset=address[2:0];
    wire [15:0] mask=(size==2 ? 16'hf : size==1 ? 16'h3 : 16'h1)<<offset;
    wire [127:0] aligned={96'b0,wdata}<<{offset,3'b0};
    wire [31:0] result=32'({second,first}>>{offset,3'b0});
    assign ram_line=first;
    assign rdata=result & (size==2 ? 32'hffffffff : size==1 ? 32'hffff : 32'hff);
    // When the instruction window is resident and the machine needs
    // no DDR transaction, commit on this edge. Keep FETCH selected if
    // the UART or disk holds the machine, so no transfer is repeated.
    wire resident=!fetch_needed || (first_hit && (next_hit || fetch_address[2:0]<=2));
    // ROM is uncached I/O. A single external read takes at least four
    // CLKA periods (180 ns on the Model 30). Allow four 50 ns host
    // clocks per ROM refill, including time already spent waiting for DDR.
    reg [1:0] rom_wait;
    wire fetch_slot=state==FETCH && rom_wait==0;
    assign complete=state==DONE || (fetch_slot && resident && !access);
    // Logical bit 25 selects the original video/ROM window. Swap it
    // with RAM bit 24 so the upper 16 MiB starts at host 0x32000000,
    // leaving the 0x311fe000 network mailbox and scanout unchanged.
    assign addr={6'h0c,location[21],location[22],location[20:0]};
    assign din=state==ZERO ? 0 : payload;
    assign be=state==ZERO || rd ? 8'hff : lanes;
    // Look up the upcoming physical beat while the bridge prepares it.
    // Both instruction and data reads use the same 64 KiB store. All CPU
    // and DMA writes reach DDR and invalidate the corresponding entry.
    wire [22:0] lookup=state==FETCH ? (resident ? address[25:3] : first_hit ? next_word : base) :
                       (state==ISSUE || state==WAIT_READ) && !fetching && !high && |mask[15:8] ?
                       location+1'b1 : location;
    wire hit;
    wire [63:0] cached;
    wire local_read=state==ISSUE && !store && hit;
    wire [63:0] returned=local_read ? cached : dout;
    // The two-word fetch window is downstream of the CVAX cache.
    // On a primary hit refill it without issuing a host read.
    assign instruction_lookup=fetch_slot && !resident;
    assign instruction_tag=instruction_lookup ? (first_hit ? next_word : base) : location;
    assign instruction_line=returned;
    wire fill=valid && (state==WAIT_READ || (rd && !busy));
    assign instruction_fill=fetching && (local_read || fill);
    ka42_ram_cache ram_cache(.clk(clk),.enabled(cache_enabled),
        .lookup(lookup),.address(location),.fill(fill),.data(dout),
        .invalidate(we && !busy),.hit(hit),.cached(cached));
    assign rd=state==ISSUE && !store && !hit;
    assign we=state==ZERO || state==LOAD || (state==ISSUE && store);
    assign loader_wait=state!=START;
    task automatic finish_beat;
        begin
            if (fetching) begin
                if (location[0]) begin tag1<=location; hit1<=1; word1<=returned; end
                else begin tag0<=location; hit0<=1; word0<=returned; end
                state<=FETCH;
            end else begin
                if (store) begin
                    if (location==tag0) hit0<=0;
                    if (location==tag1) hit1<=0;
                end else if (high) second<=returned;
                else first<=returned;
                if (!high && |mask[15:8]) begin
                    high<=1;
                    location<=location+1'b1;
                    payload<=aligned[127:64];
                    lanes<=mask[15:8];
                    state<=ISSUE;
                end else state<=DONE;
            end
        end
    endtask
    initial begin
        state=START; loaded=0; old_download=0; supplied=0; invalid_image=0;
    end
    always @(posedge clk) begin
        if (reset || download || state==START) rom_wait<=0;
        else if (instruction_lookup && instruction_tag[22]) rom_wait<=3;
        else if (rom_wait!=0) rom_wait<=rom_wait-1'b1;
        old_download<=download;
        if (download && !old_download) begin
            loaded<=0; supplied<=0; invalid_image<=0;
        end
        if (!download && old_download) loaded<=supplied==ROM_BYTES && !invalid_image;
        case(state)
            START: begin
                hit0<=0; hit1<=0;
                if (download && loader_wr) begin
                    if (loader_addr!={7'd0,supplied} || loader_addr>={7'b0,ROM_BYTES})
                        invalid_image<=1;
                    else begin
                        location<=23'h420000+{7'd0,loader_addr[18:3]};
                        lanes<=8'd1<<loader_addr[2:0];
                        payload<={8{loader_data}};
                        supplied<=loader_addr[19:0]+1'b1;
                        state<=LOAD;
                    end
                end else if (!reset && loaded && !download) begin
                    location<=0;
                    state<=ZERO;
                end
            end
            LOAD: if (!busy) state<=START;
            ZERO: if (!busy) begin
                location<=location+1'b1;
                if (location=={1'b0,memory_code,19'h7ffff}) location<=23'h400000;
`ifdef KA42_SPX_DDR
                // Clear the full 4 MiB SPX diagnostic aperture.
                if (location==23'h407fff) location<=23'h480000;
                if (location==23'h4fffff) state<=FETCH;
`else
                if (location==23'h407fff) state<=FETCH;
`endif
            end
            FETCH: if (rom_wait==0) begin
                if (!resident && primary_hit) begin
                    if (instruction_tag[0]) begin tag1<=instruction_tag; hit1<=1; word1<=primary_data; end
                    else begin tag0<=instruction_tag; hit0<=1; word0<=primary_data; end
                end else if (!resident) begin
                    fetching<=1;
                    store<=0;
                    location<=first_hit ? next_word : base;
                    state<=ISSUE;
                end else if (access) begin
                    store<=writing;
                    fetching<=0;
                    location<=address[25:3];
                    high<=0;
                    payload<=aligned[63:0];
                    lanes<=mask[7:0];
                    state<=ISSUE;
                end
            end
            ISSUE: if (local_read || !busy) begin
                if (local_read || store || valid) finish_beat();
                else state<=WAIT_READ;
            end
            WAIT_READ: if (valid) finish_beat();
            DONE: if (advance) state<=FETCH;
            default: state<=START;
        endcase
        // A branch can retire in FETCH or together with a store in DONE.
        // Discard the fetch window only, leaving both cache levels intact.
        if (advance && flush_fetch) begin
            hit0<=0;
            hit1<=0;
        end
        // Drain an outstanding DDR read before starting another boot.
        if ((reset || download) && state!=START && state!=LOAD &&
            !(state==WAIT_READ && !valid) &&
            !(state==ISSUE && !store && !busy && !valid)) state<=START;
    end
endmodule
