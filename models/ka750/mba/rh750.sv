// RH750 external register boundary, MBA0. EK-GA750-RM-001 MRC
// sections 3.2, 3.9.5-7 and 3.10. Each drive has its own Permit/Protect
// switch and a host media lock. RP06 spec sections 11.2-11.3, command 61
// (octal) and ER1 bit 11.
module ka750_rh750(
    input clk,reset,io_init,request,write_enable,
    input [19:0] disk_blocks, input disk_change,disk_locked,
    output [31:0] disk_lba,output disk_rd,input disk_ack,
    input [13:0] disk_offset,input disk_wr,input [7:0] disk_byte,
    input [19:0] target_blocks,input target_change,target_locked,
    output reg unit=0,output target_write,output reg [7:0] target_byte,
    input [31:0] dma_read_data,output dma_write,
    input [23:0] ram_bytes,
    output dma_request,output [21:0] dma_address,output [31:0] dma_data,
    output [3:0] dma_be,input dma_ready,input [1:0] dma_status,
    input [21:0] word_address,
    input [31:0] write_data,
    input [3:0] byte_enable,
    output reg ready=0,
    output reg [31:0] read_data=0,
    output reg [1:0] response_status=0
);
    wire [11:0] offset={word_address[9:0],2'b0};
    wire [31:0] mask={{8{byte_enable[3]}},{8{byte_enable[2]}},
                      {8{byte_enable[1]}},{8{byte_enable[0]}}};
    reg seen=0,ned=0;
    reg [3:1] control=0;
    reg [16:0] va=0;
    reg [15:0] byte_count=0;
    reg [5:0] maintenance=0;
    reg [3:0] timeout_count=0;
    // External register 4 is the attention summary. The wired-OR
    // response is zero with all units absent and does not set NED.
    wire summary=word_address[4:0]==4;
    // RP06 engineering specification, MASSBUS device registers 00-12
    // (octal). A logical 512-byte sector is 256 16-bit words.
    reg [9:0] cylinder[0:1];
    reg [4:0] track[0:1];
    reg [5:0] sector[0:1];
    reg [15:0] drive_error[0:1],drive_offset[0:1];
    reg [5:1] function_code[0:1];
    reg volume_valid[0:1];
    reg [15:0] transfer_status=0;
    localparam IDLE=0, READ_SECTOR=1, RECEIVE=2, LOOKUP=3, STORE=4,
               SEND=5, WAIT_ACK_LOW=6;
    reg [2:0] phase=IDLE;
    reg writing=0;
    wire active=phase!=IDLE;
    wire sel=word_address[5];
    wire present=word_address[7:6]==0 && (sel ? |target_blocks : |disk_blocks);
    wire media_change=unit ? target_change : disk_change;
    wire locked=sel ? target_locked : disk_locked;
    wire transfer_locked=unit ? target_locked : disk_locked;
    wire [31:0] status={active,12'b0,ned,2'b0,transfer_status};
    wire [15:0] drive_status={1'b0,|drive_error[sel],1'b0,1'b1,locked,2'b0,1'b1,
                              !active || unit!=sel,volume_valid[sel],6'b0};
    // Raw 512-byte data sectors. RM80 images omit the physical skip
    // sector. Short DB0 images (including the installation kit) use RP06.
    function automatic [15:0] drive_type(input [19:0] blocks);
        case(blocks)
            131680: drive_type=16'o020024; // RM03
            171798: drive_type=16'o020020; // RP04, also RP05 format
            242606: drive_type=16'o020026; // RM80
            500384: drive_type=16'o020027; // RM05
            1008000: drive_type=16'o020042; // RP07
            default: drive_type=16'o020022; // RP06
        endcase
    endfunction
    wire [19:0] capacity=unit ? target_blocks : disk_blocks;
    reg [5:0] sectors,tracks;
    always @* begin
        case(drive_type(capacity))
            16'o020024: begin sectors=32;tracks=5;end
            16'o020026: begin sectors=31;tracks=14;end
            16'o020027: begin sectors=32;tracks=19;end
            16'o020042: begin sectors=50;tracks=32;end
            default: begin sectors=22;tracks=19;end
        endcase
    end
    wire [20:0] linear_track=cylinder[unit]*tracks+track[unit];
    wire [20:0] block_number=linear_track*sectors+sector[unit];
    wire address_valid=track[unit]<tracks && sector[unit]<sectors && block_number<capacity;
    assign disk_lba={11'b0,block_number};
    assign disk_rd=phase==READ_SECTOR && address_valid && !media_change;
    assign target_write=phase==SEND && !transfer_locked && !media_change && address_valid;
    assign dma_write=!writing;
    reg [9:0] received=0;
    reg [8:0] cursor=0;
    reg [7:0] sector_memory[0:511];
    reg [7:0] byte_q;
    reg [31:0] dma_page;
    // Serialize bytes through the existing MS750 ECC read/merge port.
    // Lookup again after incrementing VA, including across map boundaries.
    wire page_ok=dma_page[31] && dma_page[20:15]==0 &&
                 {dma_page[14:0],va[8:0]}<ram_bytes;
    assign dma_request=phase==STORE && page_ok && address_valid && !media_change;
    assign dma_data={4{byte_q}};
    assign dma_be=4'b0001<<va[1:0];
    assign dma_address={dma_page[14:0],va[8:2]};
    wire [31:0] merged_va=({15'b0,va} & ~mask) | (write_data & mask);
    wire [31:0] merged_count=({16'b0,byte_count} & ~mask) | (write_data & mask);
    wire [7:0] index=word_address[7:0];
    reg [31:0] map_q;
    reg map_read=0;
    wire accept=request && !seen && !reset && !io_init;
    always @(posedge clk) begin
        if((phase==RECEIVE || phase==READ_SECTOR) && disk_ack && disk_wr) sector_memory[disk_offset[8:0]]<=disk_byte;
        if(phase==STORE && writing && dma_request && dma_ready && dma_status==3)
            sector_memory[cursor]<=dma_read_data[va[1:0]*8+:8];
        byte_q<=sector_memory[cursor];
        target_byte<=sector_memory[disk_offset[8:0]];
    end
    // Two independent synchronous read ports plus byte writes. Separate
    // replicas keep the map in M10Ks even when the CPU examines it mid-DMA.
    genvar lane;
    generate for(lane=0;lane<4;lane=lane+1) begin: map_lane
        (* ramstyle = "M10K" *) reg [7:0] cpu_map [0:255];
        (* ramstyle = "M10K" *) reg [7:0] dma_map [0:255];
        always @(posedge clk) begin
            map_q[8*lane+:8]<=cpu_map[index];
            dma_page[8*lane+:8]<=dma_map[va[16:9]];
            if(accept && offset[11:10]==2 && write_enable && byte_enable[lane]) begin
                cpu_map[index]<=write_data[8*lane+:8];
                dma_map[index]<=write_data[8*lane+:8];
            end
        end
    end endgenerate
    task automatic advance_sector(input last);
        begin
            if(sector[unit]!=sectors-1) sector[unit]<=sector[unit]+1'b1;
            else begin
                sector[unit]<=0;
                if(track[unit]!=tracks-1) track[unit]<=track[unit]+1'b1;
                else begin track[unit]<=0;cylinder[unit]<=cylinder[unit]+1'b1;end
            end
            if(last) begin phase<=IDLE;transfer_status<=16'h2000;end
            else phase<=writing ? LOOKUP : READ_SECTOR;
        end
    endtask
    always @(posedge clk) begin
        ready<=0;
        for(integer d=0;d<2;d=d+1) begin
            if(reset || io_init || (d==1 ? target_change : disk_change)) begin
                drive_error[d]<=0;volume_valid[d]<=0;cylinder[d]<=0;track[d]<=0;
                sector[d]<=0;function_code[d]<=0;drive_offset[d]<=0;
            end
        end
        if(reset || io_init || media_change) begin
            phase<=IDLE;transfer_status<=0;writing<=0;unit<=0;
        end else if(writing && active && transfer_locked && phase!=WAIT_ACK_LOW) begin
            // Cancel a pending write before it reaches the host. An
            // accepted sector finishes before sampling the next lock.
            drive_error[unit]<=16'h0800;transfer_status<=16'h1080;phase<=IDLE;
        end else case(phase)
            READ_SECTOR,RECEIVE: if(!address_valid) begin
                drive_error[unit]<=16'h0400;transfer_status<=16'h1080;phase<=IDLE;
            end else if(disk_ack) begin
                phase<=RECEIVE;
                if(disk_wr) begin
                    if(disk_offset!={4'b0,received} || received>=512) begin
                        phase<=IDLE;transfer_status<=16'h1001;
                    end else received<=received+1'b1;
                end
            end else if(phase==RECEIVE) begin
                if(received!=512) begin phase<=IDLE;transfer_status<=16'h1001;end
                else begin phase<=LOOKUP;cursor<=0;end
            end
            LOOKUP: if(!address_valid) begin
                drive_error[unit]<=16'h0400;transfer_status<=16'h1080;phase<=IDLE;
            end else phase<=STORE;
            STORE: if(!page_ok || (dma_ready && dma_status!=3)) begin
                transfer_status<=dma_page[31] ? 16'h1008 : 16'h1010;
                phase<=IDLE;
            end else if(dma_ready) begin
                va<=va+1'b1;byte_count<=byte_count+1'b1;cursor<=cursor+1'b1;
                phase<=LOOKUP;
                if(&cursor || &byte_count) begin
                    received<=0;
                    if(writing) phase<=SEND;
                    else advance_sector(&byte_count);
                end
            end
            SEND: if(disk_ack) phase<=WAIT_ACK_LOW;
            WAIT_ACK_LOW: if(!disk_ack) advance_sector(byte_count==0);
            default: ;
        endcase
        if(reset || io_init) begin
            seen<=0;ned<=0;control<=0;va<=0;byte_count<=0;
            maintenance<=0;timeout_count<=0;map_read<=0;
        end else if(!request) begin
            seen<=0;timeout_count<=0;map_read<=0;
        end else if(map_read) begin
            read_data<=map_q & 32'h801fffff;
            map_read<=0;ready<=1;
        end else if(timeout_count!=0) begin
            if(timeout_count==13) begin
                timeout_count<=0;
                if(!summary) ned<=1;
                read_data<=status | (summary ? 0 : 32'h00040000);
                ready<=1;
            end else timeout_count<=timeout_count+1'b1;
        end else if(accept) begin
            seen<=1;ready<=1;read_data<=0;response_status<=2'b11;
            case(offset[11:10])
                0: case(offset)
                    12'h000: read_data<=32'h20;
                    12'h004: begin
                        read_data<={28'b0,control,1'b0};
                        if(write_enable && byte_enable[0]) begin
                            control<=write_data[3:1];
                            if(write_data[0]) begin
                                ned<=0;va<=0;byte_count<=0;maintenance<=0;phase<=IDLE;transfer_status<=0;
                            end
                        end
                    end
                    12'h008: begin
                        read_data<=status;
                        if(write_enable && byte_enable[2] && write_data[18]) ned<=0;
                        if(write_enable && !active) transfer_status<=transfer_status & ~(mask[15:0] & write_data[15:0]);
                    end
                    12'h00c: begin
                        read_data<={15'b0,va};
                        if(write_enable && !active) va<=merged_va[16:0];
                    end
                    12'h010: begin
                        read_data<={byte_count,byte_count};
                        if(write_enable && !active) byte_count<=merged_count[15:0];
                    end
                    12'h014: begin
                        read_data<={maintenance,26'b0};
                        if(write_enable && byte_enable[3]) maintenance<=write_data[31:26];
                    end
                    12'h01c: read_data<=0;
                    default: response_status<=0;
                endcase
                1: if(!present || summary) begin ready<=0;timeout_count<=1;end
                else begin
                    read_data[31:16]<=status[31:16];
                    case(word_address[4:0])
                        0: begin
                            read_data[15:0]<={4'b0,1'b1,5'b0,function_code[sel],active};
                            if(write_enable && byte_enable[0] && !active && !(sel ? target_change : disk_change)) begin
                                function_code[sel]<=write_data[5:1];
                                if(write_data[0]) case(write_data[5:1])
                                    5'o00,5'o05: ;
                                    5'o04: drive_error[sel]<=0;
                                    5'o10: begin
                                        volume_valid[sel]<=1;cylinder[sel]<=0;track[sel]<=0;sector[sel]<=0;drive_offset[sel]<=0;
                                    end
                                    5'o11: volume_valid[sel]<=1;
                                    5'o34: begin
                                        if(!volume_valid[sel]) begin drive_error[sel]<=16'h0004;transfer_status<=16'h1080;end
                                        else begin unit<=sel;writing<=0;phase<=READ_SECTOR;received<=0;transfer_status<=0;end
                                    end
                                    5'o30: begin
                                        if(locked) begin drive_error[sel]<=16'h0800;transfer_status<=16'h1080;end
                                        else if(!volume_valid[sel]) begin drive_error[sel]<=16'h0004;transfer_status<=16'h1080;end
                                        // Reject partial sectors until short writes are implemented.
                                        else if(|byte_count[8:0]) begin drive_error[sel]<=16'h0002;transfer_status<=16'h1080;end
                                        else begin
                                            unit<=sel;writing<=1;phase<=LOOKUP;cursor<=0;transfer_status<=0;
                                        end
                                    end
                                    5'o31: begin drive_error[sel]<=locked ? 16'h0800 : 16'h0001;transfer_status<=16'h1080;end
                                    default: drive_error[sel]<=16'h0001;
                                endcase
                            end
                        end
                        1: read_data[15:0]<=drive_status;
                        2: read_data[15:0]<=drive_error[sel];
                        5: begin
                            read_data[15:0]<={3'b0,track[sel],2'b0,sector[sel]};
                            if(write_enable && !active) begin
                                if(byte_enable[0]) sector[sel]<=write_data[5:0];
                                if(byte_enable[1]) track[sel]<=write_data[12:8];
                            end
                        end
                        6: read_data[15:0]<=drive_type(sel ? target_blocks : disk_blocks);
                        9: begin
                            read_data[15:0]<=drive_offset[sel];
                            if(write_enable) drive_offset[sel]<=(drive_offset[sel] & ~mask[15:0]) | (write_data[15:0] & mask[15:0]);
                        end
                        10,11: begin
                            read_data[15:0]<={6'b0,cylinder[sel]};
                            if(write_enable && word_address[4:0]==10 && !active)begin
                                if(byte_enable[0]) cylinder[sel][7:0]<=write_data[7:0];
                                if(byte_enable[1]) cylinder[sel][9:8]<=write_data[9:8];
                            end
                        end
                        default: read_data[15:0]<=0;
                    endcase
                end
                2: if(!write_enable) begin ready<=0;map_read<=1;end
                default: response_status<=0;
            endcase
        end
    end
endmodule
