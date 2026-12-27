// Read the RT-11 directory on insertion. CON01 and CON04 share that
// directory, so check one payload sector too. Cosmetic identification only.
module tape_label(
    input wire clk,mount,ack,wr,guest_rd,
    input wire [63:0] size,
    input wire [13:0] addr,
    input wire [7:0] data,
    input wire [31:0] guest_lba,
    output wire [31:0] lba,
    output wire rd,guest_ack,
    output reg [4:0] id=0
);
    function automatic [31:0] crc_byte(input [31:0] crc,input [7:0] value);
        integer i;
        reg [31:0] c;
        begin
            c=crc^{24'b0,value};
            for(i=0;i<8;i=i+1) c=(c>>1)^(c[0]?32'hedb88320:0);
            crc_byte=c;
        end
    endfunction
    function automatic [4:0] identify(input [32:0] signature);
        case(signature)
            33'h0b98b86d4: identify=5'd1; // BE-S029O-DE
            33'h0fa4acbd0: identify=5'd2; // BE-S030M-DE
            33'h0d148519e: identify=5'd3; // BE-S198Q-DE
            33'h03cbba983: identify=5'd4; // BE-S199T-DE
            33'h0ef678c25: identify=5'd5; // BE-S200I-DE
            33'h01a1d0d7f: identify=5'd6; // BE-S201N-DE
            33'h0ad5ca64d: identify=5'd7; // BE-S202Q-DE
            33'h013429fd4: identify=5'd8; // BE-S402S-DE
            33'h03d850882: identify=5'd9; // BE-S405G-DE
            33'h0ef0312b2: identify=5'd10; // BE-T142G-DE
            33'h0ac9811fc: identify=5'd11; // BE-T204N-DE
            33'h0278d2d77: identify=5'd12; // BE-T285D-DE
            33'h009eca8f2: identify=5'd13; // BE-T300F-DE
            33'h0ee4e09bc: identify=5'd14; // BE-T536C-DE
            33'h02a014072: identify=5'd15; // BE-T538D-DE
            33'h1afdd36a7: identify=5'd16; // CON01
            33'h094350467: identify=5'd17; // CON02
            33'h04dff2aa1: identify=5'd18; // CON03
            33'h1753df4da: identify=5'd19; // CON04
            33'h0298dfd44: identify=5'd20; // CON05
            default: identify=0;
        endcase
    endfunction

    localparam IDLE=0,DRAIN=1,REQUEST=2,READ=3;
    reg [1:0] state=IDLE;
    reg extra=0,valid=0;
    reg [9:0] bytes_seen;
    reg [31:0] crc;
    assign rd=state==IDLE ? guest_rd : state==REQUEST;
    assign lba=state==IDLE ? guest_lba : extra ? 32'd273 : 32'd6;
    assign guest_ack=state==IDLE && ack;
    always @(posedge clk) begin
        if(mount) begin
            id<=0;
            valid<=size==262144;
            extra<=0;
            state<=DRAIN;
        end else case(state)
            DRAIN: if(!ack) begin
                state<=valid ? REQUEST : IDLE;
                bytes_seen<=0;
                crc<=32'hffffffff;
            end
            REQUEST,READ: if(ack) begin
                state<=READ;
                if(wr) begin
                    if(addr!={4'b0,bytes_seen} || bytes_seen>=512) valid<=0;
                    crc<=crc_byte(crc,data);
                    bytes_seen<=bytes_seen+1'b1;
                end
            end else if(state==READ) begin
                state<=IDLE;
                if(valid && bytes_seen==512) begin
                    if(!extra && ~crc==32'ha6214f36) begin
                        extra<=1;
                        state<=DRAIN;
                    end else id<=identify({extra,~crc});
                end
            end
            default: state<=IDLE;
        endcase
    end
endmodule
