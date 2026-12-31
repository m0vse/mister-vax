// AM7990 register interface, single-buffer DMA, diagnostic loopback and Ethernet.
// DMA addresses are byte addresses. Hold each word until the arbiter accepts it.
module ka42_lance (
    input wire clk, reset, valid, write,
    input wire [31:0] address,
    input wire [15:0] wdata,
    input wire [1:0] size,
    output wire ready,
    output wire [15:0] rdata,
    output wire irq, dma_valid,
    output reg dma_write,
    output wire dma_byte,
    output reg [23:0] dma_addr,
    output reg [15:0] dma_wdata,
    input wire dma_ready,
    input wire [15:0] dma_rdata,
    // Byte streams include the four Ethernet FCS bytes, low byte first.
    input wire link_up, in_valid, in_last, out_ready,
    input wire [7:0] in_data,
    output wire in_ready, out_valid, out_last,
    output wire [7:0] out_data
);
    localparam [4:0] IDLE=0, INIT=1, TX=2, RX=3, FETCH=4, STORE=5,
                     FCS_LO=6, FCS_HI=7, RX_COUNT=8, RX_DONE=9, TX_DONE=10,
                     SEND=11, SEND_CRC=12, RECEIVE=13, COPY=14, FILTER=15, TX_ERROR=16;
    reg [7:0] frame[0:2047];
    reg [7:0] frame_byte;
    reg [47:0] station, destination;
    reg [63:0] multicast;
    reg promiscuous, group_match;
    reg [1:0] fcs_index;
    reg [9:0] poll;
    reg demand;
    reg [4:0] state;
    reg [3:0] word_index;
    reg tx_buffer_error;
    reg [1:0] rap;
    reg [15:0] csr1, csr2, csr3;
    reg ie, stopped, started, initializing;
    reg [6:0] status;
    reg [1:0] disabled;
    // Both internal loopback and the modeled transceiver return frames locally.
    reg loopback, supplied_fcs, checking_address;
    reg [23:0] rx_ring, tx_ring, src, dst;
    reg [6:0] rx_index, tx_index, rx_mask, tx_mask;
    reg [11:0] length, offset;
    reg [15:0] payload;
    reg [31:0] crc;
    wire check_fcs = loopback && supplied_fcs;
    wire [12:0] receive_length = {1'b0,length} + (check_fcs ? 13'd0 : 13'd4);
    wire bad_fcs = check_fcs && crc != 32'hdebb20e3;
    wire [23:0] tx_desc = tx_ring + {14'b0,tx_index,3'b0};
    wire [23:0] rx_desc = rx_ring + {14'b0,rx_index,3'b0};
    wire [23:0] dest = dst + {12'b0,offset};
    wire last_byte = offset + 12'd1 == length;
    assign dma_byte = state == COPY || (state == FETCH || state == STORE) && last_byte;
    wire pointer = address == 32'h200e0004;
    wire csr_write = valid && ready && write && !pointer && rap == 0;
    wire stop = csr_write && wdata[2];
    wire interrupt = |(status & 7'h5f);
    wire [15:0] csr0 = {|status[6:3],status,interrupt,ie,started && !disabled[0],
                        started && !disabled[1],1'b0,stopped,started,initializing};
    assign irq = ie && interrupt;
    assign ready = (size == 1 || size == 2) && (pointer || address == 32'h200e0000);
    assign rdata = pointer ? {14'b0,rap} :
                   rap == 1 ? csr1 : rap == 2 ? csr2 : rap == 3 ? csr3 : csr0;
    assign dma_valid = !reset && ((state >= INIT && state <= TX_DONE) || state == COPY || state == TX_ERROR);
    // A live LAN can send frames while the guest has RX stopped. Consume
    // them so a pending packet cannot block the mailbox heartbeat. Keep
    // discarding through the last byte if RX starts halfway through.
    reg dropping;
    wire discard_rx = !started || disabled[0] || loopback || dropping;
    assign in_ready = link_up && (state == RECEIVE || discard_rx);
    always @(posedge clk) begin
        if (reset || !link_up) dropping <= 0;
        else if (in_valid && in_ready) dropping <= !in_last && (discard_rx || stop);
        else if (stop && state == RECEIVE && offset != 0) dropping <= 1;
    end
    assign out_valid = (state == SEND || state == SEND_CRC) && link_up;
    assign out_last = state == SEND_CRC && fcs_index==3;
    assign out_data = state == SEND_CRC ? ~crc[7:0] :
                      offset>=length ? 0 : offset[0] ? payload[15:8] : payload[7:0];
    function [31:0] fcs_word(input [31:0] initial_crc, input [15:0] data, input single_byte);
        integer i;
        reg [31:0] c;
        begin
            c = initial_crc;
            for (i=0;i<16;i=i+1)
                if (!single_byte || i < 8) c = (c >> 1) ^ ((c[0] ^ data[i]) ? 32'hedb88320 : 0);
            fcs_word = c;
        end
    endfunction
    wire [31:0] next_crc = fcs_word(crc,dma_rdata,last_byte);
    wire [31:0] rx_crc=fcs_word(crc,{8'd0,in_data},1'b1);
    wire [31:0] tx_crc=fcs_word(crc,{8'd0,out_data},1'b1);
    // Prefetch the next byte only after a successful DMA write.
    wire [10:0] read_index=state==COPY ? offset[10:0]+{10'd0,dma_ready} : 0;
    always @(posedge clk) begin
        if (in_valid && in_ready && state == RECEIVE) frame[offset[10:0]] <= in_data;
        frame_byte <= frame[read_index];
    end
    always @* begin
        dma_write = 0;
        dma_wdata = 0;
        dma_addr = 0;
        case (state)
            INIT: dma_addr = {csr2[7:0],csr1[15:1],1'b0} + {19'b0,word_index,1'b0};
            TX: dma_addr = tx_desc + {19'b0,word_index,1'b0};
            RX: dma_addr = rx_desc + {19'b0,word_index,1'b0};
            FETCH: dma_addr = src + {12'b0,offset};
            COPY: begin dma_addr=dest; dma_write=1; dma_wdata={8'd0,frame_byte}; end
            STORE: begin dma_addr=dest; dma_write=1; dma_wdata=payload; end
            FCS_LO: begin dma_addr=dest; dma_write=1; dma_wdata=~crc[15:0]; end
            FCS_HI: begin dma_addr=dest+2; dma_write=1; dma_wdata=~crc[31:16]; end
            RX_COUNT: begin dma_addr=rx_desc+6; dma_write=1; dma_wdata={3'b0,receive_length}; end
            RX_DONE: begin dma_addr=rx_desc+2; dma_write=1; dma_wdata={bad_fcs ? 8'h6b : 8'h03,dst[23:16]}; end
            TX_ERROR: begin dma_addr=tx_desc+6; dma_write=1; dma_wdata=16'hc000; end
            TX_DONE: begin
                dma_addr=tx_desc+2;
                dma_write=1;
                dma_wdata={tx_buffer_error ? 8'h42 : 8'h03,src[23:16]};
            end
            default: ;
        endcase
    end
    always @(posedge clk) begin
        if (reset) begin
            rap <= 0;
            csr1 <= 0;
            csr2 <= 0;
            csr3 <= 0;
        end else if (valid && ready && write) begin
            if (pointer) rap <= wdata[1:0];
            else if (stopped) case (rap)
                1: csr1 <= wdata;
                2: csr2 <= wdata;
                3: csr3 <= wdata;
                default: ;
            endcase
        end
        if (reset || stop) begin
            ie <= !reset && wdata[6];
            stopped <= 1;
            started <= 0;
            initializing <= 0;
            state <= IDLE;
            status <= 0;
            disabled <= 0;
            loopback <= 0;
            supplied_fcs <= 0;
            checking_address <= 0;
            word_index <= 0;
            demand <= 0;
            poll <= 0;
            rx_index <= 0;
            tx_index <= 0;
        end else begin
            if (poll!=0) poll<=poll-1'b1;
            if (csr_write) begin
                if (wdata[3]) demand<=1;
                ie <= wdata[6];
                status <= status & ~wdata[14:8];
                if (wdata[1]) begin
                    started <= 1;
                    stopped <= 0;
                end
            end
            if (csr_write && wdata[0] && stopped) begin
                stopped <= 0;
                initializing <= 1;
                state <= INIT;
                word_index <= 0;
            end else if (state == IDLE) begin
                if (!discard_rx && link_up && in_valid) begin
                    state<=RECEIVE;
                    offset<=0;
                    crc<=32'hffffffff;
                end else if (started && !disabled[1] && (loopback || demand || poll==0)) begin
                    state <= TX;
                    word_index <= 0;
                    demand<=0;
                    poll<=1023;
                end
            end else if (state==RECEIVE) begin
                if (!link_up) state<=IDLE;
                else if (in_valid) begin
                    if (offset<6) destination<={in_data,destination[47:8]};
                    if (offset==5) group_match<=multicast[rx_crc[31:26]];
                    crc<=rx_crc;
                    offset<=offset+1'b1;
                    if (in_last) state<=FILTER;
                    else if (offset>=1517) state<=IDLE;
                end
            end else if (state==FILTER) begin
                state<=loopback ? TX_DONE : IDLE;
                if ((loopback || (offset>=64 && crc==32'hdebb20e3)) &&
                    (promiscuous || destination==station || &destination || (destination[0] && group_match))) begin
                    if (!loopback) length<=offset-4;
                    word_index<=0;
                    state<=RX;
                end
            end else if (state==SEND || state==SEND_CRC) begin
                if (!link_up) state<=IDLE;
                else if (out_ready) begin
                    if (state==SEND_CRC) begin
                        crc<=crc>>8;
                        fcs_index<=fcs_index+1'b1;
                        if (out_last) state<=TX_DONE;
                    end else begin
                        crc<=tx_crc;
                        offset<=offset+1'b1;
                        if (offset+1'b1>=length && offset>=59) begin
                            state<=SEND_CRC;
                            fcs_index<=0;
                        end else if (offset[0] && offset+1'b1<length) state<=FETCH;
                    end
                end
            end else if (dma_ready) begin
                case (state)
                    INIT: begin
                        word_index <= word_index + 1'b1;
                        case (word_index)
                            0: begin
                                promiscuous <= dma_rdata[15];
                                disabled <= dma_rdata[1:0];
                                supplied_fcs <= dma_rdata[3];
                                loopback <= dma_rdata[2];
                            end
                            1,2,3: station<={dma_rdata,station[47:16]};
                            4,5,6,7: multicast<={dma_rdata,multicast[63:16]};
                            8: rx_ring[15:0] <= dma_rdata & 16'hfff8;
                            9: begin
                                rx_ring[23:16] <= dma_rdata[7:0];
                                rx_mask <= (7'd1 << dma_rdata[15:13])-1'b1;
                            end
                            10: tx_ring[15:0] <= dma_rdata & 16'hfff8;
                            11: begin
                                tx_ring[23:16] <= dma_rdata[7:0];
                                tx_mask <= (7'd1 << dma_rdata[15:13])-1'b1;
                                status[0] <= 1;
                                state <= IDLE;
                            end
                            default: ;
                        endcase
                    end
                    TX,RX: begin
                        word_index <= word_index + 1'b1;
                        case (word_index)
                            0: if (state == TX) src[15:0] <= dma_rdata;
                               else dst[15:0] <= dma_rdata;
                            1: begin
                                if (!dma_rdata[15]) begin
                                    if (state == RX) status[4] <= 1;
                                    state <= state == RX && loopback ? TX_DONE : IDLE;
                                end else if (state == TX) begin
                                    src[23:16] <= dma_rdata[7:0];
                                    tx_buffer_error <= dma_rdata[9:8]==2;
                                    if (dma_rdata[9:8]==2) begin
                                        // Single-buffer engine cannot continue an unterminated packet.
                                        // Publish BUFF/UFLO before returning ownership and stop TX.
                                        disabled[1] <= 1;
                                        state <= TX_ERROR;
                                    end else if (dma_rdata[9:8] != 3) begin
                                        status[3] <= 1;
                                        started <= 0;
                                        state <= IDLE;
                                    end
                                end else dst[23:16] <= dma_rdata[7:0];
                            end
                            2: begin
                                word_index <= 0;
                                if (state == TX) begin
                                    length <= -dma_rdata[11:0];
                                    offset<=0;
                                    crc<=32'hffffffff;
                                    checking_address <= loopback;
                                    if (loopback && (-dma_rdata[11:0]) < 12'd6)
                                        state <= TX_DONE;
                                    else state <= loopback || link_up ? FETCH : IDLE;
                                end else if (length == 0 ||
                                             receive_length > {1'b0,(-dma_rdata[11:0])}) begin
                                    status[3] <= 1;
                                    started <= 0;
                                    state <= IDLE;
                                end else begin
                                    state <= loopback ? FETCH : COPY;
                                    offset <= 0;
                                    crc <= 32'hffffffff;
                                end
                            end
                            default: ;
                        endcase
                    end
                    FETCH: begin
                        payload <= dma_rdata;
                        if (loopback) crc <= next_crc;
                        // Inspect the destination before taking an RX descriptor.
                        // Restart the CRC when copying the complete packet.
                        if (checking_address) begin
                            destination <= {dma_rdata,destination[47:16]};
                            offset <= offset+2;
                            if (offset==4) begin
                                group_match <= multicast[next_crc[31:26]];
                                checking_address <= 0;
                                state <= FILTER;
                            end
                        end else state <= loopback ? STORE : SEND;
                    end
                    COPY: begin
                        offset<=offset+1'b1;
                        if (offset==length+3) state<=RX_COUNT;
                    end
                    STORE: begin
                        offset <= last_byte ? length : offset + 12'd2;
                        state <= last_byte || offset+12'd2 == length ? (check_fcs ? RX_COUNT : FCS_LO) : FETCH;
                    end
                    FCS_LO: state <= FCS_HI;
                    FCS_HI: state <= RX_COUNT;
                    RX_COUNT: state <= RX_DONE;
                    RX_DONE: begin
                        rx_index <= (rx_index+1'b1) & rx_mask;
                        status[2] <= 1;
                        state <= loopback ? TX_DONE : IDLE;
                    end
                    TX_ERROR: state <= TX_DONE;
                    TX_DONE: begin
                        tx_index <= (tx_index+1'b1) & tx_mask;
                        status[1] <= 1;
                        state <= IDLE;
                    end
                    default: state <= IDLE;
                endcase
            end
        end
    end
endmodule
