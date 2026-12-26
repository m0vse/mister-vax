// EK-DEUNA-UG-001 tables 4-29/30/33, section 4.9.4.
// Internal loopback. No cable attached in normal mode.
module ka750_deuna_rings #(parameter integer CLOCKS_PER_US=50)(
    input wire count_clear,
    input wire [4:0] count_index,
    input wire [5:0] words,
    output wire [15:0] counter_value,
    input wire clk, reset, start, poll, stop,
    input wire [3:0] group_count,
    output reg [3:0] probe,
    input wire [47:0] group,
    output reg [7:0] events,
    input wire [95:0] rings,
    input wire [15:0] mode,
    input wire [47:0] mac,
    output wire busy,
    output reg txi, rxi, rcbi, fault,
    output reg request, writing,
    output reg [17:0] address,
    output reg [15:0] payload,
    input wire dma_done, dma_fault,
    input wire [15:0] dma_read
);
    localparam IDLE=0, FLAGS=1, LENGTH=2, BASE=3, COPY=4, PAD=5, FCS=6,
               READ_LO=7, READ_HI=8, MERGE=9, DEPOSIT=10, STATUS=11, RELEASE=12, LOOK=13, PASS=14, FILTER=15;
    reg [3:0] state;
    reg chained;
    reg [11:0] limit;
    reg rx, matched, failed, unavailable;
    reg [17:0] tx_desc, rx_desc, ptr;
    reg [15:0] tx_index, rx_index, flags, capacity, status, word_out;
    reg [11:0] pos, size;
    reg [31:0] crc;
    reg [47:0] dest;
    reg [7:0] fetched;
    reg [7:0] frame[0:1517];
    wire [17:0] desc=rx ? rx_desc : tx_desc;
    wire tx_wrap=tx_index+16'd1==rings[47:32];
    wire rx_wrap=rx_index+16'd1==rings[95:80];
    wire [17:0] next_tx=tx_wrap ? rings[17:0] : tx_desc+{9'd0,rings[31:24],1'b0};
    wire [17:0] next_rx=rx_wrap ? rings[65:48] : rx_desc+{9'd0,rings[79:72],1'b0};
    wire [17:0] following=rx ? next_rx : next_tx;
    wire [16:0] extent={1'b0,capacity}+{5'd0,pos};
    wire [7:0] octet=ptr[0] ? dma_read[15:8] : dma_read[7:0];
    wire [7:0] data_byte=state==PAD ? 8'd0 :
        pos>=6 && pos<12 ? mac[(pos-12'd6)*8+:8] : octet;
    wire match_addr=dest==mac || &dest || (mode[14] && dest[0]);
    wire last_byte=pos+1'b1==limit;
    // The reflected Ethernet CRC residue includes the supplied FCS.
    wire bad_crc=mode[3] && crc!=32'hdebb20e3;
    wire sent=state==RELEASE && !rx && dma_done && !dma_fault;
    wire accepted=sent && !failed && (matched || mode[15]);
    wire lost=rx && dma_done && !dma_fault && ((state==FLAGS && !dma_read[15]) ||
              (state==RELEASE && failed && status[15]));
    ka750_deuna_counters #(.CLOCKS_PER_US(CLOCKS_PER_US)) statistics(
        .clk(clk),.clear(reset || count_clear),.index(count_index),.words(words),.value(counter_value),
        .tx_ok(sent && !failed),.rx_ok(accepted && !bad_crc),.bad_crc(accepted && bad_crc),
        .bytes(size-12'd18),.multicast(dest[0]),.lost(lost),.carrier(sent && status[11]),
        .collision_test(sent && !failed && mode[11]));
    assign busy=state!=IDLE;
    function [31:0] update_crc(input [31:0] prev, input [7:0] data);
        integer i;
        begin
            update_crc=prev^{24'd0,data};
            for(i=0;i<8;i=i+1)
                update_crc=(update_crc>>1)^(update_crc[0] ? 32'hedb88320 : 32'd0);
        end
    endfunction
    always @* begin
        request=1; writing=0; address=desc; payload=0;
        case(state)
            FLAGS: address=desc+4;
            LENGTH: address=desc;
            BASE: address=desc+2;
            COPY, MERGE: address={ptr[17:1],1'b0};
            DEPOSIT: begin address=ptr; writing=1; payload=pos[0] ? {fetched,word_out[7:0]} : word_out; end
            STATUS: begin address=desc+6; writing=1; payload=status; end
            LOOK: address=following+4;
            PASS,RELEASE: begin
                address=desc+4; writing=1;
                payload={1'b0,failed || (rx && bad_crc && state==RELEASE),!rx && matched,
                         1'b0,rx && bad_crc && state==RELEASE,1'b0,rx ? {!chained,state==RELEASE} : flags[9:8],6'd0,flags[1:0]};
            end
            default: request=0;
        endcase
    end
    // One synchronous read port. Preserve the adjacent byte for odd lengths.
    always @(posedge clk) begin
        if(state==READ_LO || state==READ_HI) fetched<=frame[pos[10:0]];
        if(!reset && (state==PAD || state==FCS ||
           (state==COPY && dma_done && !dma_fault)))
            frame[pos[10:0]]<=state==FCS ? ~crc[7:0] : data_byte;
    end
    always @(posedge clk) begin
        events<=0; txi<=0; rxi<=0; rcbi<=0; fault<=0;
        if(reset || start) begin
            state<=IDLE; tx_desc<=rings[17:0]; rx_desc<=rings[65:48];
            tx_index<=0; rx_index<=0; chained<=0; unavailable<=0; rx<=0;
        end else if(request && dma_fault) begin
            if(state==COPY || state==MERGE || state==DEPOSIT) begin
                failed<=1; status<=16'h4000; state<=STATUS;
            end else begin
                fault<=1; events<=failed && (state==STATUS || state==RELEASE) ? 8'hc8 : 8'h88;
                state<=IDLE;
            end
        end else if(!request || dma_done) begin
            case(state)
                IDLE: if(poll) begin chained<=0; state<=FLAGS; rx<=0; unavailable<=0; end
                FLAGS: begin
                    if(!dma_read[15]) begin
                        if(rx) begin
                            rcbi<=!unavailable; unavailable<=1; rx<=0;
                        end else begin txi<=1; state<=IDLE; end
                    end else begin
                        flags<=dma_read; failed<=0; status<=0; if(!chained) pos<=0;
                        state<=LENGTH;
                    end
                end
                LENGTH: begin capacity<=dma_read; state<=BASE; end
                BASE: begin
                    ptr<={flags[1:0],dma_read};
                    if(|flags[7:2] || (rx ? (capacity[0] || dma_read[0] || capacity==0) :
                       (flags[9]==chained || capacity==0 || extent>(mode[3] ? 1518 : 1514) ||
                        (flags[8] && extent<(mode[3] ? 64 : mode[12] ? 14 : 60))))) begin
                        events<=rx ? 8'h82 : 8'h81;
                        status<=16'h8000; failed<=1; matched<=0; state<=STATUS;
                    end else if(rx) begin
                        limit<=extent<{5'd0,size} ? extent[11:0] : size;
                        status<={2'b0,mode[13],1'b0,size};
                        state<=READ_LO;
                    end else begin
                        size<=extent[11:0]; limit<=extent[11:0];
                        if(!chained) crc<=32'hffffffff;
                        state<=COPY; matched<=0;
                    end
                end
                COPY,PAD: begin
                    if(pos<6) dest<={data_byte,dest[47:8]};
                    crc<=update_crc(crc,data_byte);
                    pos<=pos+1'b1; ptr<=ptr+1'b1;
                    if(last_byte) begin
                        if(!flags[8]) state<=LOOK;
                        else if(size<60) begin size<=60; limit<=60; state<=PAD; end
                        else begin
                            matched<=match_addr; probe<=0;
                            if(mode[11] && mode[2]) events<=8'h10;
                            if(!mode[2]) begin failed<=1; status<=16'h0800; state<=STATUS; end
                            else if(mode[3]) state<=FILTER;
                            else begin size<=size+4; limit<=size+4; state<=FCS; end
                        end
                    end
                end
                FCS: begin
                    crc<=crc>>8; pos<=pos+1'b1;
                    if(last_byte) state<=FILTER;
                end
                FILTER: begin
                    if(matched || !dest[0] || probe>=group_count) state<=STATUS;
                    else if(group==dest) begin matched<=1; state<=STATUS; end
                    else probe<=probe+1'b1;
                end
                READ_LO: begin
                    if(last_byte) state<=MERGE;
                    else begin pos<=pos+1'b1; state<=READ_HI; end
                end
                READ_HI: begin word_out[7:0]<=fetched; state<=DEPOSIT; end
                MERGE: begin word_out<={dma_read[15:8],fetched}; state<=DEPOSIT; end
                DEPOSIT: begin
                    if(last_byte) begin
                        if(limit==size) state<=STATUS;
                        else if(mode[13]) begin failed<=1; status<={4'ha,limit}; state<=STATUS; end
                        else begin pos<=pos+1'b1; state<=LOOK; end
                    end else begin pos<=pos+1'b1; ptr<=ptr+2; state<=READ_LO; end
                end
                STATUS: state<=RELEASE;
                // Acquire the next entry before returning ownership of this
                // one, so a short chain still has somewhere to report BUFL.
                LOOK: begin
                    if(following==desc || !dma_read[15] || (!rx && dma_read[9])) begin
                        failed<=1; status<={4'h8,rx ? limit : 12'd0}; state<=STATUS;
                    end else state<=PASS;
                end
                PASS,RELEASE: begin
                    chained<=state==PASS;
                    state<=stop && state==RELEASE ? IDLE : FLAGS;
                    if(rx) begin
                        if(state==RELEASE) begin rxi<=1; rx<=0; end
                        rx_index<=rx_wrap ? 0 : rx_index+1'b1;
                        rx_desc<=next_rx;
                    end else begin
                        rx<=state==RELEASE && !failed && (matched || mode[15]);
                        tx_index<=tx_wrap ? 0 : tx_index+1'b1;
                        tx_desc<=next_tx;
                    end
                end
                default: state<=IDLE;
            endcase
        end
    end
endmodule
