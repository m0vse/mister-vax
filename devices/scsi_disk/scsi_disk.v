// Single-LUN SCSI disk. The media port addresses 512-byte
// sectors. Hold data stable while REQ is asserted, until the initiator ACKs.
module scsi_disk (
    input wire clk, reset, selected, attention, ack,
    input wire [7:0] initiator_data,
    output reg busy,
    output wire req,
    output reg [2:0] phase,
    output reg [7:0] data,
    input wire [31:0] sectors,
    output wire read_request,
    output wire [31:0] sector,
    output wire [8:0] byte_offset,
    input wire [7:0] media_data,
    input wire media_ready, write_protect,
    output wire write_request, write_strobe,
    output wire [7:0] write_data
);
    localparam [2:0] DATA_OUT=0, DATA_IN=1, COMMAND=2, STATUS=3, MSG_OUT=6, MSG_IN=7;
    reg [7:0] cdb[0:8];
    reg [3:0] pos;
    reg [24:0] cursor, remaining;
    reg [31:0] lba;
    reg [7:0] sense, asc;
    reg check_condition, streaming;
    wire [31:0] last_sector = sectors-1;
    wire [31:0] start = cdb[0][7:5]==0 ?
        {11'b0,cdb[1][4:0],cdb[2],cdb[3]} : {cdb[2],cdb[3],cdb[4],cdb[5]};
    wire [15:0] blocks = cdb[0][7:5]==0 ?
        (cdb[4]==0 ? 16'd256 : {8'b0,cdb[4]}) : {cdb[7],cdb[8]};
    wire [3:0] final_pos = cdb[0][7:5]==0 ? 5 : 9;
    assign sector = lba + {16'b0,cursor[24:9]};
    assign byte_offset = cursor[8:0];
    assign read_request = busy && phase==DATA_IN && streaming;
    // Request identifies the byte being offered. Only the REQ/ACK
    // handshake commits it, including when the initiator stalls DMA.
    assign write_request = busy && phase==DATA_OUT && streaming;
    assign write_strobe = write_request && req && ack && !reset;
    assign write_data = initiator_data;
    assign req = busy && !selected && (!(read_request || write_request) || media_ready);
    localparam [223:0] IDENT = "MISTER  VIRTUAL DISK    0001";
    always @* begin
        data=0;
        if (phase==STATUS) data=check_condition ? 2 : 0;
        else if (phase==DATA_IN) begin
            if (streaming) data=media_data;
            else case (cdb[0])
                8'h12: begin // INQUIRY
                    // No logical unit is present at addresses 1 through 7.
                    case (cursor)
                        0: data=cdb[1][7:5]==0 ? 8'h00 : 8'h7f;
                        2: data=1; // ANSI SCSI-1
                        3: data=1; // Common Command Set response format
                        4: data=31;
                        default: if (cursor>=8 && cursor<36)
                            data=IDENT[(35-cursor)*8 +: 8];
                    endcase
                end
                8'h03: case (cursor)
                    0: data=8'h70;
                    2: data=sense;
                    7: data=10;
                    12: data=asc;
                    default: data=0;
                endcase
                8'h25: case (cursor)
                    0: data=last_sector[31:24];
                    1: data=last_sector[23:16];
                    2: data=last_sector[15:8];
                    3: data=last_sector[7:0];
                    6: data=2;
                    default: data=0;
                endcase
                8'h1a: case (cursor) // MODE SENSE(6)
                    0: data=11;
                    2: data={write_protect,7'd0};
                    3: data=8;
                    5: data=sectors[23:16];
                    6: data=sectors[15:8];
                    7: data=sectors[7:0];
                    10: data=2;
                    default: data=0;
                endcase
                default: data=0;
            endcase
        end
    end
    task fail(input [7:0] key, code);
        begin
            sense<=key;
            asc<=code;
            check_condition<=1;
            phase<=STATUS;
        end
    endtask
    task reply(input [7:0] bytes);
        begin
            remaining<={17'b0,(cdb[4]<bytes ? cdb[4] : bytes)};
            phase<=cdb[4]==0 ? STATUS : DATA_IN;
        end
    endtask
    always @(posedge clk) begin
        if (reset) begin
            busy<=0;
            phase<=0;
            sense<=0;
            asc<=0;
            streaming<=0;
            lba<=0;
            cursor<=0;
            pos<=0;
            check_condition<=0;
        end else if (!busy) begin
            if (selected && sectors!=0) begin
                busy<=1;
                phase<=attention ? MSG_OUT : COMMAND;
                pos<=0;
                cursor<=0;
                streaming<=0;
                check_condition<=0;
            end
        end else if (ack && req) begin
            case (phase)
                MSG_OUT: begin
                    if (initiator_data==8'h0c || initiator_data==8'h06) begin
                        busy<=0;
                        phase<=0;
                    end else phase<=COMMAND;
                end
                COMMAND: begin
                    if (pos!=final_pos) begin
                        cdb[pos]<=initiator_data;
                        pos<=pos+1'b1;
                    end else begin
                        phase<=STATUS;
                        if (cdb[1][7:5]!=0 && cdb[0]!=8'h12 && cdb[0]!=8'h03) fail(5,8'h25);
                        else case (cdb[0])
                            // The backend commits each sector before reporting success.
                            8'h00,8'h1b,8'h1e,8'h35: phase<=STATUS;
                            8'h03: reply(18);
                            8'h12: reply(36);
                            8'h1a: reply(12);
                            8'h25: begin remaining<=8; phase<=DATA_IN; end
                            8'h08,8'h28,8'h0a,8'h2a: begin
                                if (blocks==0) phase<=STATUS;
                                else if (cdb[0][1] && write_protect) fail(7,8'h27);
                                else if (start>=sectors || {16'b0,blocks}>sectors-start)
                                    fail(5,8'h21);
                                else begin
                                    streaming<=1;
                                    lba<=start;
                                    remaining<={blocks,9'b0};
                                    phase<=cdb[0][1] ? DATA_OUT : DATA_IN;
                                end
                            end
                            default: fail(5,8'h20);
                        endcase
                    end
                end
                DATA_OUT,DATA_IN: begin
                    cursor<=cursor+1'b1;
                    remaining<=remaining-1'b1;
                    if (remaining==1) phase<=STATUS;
                end
                STATUS: phase<=MSG_IN;
                MSG_IN: begin
                    if (cdb[0]==3) begin sense<=0; asc<=0; end
                    busy<=0;
                    phase<=0;
                end
                default: phase<=STATUS;
            endcase
        end
    end
endmodule
