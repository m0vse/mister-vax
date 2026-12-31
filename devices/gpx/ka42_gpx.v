// VS40X-PA 8PLN register block. Offsets below are bytes on the KA42 bus.
// The host supplies a frame pulse. VRAM and the drawing engine are separate
// from the 128 KiB of banked FIFO RAM.
module ka42_gpx(
`ifdef KA42_GPX
    input wire g_sys,g_commit,g_pixel,g_busy,g_valid,
    input wire [63:0] g_din,
    input wire [8:0] g_index,
    output wire [23:0] g_colour,
    output wire g_wait,g_rd,g_wr,
    output wire [17:0] g_addr,
    output wire [63:0] g_dout,
    output wire [10:0] g_origin,
    output wire [15:0] g_command,g_cx,g_cy,
    output wire [511:0] g_sprite,
    input wire [2:0] g_page,
    output wire [47:0] g_sample,
`endif
    input wire clk, reset, valid, write,
    input wire [31:0] address, wdata,
    input wire [1:0] size,
    input wire frame,
    output wire ready,
    output wire [31:0] rdata,
    output wire irq, fifo_irq
);
    wire [15:0] a = address[15:0];
    wire selected = address[31:16]==16'h3c00 && size!=3;
    assign ready = selected;
    wire access = valid && selected;
    wire wr = access && write;
    wire [15:0] data = wdata[15:0];
    wire [15:0] mask = size==0 ? (a[0] ? 16'hff00 : 16'h00ff) : 16'hffff;
    wire [15:0] aligned = size==0 && a[0] ? {data[7:0],8'b0} : data;
    wire [15:0] value;

    // The colour board maps the same DC503 registers at word spacing.
    wire cursor_test_n,cursor_ready;
    wire [15:0] cursor_cmd,cursor_x,cursor_y;
    wire [511:0] sprite;
    ka42_cursor cursor(.clk(clk),.reset(reset),.valid(access && a[15:5]==11'h20),
        .write(write),.address({26'h803c00,a[4:1],2'b0}),.data(data),.size(size),
        .ready(cursor_ready),.command(cursor_cmd),.eof(frame),.test_n(cursor_test_n),
        .cursor_x(cursor_x),.cursor_y(cursor_y),.image(sprite));

    // Bt458 palette, control and overlay address/data ports.
    reg [7:0] dac_addr;
    reg [1:0] channel;
`ifndef KA42_GPX
    reg [7:0] rgb[0:791];
`endif
    reg [7:0] control[0:7];
    wire [1:0] port_id = a[2:1];
    wire [8:0] entry_id = port_id==3 ? {6'd32,dac_addr[2:0]} : {1'b0,dac_addr};
`ifdef KA42_GPX
    wire [7:0] cpu_rgb;
    wire [7:0] dac_data = port_id==0 ? dac_addr : port_id==2 ?
                          control[dac_addr[2:0]] : cpu_rgb;
`else
    wire [9:0] component_id = {entry_id,1'b0}+{1'b0,entry_id}+{8'd0,channel};
    wire [7:0] dac_data = port_id==0 ? dac_addr : port_id==2 ?
                          control[dac_addr[2:0]] : rgb[component_id];
`endif
    always @(posedge clk) begin
        if (reset) begin
            dac_addr<=0;
            channel<=0;
        end else if (access && a[15:8]==3 && !a[0]) begin
            case (port_id)
                0: if (write) begin dac_addr<=data[7:0]; channel<=0; end
                2: begin
                    if (write) control[dac_addr[2:0]]<=data[7:0];
                    dac_addr<={5'd0,dac_addr[2:0]+3'd1};
                end
                default: begin
`ifndef KA42_GPX
                    if (write) rgb[component_id]<=data[7:0];
`endif
                    if (channel==2) begin
                        channel<=0;
                        dac_addr<=port_id==3 ? {5'd0,dac_addr[2:0]+3'd1} : dac_addr+1'b1;
                    end else channel<=channel+1'b1;
                end
            endcase
        end
    end

    // FIFO compression controller. Four banks of 16K words.
`ifndef KA42_GPX
    reg [15:0] fifo[0:65535];
`endif
    reg [15:0] csr, fcsr, threshold, put, get;
    reg [7:0] intcsr;
    reg prev_fifo;
    wire pixel_done;
    wire fifo_level=(intcsr[7] && intcsr[6]) || (intcsr[1] && intcsr[0]);
    assign fifo_irq=fifo_level && !prev_fifo;
    always @(posedge clk) prev_fifo<=!reset && fifo_level;
    wire [15:0] fifo_addr = {csr[1:0],a[14:1]};
    // The last 16K words are outside the circular queue.
    wire [15:0] used = put-get+(put<get ? 16'hc000 : 16'd0);
    reg [15:0] fcc_data;
    wire [3:0] fcc_index = a[4:1];
    // The FCC control and interrupt registers form a longword pair.
    wire pair=fcc_index==0 && size==2;
    wire [7:0] irq_data=pair ? wdata[23:16] : data[7:0];
    wire [7:0] irq_update=(intcsr & ~irq_data & 8'h81) | (irq_data & 8'h42);
    reg loading, drawing;
    wire adp_request;
    wire pack_take,pack_push,pack_empty;
    wire [15:0] pack_data;
    wire btp=csr[10:9]==2;
    // Display lists can branch into template RAM, pull an argument
    // from the queue and resume at the next template word.
    reg [12:0] template_pc;
    reg [13:0] remaining;
    reg literal, argument, indirect_jump;
    wire ptb=csr[10:9]==3;
    reg upper_byte;
    wire decompress=ptb && csr[12:11]==3;
    wire [3:0] decoded;
    wire pop,pixel_valid;
    wire sink=loading && adp_request && !access;
    wire [15:0] host_word,token,fifo_next,fifo_low;
    gpx_unpack unpacker(clk,reset,decompress,used!=0,sink,host_word,pop,pixel_valid,decoded);
    wire pump=ptb && (decompress ? pixel_valid : used!=0) && sink;
    wire advance=decompress ? pop : pump && (!csr[8] || upper_byte);
    always @(posedge clk)
        if (reset || !ptb) upper_byte<=0;
        else if (pump) upper_byte<=csr[8] && !upper_byte;

    wire [15:0] unpacked_word=decompress ? {12'd0,decoded} : csr[8] ? {8'b0,upper_byte ? host_word[15:8] : host_word[7:0]} : host_word;
    wire list=csr[10:9]==1;
    wire from_fifo=argument || template_pc<64;
    wire [15:0] list_address=from_fifo ? get : {3'b110,template_pc};
    wire consume=list && !drawing && (!from_fifo || used!=0) && !access;
    wire payload=literal || remaining!=0;
    wire control_word=token[15] && !payload && !indirect_jump;
    wire jump_address=indirect_jump || (!payload && token[15:13]==2);
    wire stream=!payload && !indirect_jump && token[15:13]==3;
    wire list_write=consume && !jump_address && !stream &&
                    (!control_word || (!token[14] && !token[11]));
    always @(posedge clk) begin
        if (reset || !list) begin
            template_pc<=0; remaining<=0; literal<=0; argument<=0; indirect_jump<=0;
        end else if (consume) begin
            literal<=control_word && token[12] && !token[11];
            argument<=control_word && token[13] && !token[11];
            indirect_jump<=control_word && token[11];
            if (jump_address) template_pc<=token[12:0];
            else if (stream) begin
                remaining<=14'h2000-{1'b0,token[12:0]};
                template_pc<=0;
            end else if (!from_fifo) template_pc<=template_pc+1'b1;
            if (remaining!=0) remaining<=remaining-1'b1;
        end
    end
`ifdef KA42_GPX
    // A common synchronous read port serves the CPU, display list and PTB.
    // Longword stores use both halves of one aligned RAM word.
    wire fifo_cpu=access && a[15];
    wire [15:0] faddr=fifo_cpu ? fifo_addr : list ? list_address : get;
    wire [15:0] fwaddr=pack_push ? put : fifo_addr;
    wire [31:0] fwdata=pack_push ? {2{pack_data}} :
                         size==2 ? wdata : {2{aligned}};
    wire [3:0] fbytes=pack_push ? (put[0] ? 4'hc : 4'h3) :
                       size==2 ? 4'hf : {2'd0,mask[15],mask[7]} << {fifo_addr[0],1'b0};
    wire fw=g_commit && !reset && (pack_push || (fifo_cpu && write));
    reg [31:0] fq;
    genvar lane;
    generate for (lane=0;lane<4;lane=lane+1) begin : queue
        reg [7:0] bytes[0:32767];
        always @(posedge g_sys) begin
            if (fw && fbytes[lane]) bytes[fwaddr[15:1]]<=fwdata[lane*8+:8];
            fq[lane*8+:8]<=bytes[faddr[15:1]];
        end
    end endgenerate
    assign fifo_next=fq[31:16];
    assign fifo_low=faddr[0] ? fifo_next : fq[15:0];
    assign token=fifo_low;
    assign host_word=fifo_low;
    reg prefetched;
    always @(posedge g_sys) prefetched<=!reset && !g_commit;
    wire fifo_wait=!prefetched && ((fifo_cpu && !write) || consume || (ptb && used!=0));
`else
    assign host_word=fifo[get];
    assign token=fifo[list_address];
    assign fifo_next=fifo[fifo_addr+1'b1];
    assign fifo_low=fifo[fifo_addr];
`endif
    wire [15:0] upper=a[15] ? fifo_next :
                      a[15:8]==2 && pair ? {8'b0,intcsr} : 16'b0;
    assign rdata = {size==2 ? upper : 16'b0,value & mask} >> {a[0],3'b0};
    always @* case (fcc_index)
        0: fcc_data=16'h8000 | csr | (cursor_test_n ? 0 : 16'h0040) | (adp_request ? 16'h2000 : 0);
        1: fcc_data={8'b0,intcsr};
        2: fcc_data=fcsr | ((((list || ptb) && used<=threshold) || (btp && used>=threshold)) ? 16'h4000 : 0) | (used==0 ? 16'h0080 : 0) |
                    (put<get ? 16'h0004 : 0) | (used==16'hbfff ? 16'h8000 : 0);
        3: fcc_data=used;
        4: fcc_data=threshold;
        6: fcc_data=put;
        7: fcc_data=get;
        default: fcc_data=0;
    endcase
    always @(posedge clk) begin
        if (reset) begin
            csr<=0; fcsr<=0; threshold<=0; put<=0; get<=0; intcsr<=0;
        end else if (advance || (consume && from_fifo)) begin
            if (used<=threshold+1'b1) intcsr[7]<=1;
            get<=get==16'hbfff ? 0 : get+1'b1;
        end else if (pack_push) begin
`ifndef KA42_GPX
            fifo[put]<=pack_data;
`endif
            put<=put==16'hbfff ? 0 : put+1'b1;
            if (used>=threshold) intcsr[7]<=1;
        end else if (wr && a[15]) begin
`ifndef KA42_GPX
            if (size==2) fifo[fifo_addr+1'b1]<=wdata[31:16];
            if (mask[7]) fifo[fifo_addr][7:0]<=aligned[7:0];
            if (mask[15]) fifo[fifo_addr][15:8]<=aligned[15:8];
`endif
        end else if (wr && a[15:8]==2) begin
            case (fcc_index)
                0: begin
                    csr<=data & 16'h5f83;
                    if (pair) intcsr<=irq_update;
                    // A new pixel transfer owns the completion latch.
                    // Never deliver the previous operation's event when
                    // GAA starts a transfer and enables IRQ in one write.
                    if (data[10]) intcsr[0]<=0;
                    if (data[14]) intcsr[7]<=1;
                    else if (data[10:9]==0) intcsr[7]<=0;
                end
                1: intcsr<=irq_update;
                2: fcsr<=data;
                4: threshold<=data;
                6: begin
                    put<=data;
                    if (size==2) begin
                        get<=wdata[31:16];
                        intcsr[7]<=data-wdata[31:16]==threshold;
                    end else if (list && data!=get) begin
                        // VMS resets both pointers, publishes a list with
                        // PUT, then enables interrupts. Discard the empty
                        // event from the reset when a new batch arrives.
                        intcsr[7]<=0;
                    end
                end
                7: get<=data;
                default: ;
            endcase
        end
        // Pixel completion is latched even when the threshold interrupt
        // is masked. A new completion wins over simultaneous W1C.
        if (!reset && pixel_done) intcsr[0]<=1;
    end

    // Dragon address processor. Register zero is the indirect address port.
    reg [15:0] adp[0:63];
    reg [5:0] index;
    wire indirect = a[7:1]==0;
    wire [5:0] regno = pump ? 7 : list_write ? (remaining!=0 ? 6'd7 : index) : indirect ? index : a[6:1];
    wire full_word = index==7 || index==12;
    wire set_index = list_write ? control_word : indirect && !full_word && data[15];
    wire [15:0] operand = pump ? unpacked_word : list_write ? token : indirect && !full_word ? data & 16'h3fff : data;
    wire adp_access = access && a[15:7]==0;
    wire adp_write = pump || (list_write || (adp_access && write)) && !set_index;
    wire command = adp_write && (regno==8 || regno==10);
    reg [15:0] events;
    reg [15:0] id_bus;
    reg id_full;
    // Each Viper operates on a 16-pixel word in one plane. The DDR
    // and simulation stores expose the same eight-plane group.
    reg [15:0] planes[0:7][0:23];
    reg [7:0] update_mask;
    reg [15:0] op;
    reg [13:0] xpos,ypos;
    wire [10:0] x=xpos[10:0],y=ypos[10:0];
    reg [11:0] nx,ny;
    reg reading;
    wire load_word=loading && adp_write && regno==7;
    reg [15:0] packed_bits;
    // Down-scroll advances the display origin while preserving the
    // scroll window. The backing store moves the window to compensate.
    reg [10:0] origin;
    reg scroll_pending;
    wire scroll=frame && scroll_pending;
    wire [10:0] next_origin=origin+(adp[20][12] ? adp[20][10:0] : 11'd0);
    wire [16:0] dest={y+origin,x[9:4]};
    wire [47:0] scroll_mode;
    wire [127:0] fill;
    genvar v;
    generate for (v=0;v<8;v=v+1) begin : scroll_registers
        assign scroll_mode[v*6+:6]=planes[v][2][5:0];
        assign fill[v*16+:16]=planes[v][11];
    end endgenerate
    always @(posedge clk) begin
        if (reset) begin origin<=0; scroll_pending<=0; end
        else begin
            if (scroll) begin origin<=next_origin; scroll_pending<=0; end
            if (adp_write && regno==19) origin<=operand[10:0];
            if (adp_write && regno==20) scroll_pending<=1;
        end
    end
    wire [127:0] pixels, source_pixels;
    // Snapshot the indexed origin for a whole operation, including rows
    // that straddle a frame pulse and a change of the index registers.
    reg [13:0] x0;
    reg [10:0] y0,src_x,src_y;
    reg [11:0] width;
    wire [13:0] dx=adp[36][13:0]+(adp[9][6] ? adp[23][13:0] : 14'd0);
    wire [13:0] dy=adp[37][13:0]+(adp[9][6] ? adp[24][13:0] : 14'd0);
    wire [10:0] ax=adp[34][10:0]+(adp[9][5] ? adp[23][10:0] : 11'd0);
    wire [10:0] ay=adp[35][10:0]+(adp[9][5] ? adp[24][10:0] : 11'd0);
    // Axis-aligned vectors can run in either direction. A vertical
    // fast vector with a unit horizontal slow vector is a column.
    wire column=adp[38]==0 && adp[39]!=0;
    wire [13:0] vx=column ? adp[40][13:0] : adp[38][13:0];
    wire [13:0] vy=column ? adp[39][13:0] : adp[41][13:0];
    wire [11:0] xcount=vx[13] ? 12'(-vx) : vx[11:0];
    wire [11:0] ycount=vy[13] ? 12'(-vy) : vy[11:0];
    reg reverse_x,reverse_y;
    wire [10:0] tile_xmask=(11'd4 << adp[46][2:0])-1'b1;
    wire [10:0] tile_ymask=(11'd4 << adp[46][6:4])-1'b1;
    wire [10:0] sx=op[12] ? adp[44][10:0]+(x & tile_xmask) : src_x+x-x0[10:0];
    wire [10:0] sy=op[12] ? adp[45][10:0]+(y & tile_ymask) : src_y+y-y0+origin;
    reg [127:0] result;
    reg [7:0] pixel;
    // Split at either word boundary so the DDR store needs only one
    // source read even when source and destination are misaligned.
    wire [4:0] dest_room=reverse_x ? {1'b0,x[3:0]}+1'b1 : 5'd16-{1'b0,x[3:0]};
    wire [4:0] src_room=reverse_x ? {1'b0,sx[3:0]}+1'b1 : 5'd16-{1'b0,sx[3:0]};
    wire [4:0] room=drawing && |op[12:11] && src_room<dest_room ? src_room : dest_room;
    wire [11:0] span=loading && !op[6] ? 12'd1 : reading ? 12'd16 : {7'd0,room};
    wire [4:0] count=nx<span ? nx[4:0] : span[4:0];
    wire [3:0] first_lane=reading ? 0 : reverse_x ? x[3:0]-count[3:0]+1'b1 : x[3:0];
    wire [15:0] lanes=(16'hffff >> (5'd16-count)) << first_lane;
    // DECwindows programs adjacent rectangles with a shared boundary.
    // Compare signed logical coordinates before the display origin and
    // VRAM wrap. Only the destination mask changes, never the stream.
    wire signed [9:0] group_x=xpos[13:4];
    wire signed [9:0] min_group=adp[27][13:4],max_group=adp[28][13:4];
    wire [15:0] left_mask=group_x<min_group ? 0 :
                          group_x==min_group ? 16'hffff << adp[27][3:0] : 16'hffff;
    wire [15:0] right_mask=group_x>max_group ? 0 :
                           group_x==max_group ? ~(16'hffff << adp[28][3:0]) : 16'hffff;
    wire in_rows=$signed(ypos)>=$signed(adp[29][13:0]) &&
                 $signed(ypos)<$signed(adp[30][13:0]);
    wire [15:0] write_lanes=in_rows ? lanes & left_mask & right_mask : 16'd0;
    wire [3:0] shift=sx[3:0]-x[3:0];
    integer plane;
    reg [15:0] src,old,logic_result,enable,broadcast,local_word,source_word;
    reg [6:0] fn;
    reg [2:0] sender;
    reg [1:0] route;
    wire [4:0] source_csr={2'b10,op[2],1'b0,op[12]};
    always @* begin
        sender=0;
        for (plane=0;plane<8;plane=plane+1)
            if (update_mask[plane] && planes[plane][source_csr][4])
                sender=plane[2:0];
        broadcast=16'({2{source_pixels[sender*16+:16]}} >> shift);
        result=pixels;
        packed_bits=0;
        pixel=0;
        for (plane=0;plane<8;plane=plane+1) begin
            old=pixels[plane*16+:16];
            if (update_mask[plane]) packed_bits=packed_bits |
                16'({source_pixels[plane*16+:16],old} >> x[3:0]);
            pixel[plane]=old[x[3:0]];
            fn=planes[plane][{3'b001,op[5:4]}][6:0];
            local_word=16'({2{source_pixels[plane*16+:16]}} >> shift);
            route=0;
            source_word=local_word;
            if (|op[12:11]) begin
                route=planes[plane][source_csr][3:2];
                if (planes[plane][source_csr][1:0]!=0) begin
                    route=planes[plane][source_csr][1:0];
                    source_word=broadcast;
                end
            end
            src=(route==1 ? source_word : planes[plane][10]) ^ {16{!fn[6]}};
            logic_result=({16{fn[0]}} & ~old & ~src) |
                         ({16{fn[1]}} & ~old &  src) |
                         ({16{fn[2]}} &  old & ~src) |
                         ({16{fn[3]}} &  old &  src);
            enable=write_lanes & ((route==2 ? source_word : planes[plane][8]) ^ {16{fn[4]}}) &
                           ((route[1] ? source_word : planes[plane][9]) ^ {16{fn[5]}});
            if (loading && !op[6] && update_mask[plane] && write_lanes[x[3:0]])
                result[plane*16+int'(x[3:0])]=operand[plane];
            else if (loading && op[6] && update_mask[plane])
                result[plane*16+:16]=(old & ~write_lanes) | (operand & write_lanes);
            else if (!loading && update_mask[plane] && op[10] && adp[9][7])
                result[plane*16+:16]=(old & ~enable) |
                    (enable & ((logic_result & planes[plane][15]) |
                               (~logic_result & planes[plane][14])));
        end
    end
    // The colour-board feedback latch samples at the start of region 2.
    // Coordinates include the DC503 raster offsets and DAC pipeline delay.
    reg [10:0] sample_x,sample_y;
    reg [3:0] feedback;
    wire [10:0] cx=sample_x+11'd216-cursor_x[10:0];
    wire [10:0] cy=sample_y+11'd38-cursor_y[10:0];
    wire [7:0] sprite_bit={cy[3:0],cx[3:0]};
    wire cursor_visible=cx<16 && cy<16 && !cursor_cmd[12];
    wire [1:0] overlay={cursor_cmd[3] || (cursor_cmd[2] && cursor_visible && sprite[{1'b1,sprite_bit}]),
                        cursor_cmd[1] || (cursor_cmd[0] && cursor_visible && sprite[{1'b0,sprite_bit}])};
    wire [127:0] sample_pixels;
    // Hold the last visible pixel until blanking, without wrapping into column zero.
    wire [9:0] sample_column=sample_x[10] ? 10'd1023 : sample_x[9:0];
    wire [7:0] colour;
    generate for (v=0;v<8;v=v+1) begin : sample_planes
        assign colour[v]=sample_pixels[v*16+int'(sample_column[3:0])];
    end endgenerate
`ifdef KA42_GPX
    wire sample=frame && cursor_cmd[10];
    wire [8:0] sense_index=(!control[6][6] || overlay!=0) ? {7'd64,overlay} : {1'b0,colour};
    wire dac_cycle=access && a[15:8]==3 && port_id[0];
    wire [8:0] look=sample ? sense_index : entry_id;
    wire [23:0] sense;
    genvar c;
    generate for (c=0;c<3;c=c+1) begin : palette
        wire update=g_commit && dac_cycle && write && !a[0] && channel==c;
        gpx_palette readback(g_sys,update,entry_id,data[7:0],g_sys,look,sense[8*c+:8]);
        gpx_palette display(g_sys,update,entry_id,data[7:0],g_pixel,g_index,g_colour[23-8*c-:8]);
    end endgenerate
    assign cpu_rgb=sense[channel*8+:8];
    wire [8:0] red={1'b0,sense[7:0]};
    wire [8:0] green=9'd108+{1'b0,sense[15:8]};
    wire [8:0] blue={1'b0,sense[23:16]};
`else
    wire [9:0] dac_index=(!control[6][6] || overlay!=0) ? 10'd768+10'd3*10'(overlay) : 10'd3*10'(colour);
    wire [8:0] red={1'b0,rgb[dac_index]};
    // Approximate the sync-on-green pedestal in DAC units.
    wire [8:0] green=9'd108+{1'b0,rgb[dac_index+1'b1]};
    wire [8:0] blue={1'b0,rgb[dac_index+10'd2]};
`endif
    always @(posedge clk) begin
        if (reset) begin sample_x<=0; sample_y<=0; feedback<=0; end
        else begin
            if (wr && a==16'h416) sample_x<=data[10:0]-11'd233;
            if (wr && a==16'h41a) sample_y<=data[10:0]-11'd38;
            if (frame && cursor_cmd[10])
                feedback<={sample_x>1024 || sample_y>=864,red>blue,blue>green,green>red};
        end
    end
`ifdef KA42_GPX
    assign g_command=cursor_cmd;
    assign g_sprite=sprite;
    assign g_cx=cursor_x;
    assign g_cy=cursor_y;
    assign g_origin=origin;
    wire store_wait,scrolling;
    wire [16:0] scroll_dest,scroll_src;
    wire [127:0] moved;
    gpx_scroll mover(g_sys,reset,scroll && g_commit,!store_wait,origin,
        adp[14][10:0],adp[15][10:0],adp[16][11:0],adp[17][11:0],
        adp[20][13:0],scroll_mode,fill,pixels,source_pixels,
        scrolling,scroll_dest,scroll_src,moved);
    wire fetching=reading && !id_full;
    wire need_src=(drawing && |op[12:11]) || (fetching && op[6] && |x[3:0]);
    wire storing=drawing || load_word;
    gpx_ddr_store store(g_sys,reset,scrolling || g_commit,
        scrolling || storing || fetching,scrolling || need_src,
        scrolling || storing,sample,scrolling ? scroll_dest : dest,
        scrolling ? scroll_src : reading ? dest+1'b1 : {sy,sx[9:4]},
        {sample_y+origin,sample_column[9:4]},scrolling ? moved : result,
        pixels,source_pixels,sample_pixels,store_wait,g_rd,g_wr,g_addr,g_dout,g_busy,g_valid,g_din);
    reg sensed;
    always @(posedge g_sys) sensed<=!reset && sample && !store_wait && !g_commit;
    assign g_wait=fifo_wait || scrolling || store_wait || (sample && !sensed) ||
                  (dac_cycle && !write && !prefetched);
`else
    ka42_gpx_vram store(clk,drawing || load_word,dest,reading ? dest+1'b1 : {sy,sx[9:4]},result,pixels,source_pixels,
        scroll,origin,adp[14][10:0],adp[15][10:0],adp[16][11:0],adp[17][11:0],
        adp[20][13:0],scroll_mode,fill,
        {sample_y+origin,sample_column[9:4]},sample_pixels);
`endif
    // Wait for the last packed word to reach the host FIFO on reads.
    reg draining;
    always @(posedge clk)
        if (reset || !btp || pack_empty && !pack_take) draining<=0;
        else if (pack_take && nx==0) draining<=1;
    assign pixel_done=(pump && nx<=span && ny<=1) || (btp && draining && pack_empty);
    wire busy=drawing || reading || loading || !pack_empty;
    gpx_pack pack(clk,reset,btp,csr[12:11]==3,csr[8],reading && id_full && adp_request,
                  nx==0,id_bus,pack_take,pack_push,pack_data,pack_empty);
    // IRR reports a word available to read. ITR reports room to write.
    // After address completion a new ID write replaces the staged word.
    // Protect unread bitmap data while the transfer owns the ID port.
    wire id_writable = !reading || !id_full;
    wire [15:0] status = events | 16'h0084 | (busy ? 16'h0 : 16'h18) |
                         (id_full ? 16'h0020 : 16'h0) | (id_writable ? 16'h0040 : 16'h0);
    wire [15:0] adp_data = regno==3 ? status : regno==7 ? id_bus :
                           regno==19 ? {5'd0,origin} : adp[regno];
    assign adp_request = |(status & adp[1]);
    reg prev_irq;
    wire interrupting = |(status & adp[2]);
    assign irq = interrupting && !prev_irq;
    integer i;
    always @(posedge clk) begin
        if (reset) begin
            for (i=0;i<64;i=i+1) adp[i]<=0;
            adp[28]<=1024; adp[30]<=2048;
            reverse_x<=0; reverse_y<=0;
            drawing<=0; reading<=0; loading<=0; op<=0; update_mask<=0;
            xpos<=0; ypos<=0; nx<=0; ny<=0;
            index<=0; events<=0; prev_irq<=0; id_full<=0; id_bus<=0;
        end else begin
            prev_irq<=interrupting;
            if (list_write && remaining==0)
                index<=set_index ? token[5:0] : index+1'b1;
            else if (adp_access && indirect)
                index<=write && set_index ? data[5:0] : index+1'b1;
            if (adp_access && regno==7 && !write) id_full<=0;
            if (adp_write) begin
                case (regno)
                    3: events<=events & operand;
                    7: begin id_bus<=operand; id_full<=!loading; end
                    8,10: adp[8]<=operand;
                    default: adp[regno]<=operand;
                endcase
            end
            if (drawing || load_word) begin
                if (nx>span) begin
                    xpos<=reverse_x ? xpos-{2'b0,span} : xpos+{2'b0,span}; nx<=nx-span;
                end else if (ny>1) begin
                    xpos<=x0; nx<=width;
                    ypos<=reverse_y ? ypos-1'b1 : ypos+1'b1; ny<=ny-1'b1;
                end else begin drawing<=0; loading<=0; end
            end
            if (reading && !id_full) begin
                id_bus<=op[6] ? packed_bits & lanes : x[10] ? 0 : {8'd0,pixel}; id_full<=1;
                if (nx>(op[6] ? span : 12'd1)) begin
                    xpos<=xpos+(op[6] ? 14'd16 : 14'd1);
                    nx<=nx-(op[6] ? span : 12'd1);
                end
                else if (ny>1) begin
                    xpos<=adp[34][13:0]; nx<=adp[32][11:0];
                    ypos<=ypos+1'b1; ny<=ny-1'b1;
                end else nx<=0;
            end
            if (pack_take) begin
                id_full<=0;
                if (nx==0) reading<=0;
            end
            if (reading && adp_access && !write && regno==7 && nx==0) reading<=0;
            if (command) begin
                op<=operand; id_full<=0;
                case (operand[10:8])
                    0: begin drawing<=0; reading<=0; loading<=0; end
                    1: begin
                        if (operand[7:0]==8'h60) update_mask<=id_bus[7:0];
                        for (i=0;i<8;i=i+1) if (update_mask[i] && operand[7]) begin
                            if (operand[5]) case (operand[3:2])
                                0: planes[i][10]<={16{id_bus[i]}};
                                1: planes[i][15]<={16{id_bus[i]}};
                                2: planes[i][11]<={16{id_bus[i]}};
                                3: planes[i][14]<={16{id_bus[i]}};
                            endcase
                            else if (operand[4:0]<24) begin
                                planes[i][operand[4:0]]<=id_bus;
                                if (operand[4:0]==8) planes[i][9]<=id_bus;
                            end
                        end
                    end
                    3: begin
                        reading<=1;
                        xpos<=adp[34][13:0]; ypos<=adp[35][13:0];
                        nx<=adp[32][11:0]; ny<=adp[33][11:0];
                    end
                    6,7: begin
                        drawing<=operand[10:8]==6;
                        loading<=operand[10:8]==7;
                        xpos<=dx; ypos<=dy; x0<=dx; y0<=dy[10:0];
                        src_x<=ax; src_y<=ay;
                        reverse_x<=vx[13]; reverse_y<=vy[13];
                        nx<=xcount; width<=xcount; ny<=ycount;
                    end
                    default: ;
                endcase
            end
            if (frame) begin
                events[13]<=1;
                events[1]<=1;
                adp[25]<=adp[23]; adp[26]<=adp[24];
                adp[23]<=adp[21]; adp[24]<=adp[22];
            end
        end
    end
`ifdef KA42_GPX
    // Read-only snapshots never consume FIFO words or acknowledge IRQs.
    reg [7:0] irq_writes;
    always @(posedge clk)
        if (reset) irq_writes<=0;
        else if (wr && a[15:8]==2 && (fcc_index==1 || pair))
            irq_writes<={irq_writes[3:0],irq_data[7:6],irq_data[1:0]};
    reg [47:0] debug_word;
    always @* case (g_page)
        0: debug_word={csr,put,get};
        1: debug_word={threshold,intcsr,irq_writes,used};
        2: debug_word={adp[1],adp[2],status};
        3: debug_word={op,adp[9],adp[8]};
        4: debug_word={adp[36],adp[37],adp[38]};
        5: debug_word={adp[34],adp[35],adp[41]};
        6: debug_word={5'd0,x,5'd0,y,3'd0,template_pc};
        7: debug_word={remaining,loading,reading,drawing,id_full,consume,pump,
                       pack_empty,pack_push,fifo_irq,irq,nx,ny};
    endcase
    assign g_sample=debug_word;
`endif
    wire _unused=&{1'b0,cursor_ready,cursor_cmd[15:13],cursor_cmd[11],
                   cursor_cmd[9:4],cursor_x[15:11],cursor_y[15:11],
                   op[15:12],op[9:7],op[3],op[1:0],sx[10],sx[3:0]};
    assign value = a[15] ? fifo_low :
                   a>=16'h500 ? {12'h008,feedback} :
                   a>=16'h400 ? 0 :
                   a>=16'h300 ? {8'b0,dac_data} :
                   a>=16'h200 ? fcc_data :
                   a<16'h80 ? adp_data : 0;

endmodule

`ifdef KA42_GPX
// Each read clock needs its own copy. Keeping the memory in a separate
// module prevents Quartus 17 from merging it into a register bank.
/* verilator lint_off DECLFILENAME */
module gpx_palette(
    input wire clk,wr,
    input wire [8:0] waddr,
    input wire [7:0] data,
    input wire pixel,
    input wire [8:0] raddr,
    output reg [7:0] q
);
    (* ramstyle = "M10K, no_rw_check" *) reg [7:0] entries[0:511];
    always @(posedge clk) if (wr) entries[waddr]<=data;
    always @(posedge pixel) q<=entries[raddr];
endmodule
/* verilator lint_on DECLFILENAME */
`endif
