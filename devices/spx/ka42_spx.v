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
`ifdef KA42_SPX_DDR
    output wire wide,
`endif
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
    wire engine=(address[31:20]==12'h393 || address[31:20]==12'h397) && address[15:12]==4'h2 && size!=3;
`ifdef KA42_SPX_DDR
    // Full longword writes need no previous contents. Reads and
    // subword writes take a cycle to fetch the old value from RAM.
    reg pending;
    wire fetch_reg=valid && engine && !busy && (!write || size!=2) &&
                   address[31:2]!=30'h0e4c0840 && !pending;
    always @(posedge clk) pending<=!reset && fetch_reg;
`else
    wire fetch_reg=0;
`endif
    assign ready=valid && (status || config_reg || (engine && !busy && !fetch_reg));
    // Clearing an idle completion must keep it clear. Acknowledge
    // during drawing only clears the previous command's event.
    reg completed;
    always @(posedge clk)
        if(reset || busy || (valid && write && address==32'h39b00014 && data[1]))
            completed<=1;
        else if(valid && write && status && data[1]) completed<=0;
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
`ifdef KA42_SPX_DDR
    reg [31:0] prev_mask,prev_reg;
    always @(posedge clk) begin
        prev_mask<=masks[address[7:2]];
        prev_reg<=scan_regs[regno];
    end
    wire [31:0] current=address[9:8]==0 ? prev_mask : prev_reg;
`else
    wire [31:0] current=address[9:8]==0 ? masks[address[7:2]] : scan_regs[regno];
`endif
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
    always @* rdata=status && completed && !busy ? 32'd2 :
                    engine && address[11:0]==12'h12c && index>=10'h39c ?
                        {6'b0,index,selected[47:32]} :
                    engine && address[11:0]==12'h3f8 && index>=10'h39c ?
                        selected[31:0] :
                    engine ? (current>>shift) : 32'd0;

    // SPGFX selects a native fill entry for small rectangles.
    wire fill_cmd=wdata==32'h2019 || wdata==32'h91 || wdata==32'h23ae;
    wire copy_cmd=wdata==32'h201a || wdata==32'ha9 || wdata==32'h23cb;
    // The SPGFX console entries take the last pixel in each axis.
    // Keep their row length across the following command fetches.
    wire inclusive=wdata==32'h23ae || wdata==32'h23cb;
    reg [15:0] row_length;
    wire [15:0] width_px=decx ? xstart-xend : xend-xstart;
    wire [15:0] height_px=decy ? ystart-yend : yend-ystart;
    wire [15:0] columns=width_px+{15'd0,inclusive};
    wire [15:0] lines=height_px+{15'd0,inclusive};
    // Reverse copies are programmed with the exclusive right/bottom
    // endpoint. Step inside the rectangle before the first access.
    wire [21:0] dst0=dst-(decy ? {6'd0,dstride} : 22'd0)-{21'd0,decx};
    wire [21:0] src0=src-(decy ? {6'd0,sstride} : 22'd0)-{21'd0,decx};
    wire [21:0] next_dst=drow+(decy ? -{6'd0,dstride} : {6'd0,dstride});
    wire [21:0] next_src=srow+(decy ? -{6'd0,sstride} : {6'd0,sstride});
    reg [15:0] xmin,ymin,xmax,ymax,px,py;
    reg clipping;
    wire clipped=clipping && (px<xmin || py<ymin || px>=xmax || py>=ymax);
    // Trapezoids have two independent 16.16 X edges. One setup
    // cycle per row keeps the edge additions off the memory path.
    reg trapezoid,prepare_row;
    reg [15:0] xfrac,endfrac,yfrac,yendfrac;
    reg carry0,carry1;
    // DEC's edge stepper adds the slope fraction until carry, then
    // subtracts the corresponding Y fraction until borrow.
    function automatic [32:0] step_edge(input [31:0] start,delta,
                                         input [15:0] correction,input carry);
        reg [16:0] sum;
        reg out_carry;
        begin
            sum={1'b0,start[15:0]}+(carry ? -{1'b0,correction} : {1'b0,delta[15:0]});
            out_carry=sum[16]^carry;
            step_edge={out_carry,start[31:16]+delta[31:16]+{15'b0,out_carry},sum[15:0]};
        end
    endfunction
    reg [31:0] edge0,edge1,delta0,delta1;
    wire [15:0] row_left=decx ? edge1[31:16] : edge0[31:16];
    wire [15:0] row_right=decx ? edge0[31:16] : edge1[31:16];
    assign mem_valid=busy && !clipped && !prepare_row;
    assign mem_write=state==STORE;
    assign mem_addr=state==FETCH ? sptr : dptr;
    // Integer line entry. Reverse traversal must take the opposite
    // half-pixel tie so both directions visit the same pixels.
    reg line_mode;
    wire [15:0] dx=xend<xstart ? xstart-xend : xend-xstart;
    wire [15:0] dy=yend<ystart ? ystart-yend : yend-ystart;
    wire steep=dy>dx;
    wire [15:0] major=steep ? dy : dx;
    wire [15:0] minor=steep ? dx : dy;
    reg [17:0] error_term;
    wire [21:0] line_x=xend<xstart ? 22'h3fffff : 22'd1;
    wire [21:0] line_y=yend<ystart ? -{6'd0,dstride} : {6'd0,dstride};
    wire move_x=!steep || !error_term[17];
    wire move_y=steep || !error_term[17];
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
    wire logic_op=(line_mode || mask_mode==4 || mask_mode==7 || trapezoid) && rop!=3;
    wire [1:0] output_state=logic_op && rop!=0 && rop!=15 ? READ_DST : STORE;
    // A forward, unmasked copy can move one aligned DDR beat per
    // read/write pair. Both pointers stay fixed until the write commits.
`ifdef KA42_SPX_DDR
    assign wide=busy && copy && !clipping && !trapezoid && !decx && !decy &&
                !expand && !plane_expand && !mask_dest && mask_mode==3 &&
                rop==3 && left>=8 && dptr[2:0]==0 && sptr[2:0]==0;
    wire block=wide;
`else
    wire block=0;
`endif
    wire end_column=block ? left==8 : left==1;
    wire [15:0] step_x=decx && !trapezoid ? 16'hffff : block ? 16'd8 : 16'd1;
    wire [21:0] step_address=decx ? 22'h3fffff : block ? 22'd8 : 22'd1;
    genvar b;
    generate for(b=0;b<8;b=b+1) begin: combine
        assign combined[b]=!logic_op ? source_pixel[b] : rop==15 ? 1'b1 :            rop==0 ? 1'b0 : rop[{~source_pixel[b],~old_pixel[b]}];
    end
    endgenerate

    always @(posedge clk) begin
        if (reset) begin
            line_mode<=0; error_term<=0;
            trapezoid<=0; prepare_row<=0; edge0<=0; edge1<=0;
            carry0<=0; carry1<=0; yfrac<=0; yendfrac<=0;
            delta0<=0; delta1<=0; xfrac<=0; endfrac<=0;
            plane_expand<=0; opaque<=0; select_plane<=1;
            old_pixel<=0; rop<=3; source_mask<='1; dest_mask<='1; mask_dest<=0; mask_mode<=0;
            clipping<=0; xmin<=0; ymin<=0; xmax<=0; ymax<=0; px<=0; py<=0;
            state<=IDLE; decx<=0; decy<=0; expand<=0; copy<=0;
            xstart<=0; xend<=0; ystart<=0; yend<=0;
            row_length<=0; dst<=0; src<=0; dstride<=0; sstride<=0; fg<=0; bg<=0;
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
                12'h1c8: delta0<=wdata;
                12'h1cc: delta1<=wdata;
                12'h1d0: {xstart,xfrac}<=wdata;
                12'h1d4: {ystart,yfrac}<=wdata;
                12'h1d8: {xend,endfrac}<=wdata;
                12'h1dc: {yend,yendfrac}<=wdata;
                12'h1e0: dst<=wdata[21:0];
                12'h1e4: src<=wdata[21:0];
                12'h1e8: {sstride,dstride}<=wdata;
                12'h1ec: {mask_dest,mask_mode,trapezoid,clipping,decy,decx}<=
                    {wdata[24],wdata[18:16],wdata[15],wdata[5],wdata[1:0]};
                12'h1f0: source_mask<=wdata;
                12'h1f4: dest_mask<=wdata;
                12'h260: fg<=wdata[7:0];
                12'h264: bg<=wdata[7:0];
                12'h270: begin expand<=wdata==32'h20142003; rop<=wdata[3:0]; end
                12'h1fc: if(wdata==32'h2099) begin
                    line_mode<=1; state<=STORE; copy<=0;
                    px<=xstart; py<=ystart; dptr<=dst;
                    left<=major;
                    error_term<={1'b0,minor,1'b0}-{2'b0,major}-{17'b0,xend>=xstart};
                end else if ((fill_cmd || copy_cmd) &&
                             columns!=0 && lines!=0) begin
                    state<=copy_cmd ? FETCH : output_state;
                    copy<=copy_cmd;
                    px<=xstart-{15'd0,decx}; py<=ystart-{15'd0,decy};
                    row_length<=columns; left<=columns; rows<=lines;
                    dptr<=dst0; sptr<=src0; drow<=dst0; srow<=src0;
                    if(trapezoid && fill_cmd) begin
                        prepare_row<=1;
                        {carry0,edge0}<=step_edge({xstart,xfrac},decy ? delta0 : 0,yfrac,0);
                        {carry1,edge1}<=step_edge({xend,endfrac},decy ? delta1 : 0,yendfrac,0);
                        drow<=dst-{6'd0,xstart}-(decy ? {6'd0,dstride} : 0);
                    end
                end
                default: ;
            endcase
        end else if(line_mode && (mem_ready || clipped)) begin
            if(left==0) begin line_mode<=0; state<=IDLE; end
            else begin
                left<=left-1'b1;
                error_term<=error_term+{1'b0,minor,1'b0}-
                    (error_term[17] ? 18'd0 : {1'b0,major,1'b0});
                dptr<=dptr+(move_x ? line_x : 22'd0)+(move_y ? line_y : 22'd0);
                if(move_x) px<=px+line_x[15:0];
                if(move_y) py<=yend<ystart ? py-1'b1 : py+1'b1;
            end
        end else if(prepare_row) begin
            {carry0,edge0}<=step_edge(edge0,delta0,yfrac,carry0);
            {carry1,edge1}<=step_edge(edge1,delta1,yendfrac,carry1);
            if(row_right<=row_left) begin
                if(rows==1) begin state<=IDLE; prepare_row<=0; end
                rows<=rows-1'b1; drow<=next_dst;
            end else begin
                prepare_row<=0;
                left<=row_right-row_left; px<=row_left;
                dptr<=drow+{6'd0,row_left};
            end
        end else if (busy && (mem_ready || clipped)) begin
            if (state==FETCH && !clipped) begin
                sample<=mem_q;
                state<=output_state;
            end else if(state==READ_DST && !clipped) begin
                old_pixel<=mem_q;
                state<=STORE;
            end else if (end_column && rows==1) state<=IDLE;
            else begin
                state<=copy ? FETCH : output_state;
                if (end_column) begin
                    prepare_row<=trapezoid && !copy;
                    px<=xstart-{15'd0,decx};
                    py<=decy ? py-1'b1 : py+1'b1;
                    rows<=rows-1'b1; left<=row_length;
                    drow<=next_dst; srow<=next_src;
                    dptr<=next_dst; sptr<=next_src;
                end else begin
                    px<=px+step_x;
                    left<=left-(block ? 16'd8 : 16'd1);
                    dptr<=dptr+(trapezoid ? 22'd1 : step_address);
                    sptr<=sptr+step_address;
                end
            end
        end
    end
endmodule
