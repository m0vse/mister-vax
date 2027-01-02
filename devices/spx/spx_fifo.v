// SPX transfer buffer. Direct RAM accesses share storage with the four
// queues but do not change the pointers or free byte counts.
module spx_fifo(
`ifdef KA42_SPX_DDR
    input wire [1:0] page,
    output wire [47:0] counters,
`endif
    input wire clk,reset,access,write,direct,diagnostic,
    input wire [15:0] addr,
    input wire [31:0] data,
    output reg [31:0] q,
    input wire command,
    output wire [31:0] csr,
    output wire [15:0] watermark,
    output wire issue,
    output reg [31:0] target,value,
    input wire accepted,
    input wire armed,stream,upload,can_transfer,
    output wire transfer,
    output wire [31:0] pixels,
    input wire [31:0] framebuffer
);
    reg [31:0] ram[0:16383];
    reg [13:0] put[0:3],get[0:3];
    reg [14:0] free_bytes[0:3],threshold[0:3];
    reg [31:0] sem_value[0:3];
    wire [1:0] bank={~addr[6],addr[5]};
    wire [2:0] port_id=addr[4:2];
    reg [3:0] enabled,output_mode;
    reg [1:0] input_fifo,output_fifo,selected;
    reg [2:0] phase;
    wire [3:0] available;
`ifdef KA42_SPX_DDR
    assign counters={selected,phase,free_bytes[page],put[page],get[page]};
`endif
    genvar j;
    generate for(j=0;j<4;j=j+1) begin: channel
        localparam integer SHIFT=j==3 ? 16 : j*5;
        // Count is space remaining in bytes. The TBC allocates
        // one nibble per FIFO with GE and LT in its low two bits.
        assign watermark[j*4+:4]=!enabled[j] || threshold[j]==0 ? 4'd0 :
                                  free_bytes[j]>=threshold[j] ? 4'd1 : 4'd2;
        assign available[j]=enabled[j] && !output_mode[j] && free_bytes[j]<=16376;
        always @(posedge clk)
            if(reset) begin enabled[j]<=0; output_mode[j]<=0; end
            else if(command) begin
                if(data[SHIFT]) enabled[j]<=1;
                else if(data[SHIFT+1]) enabled[j]<=0;
                if(data[SHIFT+2]) output_mode[j]<=1;
                else if(data[SHIFT+3]) output_mode[j]<=0;
            end
    end
    endgenerate
    assign csr={8'd0,output_mode,enabled,6'd0,output_fifo,6'd0,input_fifo};
    wire [13:0] head={selected,get[selected][13:2]};
    wire [1:0] channel_id=upload ? input_fifo : output_fifo;
    wire [13:0] stream_head={channel_id,get[channel_id][13:2]};
    wire [13:0] stream_tail={channel_id,put[channel_id][13:2]};
    wire eligible=stream && can_transfer && !access && !diagnostic &&
                  enabled[channel_id] && (upload ? free_bytes[channel_id]!=16384 :
                                                    free_bytes[channel_id]!=0);
    reg primed;
    always @(posedge clk) primed<=!reset && eligible && upload && !primed;
    assign transfer=eligible && (!upload || primed);
    // A producer writing the tail or polling free space does not
    // use the RAM read port. Let the two-word prefetch finish even
    // when the host polls more often than every six machine clocks.
    wire interrupt_fetch=access && (direct || (port_id==0 && !write) ||
                                    (write && port_id>=1 && port_id<=3));
    wire [13:0] index=eligible ? stream_head : !interrupt_fetch && phase!=0 ? {head[13:12],head[11:0]+{11'b0,phase>=3}} : direct ? {addr[15:2]} : {bank,get[bank][13:2]};
`ifdef KA42_SPX_DDR
    reg [31:0] word_q;
    always @(posedge clk) word_q<=ram[index];
`else
    wire [31:0] word_q=ram[index];
`endif
    assign pixels=word_q;
    // Read two successive words. Restart a partial fetch on a conflicting
    // access so a synchronous RAM result cannot be mistaken for data.
    assign issue=phase==5;
    wire consume=issue && accepted && !access;
    always @(posedge clk) begin
        if(reset) begin phase<=0; input_fifo<=0; output_fifo<=0; end
        else begin
            if(command && data[23]) input_fifo<=data[22:21];
            if(command && data[26]) output_fifo<=data[25:24];
            if(interrupt_fetch || diagnostic || armed || stream) phase<=0;
            else case(phase)
                0: if(|available) begin
                    selected<=available[0] ? 0 : available[1] ? 1 : available[2] ? 2 : 3;
                    phase<=1;
                end
                1: phase<=2;
                2: begin target<=word_q; phase<=3; end
                3: phase<=4;
                4: begin value<=word_q; phase<=5; end
                default: if(consume) phase<=0;
            endcase
        end
    end
    always @* begin
        if (direct) q=word_q;
        else case (port_id)
            0: q=free_bytes[bank]<16384 ? word_q : 0;
            1: q={18'd0,put[bank]};
            2: q={18'd0,get[bank]};
            3: q={17'd0,free_bytes[bank]};
            4: q={17'd0,threshold[bank]};
            5: q=sem_value[bank];
            default: q=0;
        endcase
    end
    wire push=access && write && !direct && port_id==0 && free_bytes[bank]>=4;
    wire [13:0] dest=direct ? index : {bank,put[bank][13:2]};
    // DECwindows appends a TBC FIFO reset after the final upload
    // word and waits for both pointers to return to zero. Apply it
    // on retirement, ahead of the ordinary eight-byte GET increment.
    wire queued_reset=consume && target[21:0]==22'h20000c;
    wire indirect_ram=consume && target[21:17]==5'h11;
    wire [13:0] indirect_dest={target[16:15],target[13:2]};
    always @(posedge clk)
        if (!reset && transfer && !upload) ram[stream_tail]<=framebuffer;
        else if (!reset && indirect_ram) ram[indirect_dest]<=value;
        else if (!reset && ((push && !(diagnostic && (data[4] || data[{3'd0,bank}]))) ||
                       (access && direct && write))) ram[dest]<=data;
    // The server also fills RAM directly, then publishes new bytes
    // by advancing PUT. Pointers wrap at the 16 KiB boundary.
    wire [13:0] advance_put={data[13:2],2'b0}-put[bank];
    wire [13:0] advance_get={data[13:2],2'b0}-get[bank];
    integer i;
    always @(posedge clk) begin
        for(i=0;i<4;i=i+1) begin
            if(reset || (diagnostic && (data[4] || data[i])) ||
               (queued_reset && (value[4] || value[i]))) begin
                put[i]<=0; get[i]<=0; free_bytes[i]<=16384;
                threshold[i]<=0; sem_value[i]<=0;
            end else if(transfer && channel_id==i[1:0]) begin
                if(upload) begin
                    get[i]<=get[i]+14'd4;
                    free_bytes[i]<=free_bytes[i]+15'd4;
                end else begin
                    put[i]<=put[i]+14'd4;
                    free_bytes[i]<=free_bytes[i]-15'd4;
                end
            end else if(consume) begin
                if(selected==i[1:0]) begin
                    get[i]<=get[i]+14'd8;
                    free_bytes[i]<=free_bytes[i]+15'd8;
                end
                if(target[21:8]==14'h2000 && target[7:0]==(8'h54+{1'b0,i[1:0],5'd0}))
                    sem_value[i]<=value;
            end else if(access && !direct && bank==i[1:0]) begin
                if(write) case(port_id)
                    0: if(free_bytes[i]>=4) begin
                        put[i]<=put[i]+14'd4;
                        free_bytes[i]<=free_bytes[i]-15'd4;
                    end
                    1: begin
                        put[i]<={data[13:2],2'b0};
                        // DDX fills a stopped input queue by direct RAM
                        // writes, publishes PUT, then enables consumption.
                        if(!output_mode[i] && {1'b0,advance_put}<=free_bytes[i])
                            free_bytes[i]<=free_bytes[i]-{1'b0,advance_put};
                    end
                    2: begin
                        // A direct read retires bytes when GET advances.
                        // Moving both pointers together preserves capacity.
                        get[i]<={data[13:2],2'b0};
                        if({1'b0,advance_get}<=15'd16384-free_bytes[i])
                            free_bytes[i]<=free_bytes[i]+{1'b0,advance_get};
                    end
                    3: free_bytes[i]<={data[14:2],2'b0};
                    4: threshold[i]<={data[14:2],2'b0};
                    5: sem_value[i]<=data;
                    default: ;
                endcase
                else if(port_id==0 && free_bytes[i]<16384) begin
                    get[i]<=get[i]+14'd4;
                    free_bytes[i]<=free_bytes[i]+15'd4;
                end
            end
        end
    end
    wire _unused=&{1'b0,addr[1:0]};
endmodule
