// Group consecutive DKA100 sectors within one SCSI command. Hold the
// machine at every group boundary until the HPS releases sd_ack.
module ka42_media #(parameter bit MULTI=0) (
    input wire [2:0] block_index,blocks_after,
    output reg [2:0] block_count, // HPS encodes sectors minus one
    input wire clk,reset,advance,
    input wire [1:0] changed,
    input wire read_request,write_strobe,secondary,
    output reg target,
    input wire [31:0] sector,
    input wire [8:0] offset,
    input wire [7:0] byte_in,
    output wire [7:0] byte_out,
    output wire stall,
    output reg [31:0] lba,
    output reg rd,wr,
    input wire ack,buff_wr,
    input wire [11:0] addr,
    input wire [7:0] dout,
    output reg [7:0] din
);
    localparam AW=MULTI ? 12 : 9;
    reg [7:0] buffer[0:(1<<AW)-1];
    reg cached,active,accepted,reading;
    // SCSI serializes the targets. Keep the target with the LBA through
    // the last HPS acknowledgement, even after the SCSI phase changes.
    // A mount is a target-local cache invalidation. Never reset the
    // other drive or cancel its outstanding HPS acknowledgement.
    reg replaced;
    wire grouped=MULTI && secondary;
    wire [2:0] index=grouped ? block_index : 0;
    wire [31:0] delta=sector-lba;
    wire miss=read_request && (changed[target] || !cached || target!=secondary ||
                               delta>{29'b0,block_count});
    // Synchronous RAM. The HPS reads only during a write transaction.
    // On DATA IN wait for the requested byte before advancing SCSI DMA.
    wire [11:0] requested={delta[2:0],offset};
    wire [11:0] source=active && !reading ? addr : requested;
    wire [11:0] dest=active ? addr : {index,offset};
    reg [AW-1:0] sampled;
    assign stall=active || miss || (read_request && sampled!=requested[AW-1:0]);
    assign byte_out=din;
    always @(posedge clk) begin
        sampled<=source[AW-1:0];
        din<=buffer[source[AW-1:0]];
        if (!reset && (active ? reading && ack && buff_wr : advance && write_strobe))
            buffer[dest[AW-1:0]]<=active ? dout : byte_in;
    end
    always @(posedge clk) begin
        if (reset || !active) replaced<=0;
        else if (changed[target]) replaced<=1;
        if (changed[target]) cached<=0;
        if (reset) begin
            cached<=0; active<=0; accepted<=0; rd<=0; wr<=0; lba<=0; target<=0; block_count<=0; reading<=0;
        end else if (active) begin
            if (ack) begin
                rd<=0; wr<=0; accepted<=1;
            end else if (accepted) begin
                active<=0; accepted<=0; cached<=!replaced && !changed[target];
            end
        end else if (miss) begin
            target<=secondary; lba<=sector; active<=1; reading<=1; rd<=1;
            block_count<=grouped ? blocks_after : 0;
        end else if (advance && write_strobe) begin
            if (index==0 && offset==0) begin
                target<=secondary; lba<=sector;
            end
            cached<=0;
            if (&offset && (!grouped || &index || blocks_after==0)) begin
                block_count<=index; active<=1; reading<=0; wr<=1;
            end
        end
    end
endmodule
