// SPX simulation store. CPU, scan processor and display share eight-bit
// pixels. The CPU has priority and stalls the accelerator on VRAM cycles.
module ka42_spx_board #(parameter integer CLOCKS_PER_US=10)(
    input wire clk,reset,valid,write,
    input wire [31:0] address,wdata,
    input wire [1:0] size,
    output wire ready,
    output wire [31:0] rdata,
    input wire [7:0] origin,
    input wire [10:0] x,y,
    output wire [23:0] rgb,
    output wire frame,wait_request,irq
);
    localparam [21:0] LIMIT=22'h280000;
    reg [7:0] ram[0:2621439];
    wire [21:0] offset=address[21:0];
    wire [21:0] last=offset+(size==2 ? 22'd3 : size==1 ? 22'd1 : 0);
    wire fb=address[31:22]==10'he0 && offset<LIMIT && last<LIMIT;
    // The data ports repeat every longword within the 16 KiB window.
    // SPGFX reads consecutive RGB components using indexed longwords.
    wire dac=address[31:16]==16'h39b1 && address[1:0]==0 &&
             (address[15] || address[13:2]==0);
    wire romcfg=address[31:2]==30'h0e6f0000 && (size==0 ||
                (size==1 && !address[0]) || (size==2 && address[1:0]==0));
    // Four 4 KiB direct FIFO windows, accessed as aligned longwords.
    wire direct=address[31:14]==18'he6c8 && size==2 && address[1:0]==0;
    wire control=address[31:8]==24'h39b000 && address[1:0]==0;
    wire queue_reg=control && address[7:0]>=8'h40 && address[7:0]<8'hc0;
    wire [31:0] fifo_q;
    spx_fifo queues(clk,reset,valid && size==2 && (direct || queue_reg),write,direct,
                    valid && write && size==2 && address==32'h39b0000c,
                    address[13:0],wdata,fifo_q);
    wire [31:0] lanes=size==2 ? '1 : size==1 ? 32'hffff : 32'hff;
    wire timing=address[31:7]==25'h736002 && (size==0 ||
                (size==1 && !address[0]) || (size==2 && address[1:0]==0));
    wire [31:0] timing_q;
    wire finish;
    spx_timing #(.CLOCKS_PER_US(CLOCKS_PER_US)) raster(clk,reset,
        valid && timing && size!=3,write,{address[6:2],2'b0},
        wdata << {address[1:0],3'b0},lanes << {address[1:0],3'b0},timing_q,frame,finish);
    reg [1:0] vblank;
    wire [1:0] clear_blank=valid && write && address==32'h39b00018 ? wdata[4:3] : 2'b0;
    always @(posedge clk)
        if(reset) vblank<=0;
        else vblank<=(vblank & ~clear_blank) | {finish,frame};
    wire scan_status=address[31:2]==30'h0e4c0840;
    // SPGFX samples the active-low scan interrupt in the configuration
    // word between a scan processor probe and a DAC address read.
    reg scan_pending;
    always @(posedge clk)
        if(reset) scan_pending<=0;
        else if(valid && !write && size==2) begin
            if(address==32'h39302180) scan_pending<=1;
            else if(address==32'h39b10000) scan_pending<=0;
        end
    wire cmdalt=address==32'h3930316c;
    reg [31:0] alternate;
    reg [31:0] int_mask,format_cp,format_gf;
    wire [31:0] acc_data;
    reg [31:0] ctl_data;
    always @* case(address[7:0])
        'h10: ctl_data=format_cp;
        'h14: ctl_data=int_mask;
        'h18: ctl_data=acc_data | {27'd0,vblank,3'b001};
        'h20: ctl_data=format_gf;
        default: ctl_data=0;
    endcase
    wire interrupting=scan_pending || |(int_mask[4:3] & vblank);
    reg previous;
    always @(posedge clk) previous<=!reset && interrupting;
    assign irq=interrupting && !previous;
    wire rmask=address==32'h39303174;
    wire wmask=address==32'h39303170;
    reg [31:0] rdmask,wrmask;
    wire [31:0] raw={ram[offset+22'd3],ram[offset+22'd2],ram[offset+22'd1],ram[offset]};
    wire [31:0] marked=wdata & (wrmask >> {address[1:0],3'b0});
    wire [31:0] fbdata=raw & (rdmask >> {address[1:0],3'b0});
    wire acc_ready,request,store;
    wire [21:0] ptr;
    wire [7:0] value;
    wire grant=!(valid && fb);
    ka42_spx accelerator(clk,reset,valid && size==2,write,address,wdata,acc_ready,
        acc_data,request,store,ptr,value,grant,ptr<LIMIT ? ram[ptr] : 8'd0);
    wire [10:0] line=y+{origin,3'b0};
    wire [21:0] scan={1'b0,line,10'b0}+{3'b0,line,8'b0}+{11'b0,x};
    wire [7:0] dac_data;
    wire [23:0] colour;
    spx_bt459 ramdac(clk,reset,valid && dac && size!=3,write,address[15:14],
                      wdata[7:0],dac_data,x,y,ram[scan],colour);
    assign rgb=x<1280 && y<1024 ? colour : 24'd0;
    assign wait_request=valid && size==2 && address[31:12]==20'h39302 &&
                        address[1:0]==0 && !scan_status && !acc_ready;
    assign ready=size!=3 && (fb || direct || timing || control || cmdalt || scan_status || dac || romcfg || rmask || wmask || acc_ready);
    assign rdata=lanes & (timing ? timing_q >> {address[1:0],3'b0} : direct || queue_reg ? fifo_q : fb ? fbdata : control ? ctl_data :
                 cmdalt ? alternate :
                 scan_status ? ((request ? 32'd0 : 32'h200) >> {address[1:0],3'b0}) : dac ? {24'd0,dac_data} :
                 romcfg ? {1'b1,!scan_pending,30'h202} >> {address[1:0],3'b0} : rmask ? rdmask : wmask ? wrmask : acc_data);
    always @(posedge clk) begin
        if (reset) begin
            alternate<=0; rdmask<='1; wrmask<='1;
            int_mask<=0; format_cp<=0; format_gf<=0;
        end
        else begin
            if (valid && write && size==2) begin
                if (cmdalt) alternate<=wdata;
                if (rmask) rdmask<=wdata;
                if (control) case(address[7:0])
                    'h10: format_cp<=wdata;
                    // Four FIFO nibbles and the five low CP sources.
                    // Reserved bits read as zero on SPGFX V1.3.
                    'h14: int_mask<=wdata & 32'h00ffff1f;
                    'h20: format_gf<=wdata;
                    default: ;
                endcase
                if (wmask) wrmask<=wdata;
            end
            if (valid && fb && write && size!=3) begin
                ram[offset]<=marked[7:0];
                if (size>=1) ram[offset+22'd1]<=marked[15:8];
                if (size==2) begin
                    ram[offset+22'd2]<=marked[23:16];
                    ram[offset+22'd3]<=marked[31:24];
                end
            end
            if (request && grant && store && ptr<LIMIT) ram[ptr]<=value;
        end
    end
endmodule
