// KA42 SPX accelerator subset. Register addresses and command sequences
// follow the SPX (not SPXg) paths in NetBSD sys/arch/vax/vsa/spx.c.
// The host issues aligned longwords. The memory port uses byte offsets
// in a 1280 x 2048 indexed framebuffer. A read returns data with mem_ready.
module ka42_spx(
    input wire clk, reset,
    input wire valid, write,
    input wire [31:0] address, data,
    input wire [1:0] size,
    output wire ready,
    output reg [31:0] rdata,
    output wire mem_valid, mem_write,
    output wire [21:0] mem_addr,
    output wire [7:0] mem_data,
    input wire mem_ready,
    input wire [7:0] mem_q
);
    localparam IDLE=2'd0, FETCH=2'd1, STORE=2'd2, READ_DST=2'd3;
    reg [1:0] state;
    reg [15:0] xstart,ystart,xend,yend;
    reg [21:0] dst,src;
    reg [15:0] dstride,sstride;
    reg [7:0] fg,bg,sample;
    reg decx,decy,expand;
    reg [15:0] left,rows;
    reg [21:0] drow,srow,dptr,sptr;
    reg copy;
    wire busy=state!=IDLE;
    wire status=address==32'h39b00018;
    wire config_reg=address==32'h39b00010;
    wire engine=address[31:20]==12'h393 && address[15:12]==4'h2 && size!=3;
    assign ready=valid && (status || config_reg || (engine && !busy));
    // The driver acknowledges status after starting a command, then
    // waits for bit 1. Model completion as a level while idle.
    // Direct register and masked write apertures. A masked byte
    // write selects those lanes and records the inverse byte enables.
    wire masked=address[9:8]==3;
    wire [7:0] regno=masked ? {address[7] ? 2'b01 : 2'b10,address[7:2]} : address[9:2];
    reg [31:0] scan_regs[0:255];
    reg [31:0] masks[0:63];
    initial begin
        for (integer i=0;i<256;i=i+1) scan_regs[i]=0;
        for (integer i=0;i<64;i=i+1) masks[i]=0;
    end
    wire [4:0] shift={address[1:0],3'd0};
    wire [31:0] mask=(size==2 ? 32'hffffffff : size==1 ? 32'hffff : 32'hff)<<shift;
    wire [31:0] current=address[9:8]==0 ? masks[address[7:2]] : scan_regs[regno];
    wire [31:0] wdata=(current & ~mask) | ((data<<shift) & mask);
    always @(posedge clk)
        if (!reset && ready && write && engine) begin
            if (address[9:8]!=0) scan_regs[regno]<=wdata;
            if (masked || address[9:8]==0) masks[address[7:2]]<=masked ? ~mask : wdata;
        end
    // SPGFX loads 48-bit scan words at indices 39C..3FF. Writing
    // the data port commits the low halfword from the index port.
    reg [47:0] control_store[0:127];
    reg [9:0] index;
    reg [15:0] latch;
    reg [47:0] selected;
    always @(posedge clk) begin
        selected<=control_store[index[6:0]];
        if(reset) begin index<=0; latch<=0; end
        else if(ready && write && engine) begin
            if(address[11:0]==12'h12c) begin
                index<=wdata[25:16];
                latch<=wdata[15:0];
            end
            if(address[11:0]==12'h3f8 && index>=10'h39c)
                control_store[index[6:0]]<={latch,wdata};
        end
    end
    always @* rdata=status && !busy ? 32'd2 :
                    engine && address[11:0]==12'h12c && index>=10'h39c ?
                        {6'b0,index,selected[47:32]} :
                    engine && address[11:0]==12'h3f8 && index>=10'h39c ?
                        selected[31:0] :
                    engine ? (current>>shift) : 32'd0;

    // SPGFX selects a native fill entry for small rectangles.
    wire fill_cmd=wdata==32'h2019 || wdata==32'h91 || wdata==32'h23ae;
    wire copy_cmd=wdata==32'h201a || wdata==32'ha9 || wdata==32'h23cb;
    wire [15:0] width_px=decx ? xstart-xend : xend-xstart;
    wire [15:0] height_px=decy ? ystart-yend : yend-ystart;
    // Reverse copies are programmed with the exclusive right/bottom
    // endpoint. Step inside the rectangle before the first access.
    wire [21:0] dst0=dst-(decy ? {6'd0,dstride} : 22'd0)-{21'd0,decx};
    wire [21:0] src0=src-(decy ? {6'd0,sstride} : 22'd0)-{21'd0,decx};
    wire [21:0] next_dst=drow+(decy ? -{6'd0,dstride} : {6'd0,dstride});
    wire [21:0] next_src=srow+(decy ? -{6'd0,sstride} : {6'd0,sstride});
    reg [15:0] xmin,ymin,xmax,ymax,px,py;
    reg clipping;
    wire clipped=clipping && (px<xmin || py<ymin || px>=xmax || py>=ymax);
    assign mem_valid=busy && !clipped;
    assign mem_write=state==STORE;
    assign mem_addr=state==FETCH ? sptr : dptr;
    reg [31:0] source_mask,dest_mask;
    reg mask_dest;
    reg [2:0] mask_mode;
    wire [7:0] plane=source_mask[{dptr[1:0],3'b0}+:8];
    wire [7:0] dest_plane=dest_mask[{dptr[1:0],3'b0}+:8];
    wire [7:0] fill_colour=(mask_mode==2 || mask_mode==5) ? fg & plane : fg;
    reg [3:0] rop;
    reg [7:0] old_pixel;
    reg [7:0] select_plane;
    reg plane_expand,opaque;
    wire [7:0] source_pixel=!copy ? fill_colour :
        expand ? (sample[0] ? fg : bg) :
        plane_expand ? (|(sample & select_plane) ? fg : opaque ? bg : 8'd0) :
        (mask_mode==2 || mask_mode==5) ? sample & plane : sample;
    // ROP bit zero applies when both operands are one. Copy (3)
    // can bypass the destination read, including overlapping blits.
    wire [7:0] combined;
    assign mem_data=copy && mask_dest ? combined & dest_plane : combined;
    wire logic_op=mask_mode==4 && rop!=3;
    wire [1:0] output_state=logic_op ? READ_DST : STORE;
    genvar b;
    generate for(b=0;b<8;b=b+1) begin: combine
        assign combined[b]=logic_op ? rop[{~source_pixel[b],~old_pixel[b]}] : source_pixel[b];
    end
    endgenerate

    always @(posedge clk) begin
        if (reset) begin
            plane_expand<=0; opaque<=0; select_plane<=1;
            old_pixel<=0; rop<=3; source_mask<='1; dest_mask<='1; mask_dest<=0; mask_mode<=0;
            clipping<=0; xmin<=0; ymin<=0; xmax<=0; ymax<=0; px<=0; py<=0;
            state<=IDLE; decx<=0; decy<=0; expand<=0; copy<=0;
            xstart<=0; xend<=0; ystart<=0; yend<=0;
            dst<=0; src<=0; dstride<=0; sstride<=0; fg<=0; bg<=0;
            sample<=0; left<=0; rows<=0;
            drow<=0; srow<=0; dptr<=0; sptr<=0;
        end else if (ready && write && engine) begin
            case ({2'd0,regno,2'b00})
                12'h19c: select_plane<=wdata[7:0];
                12'h268: begin
                    plane_expand<=wdata==32'h202223b6 || wdata==32'h202223b8;
                    opaque<=wdata==32'h202223b8;
                end
                12'h1c0: {ymin,xmin}<=wdata;
                12'h1c4: {ymax,xmax}<=wdata;
                12'h1d0: xstart<=wdata[31:16];
                12'h1d4: ystart<=wdata[31:16];
                12'h1d8: xend<=wdata[31:16];
                12'h1dc: yend<=wdata[31:16];
                12'h1e0: dst<=wdata[21:0];
                12'h1e4: src<=wdata[21:0];
                12'h1e8: {sstride,dstride}<=wdata;
                12'h1ec: {mask_dest,mask_mode,clipping,decy,decx}<={wdata[24],wdata[18:16],wdata[5],wdata[1:0]};
                12'h1f0: source_mask<=wdata;
                12'h1f4: dest_mask<=wdata;
                12'h260: fg<=wdata[7:0];
                12'h264: bg<=wdata[7:0];
                12'h270: begin expand<=wdata==32'h20142003; rop<=wdata[3:0]; end
                12'h1fc: if ((fill_cmd || copy_cmd) &&
                             width_px!=0 && height_px!=0) begin
                    state<=copy_cmd ? FETCH : output_state;
                    copy<=copy_cmd;
                    px<=xstart-{15'd0,decx}; py<=ystart-{15'd0,decy};
                    left<=width_px; rows<=height_px;
                    dptr<=dst0; sptr<=src0; drow<=dst0; srow<=src0;
                end
                default: ;
            endcase
        end else if (busy && (mem_ready || clipped)) begin
            if (state==FETCH && !clipped) begin
                sample<=mem_q;
                state<=output_state;
            end else if(state==READ_DST && !clipped) begin
                old_pixel<=mem_q;
                state<=STORE;
            end else if (left==1 && rows==1) state<=IDLE;
            else begin
                state<=copy ? FETCH : output_state;
                if (left==1) begin
                    px<=xstart-{15'd0,decx};
                    py<=decy ? py-1'b1 : py+1'b1;
                    rows<=rows-1'b1; left<=width_px;
                    drow<=next_dst; srow<=next_src;
                    dptr<=next_dst; sptr<=next_src;
                end else begin
                    px<=decx ? px-1'b1 : px+1'b1;
                    left<=left-1'b1;
                    dptr<=decx ? dptr-1'b1 : dptr+1'b1;
                    sptr<=decx ? sptr-1'b1 : sptr+1'b1;
                end
            end
        end
    end
endmodule
