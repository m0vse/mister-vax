// One cached 512-byte sector. Pause the entire machine on a miss or
// while the HPS commits a completed DATA OUT sector. The guest cannot
// observe GOOD status before the falling edge of sd_ack.
module ka42_media(
    input wire clk,reset,advance,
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
    input wire [8:0] addr,
    input wire [7:0] dout,
    output reg [7:0] din
);
    reg [7:0] buffer[0:511];
    reg cached,active,accepted,reading;
    // SCSI serializes the targets. Keep the target with the LBA through
    // the last HPS acknowledgement, even after the SCSI phase changes.
    wire miss=read_request && (!cached || target!=secondary || lba!=sector);
    assign stall=active || miss;
    assign byte_out=buffer[offset];
    always @(posedge clk) begin
        din<=buffer[addr];
        if (reset) begin
            cached<=0; active<=0; accepted<=0; rd<=0; wr<=0; lba<=0; target<=0;
        end else if (active) begin
            if (ack) begin
                rd<=0; wr<=0; accepted<=1;
                if (reading && buff_wr) buffer[addr]<=dout;
            end else if (accepted) begin
                active<=0; accepted<=0; cached<=1;
            end
        end else if (miss) begin
            target<=secondary; lba<=sector; active<=1; reading<=1; rd<=1;
        end else if (advance && write_strobe) begin
            buffer[offset]<=byte_in;
            cached<=0;
            if (&offset) begin
                target<=secondary; lba<=sector; active<=1; reading<=0; wr<=1;
            end
        end
    end
endmodule
