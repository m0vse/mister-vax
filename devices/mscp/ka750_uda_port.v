// UDA50 IP/SA initialization. AA-L621A-TK §§3.3,4.1,7,9.2,10.1
// and EK-UDA50-UG-002 §3.2. DMA addresses are UNIBUS byte addresses.
// Hold dma until done or fault. IP writes and bus INIT abort the transfer.
module ka750_uda_port #(parameter [7:0] VERSION=0) (
    input wire clk, reset, request, writing,
    input wire [31:0] address, write_data,
    input wire [3:0] lanes,
    output wire selected, ready,
    output wire [31:0] read_data,
    output wire dma, dma_write,
    output reg [17:0] dma_address,
    input wire dma_done, dma_fault,
    input wire [10:0] port_error,
    input wire irq_ack,
    output wire running, poll, init_irq,
    output wire [8:0] vector,
    output reg [17:0] ring_base,
    output wire [2:0] command_log, response_log
);
    localparam STEP1=0, STEP2=1, STEP3=2, PURGE=3, POLL_TEST=4,
               TEST_DMA=5, CLEAR=6, STEP4=7, RUN=8, WRAP=9, ERROR=10;
    reg [3:0] state;
    reg [15:0] config_word, echo, status;
    reg purge_interrupts;
    reg [9:0] words_left;
    reg [10:0] error_code;
    wire [15:0] sa = write_data[31:16];
    assign selected = address==32'h00fff468 && (lanes==3 || lanes==12);
    assign ready = request && selected && !reset;
    wire ip = ready && lanes==3;
    wire hard_init = ip && writing;
    wire sa_write = ready && writing && lanes==12;
    assign command_log = config_word[13:11];
    assign response_log = config_word[10:8];
    assign vector = {config_word[6:0],2'b0};
    assign running = state==RUN && !reset && !hard_init;
    assign poll = running && ip && !writing;
    assign dma = (state==TEST_DMA || state==CLEAR) && !reset && !hard_init;
    assign dma_write = state==CLEAR;
    // One interrupt per initialization step. The next SA write can
    // request another grant without dropping IE between the steps.
    reg acknowledged;
    always @(posedge clk)
        if(reset || hard_init || sa_write) acknowledged <= 0;
        else if(irq_ack && init_irq) acknowledged <= 1;
    assign init_irq = !acknowledged && config_word[7] && |vector && !reset && !hard_init &&
                      (state==STEP2 || state==STEP3 || state==STEP4);
    assign read_data = {status,16'b0};
    always @* begin
        case(state)
            STEP1: status=16'h0900; // settable vector, wrap and purge/poll tests
            STEP2: status={8'h10,config_word[15:8]};
            STEP3: status={8'h20,config_word[7:0]};
            STEP4: status={8'h40,VERSION};
            WRAP: status=echo;
            ERROR: status={5'b10000,error_code};
            default: status=0;
        endcase
    end
    // Two words per descriptor. The interrupt indicators precede the
    // response ring. The additional purge pair is optional (p.4-2).
    wire [17:0] start_address = ring_base - (purge_interrupts ? 18'd8 : 18'd4);
    wire [9:0] area_words = (10'd2<<command_log) + (10'd2<<response_log) +
                            (purge_interrupts ? 10'd4 : 10'd2);
    always @(posedge clk) begin
        if(reset || hard_init) begin
            state <= STEP1;
            config_word <= 0;
            ring_base <= 0;
            purge_interrupts <= 0;
            dma_address <= 0;
            words_left <= 0;
        end else case(state)
            STEP1: if(sa_write && sa[15]) begin
                config_word <= sa;
                echo <= sa;
                state <= sa[14] ? WRAP : STEP2;
            end
            STEP2: if(sa_write) begin
                ring_base[15:0] <= {sa[15:1],1'b0};
                purge_interrupts <= sa[0];
                state <= STEP3;
            end
            STEP3: if(sa_write) begin
                ring_base[17:16] <= sa[1:0];
                dma_address <= {sa[1:0],ring_base[15:0]};
                state <= sa[15] ? PURGE : TEST_DMA;
            end
            PURGE: if(sa_write && sa==0) state <= POLL_TEST;
            POLL_TEST: if(ip && !writing) state <= TEST_DMA;
            TEST_DMA,CLEAR: if(dma_fault) begin
                error_code <= state==CLEAR ? 11'd7 : 11'd6;
                state <= ERROR;
            end else if(dma_done) begin
                if(state==TEST_DMA) begin
                    dma_address <= start_address;
                    words_left <= area_words;
                    state <= CLEAR;
                end else if(words_left==1) state <= STEP4;
                else begin
                    dma_address <= dma_address+18'd2;
                    words_left <= words_left-1'b1;
                end
            end
            STEP4: if(sa_write && sa[0]) state <= RUN;
            RUN: if(port_error!=0) begin
                error_code <= port_error;
                state <= ERROR;
            end
            WRAP: if(sa_write) echo <= sa;
            default: ;
        endcase
    end
endmodule
