// KA42 SPX accelerator subset. Register addresses and command sequences
// follow the SPX (not SPXg) paths in NetBSD sys/arch/vax/vsa/spx.c.
// The host issues aligned longwords. The memory port uses byte offsets
// in a 1280 x 2048 indexed framebuffer. A read returns data with mem_ready.
module ka42_spx(
    input wire clk, reset,
    input wire valid, write,
    input wire [31:0] address, wdata,
    output wire ready,
    output reg [31:0] rdata,
    output wire mem_valid, mem_write,
    output wire [21:0] mem_addr,
    output wire [7:0] mem_data,
    input wire mem_ready,
    input wire [7:0] mem_q
);
    localparam IDLE=2'd0, FETCH=2'd1, STORE=2'd2;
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
    wire engine=address[31:12]==20'h39302 && address[1:0]==0;
    assign ready=valid && (status || config_reg || (engine && !busy));
    // The driver acknowledges status after starting a command, then
    // waits for bit 1. Model completion as a level while idle.
    always @* rdata=status && !busy ? 32'd2 : 32'd0;

    wire [15:0] width_px=decx ? xstart-xend : xend-xstart;
    wire [15:0] height_px=decy ? ystart-yend : yend-ystart;
    // Reverse copies are programmed with the exclusive right/bottom
    // endpoint. Step inside the rectangle before the first access.
    wire [21:0] dst0=dst-(decy ? {6'd0,dstride} : 22'd0)-{21'd0,decx};
    wire [21:0] src0=src-(decy ? {6'd0,sstride} : 22'd0)-{21'd0,decx};
    wire [21:0] next_dst=drow+(decy ? -{6'd0,dstride} : {6'd0,dstride});
    wire [21:0] next_src=srow+(decy ? -{6'd0,sstride} : {6'd0,sstride});
    assign mem_valid=busy;
    assign mem_write=state==STORE;
    assign mem_addr=mem_write ? dptr : sptr;
    assign mem_data=!copy ? fg : expand ? (sample[0] ? fg : bg) : sample;

    always @(posedge clk) begin
        if (reset) begin
            state<=IDLE; decx<=0; decy<=0; expand<=0; copy<=0;
            xstart<=0; xend<=0; ystart<=0; yend<=0;
            dst<=0; src<=0; dstride<=0; sstride<=0; fg<=0; bg<=0;
            sample<=0; left<=0; rows<=0;
            drow<=0; srow<=0; dptr<=0; sptr<=0;
        end else if (ready && write && engine) begin
            case (address[11:0])
                12'h1d0: xstart<=wdata[31:16];
                12'h1d4: ystart<=wdata[31:16];
                12'h1d8: xend<=wdata[31:16];
                12'h1dc: yend<=wdata[31:16];
                12'h1e0: dst<=wdata[21:0];
                12'h1e4: src<=wdata[21:0];
                12'h1e8: {sstride,dstride}<=wdata;
                12'h1ec: {decy,decx}<=wdata[1:0];
                12'h260: fg<=wdata[7:0];
                12'h264: bg<=wdata[7:0];
                12'h270: expand<=wdata==32'h20142003;
                12'h1fc: if ((wdata==32'h2019 || wdata==32'h201a) &&
                             width_px!=0 && height_px!=0) begin
                    state<=wdata[1] ? FETCH : STORE;
                    copy<=wdata[1];
                    left<=width_px; rows<=height_px;
                    dptr<=dst0; sptr<=src0; drow<=dst0; srow<=src0;
                end
                default: ;
            endcase
        end else if (busy && mem_ready) begin
            if (state==FETCH) begin
                sample<=mem_q;
                state<=STORE;
            end else if (left==1 && rows==1) state<=IDLE;
            else begin
                state<=copy ? FETCH : STORE;
                if (left==1) begin
                    rows<=rows-1'b1; left<=width_px;
                    drow<=next_dst; srow<=next_src;
                    dptr<=next_dst; sptr<=next_src;
                end else begin
                    left<=left-1'b1;
                    dptr<=decx ? dptr-1'b1 : dptr+1'b1;
                    sptr<=decx ? sptr-1'b1 : sptr+1'b1;
                end
            end
        end
    end
endmodule
