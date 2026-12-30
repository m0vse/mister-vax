// CVAX Engineering Specification, sections 2.8 and 3. Two sets of
// 64 physical quadwords, shared by instruction and data references.
// A refill can arrive on the host clock while the CPU clock is stopped.
module cvax_cache (
    input wire clk, reset, flush,
    input wire [7:0] cadr,
    input wire lookup, commit, instruction, locked, write, dma,
    input wire [28:0] address,
    input wire [1:0] size,
    input wire [31:0] wdata,
    input wire [63:0] line_in,
    input wire bus_error,
    output wire hit,
    output wire [63:0] line_out,
    output wire [31:0] rdata,
    output reg last_miss,
    output wire [1:0] parity_fault
);
    // Separate valid bits allow a single-cycle flush without clearing RAM.
    reg [63:0] valid0, valid1;
    // Read asynchronously and consume the old line before the write
    // edge. No output is sampled during a mixed-port write transition.
    (* ramstyle = "MLAB, no_rw_check" *) reg [92:0] way0[0:63], way1[0:63];
    reg [7:0] random_set;
    wire [5:0] row=address[8:3];
    wire [19:0] tag=address[28:9];
    wire [92:0] a=way0[row], b=way1[row];
    wire match0=valid0[row] && a[19:0]==tag;
    wire match1=valid1[row] && b[19:0]==tag;
    wire use0=cadr[6] && match0;
    wire use1=cadr[7] && match1;
    wire [92:0] selected=use0 ? a : b;
    assign line_out=selected[92:29];
    wire [15:0] lanes=(size==2 ? 16'hf : size==1 ? 16'h3 : 16'h1)<<address[2:0];
    wire crossing=|lanes[15:8];
    wire qualified=lookup && !dma && !locked && !crossing &&
                   (instruction ? cadr[5] : cadr[4]);
    wire found=use0 || use1;
    wire [63:0] shifted=line_out >> {address[2:0],3'b0};
    assign rdata=shifted[31:0] & (size==2 ? 32'hffffffff : size==1 ? 32'hffff : 32'hff);
    function automatic [7:0] parity(input [63:0] v);
        integer i;
        for (i=0;i<8;i=i+1) parity[i]=^v[i*8+:8];
    endfunction
    wire [7:0] bad=parity(line_out)^selected[28:21];
    wire data_error=instruction ? |bad : |(bad & (address[2] ? 8'hf0 : 8'h0f));
    wire tag_error=^selected[20:0];
    assign parity_fault=qualified && found ? {!write && data_error,tag_error} : 2'b0;
    assign hit=qualified && !write && found && !tag_error && !data_error;
    // Writes go to the backing store even on hits. Merge only the written
    // lanes, preserving the other bytes and their parity.
    wire [63:0] payload={32'b0,wdata} << {address[2:0],3'b0};
    wire [63:0] merged;
    genvar j;
    generate for (j=0;j<8;j=j+1) begin : merge
        assign merged[j*8+:8]=lanes[j] ? payload[j*8+:8] : line_out[j*8+:8];
    end endgenerate
    wire [63:0] data=write ? merged : line_in;
    wire [7:0] new_parity=parity(data) ^ {8{cadr[1]}};
    wire [7:0] check_bits=write ? ((new_parity & lanes[7:0]) |
                                   (selected[28:21] & ~lanes[7:0])) : new_parity;
    wire [92:0] entry={data,check_bits,(^tag)^cadr[1],tag};
    wire select1=found ? use1 : cadr[7] && (!cadr[6] || random_set[0]);
    wire update=commit && qualified && !bus_error && !(|parity_fault) &&
                (write ? found : !found) && |cadr[7:6];
    always @(posedge clk) begin
        if (reset) begin
            valid0<=0; valid1<=0; last_miss<=0; random_set<=8'had;
        end else begin
            if (commit && qualified) last_miss<=!found;
            if (flush || (commit && |parity_fault && !cadr[0])) begin
                valid0<=0; valid1<=0;
            end else if (commit && lookup && (bus_error || (write && !qualified))) begin
                // DMA and bypass writes must also invalidate disabled ways.
                if (match0) valid0[row]<=0;
                if (match1) valid1[row]<=0;
                if (crossing) begin
                    valid0[row+6'd1]<=0;
                    valid1[row+6'd1]<=0;
                end
            end else if (update) begin
                if (!write) random_set<={random_set[6:0],^(random_set & 8'hb8)};
                if (select1) begin way1[row]<=entry; valid1[row]<=1; end
                else begin way0[row]<=entry; valid0[row]<=1; end
            end
        end
    end
endmodule
