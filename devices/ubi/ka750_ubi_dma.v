// UI750 aligned word transfers. Drain each word to RAM before
// acknowledgement, so no partial longword remains after a transfer. The device holds
// request/address until done or fault. Never take over a stalled CPU beat.
module ka750_ubi_dma(
    input wire clk, reset, request, writing, byte_write,
    input wire [15:0] write_data,
    input wire io_init, ram_nxm, csr_write,
    input wire [2:0] csr_index,
    input wire [3:0] csr_lanes,
    input wire [31:0] csr_data,
    output wire [31:0] csr_status,
    output wire done, fault,
    output wire [15:0] read_data,
    output wire lookup,
    input wire lookup_ready, response, valid,
    input wire [1:0] path,
    input wire [23:0] physical,
    input wire cpu_busy, ram_ready, ram_fault,
    input wire [31:0] ram_data,
    output wire owner,
    output reg [31:0] address,
    output reg write,
    output reg [31:0] payload,
    output reg [3:0] lanes
);
    localparam IDLE=0, TRANSLATE=1, WAIT_BUS=2, BEAT=3;
    reg [1:0] state;
    assign lookup = request && !reset && state==IDLE;
    assign owner = state==BEAT;
    // EK-UI750-TD-001 §§2.5.3.2–3, figs.2-8 and 2-9.
    // CSR0 is unused. DP1..3 have separate write-one-to-clear flags.
    reg [3:0] nxm, uce, purge;
    reg [1:0] active_path;
    wire [1:0] index = csr_index[1:0];
    wire csr_valid = !csr_index[2] && index!=0;
    wire invalid = !valid || nxm[path] || (physical[0] && !byte_write);
    assign csr_status = csr_valid ?
        {nxm[index] | uce[index],nxm[index],uce[index],28'b0,purge[index]} : 0;
    always @(posedge clk) begin
        if(reset || io_init) begin
            nxm <= 0;
            uce <= 0;
            purge <= 0;
        end else begin
            // A purge waits for an outstanding transfer on that path.
            // Each completed transfer has already drained its byte lanes.
            purge <= (state==WAIT_BUS || (owner && !ram_ready && !ram_fault)) ?
                     purge & (4'b0001 << active_path) : 0;
            if(csr_write && csr_valid) begin
                if(csr_lanes[3] && csr_data[30]) nxm[index] <= 0;
                if(csr_lanes[3] && csr_data[29]) uce[index] <= 0;
                if(csr_lanes[0] && csr_data[0]) purge[index] <= 1;
            end
            if(owner && ram_fault && active_path!=0) begin
                if(ram_nxm) nxm[active_path] <= 1;
                else uce[active_path] <= 1;
            end
        end
    end
    assign fault = request && ((state==TRANSLATE && response && invalid) ||
                               (owner && ram_fault));
    assign done = request && owner && ram_ready && !ram_fault;
    assign read_data = lanes[3] ? ram_data[31:16] : ram_data[15:0];
    always @(posedge clk) begin
        // A device reset can withdraw a request during a DDR stall.
        // Drain that transaction before giving the bus back to the CPU.
        if(reset || (!request && !owner)) state <= IDLE;
        else case(state)
            IDLE: if(lookup && lookup_ready) state <= TRANSLATE;
            TRANSLATE: if(response) begin
                active_path <= path;
                address <= {8'b0,physical[23:2],2'b0};
                lanes <= byte_write ? (4'b0001 << physical[1:0]) : physical[1] ? 4'b1100 : 4'b0011;
                payload <= {write_data,write_data};
                write <= writing;
                state <= invalid ? IDLE : WAIT_BUS;
            end
            WAIT_BUS: if(!cpu_busy) state <= BEAT;
            BEAT: if(ram_ready || ram_fault) state <= IDLE;
        endcase
    end
endmodule
