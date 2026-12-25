// UI750 direct data path for aligned word transfers. The device holds
// request/address until done or fault. Never take over a stalled CPU beat.
module ka750_ubi_dma(
    input wire clk, reset, request, writing,
    input wire [15:0] write_data,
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
    wire invalid = !valid || path!=0 || physical[0];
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
                address <= {8'b0,physical[23:2],2'b0};
                lanes <= physical[1] ? 4'b1100 : 4'b0011;
                payload <= {write_data,write_data};
                write <= writing;
                state <= invalid ? IDLE : WAIT_BUS;
            end
            WAIT_BUS: if(!cpu_busy) state <= BEAT;
            BEAT: if(ram_ready || ram_fault) state <= IDLE;
        endcase
    end
endmodule
