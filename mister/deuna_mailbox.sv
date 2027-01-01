`ifdef KA42_GPX
`define KA42_GRAPHICS_SAMPLE
`elsif KA42_SPX_DDR
`define KA42_GRAPHICS_SAMPLE
`endif
// DDR3 last 8 KiB of the core's 16 MiB window, beyond 14 MiB guest RAM.
// 64-bit slots 0/1 = TX/RX length (zero means free), 2 = Linux heartbeat,
// 3 = FPGA signature. Payloads start at slots 8/512, including Ethernet FCS.
// The producer writes length last. Only the consumer clears it.
module deuna_mailbox #(parameter integer GAP=2048, TIMEOUT=40000000,
    parameter [63:0] SIGNATURE=64'h4b413735304e0101)(
    input wire clk, reset, enabled,
    input wire micro_commit, dispatching,
    input wire [63:0] cpu_sample,io_sample,
`ifdef KA42_GRAPHICS_SAMPLE
    output wire [2:0] g_page,
    input wire [47:0] g_sample,
`endif
    output wire link_up,
    input wire out_valid, out_last, in_ready,
    input wire [7:0] out_data,
    output wire out_ready, in_valid, in_last,
    output wire [7:0] in_data,
    output reg net_req,net_wr,
    output reg [9:0] net_index,
    output reg [63:0] net_data,
    input wire net_done,
    input wire [63:0] read_data
);
    localparam CLEAR_TX=0,CLEAR_RX=1,SIGN=2,WAITING=3,HEART=4,CHECK_TX=5,
               COLLECT=6,STORE=7,PUBLISH=8,CHECK_RX=9,FETCH=10,FORWARD=11,ACK=12,ALIVE=13,SAMPLE=14,IO_SAMPLE=15;
`ifdef KA42_GRAPHICS_SAMPLE
    localparam GPX_SAMPLE=16;
    reg [4:0] state;
    reg [63:0] graphics_snapshot;
`else
    reg [3:0] state;
`endif
    reg [31:0] lease,heartbeat,sequence_no;
`ifdef KA42_GRAPHICS_SAMPLE
    assign g_page=sequence_no[2:0];
`endif
    reg [15:0] delay_count;
    reg [10:0] cursor,length;
    reg [63:0] buffer;
    reg final_word,discard;
    // Capture once per poll, even with the Ethernet driver stopped.
    // Hold the DDR write data stable for the entire bus transaction.
    reg [63:0] snapshot,io_snapshot;
    reg [15:0] commits, dispatches;
    reg [31:0] progress;
    always @(posedge clk) begin
        if(reset) begin commits<=0; dispatches<=0; end
        else begin
            if(micro_commit) commits<=commits+1'b1;
            if(dispatching) dispatches<=dispatches+1'b1;
        end
        if(state==WAITING && delay_count==0) begin
`ifdef KA42_GRAPHICS_SAMPLE
            graphics_snapshot<={sequence_no[15:0],g_sample};
`endif
            snapshot<=cpu_sample; io_snapshot<=io_sample;
            progress<={dispatches,commits};
        end
    end
    assign link_up=enabled && lease!=0;
    assign out_ready=state==COLLECT && link_up && !discard;
    assign in_valid=state==FORWARD && link_up && !discard;
    assign in_data=buffer[7:0];
    assign in_last=cursor+1'b1==length;
    always @* begin
        net_req=1; net_wr=0; net_index=0; net_data=0;
        case(state)
            CLEAR_TX: net_wr=1;
            CLEAR_RX,ACK: begin net_wr=1; net_index=1; end
            SIGN: begin net_wr=1; net_index=3; net_data=SIGNATURE; end
            ALIVE: begin net_wr=1; net_index=4; net_data={progress,sequence_no}; end
            SAMPLE: begin net_wr=1; net_index=5; net_data=snapshot; end
            IO_SAMPLE: begin net_wr=1; net_index=6; net_data=io_snapshot; end
`ifdef KA42_GRAPHICS_SAMPLE
            // One page per poll above the maximum RX payload (512..767).
            GPX_SAMPLE: begin net_wr=1; net_index={7'd96,g_page}; net_data=graphics_snapshot; end
`endif
            HEART: net_index=2;
            CHECK_TX: net_index=0;
            STORE: begin
                net_wr=1; net_index=10'd8+{2'b0,cursor[10:3]}; net_data=buffer;
            end
            PUBLISH: begin net_wr=1; net_data={53'd0,length}; end
            CHECK_RX: net_index=1;
            FETCH: net_index={2'b10,cursor[10:3]};
            default: net_req=0;
        endcase
    end
    always @(posedge clk) begin
        if(reset) begin
            state<=CLEAR_TX; sequence_no<=0; lease<=0; heartbeat<=0; discard<=0; delay_count<=0;
        end else begin
            if(lease!=0) lease<=lease-1'b1;
            if(!link_up) discard<=1;
            if(!net_req || net_done) case(state)
                CLEAR_TX: state<=CLEAR_RX;
                CLEAR_RX: state<=SIGN;
                SIGN: state<=WAITING;
                WAITING: begin
                    if(delay_count==0) state<=SAMPLE;
                    else delay_count<=delay_count-1'b1;
                end
                SAMPLE: state<=IO_SAMPLE;
`ifdef KA42_GRAPHICS_SAMPLE
                IO_SAMPLE: state<=GPX_SAMPLE;
                GPX_SAMPLE: state<=ALIVE;
`else
                IO_SAMPLE: state<=ALIVE;
`endif
                ALIVE: begin state<=HEART; sequence_no<=sequence_no+1'b1; end
                HEART: begin
                    delay_count<=16'(GAP);
                    heartbeat<=read_data[31:0];
                    if(read_data[31:0]==0) lease<=0;
                    else if(read_data[31:0]!=heartbeat) lease<=TIMEOUT;
                    discard<=0;
                    state<=!link_up || read_data[31:0]==0 ? WAITING :
                           out_valid ? CHECK_TX : CHECK_RX;
                end
                CHECK_TX: begin
                    cursor<=0; buffer<=0;
                    state<=read_data[31:0]==0 && link_up ? COLLECT : WAITING;
                end
                COLLECT: begin
                    if(!link_up || discard) state<=WAITING;
                    else if(out_valid) begin
                        buffer[{cursor[2:0],3'd0}+:8]<=out_data;
                        final_word<=out_last;
                        if(out_last || &cursor[2:0]) state<=STORE;
                        else cursor<=cursor+1'b1;
                    end
                end
                STORE: begin
                    cursor<=cursor+1'b1; length<=cursor+1'b1; buffer<=0;
                    state<=discard || !link_up ? WAITING : final_word ? PUBLISH : COLLECT;
                end
                PUBLISH: state<=WAITING;
                CHECK_RX: begin
                    cursor<=0; length<=read_data[10:0];
                    if(read_data[31:0]==0) state<=WAITING;
                    else if(read_data[31:0]<64 || read_data[31:0]>1518 || !link_up) state<=ACK;
                    else state<=FETCH;
                end
                FETCH: begin buffer<=read_data; state<=FORWARD; end
                FORWARD: begin
                    if(discard || !link_up) state<=ACK;
                    // A PDMD can arrive while the first word is fetched.
                    // Leave its RX length intact and service the sender first.
                    else if(cursor==0 && !in_ready && out_valid) begin state<=CHECK_TX; end
                    else if(in_ready) begin
                        buffer<=buffer>>8; cursor<=cursor+1'b1;
                        if(in_last) state<=ACK;
                        else if(&cursor[2:0]) state<=FETCH;
                    end
                end
                ACK: state<=WAITING;
                default: state<=CLEAR_TX;
            endcase
        end
    end
endmodule

`ifdef KA42_GRAPHICS_SAMPLE
`undef KA42_GRAPHICS_SAMPLE
`endif
