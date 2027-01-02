// SPX framebuffer and register bus. CPU, scan processor and display share eight-bit
// pixels. The CPU has priority and stalls the accelerator on VRAM cycles.
module ka42_spx_board #(parameter integer CLOCKS_PER_US=10)(
`ifdef KA42_SPX_DDR
    input wire [2:0] s_page,
    output reg [47:0] s_sample,
    input wire s_sys,s_commit,s_pixel,s_busy,s_valid,
    input wire [63:0] s_din,
    input wire [7:0] s_index,
    output wire s_wait,s_rd,s_wr,
    output wire [18:0] s_addr,
    output wire [63:0] s_dout,
    output wire [7:0] s_be,
`endif
    input wire clk,reset,valid,write,
    input wire [31:0] address,wdata,
    input wire [1:0] size,
    output wire ready,
    output wire [31:0] rdata,
    input wire [7:0] origin,
    input wire [10:0] x,y,
    output wire [23:0] rgb,
    output wire frame,wait_request,irq,scan_irq
);
`ifndef KA42_SPX_DDR
    reg [7:0] ram[0:4194303];
`endif
    wire [21:0] offset=address[21:0];
    wire [21:0] last=offset+(size==2 ? 22'd3 : size==1 ? 22'd1 : 0);
    wire fb=address[31:22]==10'he0 && last>=offset;
    // The data ports repeat every longword within the 16 KiB window.
    // SPGFX reads consecutive RGB components using indexed longwords.
    wire dac=address[31:16]==16'h39b1 && address[1:0]==0 &&
             (address[15] || address[13:2]==0);
    wire romcfg=address[31:2]==30'h0e6f0000 && (size==0 ||
                (size==1 && !address[0]) || (size==2 && address[1:0]==0));
    // Four 16 KiB FIFO windows spaced 32 KiB apart, accessed as aligned longwords.
    wire direct=address[31:17]==15'h1cd9 && size==2 && address[1:0]==0;
    wire aligned=size==0 || (size==1 && !address[0]) ||
                 (size==2 && address[1:0]==0);
    wire [31:0] lanes=size==2 ? '1 : size==1 ? 32'hffff : 32'hff;
    wire [4:0] shift={address[1:0],3'b0};
    wire [31:0] enables=lanes << shift;
    wire [31:0] host_data=(wdata << shift) & enables;
    // Bit tests in the VMS driver read individual CSR bytes. Decode
    // the longword first and select the requested lanes on readback.
    // The command register following the CSR reads as zero. This
    // also covers unaligned reads straddling that boundary.
    wire control=address[31:8]==24'h39b000 &&
                 (aligned || (!write && address[7:2]==0 && size!=3));
    wire [7:0] ctl_offset={address[7:2],2'b0};
    wire command_write=valid && write && control && ctl_offset==4;
    wire diagnostic_write=valid && write && control && ctl_offset==12;
    wire queue_reg=control && address[7:0]>=8'h40 && address[7:0]<8'hc0;
    wire [31:0] fifo_q;
`ifdef KA42_SPX_DDR
    reg palette_pending;
    wire palette_wait=valid && dac && !write && address[15:14]==3 && !palette_pending;
    always @(posedge clk) palette_pending<=!reset && palette_wait;
    reg fifo_pending;
    wire fifo_wait=valid && !write && size==2 &&
                   (direct || (queue_reg && address[4:2]==0)) && !fifo_pending;
    always @(posedge clk) fifo_pending<=!reset && fifo_wait;
`else
    wire fifo_wait=0,palette_wait=0;
`endif
    // Each indirect write queues the destination and payload in order.
    // Bit 20 selects the alternate scan port. DECwindows uses it
    // for command launches, including a write to 391001FC. Keep it
    // in the packet along with the FIFO number in bits 23 and 22.
    wire packet=valid && write && size==2 && address[31:24]==8'h39 &&
        ((!address[21] && address[19:16]==0) ||
         address[21:16]==6'h20 || address[21:17]==5'h11);
    reg payload;
    // CVAX can drop valid while servicing a translation or DMA
    // between the two phases of a store. Only advance on a request.
    always @(posedge clk)
        if(reset) payload<=0;
        else if(packet) payload<=!payload;
    wire [15:0] push_port=16'h0040+{9'd0,address[23:22],5'd0};
    wire [31:0] csr,target,value_q;
    wire issue,accepted;
    // TBC packed longword streams. The scan endpoints are inclusive.
    reg stream,upload,armed;
    reg [21:0] src_base,dst_base,stream_ptr;
    reg [15:0] first_x,last_x;
    reg [14:0] remaining;
    reg [15:0] first_y,last_y,rows_left,stride;
    reg [21:0] line_base;
    // A FIFO command may itself start a packed transfer. Consume
    // the TBC command before switching the parser to raw pixels.
    wire queued=issue && accepted;
    wire queued_scan=queued && !target[21];
    wire queued_control=queued && target[21:0]==22'h200004;
    wire [31:0] param_data=queued ? value_q : command_write ? host_data : wdata;
    wire [11:0] param_addr=queued ? target[11:0] : address[11:0];
    wire [16:0] span={1'b0,last_x}-{1'b0,first_x}+1'b1;
    wire [31:0] pixels,framebuffer;
    wire transfer,request,draw_busy;
    // The VAX DDX selects 040A4248 for bitmaps and 848B4208
    // for byte pixels at 21EC. Both can update a single plane.
    // Keep the source word until every group of four pixels commits.
    // Read/modify/write only the selected planes (LSB first).
    reg scan_upload,bitmap_format,bitmap,masked,have_bits,merging;
    reg [31:0] bits,merged,planes;
    reg [2:0] group_index;
    wire merge_step=stream && masked && have_bits && !valid && !request;
    wire pixel_cycle=masked ? merge_step : transfer;
    wire pixel_write=masked ? merging : upload;
    wire [31:0] pixel_data=masked ? merged : pixels;
    wire advance=pixel_cycle && (!masked || merging);
    wire [31:0] expanded={{8{bits[3]}},{8{bits[2]}},{8{bits[1]}},{8{bits[0]}}};
    always @(posedge clk) begin
        if(reset || (diagnostic_write && host_data[4])) begin
            scan_upload<=0; bitmap_format<=0; bitmap<=0; masked<=0; have_bits<=0; merging<=0; planes<='1;
        end else begin
            if(queued_scan && param_addr=='h1fc) scan_upload<=value_q=='h239c;
            if(queued_scan && param_addr=='h1ec) bitmap_format<=value_q[6];
            if(queued_scan && param_addr=='h1f0) planes<=value_q;
            if((queued_control || (command_write && armed)) && |param_data[31:30])
            begin
                bitmap<=queued_control && scan_upload && bitmap_format && param_data[30];
                masked<=queued_control && scan_upload && param_data[30] &&
                        (bitmap_format || !(&planes));
            end
            if(transfer && masked) begin
                bits<=pixels; group_index<=0; have_bits<=1;
            end
            if(merge_step) begin
                merging<=!merging;
                if(!merging) merged<=(framebuffer & ~planes) | ((bitmap ? expanded : bits) & planes);
                else begin
                    bits<=bits>>4;
                    group_index<=group_index+1'b1;
                    if(!bitmap || group_index==7 || remaining==1) have_bits<=0;
                end
            end
        end
    end
    always @(posedge clk) begin
        if(reset) begin
            stream<=0; armed<=0; upload<=0;
            first_x<=0; last_x<=0; src_base<=0; dst_base<=0;
            remaining<=0; stream_ptr<=0;
            first_y<=0; last_y<=0; rows_left<=0; stride<=0; line_base<=0;
        end else if(advance) begin
            if(remaining!=1) begin
                stream_ptr<=stream_ptr+4;
                remaining<=remaining-1'b1;
            end else if(rows_left!=0) begin
                rows_left<=rows_left-1'b1;
                remaining<=span[16:2];
                line_base<=line_base+{6'd0,stride};
                stream_ptr<=line_base+{6'd0,stride};
            end else stream<=0;
        end else if(queued || command_write || diagnostic_write || (valid && write && size==2)) begin
            // DDX uses E300 for packed inclusive X/Y endpoints on
            // both 214D downloads and 239C uploads, with origin zero.
            if(queued_scan && target[15:0]=='he300) begin
                first_x<=0; first_y<=0;
                last_x<=value_q[15:0]; last_y<=value_q[31:16];
            end
            if(queued_scan && param_addr=='h1fc && value_q=='h214d)
                src_base<=dst_base;
            if(queued_scan || (!queued && (address[31:12]==20'h39702 || address[31:12]==20'h39302)))
                case(param_addr)
                    12'h1d0,12'h3d0: first_x<=param_data[31:16];
                    12'h1d4,12'h3d4: first_y<=param_data[31:16];
                    12'h1d8,12'h3d8: last_x<=param_data[31:16];
                    12'h1dc,12'h3dc: last_y<=param_data[31:16];
                    12'h1e0,12'h3e0,12'h7b8: dst_base<=param_data[21:0];
                    12'h1e4,12'h3e4: src_base<=param_data[21:0];
                    12'h1e8,12'h3e8: stride<=param_data[15:0];
                    // A queued setup must leave the parser running
                    // until it consumes the following TBC command.
                    12'h1fc: armed<=!queued && (param_data=='h23a2 || param_data=='h239c ||
                                               param_data=='h201e || param_data=='h201f);
                    default: ;
                endcase
            if((queued_control || (command_write && armed)) && |param_data[31:30]) begin
                stream<=span[16:2]!=0 && span[1:0]==0;
                upload<=param_data[30];
                stream_ptr<=param_data[30] ? dst_base : src_base;
                line_base<=param_data[30] ? dst_base : src_base;
                rows_left<=queued && last_y>=first_y ? last_y-first_y : 0;
                remaining<=span[16:2];
                armed<=0;
            end
            if(diagnostic_write && host_data[4]) begin armed<=0; stream<=0; end
        end
    end
`ifdef KA42_SPX_DDR
    wire [47:0] counters;
    // Cycle the recent command history through page seven. The
    // monitor only samples queue writes, never CPU main memory.
    reg [39:0] history[0:255];
    reg [7:0] writer,reader;
    reg [39:0] event_q;
    reg last_page;
    always @(posedge clk) begin
        event_q<=history[reader];
        last_page<=s_page==7;
        if(reset) begin writer<=0; reader<=0; end
        else begin
            if(last_page && s_page!=7) reader<=reader+1'b1;
            if(packet || (valid && write && control && ctl_offset!=24)) begin
                history[writer]<=packet ? (payload ? {8'hfe,wdata} : {8'hfd,address}) :
                                          {address[7:0],host_data};
                writer<=writer+1'b1;
            end
        end
    end
    reg [31:0] last_control,last_command;
    always @(posedge clk) begin
        if(command_write || queued_control) last_control<=param_data;
        if(queued_scan && param_addr=='h1fc) last_command<=value_q;
    end
    always @* case(s_page)
        4: s_sample={csr[23:16],csr[9:8],csr[1:0],armed,stream,upload,request,last_control};
        5: s_sample={issue,accepted,remaining,rows_left,last_command[14:0]};
        6: s_sample={target[23:0],value_q[23:0]};
        7: s_sample={reader,event_q};
        default: s_sample=counters;
    endcase
`endif
    wire [15:0] watermark;
    spx_fifo queues(
`ifdef KA42_SPX_DDR
                    s_page[1:0],counters,
`endif
                    clk,reset,packet || (valid && !fifo_wait && size==2 && (direct || queue_reg)),write,direct,
                    diagnostic_write,
                    packet ? push_port : {address[16:15],address[13:0]},
                    packet && !payload ? {7'd0,address[24:0]} : queued_control ? value_q : control ? host_data : wdata,fifo_q,
                    command_write || queued_control,csr,watermark,issue,target,value_q,accepted,
                    armed,stream,upload,!valid && !request && !have_bits,transfer,pixels,framebuffer);
    wire timing=address[31:7]==25'h736002 && (size==0 ||
                (size==1 && !address[0]) || (size==2 && address[1:0]==0));
    wire [31:0] timing_q;
    wire finish;
    wire [10:0] refresh_line;
    spx_timing #(.CLOCKS_PER_US(CLOCKS_PER_US)) raster(clk,reset,
        valid && timing && size!=3,write,{address[6:2],2'b0},
        wdata << {address[1:0],3'b0},lanes << {address[1:0],3'b0},timing_q,frame,finish,refresh_line);
    // TBC interrupt status is write-one-to-clear. Keep the transfer
    // event latched until acknowledged, independent of the enable mask.
    reg transfer_done;
    always @(posedge clk)
        if(reset || (advance && remaining==1 && rows_left==0) ||
           (valid && write && address==32'h39b00014 && wdata[0] && !stream))
            transfer_done<=1;
        else if(valid && write && address==32'h39b00018 && wdata[0]) transfer_done<=0;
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
    // SPGFX probes 80 longwords per bank. The A000 aperture
    // returns the one's complement of the stored pattern.
    // ScanProc parameter banks. GEBDRIVER accesses E7B0 directly
    // on shutdown. FIFO packets use the same offsets in the 39xx
    // aperture. Keep the two banks and the 3xx/7xx pages distinct.
    function automatic parameter_page(input [15:8] a);
        parameter_page=(a[15:12]==13 || a[15:12]==14) &&
                       (a[11:8]==3 || a[11:8]==7);
    endfunction
    wire params=address[31:16]==16'h3930 && parameter_page(address[15:8]) && aligned;
    wire queued_param=queued_scan && parameter_page(target[15:8]);
    wire [7:0] param_index=queued_param ? {target[13],target[10],target[7:2]} :
                                        {address[13],address[10],address[7:2]};
    wire [3:0] param_mask=queued_param ? 4'hf : {enables[24],enables[16],enables[8],enables[0]};
    wire [31:0] param_word=queued_param ? value_q : host_data;
    // Separate lanes give Quartus 17 one full-width write per RAM.
    // An indexed part-select on a single array inferred 8192 flops.
    wire [31:0] param_q;
    genvar lane;
    generate for(lane=0;lane<4;lane=lane+1) begin: parameter_bytes
        reg [7:0] bytes[0:255];
        always @(posedge clk)
            if((queued_param || (valid && write && params)) && param_mask[lane])
                bytes[param_index]<=param_word[8*lane+:8];
`ifdef KA42_SPX_DDR
        reg [7:0] result;
        always @(posedge clk) result<=bytes[param_index];
        assign param_q[8*lane+:8]=result;
`else
        assign param_q[8*lane+:8]=bytes[param_index];
`endif
    end endgenerate
`ifdef KA42_SPX_DDR
    reg param_pending;
    wire param_wait=valid && params && !write && !param_pending;
    always @(posedge clk) param_pending<=!reset && param_wait;
`else
    wire param_wait=0;
`endif
    wire scratch=address[31:20]==12'h393 &&
        (address[15:9]==7'h30 || address[15:9]==7'h50) &&
        address[8:2]<7'd80 && address[1:0]==0 && size==2;
    wire [9:0] scratch_index={address[18:16],address[8:2]};
    reg [31:0] scratch_ram[0:1023];
    always @(posedge clk)
        if(valid && write && scratch) scratch_ram[scratch_index]<=wdata;
`ifdef KA42_SPX_DDR
    reg [31:0] scratch_out;
    reg scratch_pending;
    wire scratch_wait=valid && scratch && !write && !scratch_pending;
    always @(posedge clk) begin
        scratch_out<=scratch_ram[scratch_index];
        scratch_pending<=!reset && scratch_wait;
    end
`else
    wire scratch_wait=0;
    wire [31:0] scratch_out=scratch_ram[scratch_index];
`endif
    wire [31:0] scratch_q=scratch_out ^ {32{address[15]}};
    // The refresh probe looks for movement between successive reads.
    // Use the internal raster line as a provisional refresh counter.
    wire refresh=address==32'h393031a8;
    // The workstation driver changes the write mode with MOVB at
    // 316E. Preserve the read mode and the other unselected bytes.
    wire cmdalt=aligned && address[31:2]==30'h0e4c0c5b;
    reg [31:0] alternate;
    reg [31:0] int_mask,format_cp,format_gf;
    // The server can enable a threshold after the queue has drained.
    // Latch the rising condition including enable, then allow W1C
    // without immediately reasserting at the same occupancy.
    wire [15:0] thresholds=watermark & int_mask[23:8];
    reg [15:0] previous_thresholds,threshold_pending;
    wire [15:0] threshold_clear=valid && write && control && ctl_offset==24 ?
                               host_data[23:8] : 16'd0;
    always @(posedge clk) begin
        previous_thresholds<=reset ? 16'd0 : thresholds;
        threshold_pending<=reset ? 16'd0 :
            (threshold_pending & ~threshold_clear) | (thresholds & ~previous_thresholds);
    end
    wire [31:0] acc_data;
    reg [31:0] ctl_data;
    always @* case(ctl_offset)
        'h00: ctl_data=csr | {20'd0,stream,stream && upload,10'd0};
        'h10: ctl_data=format_cp;
        'h14: ctl_data=int_mask;
        'h18: ctl_data=(draw_busy ? 0 : acc_data) | {8'd0,threshold_pending,8'd0} | {27'd0,vblank,2'b0,transfer_done};
        'h20: ctl_data=format_gf;
        default: ctl_data=0;
    endcase
    // The TBC and the scan processor have distinct KA42 vectors.
    // Sending an ordinary blanking event to the scan error handler
    // causes GEBDRIVER to reset the display during server startup.
    wire interrupting=|(int_mask[4:3] & vblank) ||
                      |(int_mask[23:8] & threshold_pending);
    reg previous,previous_scan;
    always @(posedge clk) begin
        previous<=!reset && interrupting;
        previous_scan<=!reset && scan_pending;
    end
    assign irq=interrupting && !previous;
    assign scan_irq=scan_pending && !previous_scan;
    wire rmask=aligned && address[31:2]==30'h0e4c0c5d;
    wire wmask=aligned && address[31:2]==30'h0e4c0c5c;
    reg [31:0] rdmask,wrmask;
`ifdef KA42_SPX_DDR
    wire [31:0] raw;
`else
    wire [31:0] raw={ram[offset+22'd3],ram[offset+22'd2],ram[offset+22'd1],ram[offset]};
`endif
    // Plane masks repeat at each longword, including across a boundary.
    wire [31:0] marked=!(|alternate[17:16]) ? wdata : wdata & 32'({wrmask,wrmask} >> {address[1:0],3'b0});
    wire [31:0] fbdata=!(|alternate[25:24]) ? raw : raw & 32'({rdmask,rdmask} >> {address[1:0],3'b0});
    wire acc_ready,acc_req,acc_store,draw_req,draw_store,draw_wide;
    wire [21:0] acc_ptr,draw_ptr;
    wire [7:0] acc_value,draw_value;
    assign request=draw_busy ? draw_req : acc_req;
    wire store=draw_busy ? draw_store : acc_store;
    wire [21:0] ptr=draw_busy ? draw_ptr : acc_ptr;
    wire [7:0] value=draw_busy ? draw_value : acc_value;
    wire grant=!(valid && fb);
`ifdef KA42_SPX_DDR
    assign framebuffer=raw;
    wire cpu_fb=valid && fb && size!=3;
    wire wide;
    wire [63:0] copy_result;
    reg [63:0] copy_data;
    always @(posedge clk)
        if(wide && grant && request && !store) copy_data<=copy_result;
    ka42_spx_memory memory(.clk(s_sys),.reset(reset),.commit(s_commit),
        .request(cpu_fb || request || pixel_cycle),.store(pixel_cycle ? pixel_write : cpu_fb ? write : store),
        .offset(pixel_cycle ? stream_ptr : cpu_fb ? offset : ptr),
        .size(pixel_cycle ? 2'd2 : cpu_fb ? size : (wide || draw_wide) ? 2'd3 : 2'b0),
        .copy_data(draw_wide ? {8{draw_value}} : copy_data),.copy_result(copy_result),
        .data(pixel_cycle ? pixel_data : cpu_fb ? marked : {24'b0,value}),.result(raw),.stall(s_wait),
        .busy(s_busy),.valid(s_valid),.din(s_din),.rd(s_rd),.wr(s_wr),
        .addr(s_addr),.dout(s_dout),.be(s_be));
    wire [7:0] sample=raw[7:0];
    wire [7:0] pen=s_index;
`else
    assign framebuffer={ram[stream_ptr+22'd3],ram[stream_ptr+22'd2],
                        ram[stream_ptr+22'd1],ram[stream_ptr]};
    wire [7:0] sample=ram[ptr];
    wire [10:0] line=y+{origin,3'b0};
    wire [21:0] scan={1'b0,line,10'b0}+{3'b0,line,8'b0}+{11'b0,x};
    wire [7:0] pen=ram[scan];
`endif
    spx_draw drawing(clk,reset,queued_scan,target[15:0],value_q,grant,sample,
        draw_busy,draw_req,draw_store,draw_wide,draw_ptr,draw_value);
    wire dispatch=!draw_busy && issue && !valid && !target[21];
    assign accepted=!draw_busy && !valid && (target[21:20]==2 || (dispatch && acc_ready));
    ka42_spx accelerator(clk,reset,valid || dispatch,write || dispatch,
        dispatch ? {20'h39302,target[11:0]} : address,
        dispatch ? value_q : wdata,dispatch ? 2'd2 : size,acc_ready,
        acc_data,acc_req,acc_store,acc_ptr,acc_value,grant && !draw_busy,
`ifdef KA42_SPX_DDR
        wide,
`endif
        sample);
    wire [7:0] dac_data;
    wire [23:0] colour;
    // The 8-plane scanout table follows the 1280 x 1024 framebuffer.
    // DECwindows supplies an address, BGR payload and ScanProc store.
    // Model the palette effect on command retirement. The other table
    // fields and the precise blanking interval of reload are unknown.
    localparam [21:0] TABLE_BASE=1280*1024+32;
    reg [21:0] table_addr;
    reg [31:0] table_word;
    wire [21:0] delta=table_addr-TABLE_BASE;
    // Entries occupy three 16-byte units. For unit offsets 0..767,
    // 2731 * (3*n) = 8192*n + n, so the low bits must equal n.
    wire [20:0] scaled=delta[13:4]*12'd2731;
    wire colour_store=queued_scan && target[15:0]==16'h21fc && value_q==32'h239c &&
                      table_word[31:24]==7 && delta<12288 && delta[3:0]==0 &&
                      scaled[12:0]=={5'd0,scaled[20:13]};
    always @(posedge clk)
        if(reset) begin table_addr<=0; table_word<=0; end
        else if(queued_scan) case(target[15:0])
            16'h0234: table_addr<=value_q[21:0];
            16'h0238: table_word<=value_q;
            16'h21fc: if(value_q==32'h239c) table_addr<=table_addr+22'd48;
            default: ;
        endcase
    spx_bt459 ramdac(
`ifdef KA42_SPX_DDR
                      s_pixel,
`endif
                      clk,reset,valid && dac && !palette_wait && size!=3,write,
                      colour_store,scaled[20:13],{table_word[7:0],table_word[15:8],table_word[23:16]},
                      address[15:14],
                      wdata[7:0],dac_data,x,y,pen,colour);
`ifdef KA42_SPX_DDR
    assign rgb=colour;
`else
    assign rgb=x<1280 && y<1024 ? colour : 24'd0;
`endif
    assign wait_request=param_wait || palette_wait || (packet && !payload) || scratch_wait || fifo_wait || valid && size!=3 && (address[31:20]==12'h393 || address[31:20]==12'h397) && address[15:12]==4'h2 &&
                        !scan_status && !acc_ready;
    assign ready=!param_wait && !palette_wait && !scratch_wait && !fifo_wait && size!=3 && ((packet && payload) || fb || params || scratch || direct || refresh || timing || control || cmdalt || scan_status || dac || romcfg || rmask || wmask || acc_ready);
    assign rdata=lanes & (refresh ? {21'd0,refresh_line} : params ? param_q >> shift : scratch ? scratch_q : timing ? timing_q >> {address[1:0],3'b0} : direct ? fifo_q : fb ? fbdata : control ? (queue_reg ? fifo_q : ctl_data) >> shift :
                 cmdalt ? alternate >> shift :
                 scan_status ? ((draw_busy || request ? 32'd0 : 32'h200) >> {address[1:0],3'b0}) : dac ? {24'd0,dac_data} :
                 romcfg ? {1'b1,!scan_pending,30'h202} >> {address[1:0],3'b0} : rmask ? rdmask >> shift : wmask ? wrmask >> shift : acc_data);
    always @(posedge clk) begin
        if (reset) begin
            alternate<=0; rdmask<='1; wrmask<='1;
            int_mask<=0; format_cp<=0; format_gf<=0;
        end
        else begin
            if (valid && write) begin
                if (cmdalt) alternate<=(alternate & ~enables) | host_data;
                if (rmask) rdmask<=(rdmask & ~enables) | host_data;
                if (wmask) wrmask<=(wrmask & ~enables) | host_data;
                if (control) case(ctl_offset)
                    'h10: format_cp<=(format_cp & ~enables) | host_data;
                    // Four FIFO nibbles and the five low CP sources.
                    // Reserved bits read as zero on SPGFX V1.3.
                    'h14: int_mask<=((int_mask & ~enables) | host_data) & 32'h00ffff1f;
                    'h20: format_gf<=(format_gf & ~enables) | host_data;
                    default: ;
                endcase
            end
`ifndef KA42_SPX_DDR
            if (valid && fb && write && size!=3) begin
                ram[offset]<=marked[7:0];
                if (size>=1) ram[offset+22'd1]<=marked[15:8];
                if (size==2) begin
                    ram[offset+22'd2]<=marked[23:16];
                    ram[offset+22'd3]<=marked[31:24];
                end
            end
            if (pixel_cycle && pixel_write) begin
                ram[stream_ptr]<=pixel_data[7:0];
                ram[stream_ptr+22'd1]<=pixel_data[15:8];
                ram[stream_ptr+22'd2]<=pixel_data[23:16];
                ram[stream_ptr+22'd3]<=pixel_data[31:24];
            end
            if (request && grant && store) ram[ptr]<=value;
`endif
        end
    end
    wire _unused_target=&{1'b0,draw_wide,target[31:22],target[19:12]};
endmodule
