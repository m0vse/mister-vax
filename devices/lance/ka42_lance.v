// AM7990 register interface, initialization and internal diagnostic loopback.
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
    input wire [15:0] dma_rdata
);
    localparam [3:0] IDLE=0, INIT=1, TX=2, RX=3, FETCH=4, STORE=5,
                     FCS_LO=6, FCS_HI=7, RX_COUNT=8, RX_DONE=9, TX_DONE=10;
    reg [3:0] state, word_index;
    reg [1:0] rap;
    reg [15:0] csr1, csr2, csr3;
    reg ie, stopped, started, initializing;
    reg [6:0] status;
    reg [1:0] disabled;
    reg internal_loop;
    reg [23:0] rx_ring, tx_ring, src, dst;
    reg [6:0] rx_index, tx_index, rx_mask, tx_mask;
    reg [11:0] length, offset;
    reg [15:0] payload;
    reg [31:0] crc;
    wire [23:0] tx_desc = tx_ring + {14'b0,tx_index,3'b0};
    wire [23:0] rx_desc = rx_ring + {14'b0,rx_index,3'b0};
    wire [23:0] dest = dst + {12'b0,offset};
    wire last_byte = offset + 12'd1 == length;
    assign dma_byte = (state == FETCH || state == STORE) && last_byte;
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
    assign dma_valid = !reset && state != IDLE;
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
    always @* begin
        dma_write = 0;
        dma_wdata = 0;
        dma_addr = 0;
        case (state)
            INIT: dma_addr = {csr2[7:0],csr1[15:1],1'b0} + {19'b0,word_index,1'b0};
            TX: dma_addr = tx_desc + {19'b0,word_index,1'b0};
            RX: dma_addr = rx_desc + {19'b0,word_index,1'b0};
            FETCH: dma_addr = src + {12'b0,offset};
            STORE: begin dma_addr=dest; dma_write=1; dma_wdata=payload; end
            FCS_LO: begin dma_addr=dest; dma_write=1; dma_wdata=~crc[15:0]; end
            FCS_HI: begin dma_addr=dest+2; dma_write=1; dma_wdata=~crc[31:16]; end
            RX_COUNT: begin dma_addr=rx_desc+6; dma_write=1; dma_wdata={4'b0,length}+16'd4; end
            RX_DONE: begin dma_addr=rx_desc+2; dma_write=1; dma_wdata={8'h03,dst[23:16]}; end
            TX_DONE: begin dma_addr=tx_desc+2; dma_write=1; dma_wdata={8'h03,src[23:16]}; end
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
            internal_loop <= 0;
            word_index <= 0;
            rx_index <= 0;
            tx_index <= 0;
        end else begin
            if (csr_write) begin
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
                if (started && !disabled[1] && internal_loop) begin
                    state <= TX;
                    word_index <= 0;
                end
            end else if (dma_ready) begin
                case (state)
                    INIT: begin
                        word_index <= word_index + 1'b1;
                        case (word_index)
                            0: begin
                                disabled <= dma_rdata[1:0];
                                internal_loop <= dma_rdata[6] && dma_rdata[2];
                            end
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
                                    state <= IDLE;
                                end else if (state == TX) begin
                                    src[23:16] <= dma_rdata[7:0];
                                    if (dma_rdata[9:8] != 3) begin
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
                                    state <= RX;
                                end else if (length == 0 ||
                                             {1'b0,length}+13'd4 > {1'b0,(-dma_rdata[11:0])}) begin
                                    status[3] <= 1;
                                    started <= 0;
                                    state <= IDLE;
                                end else begin
                                    state <= FETCH;
                                    offset <= 0;
                                    crc <= 32'hffffffff;
                                end
                            end
                            default: ;
                        endcase
                    end
                    FETCH: begin
                        payload <= dma_rdata;
                        crc <= next_crc;
                        state <= STORE;
                    end
                    STORE: begin
                        offset <= last_byte ? length : offset + 12'd2;
                        state <= last_byte || offset+12'd2 == length ? FCS_LO : FETCH;
                    end
                    FCS_LO: state <= FCS_HI;
                    FCS_HI: state <= RX_COUNT;
                    RX_COUNT: state <= RX_DONE;
                    RX_DONE: begin
                        rx_index <= (rx_index+1'b1) & rx_mask;
                        status[2] <= 1;
                        state <= TX_DONE;
                    end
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
