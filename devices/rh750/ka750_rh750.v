// RH750 MBA0 and a single RP/RM unit. EK-KA750-TD-002 p.202,
// MP01045 RH750 block diagram and EK-D5283-SG-002 pp.80-84.
// Register-level model. A single outstanding beat replaces silo timing.
module ka750_rh750(
    input wire clk, reset, io_init,
    input wire request, writing,
    input wire [31:0] address, write_data,
    input wire [3:0] lanes,
    output wire selected, ready,
    output reg [31:0] read_data,
    output wire irq, input wire irq_ack,
    input wire bus_free, ram_ready, ram_fault,
    input wire [31:0] ram_data,
    output wire owner, ram_write,
    output wire [31:0] ram_address, payload,
    output wire [3:0] ram_lanes,
    input wire mount, readonly,
    input wire [63:0] size,
    output wire rd, send,
    output wire [31:0] sector,
    output wire [7:0] out_byte,
    input wire ack, wr,
    input wire [13:0] addr,
    input wire [7:0] data
);
    reg [5:0] sectors, heads;
    reg [9:0] cylinders;
    reg [15:0] dtype;
    reg installed, recognized;
    always @(posedge clk) begin
        if(reset) begin
            installed<=0; recognized<=0;
            sectors<=0; heads<=0; cylinders<=0; dtype<=0;
        end else if(mount) begin
            recognized<=1;
            case(size)
                67420160:  begin sectors<=32; heads<=5;  cylinders<=823; dtype<=16'o20024; end
                87960576:  begin sectors<=22; heads<=19; cylinders<=411; dtype<=16'o20020; end
                124214272: begin sectors<=31; heads<=14; cylinders<=559; dtype<=16'o20026; end
                174423040: begin sectors<=22; heads<=19; cylinders<=815; dtype<=16'o20022; end
                256196608: begin sectors<=32; heads<=19; cylinders<=823; dtype<=16'o20027; end
                516096000: begin sectors<=50; heads<=32; cylinders<=630; dtype<=16'o20042; end
                default: recognized<=0;
            endcase
        end else if(recognized) installed<=1;
    end

    localparam IDLE=0, START=1, FETCH=2, LOOKUP=3, CHECK=4, WAIT_BUS=5,
               BEAT=6, STAGE=7, FLUSH=8, ADVANCE=9, DRAIN=10;
    reg [3:0] state;
    reg [16:0] va;
    reg [15:0] bc, da, dc, er1, offset_reg;
    reg [5:0] command;
    reg [3:0] cr;
    reg [19:0] sr;
    reg attention, volume_valid, pending;
    reg [8:0] pos;
    reg [19:0] lba;
    reg [15:0] word_buf;
    wire busy=state!=IDLE && state!=DRAIN;
    wire from_ram=command==6'o60;
    wire verify=command==6'o50;
    wire [1:0] media, reads, sends;
    wire protected_media, available, failed, stage_ready;
    wire [15:0] disk_word;
    wire online=media[0] && recognized;
    wire fetch=busy && state!=START && state!=ADVANCE && !from_ram;
    assign rd=reads[0];
    assign send=sends[0];
    ka750_disk disk(.clk(clk),.reset(reset),.drive(1'b0),.readonly(readonly),
        .mount({1'b0,mount}),.size(size),.media(media),.blocks(),.protected_media(protected_media),
        .fetch(fetch),.flush(state==FLUSH),.stage(state==STAGE),.stage_data(word_buf),
        .lba({12'b0,lba}),.index(pos[8:1]),.word_data(disk_word),.ready(available),
        .failed(failed),.stage_ready(stage_ready),.rd(reads),.send(sends),.out_byte(out_byte),
        .sector(sector),.ack({1'b0,ack}),.wr(wr),.addr(addr),.data(data));

    // The CMI address is a byte address. Internal registers, external
    // unit registers and the 256 map words occupy separate 1 KiB ranges.
    wire internal=address[11:5]==0;
    wire external_reg=address[11:10]==1;
    wire map_sel=address[11:10]==2;
    wire unit0=address[9:7]==0;
    wire [4:0] regno=address[6:2];
    assign selected=installed && address[31:12]==20'h00f28 && (internal || external_reg || map_sel);
    wire access=selected && request;
    wire [31:0] mask={{8{lanes[3]}},{8{lanes[2]}},{8{lanes[1]}},{8{lanes[0]}}};
    wire [31:0] value=write_data & mask;
    wire csr_write=access && internal && writing;
    wire unit_write=access && external_reg && unit0 && writing && |lanes[1:0];
    wire init=io_init || (csr_write && regno==1 && value[0]);
    wire abort_cmd=csr_write && regno==1 && value[1];
    assign irq=cr[2] && pending;
    wire [31:0] status={busy,11'b0,sr};
    wire [15:0] ds={attention,|er1,1'b0,online,protected_media,2'b0,1'b1,
                    online && !busy,volume_valid,6'b0};
    wire bad_addr=dc>={6'b0,cylinders} || da[15:8]>={2'b0,heads} || da[7:0]>={2'b0,sectors};
    wire [15:0] track=dc[9:0]*heads+{8'b0,da[15:8]};

    // One synchronous map read shared with the CPU. The address is
    // captured before requesting the physical bus and held through stalls.
    reg [15:0] map [0:255];
    reg [15:0] entry, translation;
    reg map_pending;
    wire map_access=access && map_sel;
    assign ready=access && (!map_sel || writing || map_pending);
    always @(posedge clk) begin
        map_pending<=!reset && map_access && !writing && !map_pending;
        if(map_access && writing && &lanes) map[address[9:2]]<={value[31],value[14:0]};
        entry<=map[map_access ? address[9:2] : va[16:9]];
    end
    always @* begin
        read_data=0;
        if(map_sel) read_data={entry[15],16'b0,entry[14:0]};
        else if(internal) case(regno)
            0: read_data=32'h20;
            1: read_data={28'b0,cr};
            2: read_data=status;
            3: read_data={15'b0,va};
            4: read_data={bc,bc};
            6: read_data={translation[15],16'b0,translation[14:0]};
            default: read_data=0;
        endcase
        else if(external_reg) begin
            read_data[31:16]=status[31:16];
            if(unit0) case(regno)
                0: read_data[15:0]=16'o4000 | {10'b0,command};
                1: read_data[15:0]=ds;
                2: read_data[15:0]=er1;
                4: read_data[0]=attention;
                5: read_data[15:0]=da;
                6: read_data[15:0]=dtype;
                8: read_data[15:0]=16'o21;
                9: read_data[15:0]=offset_reg;
                10: read_data[15:0]=dc;
                11: if(dtype==16'o20020 || dtype==16'o20022) read_data[15:0]=dc;
                default: read_data[15:0]=0;
            endcase
        end
    end

    // Transfer a word when both sides permit it. Single byte beats
    // cover odd VAs, the tail and a split across noncontiguous pages.
    wire pair=!va[0] && !pos[0] && bc!=16'hffff;
    wire [1:0] advance_by=pair ? 2'd2 : 2'd1;
    wire [15:0] ram_half=va[1] ? ram_data[31:16] : ram_data[15:0];
    wire [7:0] ram_byte=va[0] ? ram_half[15:8] : ram_half[7:0];
    wire [7:0] disk_byte=pos[0] ? disk_word[15:8] : disk_word[7:0];
    assign owner=state==BEAT || state==DRAIN;
    assign ram_write=!from_ram && !verify;
    assign ram_address={8'b0,translation[14:0],va[8:2],2'b0};
    assign ram_lanes=(pair ? 4'b0011 : 4'b0001)<<va[1:0];
    assign payload=pair ? {2{disk_word}} : {4{disk_byte}};
    wire last_byte=bc+{14'b0,advance_by}==16'b0;
    wire sector_end=pos+{7'b0,advance_by}==9'b0;
    wire mismatch=pair ? disk_word!=ram_half : ram_byte!=disk_byte;
    task automatic finish(input [19:0] flags);
        begin
            sr<=sr | 20'h02000 | flags;
            pending<=1;
            state<=IDLE;
        end
    endtask
    task automatic drive_error(input [15:0] reason);
        begin
            er1<=er1 | reason;
            attention<=1;
            finish(20'h11080);
        end
    endtask
    always @(posedge clk) begin
        if(reset || init) begin
            // Preserve a beat already accepted by memory on adapter INIT.
            state<=!reset && owner && !ram_ready && !ram_fault ? DRAIN : IDLE;
            cr<=0; sr<=0; er1<=0; pending<=0; attention<=0;
            if(reset || mount) volume_valid<=0;
            da<=0; dc<=0; offset_reg<=0;
            if(reset || !owner) begin
                va<=0; bc<=0; command<=0; translation<=0;
            end
        end else begin
            if(irq_ack) pending<=0;
            if(mount) volume_valid<=0;
            if(csr_write) case(regno)
                1: if(lanes[0]) cr<=value[3:0] & 4'hc;
                2: begin
                    sr<=sr & ~value[19:0];
                    if(!( |(sr & ~value[19:0] & 20'hf7000))) pending<=0;
                end
                3,4: if(busy) begin sr[19]<=1; pending<=1; end
                     else if(!owner) begin
                         if(regno==3) va<=(va & ~mask[16:0]) | value[16:0];
                         else bc<=(bc & ~mask[15:0]) | value[15:0];
                     end
                default: ;
            endcase
            if(access && external_reg && !unit0) begin sr[18]<=1; pending<=1; end
            if(unit_write) begin
                if(regno==4) begin
                    if(value[0]) attention<=0;
                end else if(busy || owner) begin sr[19]<=1; pending<=1; end
                else case(regno)
                    0: if(lanes[0]) begin
                        command<={value[5:1],1'b0};
                        if(value[0]) begin
                            attention<=0;
                            case(value[5:0])
                                6'o01,6'o13: ;
                                6'o11: er1<=0;
                                6'o21,6'o23: begin
                                    volume_valid<=online;
                                    if(value[5:0]==6'o21) begin da<=0; dc<=0; offset_reg<=0; end
                                end
                                6'o05,6'o07,6'o15,6'o17,6'o31: begin
                                    if(value[5:0]==6'o07) dc<=0;
                                    attention<=1; sr[16]<=1; pending<=1;
                                end
                                6'o51,6'o61,6'o71: begin
                                    state<=START; sr<=0; pending<=0;
                                end
                                default: begin er1[0]<=1; attention<=1; sr[16]<=1; pending<=1; end
                            endcase
                        end
                    end
                    5: da<=(da & ~mask[15:0]) | value[15:0];
                    9: offset_reg<=(offset_reg & ~mask[15:0]) | value[15:0];
                    10: dc<=(dc & ~mask[15:0]) | value[15:0];
                    default: ;
                endcase
            end
            if(busy && (abort_cmd || !online)) begin
                finish(20'h01080);
                if(owner && !ram_ready && !ram_fault) state<=DRAIN;
            end else case(state)
                START: begin
                    pos<=0;
                    lba<=track*sectors+{12'b0,da[7:0]};
                    if(!volume_valid) drive_error(16'o40000);
                    else if(bad_addr) drive_error(16'o2000);
                    else if(from_ram && protected_media) drive_error(16'o4000);
                    else state<=from_ram ? LOOKUP : FETCH;
                end
                FETCH: if(failed) drive_error(16'o20000);
                       else if(available) state<=LOOKUP;
                LOOKUP: if(!map_access) state<=CHECK;
                CHECK: begin
                    translation<=entry;
                    if(!entry[15]) finish(20'h01010);
                    else state<=WAIT_BUS;
                end
                WAIT_BUS: if(bus_free) state<=BEAT;
                BEAT: if(ram_fault) finish(20'h01002);
                else if(ram_ready) begin
                    if(verify && mismatch) finish(va[1] ? 20'h01400 : 20'h01200);
                    else begin
                        va<=va+{15'b0,advance_by};
                        bc<=bc+{14'b0,advance_by};
                        if(from_ram) begin
                            if(pair) word_buf<=ram_half;
                            else if(pos[0]) word_buf[15:8]<=ram_byte;
                            else word_buf<={8'b0,ram_byte};
                        end
                        if(from_ram && (pair || pos[0] || last_byte)) state<=STAGE;
                        else if(last_byte || sector_end) state<=ADVANCE;
                        else begin pos<=pos+{7'b0,advance_by}; state<=LOOKUP; end
                    end
                end
                STAGE: if(stage_ready) begin
                    if(bc==0 || pos[8:1]==255) state<=FLUSH;
                    else begin pos<={pos[8:1]+1'b1,1'b0}; state<=LOOKUP; end
                end
                FLUSH: if(failed) drive_error(16'o20000);
                       else if(available) state<=ADVANCE;
                ADVANCE: begin
                    if(da[7:0]+1'b1=={2'b0,sectors}) begin
                        da[7:0]<=0;
                        if(da[15:8]+1'b1=={2'b0,heads}) begin da[15:8]<=0; dc<=dc+1'b1; end
                        else da[15:8]<=da[15:8]+1'b1;
                    end else da[7:0]<=da[7:0]+1'b1;
                    if(bc==0) finish(0);
                    else state<=START;
                end
                DRAIN: if(ram_ready || ram_fault) state<=IDLE;
                default: ;
            endcase
        end
    end
endmodule
