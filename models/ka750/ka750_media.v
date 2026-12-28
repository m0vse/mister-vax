// MiSTer slots 1/2 are writable MSCP disks. Slot 4 overrides DUA1
// with a read-only CD image. All three ports use 512-byte logical blocks.
// Keep the underlying slot's mount metadata so ejecting the ISO restores it.
module ka750_media(
    input wire clk, reset,
    input wire [4:0] mount, ack,
    input wire [63:0] size,
    input wire readonly,
    input wire [1:0] disk_rd, disk_send,
    output wire [1:0] disk_ack, disk_mount,
    output wire [63:0] disk_size,
    output wire disk_readonly,
    output wire iso_rd,
    output wire [1:0] rd, send
);
    reg iso, saved_readonly;
    reg [63:0] saved_size;
    always @(posedge clk) begin
        if(reset) begin
            iso<=0; saved_size<=0; saved_readonly<=1;
        end else begin
            if(mount[2]) begin saved_size<=size; saved_readonly<=readonly; end
            if(mount[4]) iso<=size!=0;
        end
    end
    wire restore=mount[4] && size==0;
    assign disk_mount={mount[4] || (mount[2] && !iso),mount[1]};
    assign disk_size=restore ? saved_size : size;
    assign disk_readonly=restore ? saved_readonly : mount[4] || readonly;
    assign disk_ack={iso ? ack[4] : ack[2],ack[1]};
    assign iso_rd=iso && disk_rd[1];
    assign rd={!iso && disk_rd[1],disk_rd[0]};
    assign send={!iso && disk_send[1],disk_send[0]};
endmodule
