// EK-DEUNA-UG-001 sections 2.4, 4.3, 4.4 and 4.9.
// UNIBUS 774510 (octal). CPU addresses are longword aligned.
// Station address octets are in wire order, first octet in bits 7:0.
// Control port and internal loopback. Unsupported functions report PCEI.
module ka750_deuna #(parameter [47:0] STATION=48'h015007005602, parameter integer CLOCKS_PER_US=50) (
    // Ethernet octets from destination through FCS. Hold valid, data
    // and last until ready. Disconnect cancels a partial frame.
    input wire link_up, in_valid, in_last, out_ready,
    input wire [7:0] in_data,
    output wire net_enabled, in_ready, out_valid, out_last,
    output wire [7:0] out_data,
    input wire clk, reset, request, writing, irq_ack,
    input wire [31:0] address, write_data,
    input wire [3:0] lanes,
    output wire selected, ready, irq,
    output wire [31:0] read_data,
    output wire [47:0] port_sample,
    output wire dma, dma_write,
    output wire [17:0] dma_address,
    output wire [15:0] dma_payload,
    input wire dma_done, dma_fault,
    input wire [15:0] dma_read
);
    localparam IDLE=0, FETCH=1, LOAD=2, STORE=3, POINTER=4, FORMAT=5, LIST=6, COUNT=7;
    reg [2:0] state, offset;
    reg [17:0] udbb;
    reg counters, zero_counters;
    reg [6:0] words, count_index;
    // EK-DEUNA-UG-001 tables 4-26/27. A failed write must not
    // expose a partial parameter list. Read the active bank one
    // word ahead so synchronous RAM also works with zero DMA stalls.
    reg system_id, sid_bank, write_format;
    reg [6:0] sid_length;
    reg [15:0] sid_ram[0:255];
    reg [15:0] sid_word;
    reg [47:0] load_server;
    function [15:0] sid_default(input [6:0] idx);
        case(idx)
            11: sid_default=16'h0260;
            12: sid_default=28;
            13: sid_default=7;
            15: sid_default=1;
            16: sid_default=16'h0303;
            18: sid_default=2;
            19: sid_default=16'h0502;
            20: sid_default=16'h0700;
            21: sid_default=16'h0600;
            22: sid_default=STATION[15:0];
            23: sid_default=STATION[31:16];
            24: sid_default=STATION[47:32];
            25: sid_default=16'h0064;
            26: sid_default=16'h0101;
            default: sid_default=0;
        endcase
    endfunction
    wire [6:0] sid_next=state==COUNT ? count_index+{6'b0,dma_done} : 7'd0;
    always @(posedge clk) begin
        sid_word<=sid_ram[{sid_bank,sid_next}];
        if(state==COUNT && system_id && write_format && dma_done && !dma_fault)
            sid_ram[{~sid_bank,count_index}]<=dma_read;
    end
    wire [15:0] sid_value=count_index<sid_length ? sid_word : sid_default(count_index);
    wire [15:0] counter_value;
    wire count_last=count_index+1'b1==words;
    wire count_clear=state==COUNT && count_last && dma_done && !dma_fault && zero_counters;
    reg pending_cmd, multicast, bank, clear_status, suspended;
    // Table 4-17. Stage replacement lists separately so a bad address
    // or UNIBUS fault never exposes a partially updated filter.
    reg [47:0] groups[0:31];
    reg [3:0] group_count, list_count, entry;
    reg [1:0] part;
    reg [31:0] partial;
    wire [3:0] probe;
    wire [47:0] group=groups[{bank,state==LIST ? entry : probe}];
    wire [3:0] requested=dma_read[11:8];
    wire invalid_list=dma_read[15:8]>10 || (!write_format && requested==0);
    reg [7:0] port_status;
    wire [7:0] events;
    reg [95:0] rings, candidate;
    // Tables 4-18/19. Validate both ring descriptions before publishing
    // either one, including the reserved bits and illegal RX length of 1.
    wire invalid_format=candidate[0] || |candidate[23:18] || candidate[48] ||
                        |candidate[71:66] || dma_read==1;
    reg [17:0] pcbb, active;
    reg [47:0] mac, buffer;
    reg [15:0] mode;
    reg [3:0] command;
    reg enable, timeout, error, done, single_word;
    reg running, txi, rxi, rcbi, seri, queued, stopping;
    wire ring_busy, ring_request, ring_write, ring_tx, ring_rx, ring_empty, ring_fault;
    wire [17:0] ring_address;
    wire [15:0] ring_payload;
    wire [5:0] causes={seri,error,rxi,txi,done,rcbi};
    wire pending=|causes;
    reg [5:0] acknowledged;
    wire [15:0] pcsr0={seri,error,rxi,txi,done,rcbi,2'b0,pending,enable,2'b0,command};
    wire [15:0] pcsr1={8'b0,timeout,6'd1,running};
    assign selected=address[31:3]==29'h1fff29 &&
                    (lanes==1 || lanes==2 || lanes==3 || lanes==4 || lanes==8 || lanes==12);
    assign ready=selected && request && !reset;
    assign read_data=address[2] ? {14'b0,pcbb} : {pcsr1,pcsr0};
    assign irq=enable && |(causes & ~acknowledged);
    assign dma=state!=IDLE || ring_request;
    assign dma_write=ring_busy ? ring_write : state==STORE || (state==COUNT && !(system_id && write_format)) || ((state==FORMAT || state==LIST) && !write_format);
    assign dma_address=ring_busy ? ring_address : (state==LIST || state==COUNT) ? udbb : (state==FORMAT ? udbb : active)+{14'b0,offset,1'b0};
    assign dma_payload=ring_busy ? ring_payload :
        state==COUNT ? (system_id ? sid_value : counter_value) : state==LIST ? group[{part,4'd0}+:16] : state==FORMAT ? candidate[15:0] : buffer[15:0];
    wire port_write=ready && writing && !address[2];
    wire low=port_write && lanes[0];
    wire issue=low && !pending_cmd && enable==write_data[6] && state==IDLE;
    wire self_test=issue && write_data[3:0]==3;
    wire clear=reset || (low && write_data[5]) || self_test;
    // EK-UI750-TD-001 fig. 3-26: the device releases BR on BG.
    // EK-DEUNA-UG-001 sec. 4.3.1: PCSR0 high bits remain W1C.
    // Track grants separately so a later event can request service
    // even if software has not cleared an earlier cause.
    wire [5:0] cleared=port_write && lanes[1] ? write_data[15:10] : 6'b0;
    wire [5:0] ring_events={|events,1'b0,ring_rx,ring_tx,1'b0,ring_empty};
    always @(posedge clk) begin
        if(clear || !enable || (low && !write_data[6])) acknowledged<=0;
        else acknowledged<=(irq_ack ? causes : acknowledged & causes) & ~cleared & ~ring_events;
    end
    reg [7:0] last_function;
    always @(posedge clk) begin
        if(clear) last_function<=0;
        else if(state==FETCH && dma_done && !dma_fault) last_function<=dma_read[7:0];
    end
    assign port_sample={last_function,ring_busy,suspended,queued,pending_cmd,irq,state,pcsr1,pcsr0};
    wire start=issue && write_data[3:0]==4 && !running;
    wire stop=issue && write_data[3:0]==15;
    wire available=running && !pending_cmd && !suspended && !ring_fault && !stopping && !stop && state==IDLE &&
              !(issue && write_data[3:0]==2);
    assign net_enabled=running && !mode[2] && !suspended && !clear;
    wire poll=available && (queued || (issue && write_data[3:0]==8));
    ka750_deuna_rings #(.CLOCKS_PER_US(CLOCKS_PER_US)) engine(
        .link_up(link_up),.in_valid(in_valid),.in_last(in_last),.in_data(in_data),.in_ready(in_ready),
        .out_ready(out_ready),.out_valid(out_valid),.out_data(out_data),.out_last(out_last),
        .listen(available && !mode[2]),
        .count_clear(count_clear),.words(words[5:0]),.count_index(count_index[4:0]),.counter_value(counter_value),.clk(clk),.reset(clear),.start(start),.poll(poll),.stop(stop || stopping),
        .group_count(group_count),.probe(probe),.group(group),.events(events),
        .rings(rings),.mode(mode),.mac(mac),.busy(ring_busy),
        .txi(ring_tx),.rxi(ring_rx),.rcbi(ring_empty),.fault(ring_fault),
        .request(ring_request),.writing(ring_write),.address(ring_address),
        .payload(ring_payload),.dma_done(dma_done),.dma_fault(dma_fault),.dma_read(dma_read));
    always @(posedge clk) begin
        if(clear) begin
            pending_cmd<=0; group_count<=0; bank<=0; multicast<=0; port_status<=0; clear_status<=0; suspended<=0;
            running<=0; txi<=0; rxi<=0; rcbi<=0; seri<=0; queued<=0; stopping<=0;
            enable<=0; command<=0; pcbb<=0; active<=0;
            error<=0; timeout<=0; done<=1;
            // Table 4-28, AB-00-00-01-00-00 in wire order.
            load_server<=48'h0000010000ab;
            sid_length<=0; sid_bank<=0; system_id<=0;
            mac<=STATION; mode<=0; rings<=0; candidate<=0; udbb<=0; write_format<=0;
            state<=IDLE; offset<=0; single_word<=0; buffer<=0;
        end else begin
            if(ready && writing && address[2]) begin
                if(lanes[0]) pcbb[7:0]<=write_data[7:0];
                if(lanes[1]) pcbb[15:8]<=write_data[15:8];
                if(lanes[2]) pcbb[17:16]<=write_data[17:16];
            end
            // Table 4-9. The register retains bit 0, GETPCBB ignores it.
            if(port_write && lanes[1]) begin
                if(write_data[15]) seri<=0;
                if(write_data[13]) rxi<=0;
                if(write_data[12]) txi<=0;
                if(write_data[10]) rcbi<=0;
                if(write_data[14]) error<=0;
                if(write_data[11]) done<=0;
            end
            if(ring_tx) txi<=1;
            if(ring_rx) rxi<=1;
            if(ring_empty) rcbi<=1;
            if(|events) begin seri<=1; port_status<=port_status | events; end
            if(ring_fault) suspended<=1;
            if(stop) suspended<=0;
            if(poll && !ring_busy) queued<=0;
            if(stopping && !ring_busy) begin running<=0; stopping<=0; done<=1; end
            if(low) enable<=write_data[6];
            // Table 4-34 allows port functions while RUNNING. A
            // descriptor fetch owns DMA until the ring engine idles.
            if(pending_cmd && !ring_busy) begin
                pending_cmd<=0; offset<=0; state<=FETCH;
            end
            // Section 4.3.1 example 4-1. Changing INTE inhibits command issue.
            if(issue) begin
                command<=write_data[3:0];
                case(write_data[3:0])
                    0: ; // NO-OP does not set DNI
                    1: begin active<={pcbb[17:1],1'b0}; done<=1; end
                    2: if(ring_busy) pending_cmd<=1;
                       else begin offset<=0; state<=FETCH; end
                    4: begin running<=1; done<=1; end
                    // EK-DEUNA-UG-001 table 4-6, pp. 4-9/10.
                    // Only the upper reserved no-ops post DNI.
                    6,7: ;
                    9,10,11,12,13,14: done<=1;
                    8: begin
                        done<=1;
                        if(running && ring_busy && !stopping) queued<=1;
                    end
                    15: begin
                        queued<=0;
                        if(ring_busy) stopping<=1;
                        else begin running<=0; done<=1; end
                    end
                    default: begin error<=1; timeout<=0; end
                endcase
            end
            if(state!=IDLE && dma_fault) begin
                error<=1; timeout<=1; state<=IDLE; suspended<=running;
            end else if(state!=IDLE && dma_done) begin
                offset<=offset+1'b1;
                case(state)
                    FETCH: begin
                        // Table 4-12 lists function codes in octal.
                        clear_status<=dma_read==16'o17;
                        system_id<=dma_read==16'o22 || dma_read==16'o23;
                        counters<=dma_read==16'o12 || dma_read==16'o13;
                        zero_counters<=dma_read==16'o13;
                        multicast<=dma_read==6 || dma_read==7;
                        single_word<=dma_read==16'o14 || dma_read==16'o15;
                        case(dma_read)
                            0,3: begin state<=IDLE; done<=1; end
                            2,4: begin state<=STORE; buffer<=dma_read==2 ? STATION : mac; end
                            16'o24: begin state<=STORE; buffer<=load_server; end
                            5,16'o15,16'o25: state<=LOAD;
                            6,7,16'o12,16'o13,16'o22,16'o23: begin state<=POINTER; write_format<=dma_read[0]; end
                            16'o16,16'o17: begin
                                // Table 4-23. No operational ROM is installed.
                                buffer<={16'd32,4'd0,group_count,8'd10,port_status,8'd0};
                                state<=STORE;
                            end
                            16'o10,16'o11: if(running && dma_read[0]) begin
                                state<=IDLE; error<=1; timeout<=0;
                            end else begin state<=POINTER; write_format<=dma_read[0]; end
                            16'o14: begin state<=STORE; buffer<={32'b0,mode}; end
                            default: begin state<=IDLE; error<=1; timeout<=0; end
                        endcase
                    end
                    POINTER: begin
                        if(offset==1) udbb[15:0]<=dma_read;
                        else if((system_id || counters) && offset==3) begin
                            if(dma_read[0] || (system_id && (dma_read<=27 || dma_read>100))) begin error<=1; timeout<=0; state<=IDLE; end
                            else if(dma_read==0) begin done<=1; state<=IDLE; end
                            else begin
                                words<=!system_id && dma_read>32 ? 7'd32 : dma_read[6:0];
                                count_index<=0; state<=COUNT;
                            end
                        end else if(udbb[0] || |dma_read[7:2] || (multicast ? invalid_list : |dma_read[15:8])) begin
                            error<=1; timeout<=0; state<=IDLE;
                        end else if(counters || system_id) begin
                            udbb[17:16]<=dma_read[1:0];
                        end else if(multicast) begin
                            udbb[17:16]<=dma_read[1:0]; entry<=0; part<=0;
                            list_count<=write_format || requested<group_count ? requested : group_count;
                            if(requested==0 || (!write_format && group_count==0)) begin
                                if(write_format) group_count<=0;
                                state<=IDLE; done<=1;
                            end else state<=LIST;
                        end else begin
                            udbb[17:16]<=dma_read[1:0]; candidate<=rings;
                            state<=FORMAT; offset<=0;
                        end
                    end
                    COUNT: begin
                        udbb<=udbb+18'd2; count_index<=count_index+1'b1;
                        if(count_last) begin
                            if(system_id && write_format) begin
                                sid_bank<=~sid_bank; sid_length<=words;
                            end
                            done<=1; state<=IDLE;
                        end
                    end
                    LIST: begin
                        udbb<=udbb+18'd2;
                        if(write_format && part==0 && !dma_read[0]) begin
                            state<=IDLE; error<=1; timeout<=0;
                        end else if(part==2) begin
                            if(write_format) groups[{~bank,entry}]<={dma_read,partial};
                            part<=0; entry<=entry+1'b1;
                            if(entry+1'b1==list_count) begin
                                if(write_format) begin bank<=~bank; group_count<=list_count; end
                                state<=IDLE; done<=1;
                            end
                        end else begin
                            partial<={dma_read,partial[31:16]}; part<=part+1'b1;
                        end
                    end
                    FORMAT: begin
                        if(write_format) candidate[{offset,4'b0}+:16]<=dma_read;
                        else candidate<=candidate>>16;
                        if(offset==5) begin
                            state<=IDLE;
                            if(write_format && invalid_format) begin error<=1; timeout<=0; end
                            else begin
                                if(write_format) rings<={dma_read,candidate[79:0]};
                                done<=1;
                            end
                        end
                    end
                    STORE: begin
                        buffer<=buffer>>16;
                        if(single_word || offset==3) begin
                            if(clear_status) port_status<=0;
                            state<=IDLE; done<=1;
                        end
                    end
                    LOAD: begin
                        buffer<={dma_read,buffer[47:16]};
                        if(single_word || offset==3) begin
                            state<=IDLE;
                            // Tables 4-16 and 4-22, group bit and reserved mode bits.
                            if(single_word ? |(dma_read & 16'h05f2) : last_function==5 && buffer[16]) begin
                                error<=1; timeout<=0;
                            end else begin
                                if(single_word) mode<=dma_read;
                                else if(last_function==8'o25) load_server<={dma_read,buffer[47:16]};
                                else mac<={dma_read,buffer[47:16]};
                                done<=1;
                            end
                        end
                    end
                    default: state<=IDLE;
                endcase
            end
        end
    end
endmodule
