// MSCP disk server. AA-L621A-TK §§4.1–4.2,7 and
// AA-L619A-TK §§4.16,5.6,6.9,6.13,6.16,6.18–6.19, appendices A–C.
// One outstanding command, DU0 and optional DU1. All offsets are bytes.
module ka750_mscp(
    input wire clk, running, poll, irq_enable, irq_ack,
    output reg ring_irq,
    input wire [17:0] ring_base,
    input wire [2:0] command_log, response_log,
    output wire request, writing,
    output reg [17:0] address,
    output reg [15:0] payload,
    input wire done, fault,
    input wire [15:0] data,
    input wire [1:0] media,
    output wire drive,
    input wire ready, failed, protected_media, stage_ready,
    input wire [31:0] blocks,
    input wire [15:0] word_data,
    output wire fetch, flush, stage,
    output wire [15:0] stage_data,
    output reg [31:0] lba,
    output wire [7:0] index,
    output reg [10:0] error
);
    localparam IDLE=0, CMD_HI=1, CMD_LO=2, FETCH=3, RELEASE=4,
               RSP_HI=5, RSP_LO=6, SEND=7, RETURN_RSP=8, FAILED=9, SECTOR=10, TRANSFER=11, NEXT_WORD=12,
               CHECK_PREV=13, INDICATE=14, FLUSH=15, VERIFY=16;
    reg [4:0] state;
    reg [6:0] ci, ri;
    reg [15:0] desc_high;
    reg [17:0] packet;
    reg [5:0] offset;
    reg [15:0] length, unit_number, opcode, version, flags, modifier;
    reg [31:0] reference;
    reg first, repoll, word_pending;
    reg [1:0] online_units;
    wire available=online_units[drive];
    wire present=media[drive];
    reg [31:0] byte_count, transferred, buffer_address;
    reg [15:0] status;
    wire read_op = opcode==33;
    // AA-L619A-TK §6.9 and Table A-1. ERASE has a count and LBN
    // but no host buffer. Feed zeros into the same staging path as WRITE.
    wire erase = opcode==18;
    wire write_op = opcode==34 || erase;
    wire disk_op = read_op || write_op;
    // AA-L619A-TK §§4.11–4.13, 6.12 and Appendix A. Flat images
    // contain just the host area. Expose one separate RCT control
    // block with no pending replacement or volume write protection.
    // Never forward its LBN to the image adapter.
    wire rct = lba==blocks;
    // Keep two banks per mounted volume so a failed host DMA cannot
    // replace a good control block with part of the next one.
    reg [15:0] control_blocks[0:1023];
    reg [1:0] active_bank=0, valid_rct=0;
    reg [15:0] control_word;
    wire [15:0] sector_word = rct ? (valid_rct[drive] ? control_word : 16'b0) : word_data;
    reg comparing, retried;
    reg [31:0] committed;
    // MSCP §5.5 permits block granularity on a failed transfer.
    // Keep unacknowledged and unverified bytes out of the end packet.
    wire [31:0] reported = write_op ? committed : transferred;
    wire filling = write_op && !comparing;
    wire compare_failed = comparing && data!=sector_word;
    // An odd ERASE count has no UNIBUS alignment restriction. The
    // image adapter pads the last partial block with zeros as for WRITE.
    wire [31:0] last_byte = byte_count - 1'b1;
    wire last_word = transferred[31:1]==last_byte[31:1];
    assign index = transferred[8:1];
    assign fetch = running && available && state==SECTOR;
    assign flush = running && available && state==FLUSH && !rct;
    wire erase_word = running && erase && state==TRANSFER && present && available && stage_ready;
    wire accept_word = erase_word ||
                       (present && available && state==TRANSFER && filling && done && request && !fault);
    assign stage = accept_word && !rct;
    always @(posedge clk) begin
        control_word <= control_blocks[{drive,active_bank[drive],index}];
        if(accept_word && rct)
            control_blocks[{drive,~active_bank[drive],index}] <= stage_data;
        valid_rct <= valid_rct & media;
        if(running && state==FLUSH && rct && present && available) begin
            active_bank[drive] <= ~active_bank[drive];
            valid_rct[drive] <= 1;
        end
    end
    assign stage_data = erase ? 0 : data;
    reg [15:0] host_timeout;
    wire [17:0] cmd_slot = ring_base + (18'd4<<response_log) + {9'b0,ci,2'b0};
    wire [17:0] rsp_slot = ring_base + {9'b0,ri,2'b0};
    // AA-L621A-TK §§4.1.1–2 and 4.2.3. The host fills slots
    // in order. After returning ownership, the preceding slot is
    // port-owned only on full-to-not-full (command) or empty-to-
    // nonempty (response). A singleton ring always transitions.
    reg response_event;
    reg [17:0] previous_high;
    wire scc = opcode==4;
    // AA-L619A-TK §6.5. AVAILABLE releases this unit after prior
    // transfers complete. The flat-image model has no spindle delay.
    wire release_unit = opcode==8;
    wire online = opcode==9;
    wire set_unit = opcode==10;
    wire characteristics = online || set_unit;
    // AA-L619A-TK §§4.13, 6.17. MD.SWP copies UF.WPS only on a
    // successful SET UNIT or first ONLINE. An already online unit
    // keeps its characteristics even when another ONLINE requests changes.
    reg [1:0] software_wp;
    wire change_wp = modifier[2] && (set_unit || (online && !available));
    wire next_wp = change_wp ? flags[12] : software_wp[drive];
    // AA-L619A-TK §6.8 and table A-1. Each mounted RD54 has
    // one path. DAP succeeds without changing state or issuing
    // an attention to another controller.
    wire dap = opcode==11;
    // AA-L619A-TK §6.12. DU0 is fixed. DU1 exists while mounted. Next Unit
    // wraps to unit zero if no unit at or above the request exists.
    wire gus = opcode==3;
    wire known = unit_number==0 || (unit_number==1 && media[1]);
    wire [15:0] selected_unit = gus && modifier[0] && !known ? 16'b0 : unit_number;
    assign drive=selected_unit[0];
    // Freeze end-message identity across a hot swap during response DMA.
    reg [15:0] unit_reply;
    reg [31:0] reply_blocks;
    reg [1:0] reply_protected;
    // The subcode of an invalid command names the offending field.
    wire [15:0] check_status = length<12 ? 16'h0001 :
                         !scc && !characteristics && !release_unit && !gus && !dap && !disk_op ? 16'h0801 :
                         ((scc && length<28) || ((characteristics || disk_op) && length<32)) ? 16'h0001 :
                         ((scc || dap) && modifier!=0) || (gus && |modifier[15:1]) || (release_unit && |modifier[15:2]) ? 16'h0a01 :
                         set_unit && |(modifier & 16'hfffb) ? 16'h0a01 :
                         scc && version!=0 ? 16'h0c01 :
                         scc && |(flags & 16'hff0e) ? 16'h0e01 :
                         scc ? 0 : selected_unit!=0 && !known ? 3 : !present ? 16'h23 :
                         (online || release_unit || dap) ? 0 : !available ? 4 : (gus || set_unit) ? 0 :
                         write_op && protected_media ? 16'h2006 :
                         write_op && software_wp[drive] ? 16'h1006 :
                         // Force Error needs persistent per-sector metadata.
                         write_op && |(modifier & ~(erase ? 16'h8100 : 16'hc300)) ? 16'h0a01 :
                         !erase && buffer_address[0] ? 16'h29 : !erase && byte_count[0] ? 16'h49 :
                         // UNIBUS Port Description §5 (scan p.25). The top
                         // byte selects an adapter channel. DMA is uncached,
                         // so no purge is required for repeated access.
                         !erase && |buffer_address[23:18] ? 16'h69 :
                         rct ? (byte_count>512 || (write_op && byte_count!=512) ? 16'h0c01 : 0) :
                         lba>=blocks ? 16'h1c01 :
                         {9'b0,byte_count} > {blocks-lba,9'b0} ? 16'h0c01 : 0;
    wire [4:0] after_command = disk_op && check_status==0 && byte_count!=0 ?
                               (read_op ? (rct ? NEXT_WORD : SECTOR) : TRANSFER) : RSP_HI;
    wire [4:0] resume_poll = response_event ? CMD_HI : after_command;
    wire notify = desc_high[14] && irq_enable;
    wire invalid = status[4:0]==1;
    wire [5:0] end_length = invalid || release_unit || dap ? 12 : gus ? 48 : characteristics ? 44 : disk_op ? 32 : 28;
    wire identify = (characteristics || gus) && (status==0 || status==4);
    assign request = running && state!=IDLE && state!=FAILED && state!=SECTOR && state!=NEXT_WORD &&
                     state!=FLUSH && state!=VERIFY &&
                     (state!=TRANSFER || (!erase && (word_pending || (present && available && (!filling || stage_ready)))));
    assign writing = state==RELEASE || state==SEND || state==RETURN_RSP || (state==TRANSFER && read_op) || state==INDICATE;
    always @* begin
        case(state)
            CHECK_PREV: address=previous_high;
            INDICATE: address=ring_base-(response_event ? 18'd2 : 18'd4);
            TRANSFER: address=buffer_address[17:0]+transferred[17:0];
            CMD_HI,RELEASE: address=cmd_slot+2;
            CMD_LO: address=cmd_slot;
            RSP_HI,RETURN_RSP: address=rsp_slot+2;
            RSP_LO: address=rsp_slot;
            default: address=packet-18'd4+{12'b0,offset};
        endcase
        // Offset includes the four-byte envelope. Set F on return
        // and drop ownership only after the final packet word.
        payload=0;
        if(state==INDICATE) payload=1;
        else if(state==TRANSFER) payload=sector_word;
        else if(state==RELEASE || state==RETURN_RSP) payload={2'b01,desc_high[13:0]};
        else case(offset)
            0: payload={10'b0,end_length};
            2: payload=first ? 2 : 1;
            4: payload=reference[15:0];
            6: payload=reference[31:16];
            8: payload=unit_reply;
            12: payload=invalid ? 16'h80 : 16'h80|opcode;
            14: payload=status;
            16: if(disk_op) payload=reported[15:0];
            18: if(scc) payload=flags & 16'h00f0;
                else if(disk_op) payload=reported[31:16];
                else if(identify) payload={2'b0,reply_protected,12'b0};
            20: if(scc) payload=60;
            24: if(scc || identify) payload=identify ? unit_reply+16'd1 : 16'd1;
            30: if(scc) payload=16'h0102; // mass storage class, UDA50
                else if(identify) payload=16'h020d;
            // DU, RD54 media encoding (MSCP §4.17).
            32: if(identify) payload=16'h4036;
            34: if(identify) payload=16'h2564;
            36: if(gus) payload=unit_reply;
            // GUS returns the RD54 geometry instead of ONLINE's
            // capacity. Offsets include the four-byte port header.
            40: if(identify) payload=gus ? 16'd17 : reply_blocks[15:0];
            42: if(identify) payload=gus ? 16'd15 : reply_blocks[31:16];
            44: if(gus && identify) payload=1;
            48: if(gus && identify) payload=1; // blocks per RCT copy
            50: if(gus && identify) payload=16'h0100; // one copy, no RBNs
            default: payload=0;
        endcase
    end
    always @(posedge clk) begin
        // The UI750 can be waiting on DDR when a cartridge is changed.
        // Keep that word on the bus until it retires, discarding its result.
        word_pending<=running && state==TRANSFER && request && !done && !fault;
        if(!running || irq_ack) ring_irq<=0;
        software_wp<=running ? software_wp & media : 2'b0;
        online_units<=running ? online_units & media : 2'b0;
        if(!running) begin
            state<=IDLE;
            ci<=0;
            ri<=0;
            error<=0;
            first<=1;
            repoll<=0;
            host_timeout<=60;
        end else if((state==TRANSFER || state==VERIFY || state==FLUSH ||
                     state==NEXT_WORD || state==SECTOR) && (!available || !present)) begin
            status<=16'h23;
            if(!word_pending || done || fault) state<=RSP_HI;
        end else if(fault && request && state==TRANSFER) begin
            status<=16'h69;
            state<=RSP_HI;
        end else if(fault && request) begin
            state<=FAILED;
            error<=state==FETCH ? 1 : state==SEND ? 2 : writing ? 7 : 6;
        end else begin
            if(poll) repoll<=1;
            if(state==NEXT_WORD) state<=TRANSFER;
            // Drop FLUSH for a clock before asking the adapter to read back.
            if(state==VERIFY) state<=rct ? NEXT_WORD : SECTOR;
            if(state==SECTOR || state==FLUSH) begin
                if(!rct && failed) begin
                    status<=11;
                    state<=RSP_HI;
                end else if(rct || ready) begin
                    if(state==SECTOR) state<=TRANSFER;
                    else if(modifier[14]) begin
                        comparing<=1;
                        transferred<=committed;
                        state<=VERIFY;
                    end else begin
                        committed<=transferred;
                        if(transferred==byte_count) state<=RSP_HI;
                        else begin lba<=lba+1'b1; state<=NEXT_WORD; end
                    end
                end
            end
            if(state==IDLE && (poll || repoll)) begin
                state<=CMD_HI;
                repoll<=0;
            end
            if((done && request) || erase_word) case(state)
                CMD_HI: begin
                    desc_high<=data;
                    state<=data[15] ? CMD_LO : IDLE;
                end
                CMD_LO: begin
                    packet<={desc_high[1:0],data};
                    offset<=0;
                    transferred<=0;
                    committed<=0;
                    comparing<=0;
                    retried<=0;
                    unit_number<=0;
                    reference<=0;
                    opcode<=0;
                    version<=0;
                    modifier<=0;
                    flags<=0;
                    state<=FETCH;
                end
                FETCH: begin
                    offset<=offset+2;
                    case(offset)
                        0: length<=data;
                        4: reference[15:0]<=data;
                        6: reference[31:16]<=data;
                        8: unit_number<=data;
                        12: opcode<=data;
                        14: modifier<=data;
                        16: begin version<=data; byte_count[15:0]<=data; end
                        18: begin flags<=data; byte_count[31:16]<=data; end
                        20: begin
                            if(scc && check_status==0) host_timeout<=data;
                            buffer_address[15:0]<=data;
                        end
                        22: buffer_address[31:16]<=data;
                        32: lba[15:0]<=data;
                        34: lba[31:16]<=data;
                        default: ;
                    endcase
                    if(offset==2 && data[15:8]!=0) begin
                        error<=14;
                        state<=FAILED;
                    end else if(offset==34 || (offset>=2 && {10'd0,offset}-16'd2>=length))
                        state<=RELEASE;
                end
                RELEASE: begin
                    status<=check_status;
                    unit_reply<=selected_unit;
                    reply_blocks<=blocks;
                    reply_protected<={protected_media,check_status==0 ? next_wp : software_wp[drive]};
                    if(check_status==0 && (change_wp || release_unit))
                        software_wp[drive]<=!release_unit && flags[12];
                    if((online || release_unit) && check_status==0) online_units[drive]<=online;
                    ci<=(ci+7'd1)&((7'd1<<command_log)-7'd1);
                    response_event<=0;
                    previous_high<=cmd_slot-18'd2+(ci==0 ? (18'd4<<command_log) : 18'd0);
                    state<=!notify ? after_command : command_log==0 ? INDICATE : CHECK_PREV;
                end
                TRANSFER: begin
                    if(compare_failed) begin
                        // Re-fetch the source and retry this sector once
                        // unless Suppress Error Recovery was requested.
                        if(retried || modifier[8]) begin
                            status<=7;
                            state<=RSP_HI;
                        end else begin
                            comparing<=0;
                            retried<=1;
                            transferred<=committed;
                            state<=NEXT_WORD;
                        end
                    end else begin
                        transferred<=last_word ? byte_count : transferred+2;
                        if(filling && (last_word || index==255)) state<=FLUSH;
                        else if(last_word || index==255) begin
                            if(comparing) begin
                                committed<=transferred+2;
                                comparing<=0;
                                retried<=0;
                            end
                            if(last_word) state<=RSP_HI;
                            else begin
                                lba<=lba+1'b1;
                                state<=read_op ? SECTOR : NEXT_WORD;
                            end
                        end else state<=NEXT_WORD;
                    end
                end
                RSP_HI: if(data[15]) begin
                    desc_high<=data;
                    state<=RSP_LO;
                end
                RSP_LO: begin
                    packet<={desc_high[1:0],data};
                    offset<=0;
                    state<=SEND;
                end
                SEND: begin
                    if(offset==end_length+2) state<=RETURN_RSP;
                    offset<=offset+2;
                end
                RETURN_RSP: begin
                    ri<=(ri+7'd1)&((7'd1<<response_log)-7'd1);
                    first<=0;
                    response_event<=1;
                    previous_high<=rsp_slot-18'd2+(ri==0 ? (18'd4<<response_log) : 18'd0);
                    state<=!notify ? CMD_HI : response_log==0 ? INDICATE : CHECK_PREV;
                end
                CHECK_PREV: state<=data[15] ? INDICATE : resume_poll;
                INDICATE: begin
                    // Assert BR only after DMA has committed the flag.
                    // A concurrent acknowledgement consumes the old IRQ.
                    ring_irq<=1;
                    state<=resume_poll;
                end
                default: ;
            endcase
        end
    end
endmodule
