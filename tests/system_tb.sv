// Only external pins are driven. No microaddress injection or register seeding.
module system_tb #(parameter FULL_ROM=0, LOAD_PCS=0);
    reg clk=0, reset=1, cpu_reset=0, rx=1;
    wire tx, framing, overrun, unsupported, present, parity_error;
    wire [31:0] pc, wbus;
    wire [13:0] address;
    wire sd_rd, tape_mounted, tape_error, tape_irq, tape_active;
    // Byte-wide MiSTer transfers for consecutive DD bootstrap blocks.
    reg sd_ack=0;
    wire [31:0] sd_lba;
    integer sector_index=0, sectors=0;
    // The CON03 fixture has two directory segments followed by the
    // 39-block PCSLOD.EXE extent. The loader reads both segments again
    // before loading the 22 blocks of PCS750.BIN. Keep the expected LBAs independent
    // of the guest's directory parser.
    localparam PATCH_BLOCKS=69;
    localparam BOOT_BLOCKS=PATCH_BLOCKS+24;
    localparam SCRIPT_BLOCKS=BOOT_BLOCKS+5;
    localparam VMB_START=SCRIPT_BLOCKS+4;
    localparam VMB_BLOCKS=57;
    localparam BLOCKS=LOAD_PCS ? VMB_START+VMB_BLOCKS : 2;
    localparam RESTART_TX=5+14*PATCH_BLOCKS;
    localparam RESTART_RX=1+542*PATCH_BLOCKS;
    localparam DIR_BYTES=LOAD_PCS ? 2048 : 1024;
    reg [7:0] sector_byte[0:BLOCKS*512-1];
    wire [31:0] expected_lba=sectors<4 ? 6+sectors :
                             sectors<43 ? 174+sectors-4 :
                             sectors<47 ? 6+sectors-43 :
                             sectors<69 ? 152+sectors-47 :
                             sectors==69 ? 0 : sectors<BOOT_BLOCKS ? 10+sectors-70 :
                             sectors<SCRIPT_BLOCKS-1 ? 6+sectors-BOOT_BLOCKS :
                             sectors==SCRIPT_BLOCKS-1 ? 272 :
                             sectors<VMB_START ? 6+sectors-SCRIPT_BLOCKS : 215+sectors-VMB_START;
    string tape_path;
    always @(posedge clk) begin
        if(sd_rd && !sd_ack) begin
            if(sd_lba!==expected_lba || sectors>=BLOCKS) $fatal(1,"sector %h",sd_lba);
            sd_ack<=1;
            sectors<=sectors+1;
        end else if(sd_ack) begin
            if(sector_index[8:0]==511) sd_ack<=0;
            sector_index<=sector_index+1;
        end
    end
    reg img_mounted=0;
    reg [63:0] img_size=0;
    wire [28:0] location;
    wire [63:0] payload;
    wire [7:0] lanes, burst;
    wire rd, wr;
    reg [63:0] ram[0:262143];
    integer delay_count=0, cycles=0, writes=0, reads=0;
    wire busy=cycles[1:0]==0;
    wire response=delay_count==1;
    integer disk_file=0, disk_pos=0, disk_reads=0;
    reg [7:0] disk_bytes[0:511];
    reg [1:0] disk_ack=0;
    reg sending=0, byte_ready=0, sample_ready=0, rct_written=0;
    wire [7:0] disk_out;
    integer target=0, sectors_written=0;
    string scratch;
    wire copy_run=$test$plusargs("scratch=");
    initial if($value$plusargs("scratch=%s",scratch)) begin
        target=$fopen(scratch,"r+b");
        if(!target || $fseek(target,0,2)!=0 || $ftell(target)!=311200*512)
            $fatal(1,"expected blank test disk");
    end
    wire [1:0] disk_rd, disk_send;
    wire [31:0] disk_sector;
    reg [63:0] disk_size=0;
    string disk_name;
    initial if($value$plusargs("disk=%s",disk_name)) begin
        disk_file=$fopen(disk_name,"rb");
        if(!disk_file || $fseek(disk_file,0,2)!=0) $fatal(1,"disk open");
        disk_size=$ftell(disk_file);
        if(!disk_size || disk_size[8:0]!=0) $fatal(1,"disk size");
    end
    always @(posedge clk) begin
        if(disk_send[0] || (!copy_run && (disk_send[1] || disk_rd[1])))
            $fatal(1,"unexpected VMS disk request");
        if((disk_send[1] || disk_rd[1]) && !disk_ack) begin
            if(disk_sector>=311200 || $fseek(target,disk_sector*512,0)!=0)
                $fatal(1,"DU1 sector %h",disk_sector);
            if(disk_rd[1] && $fread(disk_bytes,target)!=512) $fatal(1,"DU1 read");
            disk_ack<=2; disk_pos<=0; sending<=disk_send[1];
        end else if(disk_ack[1] && sending && disk_pos==512) begin
            disk_ack<=0; sending<=0; sectors_written<=sectors_written+1;
        end else if(disk_ack[1] && sending) begin
            // The sector RAM output is registered. Hold the address
            // for one clock before sampling each byte.
            byte_ready<=!byte_ready;
            if(byte_ready) begin
                $fwrite(target,"%c",disk_out);
                disk_pos<=disk_pos+1;
                if(disk_pos==511) $fflush(target);
            end
        end else if(disk_rd[0] && !disk_ack) begin
            if(!disk_file || $fseek(disk_file,disk_sector*512,0)!=0 ||
               $fread(disk_bytes,disk_file)!=512) $fatal(1,"disk sector %h",disk_sector);
            disk_reads<=disk_reads+1;
            $display("DU0 read %h",disk_sector);
            disk_ack<=1;
            disk_pos<=0;
        end else if(disk_ack) begin
            disk_pos<=disk_pos+1;
            if(disk_pos==511) disk_ack<=0;
        end
    end
    ka750_system #(.IMAGE("build/init.hex"), .BIT_CLOCKS(8), .TAPE_FRAME_CLOCKS(160)) dut(.toy_seed(1'b0), .toy_base(32'b0),
        .peer_lock_request(1'b0), .peer_unlock(1'b0), .peer_lock_granted(),
        .fp_absent(1'b0),
        .clk(clk), .reset(reset), .cpu_advance(1'b1), .cpu_reset(cpu_reset), .aclo(1'b0),
        .boot_device(2'b11), .panel_action(2'b11), .panel_halt(1'b0), .panel_locked(1'b0),
        .rx(rx), .key_valid(1'b0), .key_data(8'b0), .key_take(), .tx(tx), .framing(framing), .overrun(overrun), .pc(pc),
        .disk_readonly(cycles==3), .disk_send(disk_send), .disk_out(disk_out),
        .mba_mount(1'b0),.mba_ack(1'b0),.mba_rd(),.mba_send(),.mba_byte(),.mba_sector(),
        .disk_mount({copy_run && !reset && cycles==5,!reset && cycles==3}), .disk_size(cycles==5 ? 64'd159334400 : disk_size),
        .disk_rd(disk_rd), .disk_sector(disk_sector), .disk_ack(disk_ack), .disk_wr((|disk_ack) && !sending),
        .disk_addr(disk_pos[13:0]), .disk_data(disk_bytes[disk_pos[8:0]]),
        .memscr(32'b0), .img_mounted(img_mounted), .img_size(img_size),
        .sd_blk_cnt(), .memscar(), .memscr_write(), .io_init(), .DDRAM_CLK(),
        .sd_lba(sd_lba), .sd_ack(sd_ack), .sd_buff_wr(sd_ack),
        .sd_buff_addr({5'b0,sector_index[8:0]}), .sd_buff_dout(sector_byte[sector_index]),
        .sd_rd(sd_rd), .tape_mounted(tape_mounted), .tape_error(tape_error), .tape_irq(tape_irq), .tape_active(tape_active),
        .wbus(wbus), .address(address), .unsupported(unsupported),
        .parity_error(parity_error), .present(present),
        .base_page(8'h30), .installed_bytes(25'h200000),
        .DDRAM_BUSY(busy), .DDRAM_ADDR(location), .DDRAM_BURSTCNT(burst),
        .DDRAM_DOUT(ram[location[17:0]]), .DDRAM_DOUT_READY(response),
        .DDRAM_RD(rd), .DDRAM_DIN(payload), .DDRAM_BE(lanes), .DDRAM_WE(wr));
    integer lane, count=0, break_ticks=0, checksum_writes=0, upper_writes=0;
    always @(posedge clk) if(wr && !busy && location[17:0]==('hfa68>>3) && lanes==8'h0c)
        checksum_writes<=checksum_writes+1;
    always @(posedge clk) if(wr && !busy && location[17:0]==('hfa68>>3) && lanes==8'h30)
        upper_writes<=upper_writes+1;
    always @(posedge clk) if(!reset && pc=='hfa23 && dut.tape_break)
        break_ticks <= break_ticks+1;
    integer sent=0, replies=0;
    // DD repeats its break and initialization after PCSLOD returns.
    wire [31:0] session_tx=replies>=RESTART_RX ? sent-RESTART_TX : sent;
    wire [31:0] session_rx=replies>=RESTART_RX ? replies-RESTART_RX : replies;
    localparam [263:0] EXCHANGE=264'h0c0b000702000000000000020a020c0a000602000000000000020a021004040000;
    always @(posedge clk) if (!reset) begin
        if (dut.tape_tx_valid && dut.tape_tx_ready) begin
            if (sent>=(LOAD_PCS ? 10 : 5)+14*BLOCKS ||
                ((sent<33 || session_tx<5) && dut.tape_tx_data!==EXCHANGE[8*session_tx+:8]))
                $fatal(1,"DD byte %d got %h",sent,dut.tape_tx_data);
            sent<=sent+1;
        end
        if (dut.port_rx_valid && dut.port_rx_ready) begin
            if (session_tx<4 || (session_rx==0 && dut.port_rx_data!==8'h10) ||
                (session_rx>0 && session_tx!=19+14*((session_rx-1)/542)))
                $fatal(1,"TU58 reply %h after %d bytes",dut.port_rx_data,sent);
            replies<=replies+1;
        end
    end
    // VMB preserves the low 64 KiB while clearing and testing the
    // remainder with CLRQ and CMPL (R0)+,(R0)+ before probing slot 1.
    integer zero_words=0, checked_words=0;
    reg absent_controller=0, controller_scan_done=0;
    wire [31:0] opcode_pc = dut.cpu.pcback - 32'd2;
    integer machine_checks=0, map_writes=0, vms_map=0;
    reg found_ubi=0, vms_ubi=0;
    reg [31:0] adapter_record=0;
    reg vms_ip_poll=0, old_ring_fault=0;
    integer ub_probes=0, init_beats=0, sa_writes=0;
    integer br5_grants=0, br5_vectors=0;
    integer responses=0, read_words=0;
    wire backup_run = copy_run || $test$plusargs("vms_backup");
    wire date_input = backup_run || $test$plusargs("vms_input");
    wire date_run = date_input || $test$plusargs("vms_date");
    wire extended_run = date_run || $test$plusargs("vms_read");
    reg discovered_du1=0;
    wire driver_active = extended_run && sa_writes==8 && dut.running;
    always @(posedge clk) if(!reset && driver_active && dut.dma_done) begin
        if(dut.server.state==dut.server.TRANSFER && responses<6) begin
            if(responses!=5 || read_words>=256 || disk_sector!=='h26001 ||
               dut.uda_address!==18'hd0+2*read_words || !dut.uda_write ||
               dut.packet_data!=={disk_bytes[2*read_words+1],disk_bytes[2*read_words]})
                $fatal(1,"VMS READ word %d UB %h data %h",read_words,dut.uda_address,dut.packet_data);
            read_words<=read_words+1;
        end
        if(dut.server.state==dut.server.RETURN_RSP) begin
            if(copy_run && responses==2 && !discovered_du1) begin
                if(dut.server.status!==4 || dut.server.opcode!==3 || dut.server.modifier!==1 ||
                   dut.server.unit_number!==1 || dut.server.unit_reply!==1)
                    $fatal(1,"missing DU1 Next Unit response");
                discovered_du1<=1;
            end else if(copy_run && responses>=258) begin
                if(dut.server.status!==0 || (dut.server.opcode==34 && dut.server.unit_number!=1))
                    $fatal(1,"BACKUP op %h status %h",dut.server.opcode,dut.server.status);
                if(dut.server.opcode==34 && dut.server.lba==311200 && dut.server.modifier==16'h4000 &&
                   dut.server.transferred==512) rct_written<=1;
                if(dut.server.opcode==34 && disk_sector=='h267f2 && dut.server.transferred==32768)
                    sample_ready<=1;
            end else begin
                if(dut.server.status!==(responses==2 ? 4 : 0))
                    $fatal(1,"VMS response %d status %h",responses,dut.server.status);
                case(responses)
                    0,1: if(dut.server.opcode!==4) $fatal(1,"expected SCC");
                    2: if(dut.server.opcode!==3 || dut.server.modifier!==1 ||
                          dut.server.unit_number!==(copy_run ? 2 : 1) || dut.server.unit_reply!==0)
                           $fatal(1,"expected Next Unit wrap");
                    3: if(dut.server.opcode!==9 || dut.server.unit_number!==0) $fatal(1,"expected ONLINE");
                    4: if(dut.server.opcode!==3 || dut.server.unit_number!==0 ||
                          dut.server.modifier!==0) $fatal(1,"expected unit status");
                    5: if(dut.server.opcode!==33 || dut.server.buffer_address!=='h010000d0 ||
                          dut.server.transferred!==512 || read_words!=256)
                           $fatal(1,"VMS READ %h count %d",dut.server.buffer_address,dut.server.transferred);
                    default: if(!date_run || responses>=(backup_run ? 258 : 50) || dut.server.opcode!==33 ||
                                dut.server.transferred!==dut.server.byte_count)
                                 $fatal(1,"unexpected response %d opcode %h",responses,dut.server.opcode);
                endcase
                responses<=responses+1;
            end
        end
    end
    // VMB uses one descriptor per ring. The VMS driver selects 16.
    wire vms_ring = init_beats>=7;
    wire [17:0] beat = vms_ring ? init_beats[17:0]-18'd7 : init_beats[17:0];
    wire [17:0] expected_ub = (vms_ring ? 18'h3cdd8 : 18'h3dd84) +
                              (beat==0 ? 18'd0 : 2*beat-18'd6);
    // The larger ring straddles consecutive UI750 map entries.
    wire [31:0] expected_cmi = vms_ring ? 32'h1c97d4 + {14'b0,expected_ub[17:2],2'b00} - 32'h3cdd4 :
                                           32'h800 + {23'b0,expected_ub[8:2],2'b00};
    always @(posedge clk) if(!reset && LOAD_PCS) begin
        // VMS has cleared the UI750 MAP since VMB's last transfer.
        // TSTW on the IP register initiates a real command-ring poll.
        if(dut.poll && dut.cpu.mme && !driver_active) begin
            if(vms_ip_poll || opcode_pc!=='h801428c6 || dut.memory_address!=='hfff468 ||
               dut.memory_write || dut.memory_lanes!==3 || vms_map!=496)
                $fatal(1,"unexpected mapped IP poll at %h MAP count %d",opcode_pc,vms_map);
            vms_ip_poll<=1;
        end
        if(dut.dma_fault) begin
            if(!vms_ip_poll || old_ring_fault || !dut.running || !dut.packet_dma ||
               dut.uda_write || dut.uda_address!=='h3dd8a || !dut.translated || dut.mapped || dut.dma_owner)
                $fatal(1,"unexpected DMA fault PC %h UB %h",pc,dut.uda_address);
            old_ring_fault<=1;
        end
        if(dut.br5_grant) begin
            if(dut.uda_vector!=='h1fc || dut.cpu.ipl>='h15 ||
               (driver_active ? !dut.ring_irq :
                (!dut.init_irq || sa_writes!=5+br5_grants || br5_grants>=3)))
                $fatal(1,"VMS BR5 grant %d SA writes %d",br5_grants,sa_writes);
            br5_grants<=br5_grants+1;
        end
        if(dut.cpu.commit && address=='hf93) begin
            if(br5_vectors>=br5_grants || wbus!=='h1fb9fc || dut.cpu.mdr!=='h3fc)
                $fatal(1,"VMS SCB vector %h MDR %h",wbus,dut.cpu.mdr);
            br5_vectors<=br5_vectors+1;
        end
        if(dut.dma_done && !dut.running) begin
            if(init_beats>=74 || (vms_ring && sa_writes!=7) || dut.uda_address!==expected_ub || dut.dma_address!==expected_cmi ||
               dut.dma_lanes!==(expected_ub[1] ? 12 : 3) ||
               dut.dma_writing!==(beat!=0) || dut.dma_payload!==0)
                $fatal(1,"UDA DMA beat %d UB %h physical %h",init_beats,dut.uda_address,dut.dma_address);
            init_beats<=init_beats+1;
        end
        if(dut.uda_ready && dut.memory_write && dut.memory_lanes==12) begin
            case(sa_writes)
                0: if(dut.memory_write_data[31:16]!==16'h8000) $fatal(1,"UDA configuration");
                1: if(dut.memory_write_data[31:16]!==16'hdd84) $fatal(1,"UDA ring low");
                2: if(dut.memory_write_data[31:16]!==3) $fatal(1,"UDA ring high");
                3: if(dut.memory_write_data[31:16]!==1) $fatal(1,"UDA GO");
                4: if(!old_ring_fault || dut.memory_write_data[31:16]!==16'ha4ff) $fatal(1,"VMS UDA configuration");
                5: if(dut.memory_write_data[31:16]!==16'hcdd8) $fatal(1,"VMS UDA ring low");
                6: if(dut.memory_write_data[31:16]!==3) $fatal(1,"VMS UDA ring high");
                7: if(dut.memory_write_data[31:16]!==3 || br5_vectors!=3 || init_beats!=74)
                       $fatal(1,"VMS UDA GO, vectors %d beats %d",br5_vectors,init_beats);
                default: $fatal(1,"extra SA write");
            endcase
            sa_writes<=sa_writes+1;
        end
        if(!controller_scan_done && opcode_pc=='h54de && wr && !busy) begin
            if(location[20:0]!==('h2000+(zero_words>>1)) || payload!==0 ||
               lanes!==(zero_words[0] ? 8'hf0 : 8'h0f))
                $fatal(1,"CLRQ word %d addr %h data %h",zero_words,location,payload);
            zero_words<=zero_words+1;
        end
        if(!controller_scan_done && opcode_pc=='h54e0 && rd && !busy && !dut.cpu.prefetch) begin
            if(dut.memory_address!==('h10000+4*checked_words) ||
               ram[location[17:0]][32*checked_words[0]+:32]!==0)
                $fatal(1,"CMPL word %d addr %h",checked_words,dut.memory_address);
            checked_words<=checked_words+1;
        end
        if(dut.memory_request && dut.memory_ready && dut.ubi_csr && dut.memory_address=='hf30000 && !dut.memory_write) begin
            if(dut.memory_fault || dut.memory_read_data!==0) $fatal(1,"UI750 CSR0 probe");
            if(pc=='h5423) found_ubi<=1;
            if(pc=='h801413f8) vms_ubi<=1;
        end
        if(pc=='h801415bf && dut.memory_request && dut.map_selected && dut.memory_ready) begin
            if(!vms_ubi || !dut.memory_write || dut.memory_write_data!==0 ||
               dut.memory_address!==('hf30800+4*vms_map)) $fatal(1,"VMS MAP %d",vms_map);
            vms_map<=vms_map+1;
        end
        if(dut.cpu.commit && pc=='h80142905 && address=='hee && dut.cpu.va=='h80000ed0)
            adapter_record<=wbus;
        if(!dut.running && dut.memory_request && dut.map_selected && dut.memory_ready && !vms_ubi) begin
            // After the clear, the DU driver maps two pages for DMA.
            if(!dut.memory_write || dut.memory_lanes!==15 || rd || wr || dut.memory_fault ||
               (map_writes<496 ? (dut.memory_write_data!==0 ||
                dut.memory_address!==('hf30800+4*map_writes)) :
                (dut.memory_address!==('hf30fb8+4*(map_writes-496)) ||
                 dut.memory_write_data!==(32'h80000004+(map_writes-496)))))
                $fatal(1,"UBA MAP write %d address %h data %h",map_writes,
                       dut.memory_address,dut.memory_write_data);
            map_writes<=map_writes+1;
        end
        if(dut.memory_request && dut.memory_fault && pc=='h4854) begin
            if(dut.memory_address!==('hfc0000+ub_probes*2048) || dut.memory_write)
                $fatal(1,"UNIBUS probe %d at %h",ub_probes,dut.memory_address);
            ub_probes<=ub_probes+1;
        end
        if(pc=='h488c && dut.cpu.native && dut.cpu.commit) begin
            if(!dut.cpu.bus_error || ram['h85cc>>3][63:32]!==('hfc0000+(ub_probes-1)*2048) ||
               ram['h85e8>>3][31:0]!==8)
                $fatal(1,"UNIBUS probe VA %h BER %h",ram['h85cc>>3],ram['h85e8>>3]);
        end
        if(dut.memory_request && dut.memory_address=='hf22000 && dut.memory_fault)
            absent_controller<=1;
        // Present slots 0 and 8 reach this handler by a normal branch.
        // SYSBOOT later overlays the VMB handler at 54C0 with INCL R6.
        if(absent_controller && !controller_scan_done && pc=='h54c0 && dut.cpu.scratch[38]!='h85f0 && dut.cpu.native && dut.cpu.commit) begin
            if(dut.cpu.scratch[38]!=='h85bc || !dut.cpu.bus_error ||
               ram['h85bc>>3][63:32]!==40 || ram['h85c0>>3][31:0]!==2 ||
               ram['h85c4>>3][63:32]!==('hf22000+(machine_checks+(machine_checks>=7 ? 1 : 0))*'h2000) ||
               ram['h85c8>>3][31:0]!=='h5424 || ram['h85e0>>3]!==64'h00000008_00000008 ||
               ram['h85e8>>3]!=={machine_checks==0 ? 32'h041e0000 : 32'h041f0000,32'h5421})
                $fatal(1,"VMB machine check frame for slot %d",machine_checks+1);
            machine_checks<=machine_checks+1;
        end
    end
    reg saw_sid_patch=0;
    integer cleared=0;
    reg [2:0] csr_seen=0;
    always @(posedge clk) if(!reset && dut.memory_request && dut.csr_selected) begin
        // A local MS750 register cycle can overlap an unrelated UDA
        // transfer. Only the DMA owner may issue DDR traffic here.
        if(dut.ram_request!==0 || dut.memory_fault!==0 || dut.memory_ready!==1)
            $fatal(1,"MS750 CSR not completed locally at %h",dut.memory_address);
        if((rd || wr) && (dut.dma_owner!==1 ||
           location!=={8'h30,dut.dma_address[23:3]} ||
           {rd,wr}!=={!dut.dma_writing,dut.dma_writing}))
            $fatal(1,"unexpected DDR command during CSR at %h, DDR %h DMA %h",
                   dut.memory_address,location,dut.dma_address);
        case(dut.memory_address)
            'hf20000: if(!dut.memory_write && dut.memory_read_data===0) csr_seen[0]<=1;
            'hf20004: if(dut.memory_write && dut.memory_write_data==='h10000000) csr_seen[1]<=1;
            'hf20008: if(!dut.memory_write && dut.memory_read_data==='hffff) csr_seen[2]<=1;
        endcase
    end
    always @(posedge clk) if(!reset && wr && !busy && opcode_pc=='h3c97 && dut.cpu.ir=='h2c) begin
        if(location[20:0]!==cleared>>3 || lanes!==(cleared[2] ? 8'hf0 : 8'h0f))
            $fatal(1,"MOVC5 DDR3 offset %h location %h lanes %h",cleared,location,lanes);
        cleared<=cleared+4;
    end
    reg refetched=0;
    always @(posedge clk) if (!reset) begin
        cycles <= cycles+1;
        if ({tape_error,tape_irq,((sd_rd || tape_active) && sent<19)} !== 0) $fatal(1,"unexpected tape activity");
        if (cycles>(backup_run ? 1600000000 : date_run ? 1000000000 : extended_run ? 600000000 : disk_file!=0 ? 105000000 : LOAD_PCS ? 45000000 : 3000000) || unsupported===1 || present !== 1 || (parity_error !== 0 && address !== 'h17fd))
            $fatal(1,"startup uPC %h PC %h cycles %d serial %d",address,pc,cycles,count);
        if (delay_count!=0) delay_count <= delay_count-1;
        if ((rd || wr) && !busy) begin
            if (rd===wr || delay_count!=0 || burst!==1 || location[28:18]!==11'h180)
                $fatal(1,"bad DDR command %h at %h",location,address);
            if (rd) begin
                delay_count <= 5;
                if(writes==2 && location[17:0]==64) refetched <= 1;
                reads <= reads+1;
            end else begin
                for(lane=0;lane<8;lane=lane+1)
                    if(lanes[lane]) ram[location[17:0]][lane*8+:8] <= payload[lane*8+:8];
                writes <= writes+1;
            end
        end
    end
    localparam CRLF=16'h0d0a;
    localparam COLD={CRLF,"%%",CRLF,CRLF,"00000000  16",CRLF,">>>",
        "D/P 200 5507D0",CRLF,">>>","D/P 1200 FFFFFFFF",CRLF,">>>","S 200",CRLF,CRLF,"00000204  06",CRLF,">>>",
        "E/G 5",CRLF,"      G      00000005      00000007",CRLF,">>>",
        "D/G 6 5A5A",CRLF,">>>"};
    localparam RESTARTED={COLD,CRLF,"%%",CRLF,CRLF,"00000000  16",CRLF,">>>",
        "E/G 5",CRLF,"      G      00000005      00000000",CRLF,">>>",
        "E/G 6",CRLF,"      G      00000006      00005A5A",CRLF,">>>",
        "E/P 200",CRLF,"      P      00000200      005507D0",CRLF,">>>"};
    localparam ROM_TRANSCRIPT={RESTARTED,"D/G E 0200",CRLF,">>>","S FA02",CRLF,"@"};
    localparam DEPOSIT_TRANSCRIPT={RESTARTED,
        "D/G E 0200",CRLF,">>>","D/P FA00 8FC34444",CRLF,">>>",
        "D/P FA04 200",CRLF,">>>","D/P FA08 3FBB575E",CRLF,">>>",
        "D/P FA0C 2F430",CRLF,">>>","D/P FD00 9A004353",CRLF,">>>","D/P FD04 DA5A408F",CRLF,">>>",
        "D/P FD08 1D0235A",CRLF,">>>","D/P FD0C FD103054",CRLF,">>>",
        "D/P FA20 D41E01DA",CRLF,">>>","D/P FA24 B0451052",CRLF,">>>",
        "D/P FA28 5204048F",CRLF,">>>",
        "D/P FA2C 10D03E10",CRLF,">>>",
        "D/P FA30 DB471052",CRLF,">>>",
        "D/P FA34 4F10521D",CRLF,">>>",
        "D/P FA38 135210D1",CRLF,">>>",
        "D/P FA3C 54E80001",CRLF,">>>",
        "D/P FA40 9E58D41C",CRLF,">>>",
        "D/P FA5C A0205FE",CRLF,">>>",
        "D/P FD10 23058FDD",CRLF,">>>",
        "D/P FD14 8FDD0000",CRLF,">>>",
        "D/P FD18 4D5C648B",CRLF,">>>",
        "D/P FD1C 9E5506D0",CRLF,">>>",
        "D/P FD20 F600E7",CRLF,">>>",
        "D/P FD24 55DD7E00",CRLF,">>>",
        "D/P FD28 6EFA02DD",CRLF,">>>",
        "D/P FA68 55AA",CRLF,">>>","D/P FA6C FAAF52A0",CRLF,">>>",
        "D/P FA70 F6AF00D8",CRLF,">>>","D/P FA74 189C0410",CRLF,">>>","D/P FA78 1EDB5252",CRLF,">>>",
        "D/P FA7C 5107E151",CRLF,">>>",
        "D/P FA80 1F52DAF9",CRLF,">>>",
        "D/P FA84 DB51D405",CRLF,">>>",
        "D/P FA88 7E1521C",CRLF,">>>",
        "D/P FA8C 1DDBF952",CRLF,">>>",
        "D/P FA90 D4021852",CRLF,">>>",
        "D/P FA94 51528050",CRLF,">>>",
        "D/P FA98 55100D8",CRLF,">>>",
        "S FA02",CRLF,"@",CRLF,"0000FD44  06",CRLF,">>>",
        "E/G 7",CRLF,"      G      00000007      00000000",CRLF,">>>",
        "E/G E",CRLF,"      G      0000000E      000001D0",CRLF,">>>",
        "E/P 01E4",CRLF,"      P      000001E4      0000FA0F",CRLF,">>>"};
    localparam N=(FULL_ROM ? $bits(ROM_TRANSCRIPT) : $bits(DEPOSIT_TRANSCRIPT))/8;
    localparam FIRST=$bits(COLD)/8;
    localparam [N*8-1:0] EXPECTED=FULL_ROM ? ROM_TRANSCRIPT : DEPOSIT_TRANSCRIPT;
    localparam PCS_TEXT={"@",CRLF,"Patch Control Store is Present",CRLF,
                         CRLF,"Done loading Patch bits and PCS",CRLF};
    localparam PCS_BYTES=$bits(PCS_TEXT)/8;
    // CON03 block 272 through the START line. Each echoed line has
    // an extra CR/LF prefix. Compare every byte with the local tape.
    localparam LOAD_BYTES=473;
    localparam SCRIPT_BYTES=513;
    // Actual SYSBOOT console output on the local VAXVMS047A disk.
    localparam BANNER_START=N+PCS_BYTES+SCRIPT_BYTES;
    localparam VMS_NL=40'h0d00000a0a;
    localparam VMS_TEXT={VMS_NL,"   VAX/VMS Version V4.6  6-Jul-1987 17:00",VMS_NL};
    localparam BANNER_END=BANNER_START+$bits(VMS_TEXT)/8;
    localparam DATE_TEXT={CRLF,"PLEASE ENTER DATE AND TIME (DD-MMM-YYYY  HH:MM)  "};
    localparam DATE_END=BANNER_END+$bits(DATE_TEXT)/8;
    localparam DATE_VALUE="25-DEC-1989 12:00";
    localparam DATE_ECHO={DATE_VALUE,CRLF};
    localparam ECHO_END=DATE_END+$bits(DATE_ECHO)/8;
    localparam BACKUP_ID={8'h0d,"%BACKUP-I-IDENT, Stand-alone BACKUP V4.6; the date is ",DATE_VALUE,":"};
    localparam ID_END=ECHO_END+$bits(BACKUP_ID)/8;
    localparam BACKUP_PROMPT={16'h0707,CRLF,"$ "};
    localparam PROMPT_END=ID_END+5+$bits(BACKUP_PROMPT)/8;
    // Intentionally omit file specifications. This exercises the original
    // parser and its interlocked queues without starting a copy.
    localparam COPY_COMMAND="BACKUP/IMAGE/VERIFY DUA0: DUA1:";
    localparam COPY_ECHO={COPY_COMMAND,CRLF};
    localparam COPY_END=PROMPT_END+$bits(COPY_ECHO)/8;
    localparam BACKUP_COMMAND="BACKUP/LOG";
    localparam BACKUP_REPLY={BACKUP_COMMAND,CRLF,8'h0d,
        "%CLI-W-INSFPRM, missing command parameters - supply all required parameters",CRLF,"$ "};
    localparam REPLY_END=PROMPT_END+$bits(BACKUP_REPLY)/8;
    reg [7:0] script_echo[0:SCRIPT_BYTES-1];
    integer script_len;
    integer flag_writes=0, slice_writes=0;
    always @(posedge clk) if(!reset && dut.pcs.accept) begin
        if(rd || wr) $fatal(1,"DDR transfer on PCS access");
        if(dut.pcs.store && dut.pcs.select_flag) begin
            if(dut.memory_address!=='hf00000+4*flag_writes)
                $fatal(1,"patch flag address %h",dut.memory_address);
            flag_writes<=flag_writes+1;
        end
        if(dut.pcs.store && dut.pcs.select_data) begin
            // PCSLOD saves slice zero in R6 and writes it last with D20 set.
            if(dut.memory_address!=='hf08000+4*(slice_writes%4096))
                $fatal(1,"PCS slice address %h",dut.memory_address);
            slice_writes<=slice_writes+1;
        end
    end
    wire valid, bad, lost;
    wire [7:0] data;
    ka750_receiver #(.BIT_CLOCKS(8)) monitor(.clk(clk),.reset(reset),.rx(tx),
        .take(valid),.valid(valid),.data(data),.framing(bad),.overrun(lost));
    always @(posedge clk) if(!reset) begin
        if ({framing,overrun,bad,lost} !== 0) $fatal(1,"serial framing or overrun");
        if(valid) begin
            if(LOAD_PCS && count>=N && count<N+PCS_BYTES) begin
                if(data!==PCS_TEXT[(N+PCS_BYTES-1-count)*8+:8] || (count==N && sectors!=43)) $fatal(1,"PCSLOD TXDB %h",data);
            end else if(LOAD_PCS && count>=N+PCS_BYTES && count<N+PCS_BYTES+SCRIPT_BYTES) begin
                if(sectors!=(count<N+PCS_BYTES+LOAD_BYTES ? SCRIPT_BLOCKS : BLOCKS) || data!==script_echo[count-N-PCS_BYTES])
                    $fatal(1,"DUABOO.CMD echo %h sectors %d",data,sectors);
            end else if(LOAD_PCS && count>=BANNER_START && count<BANNER_END) begin
                if(data!==VMS_TEXT[(BANNER_END-1-count)*8+:8])
                    $fatal(1,"VMS banner byte %d got %h",count-BANNER_START,data);
            end else if(date_run && count>=BANNER_END && count<DATE_END) begin
                if(data!==DATE_TEXT[(DATE_END-1-count)*8+:8])
                    $fatal(1,"VMS date prompt byte %d got %h",count-BANNER_END,data);
            end else if(date_input && count>=DATE_END && count<ECHO_END) begin
                if(data!==DATE_ECHO[(ECHO_END-1-count)*8+:8])
                    $fatal(1,"VMS date echo byte %d got %h",count-DATE_END,data);
            end else if(backup_run && count>=ECHO_END && count<ID_END) begin
                if(data!==BACKUP_ID[(ID_END-1-count)*8+:8])
                    $fatal(1,"BACKUP identification byte %d got %h",count-ECHO_END,data);
            end else if(backup_run && count>=ID_END && count<ID_END+5) begin
                // SS.hh depends on elapsed simulated time after setting TODR.
                if(count==ID_END+2 ? data!="." : data<"0" || data>(count==ID_END ? "5" : "9"))
                    $fatal(1,"BACKUP timestamp byte %d got %h",count-ID_END,data);
            end else if(backup_run && count>=ID_END+5 && count<PROMPT_END) begin
                if(data!==BACKUP_PROMPT[(PROMPT_END-1-count)*8+:8])
                    $fatal(1,"BACKUP prompt byte %d got %h",count-ID_END-5,data);
            end else if(copy_run && count>=PROMPT_END) begin
                if(count>=COPY_END || data!==COPY_ECHO[(COPY_END-1-count)*8+:8])
                    $fatal(1,"unexpected BACKUP output %h",data);
            end else if(backup_run && count>=PROMPT_END && count<REPLY_END) begin
                if(data!==BACKUP_REPLY[(REPLY_END-1-count)*8+:8])
                    $fatal(1,"BACKUP command reply byte %d got %h",count-PROMPT_END,data);
            end else if(count>=N || data!==EXPECTED[(N-1-count)*8+:8])
                $fatal(1,"serial byte %d got %h at %h",count,data,address);
            count <= count+1;
        end
    end
    // Poll the visible return of the response descriptor. Packet and
    // data writes must have reached external RAM before this transition.
    task end_packet(input [15:0] code, status);
        begin
            while(!ram['h980>>3][63]) tick();
            while(ram['h980>>3][63]) tick();
            if(ram['h980>>3][63:32]!==32'h4003ddc4 || ram['h988>>3][31:0]!==32'h4003dd90 ||
               ram['h9c0>>3][63:32]!==1 || ram['h9c8>>3][63:32]!=={status,code})
                $fatal(1,"MSCP response %h for %h",ram['h9c8>>3],code);
        end
    endtask
    task disk_block(input [31:0] expected_lba_disk, input integer destination, bytes);
        integer b, block_offset, prior_reads;
        reg [7:0] expected_bytes[0:511];
        begin
            prior_reads=disk_reads;
            end_packet('ha1,0);
            if($fseek(disk_file,expected_lba_disk*512,0)!=0)
                $fatal(1,"VMB expected disk bytes");
            if(disk_reads-prior_reads!=bytes/512 || disk_sector!==expected_lba_disk+bytes/512-1 ||
               ram['h9d0>>3][31:0]!==bytes)
                $fatal(1,"VMB disk read %h count %h",disk_sector,ram['h9d0>>3]);
            for(block_offset=0;block_offset<bytes;block_offset=block_offset+512) begin
                if($fread(expected_bytes,disk_file)!=512) $fatal(1,"short expected sector");
                for(b=0;b<512;b=b+1)
                    if(ram[(destination+block_offset+b)>>3][8*((destination+b)%8)+:8]!==expected_bytes[b])
                        $fatal(1,"VMB disk %h mismatch at byte %d",expected_lba_disk,block_offset+b);
            end
            $display("PASS VMB READ LBN %h, all %0d bytes at %h",expected_lba_disk,bytes,destination);
        end
    endtask
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task command(input string line, input integer extra);
        integer i,j,start;
        reg [7:0] ch;
        begin
            start=count;
            for(i=0;i<=line.len();i=i+1) begin
                ch=i==line.len()?13:line[i];
                rx=0; repeat(8) tick();
                for(j=0;j<8;j=j+1) begin rx=ch[j]; repeat(8) tick(); end
                rx=1; repeat(8) tick();
                while(count<start+i+1) tick();
            end
            while(count<start+line.len()+extra) tick();
        end
    endtask
    // The V4.6 image relocates file extents. Check a full 32 KiB
    // transfer after the MSCP write response, independent of the DMA bus.
    task check_copy;
        reg [7:0] src[0:511],dst[0:511];
        integer i,j;
        begin
            command(COPY_COMMAND,2);
            while(!sample_ready) tick();
            if(!rct_written || sectors_written<64 || !discovered_du1 ||
               $fseek(disk_file,'h1cf1*512,0)!=0 || $fseek(target,'h267b3*512,0)!=0)
                $fatal(1,"DU1 transfer prerequisites");
            for(i=0;i<64;i=i+1) begin
                if($fread(src,disk_file)!=512 || $fread(dst,target)!=512)
                    $fatal(1,"short verification read");
                for(j=0;j<512;j=j+1)
                    if(src[j]!==dst[j]) $fatal(1,"DU1 mismatch block %d byte %d",i,j);
            end
            $display("PASS BACKUP image copy through verified RCT write and 32 KiB extent on DU1");
        end
    endtask
    task check_read;
        integer n;
        begin
            if(sent!=19 || replies!=543 || sectors!=1 || sector_index!=512 ||
               dut.cpu.scratch[24]!==1 || dut.cpu.scratch[32]!==6 ||
               dut.cpu.scratch[36]!=='h01d0 || dut.cpu.scratch[37]!=='h01bc ||
               ram['h01d0>>3]!==64'h0000000600000002 ||
               ram['h01c8>>3]!==64'h0000fd2f00000000 ||
               ram['h01c0>>3]!==0 || ram['h01b8>>3]!==64'h000000000000f600)
                $fatal(1,"DD read PC %h R0 %h R8 %h frame %h %h %h sent %d replies %d",
                       pc,dut.cpu.scratch[24],dut.cpu.scratch[32],ram['h01b8>>3],
                       ram['h01c0>>3],ram['h01c8>>3],sent,replies);
            for(n=0;n<512;n=n+1)
                if(ram[('h0f600+n)>>3][8*(n%8)+:8]!==sector_byte[n])
                    $fatal(1,"DD sector 6 byte %d",n);
            $display("PASS CALLG frame, TU58 READ command, status and all 512 bytes of block 6 at 0F600");
        end
    endtask
    reg checked_first=0;
    always @(posedge clk) if(!FULL_ROM && !reset && !checked_first &&
                              pc=='hfafc && dut.cpu.native && dut.cpu.available) begin
        check_read();
        checked_first<=1;
    end
    task check_return;
        integer n;
        begin
            if(sent!=33 || replies!=1085 || sectors!=2 || sector_index!=1024 ||
               dut.cpu.scratch[24]!==1 || dut.cpu.scratch[32]!==7 ||
               dut.cpu.scratch[36]!==0 || dut.cpu.scratch[37]!==0 ||
               dut.cpu.scratch[38]!=='h01d0 || ram['h01d0>>3]!==64'h0000000700000002 ||
               ram['h01d8>>3]!==64'h4d5c648b0000f800 || ram['h01c8>>3]!==64'h0000fd4300000000)
                $fatal(1,"DD return PC %h R0 %h SP %h sent %d rx %d",pc,dut.cpu.scratch[24],dut.cpu.scratch[38],sent,replies);
            for(n=0;n<1024;n=n+1)
                if(ram[('h0f600+n)>>3][8*(n%8)+:8]!==sector_byte[n])
                    $fatal(1,"DD transfer byte %d",n);
            $display("PASS both TU58 reads, 1024 bytes, register restoration and RET to FD43");
        end
    endtask
    integer i,fd,j;
    reg [31:0] multiplier;
    integer first_set;
    reg [63:0] quad_source;
    reg [31:0] field_before;
    reg [79:0] expected_row;
    integer byte_base;
    task check_patch;
        begin
            if(!dut.pcs.enabled || dut.pcs.flag_mode || flag_writes!=8192 || slice_writes!=4097)
                $fatal(1,"PCS enables or counts flags %d slices %d",flag_writes,slice_writes);
            for(i=0;i<8192;i=i+1)
                if(dut.pcs.flags[i]!==sector_byte[47*512+i/8][i%8])
                    $fatal(1,"patch flag %d",i);
            for(i=0;i<1024;i=i+1) begin
                byte_base=49*512+10*i;
                for(j=0;j<10;j=j+1) expected_row[j*8+:8]=sector_byte[byte_base+j];
                if({dut.pcs.slice3[i],dut.pcs.slice2[i],dut.pcs.slice1[i],dut.pcs.slice0[i]}!==expected_row)
                    $fatal(1,"PCS row %d expected %h got %h",i,expected_row,
                           {dut.pcs.slice3[i],dut.pcs.slice2[i],dut.pcs.slice1[i],dut.pcs.slice0[i]});
            end
            $display("PASS PCSLOD serial messages, 8192 patch flags and 1024 full patch words");
        end
    endtask
    string rom_path;
    reg [7:0] rom_bytes[0:1023];
    initial begin
        for(i=0;i<262144;i=i+1) ram[i]=64'ha5a5a5a5a5a5a5a5;
        if($value$plusargs("tape=%s",tape_path)) begin
            fd=$fopen(tape_path,"rb");
            if(!fd || $fseek(fd,0,2)!=0 || $ftell(fd)!=262144 ||
               $fseek(fd,6*512,0)!=0 || $fread(sector_byte,fd,0,DIR_BYTES)!=DIR_BYTES)
                $fatal(1,"expected a 256 KiB TU58 cartridge");
            if(LOAD_PCS && ($fseek(fd,174*512,0)!=0 || $fread(sector_byte,fd,2048,19968)!=19968))
                $fatal(1,"missing PCSLOD image");
            if(LOAD_PCS && ($fseek(fd,6*512,0)!=0 || $fread(sector_byte,fd,43*512,2048)!=2048 ||
                            $fseek(fd,152*512,0)!=0 || $fread(sector_byte,fd,47*512,11264)!=11264))
                $fatal(1,"missing PCS750.BIN image");
            if(LOAD_PCS && ($fseek(fd,0,0)!=0 || $fread(sector_byte,fd,69*512,512)!=512 ||
                            $fseek(fd,10*512,0)!=0 || $fread(sector_byte,fd,70*512,11776)!=11776))
                $fatal(1,"missing CON03 bootstrap");
            if(LOAD_PCS && ($fseek(fd,6*512,0)!=0 ||
                            $fread(sector_byte,fd,BOOT_BLOCKS*512,2048)!=2048 ||
                            $fseek(fd,272*512,0)!=0 ||
                            $fread(sector_byte,fd,(SCRIPT_BLOCKS-1)*512,512)!=512))
                $fatal(1,"missing DUABOO.CMD");
            if(LOAD_PCS) begin
                if($fseek(fd,6*512,0)!=0 || $fread(sector_byte,fd,SCRIPT_BLOCKS*512,2048)!=2048 ||
                   $fseek(fd,215*512,0)!=0 || $fread(sector_byte,fd,VMB_START*512,VMB_BLOCKS*512)!=VMB_BLOCKS*512)
                    $fatal(1,"missing VMB.EXE");
                script_len=0;
                for(i=0;i<483;i=i+1) begin
                    if(i==0 || sector_byte[(SCRIPT_BLOCKS-1)*512+i-1]==10) begin
                        script_echo[script_len]=13; script_echo[script_len+1]=10;
                        script_len=script_len+2;
                    end
                    script_echo[script_len]=sector_byte[(SCRIPT_BLOCKS-1)*512+i];
                    script_len=script_len+1;
                end
                if(script_len!=SCRIPT_BYTES) $fatal(1,"unexpected CON03 script length");
            end
            $fclose(fd);
        end else if(LOAD_PCS) $fatal(1,"CON03 tape required");
        else for(i=0;i<1024;i=i+1) sector_byte[i]=(i*29+i/256+7)&255;
        if(FULL_ROM) begin
            // The ROM copy stage of BO.BOOT_SUB is still missing. Supply its
            // complete output in external RAM without patching the code.
            if(!$value$plusargs("rom=%s",rom_path)) $fatal(1,"missing ROM path");
            fd=$fopen(rom_path,"rb");
            if(!fd || $fread(rom_bytes,fd)!=1024 || $fgetc(fd)!=-1)
                $fatal(1,"expected a 1024-byte KA750 boot ROM");
            $fclose(fd);
            for(i=0;i<1024;i=i+1)
                ram[('hfa00+i)>>3][(i%8)*8+:8]=rom_bytes[i];
        end else begin
            // DD read routine and CALLG target. Keep the header,
            // initialization and argument setup as serial deposits.
            // Stop at FD43 after returning from the second CALLG.
            ram['hfa60>>3]=64'h0200000000000002;
            ram['hfa98>>3]=64'h529ae910055100d8;
            ram['hfaa0>>3]=64'h54f5855290e41054;
            ram['hfaa8>>3]=64'hd710d710545190f8;
            ram['hfab0>>3]=64'h0550d40213545191;
            ram['hfab8>>3]=64'haf53905001d036bb;
            ram['hfac0>>3]=64'h96af9ea3af58b0a1;
            ram['hfac8>>3]=64'hb05407d09eafb455;
            ram['hfad0>>3]=64'hd0f854f598105285;
            ram['hfad8>>3]=64'h0452f5a8105514ae;
            ram['hfae0>>3]=64'h9e1352f5f711ba10;
            ram['hfae8>>3]=64'hf7a595af1055e4ae;
            ram['hfaf0>>3]=64'hfca502008fb10819;
            ram['hfaf8>>3]=64'h000536ba50d40213;
            ram['hfd28>>3]=64'he800b9cf6efa02dd;
            ram['hfd30>>3]=64'h04aed60082310350;
            ram['hfd38>>3]=64'h6efa08ae02008fa0;
            ram['hfd40>>3]=64'h000000000000a5cf;
            ram['hfdf8>>3]=64'h0000000000000004;
            ram['hfde8>>3]=64'h5804acd053d40000;
            ram['hfdf0>>3]=64'h8ed5fcc23008acdd;
        end
        tick(); reset=0;
        while(count<25) tick();
        if(writes!=0 || dut.tape.cold!==0) $fatal(1,"startup touched RAM or left cold flag");
        command("D/P 200 5507D0",5); // MOVL #7,R5 / HALT
        // Evict the instruction line so the fetch must go out to DDR.
        command("D/P 1200 FFFFFFFF",5);
        // Mount and eject between deposit and START, with no CPU reset.
        img_size=262144; img_mounted=1; tick(); img_mounted=0; tick();
        if (tape_mounted!==1) $fatal(1,"mount");
        img_size=0; img_mounted=1; tick(); img_mounted=0; tick();
        if (tape_mounted!==0) $fatal(1,"eject");
        command("S 200",21);
        command("E/G 5",42);
        command("D/G 6 5A5A",5);
        repeat(100) tick();
        if (writes!=2 || !refetched || ram[576]!==64'ha5a5a5a5ffffffff ||
            reads==0 || ram[64]!==64'ha5a5a5a5005507d0 || count!=FIRST || pc!=='h204)
            $fatal(1,"system PC %h writes %d reads %d RAM %h",pc,writes,reads,ram[64]);
        $display("PASS cold serial console, DDR3 deposit, eviction, refetch, START, MOVL, HALT and R5 examine");
        cpu_reset=1; repeat(3) tick(); cpu_reset=0;
        while(count<FIRST+25) tick();
        command("E/G 5",42);
        // CMT098 line 5352 clears boot flags in R5 following MV.
        command("E/G 6",42);
        command("E/P 200",42);
        repeat(100) tick();
        if (count!=$bits(RESTARTED)/8 || writes!=2) $fatal(1,"reset transcript or writes");
        $display("PASS CPU reset clears R5 boot flags and preserves R6 and physical RAM across microverify");
        // DD header and SUBL3 #512,SP,R7 followed by PUSHR #63 and BSBW. Mount unit zero for the read.
        img_size=262144; img_mounted=1; tick(); img_mounted=0; tick();
        // CMT098 p.140, line 5590. With good RAM from zero, the second
        // page starts at 0200. DD derives the workspace base in R7 from SP.
        command("D/G E 0200",5);
        if(FULL_ROM) begin
            command("S FA02",3);
            // ADWC at FA70 modifies a longword at FA6A across the
            // checksum and the first two bytes of the preceding instruction.
            while(!(pc=='hfa38 && dut.cpu.native && dut.cpu.available)) tick();
            if(count!=N || writes!=22 || sent!=5 || replies!=1 || checksum_writes!=4 || upper_writes!=2 || break_ticks!=1 || dut.tape_break ||
               dut.cpu.scratch[31]!=='h0000 || dut.cpu.scratch[38]!=='h01e0 ||
               dut.cpu.scratch[26]!=='h10 || dut.cpu.scratch[28]!==1 ||
               ram['h01e0>>3]!==64'h0000fa0f0000fd10 ||
               ram['h01d8>>3]!==64'h0000fa380000fa76 || ram['hfa68>>3]!==64'hfaaf52a004040000)
                $fatal(1,"DD ROM at %h writes %d stack %h %h",pc,writes,ram['h01e0>>3],ram['h01d8>>3]);
            // FD1F computes the transfer address with a long displacement.
            // Check the arguments before the final PUSHL.
            while(!(pc=='hfd28 && dut.cpu.native && dut.cpu.commit)) tick();
            if(writes!=26 || dut.cpu.scratch[38]!=='h01d4 || dut.cpu.scratch[29]!==6 ||
               ram['h01d0>>3][63:32]!==6 || ram['h01d8>>3]!==64'h4d5c648b0000f600 ||
               ram['h01e0>>3]!==64'h0000fa0f00002305)
                $fatal(1,"DD stack %h %h %h SP %h writes %d",ram['h01d0>>3],ram['h01d8>>3],
                       ram['h01e0>>3],dut.cpu.scratch[38],writes);
            // At FAFC, TSTB and CMPW have accepted the drive's status
            // and 512-byte count. The next instruction is POPR.
            while(!(pc=='hfafc && dut.cpu.native && dut.cpu.available)) tick();
            check_read();
            while(!(pc=='hfd43 && dut.cpu.native && dut.cpu.commit)) tick();
            check_return();
            $display("PASS unmodified DD ROM through two complete block reads");
            if(LOAD_PCS) begin
                while(!(pc=='hfd8c && dut.cpu.native && dut.cpu.commit)) tick();
                tick(); // MOVZWL writes the file length on this edge.
                if(sectors!=4 || dut.cpu.scratch[28]!==174 || dut.cpu.scratch[30]!==39)
                    $fatal(1,"PCSLOD directory block %h length %h",dut.cpu.scratch[28],dut.cpu.scratch[30]);
                for(i=0;i<1024;i=i+1)
                    if(ram[('hf600+i)>>3][8*(i%8)+:8]!==sector_byte[1024+i])
                        $fatal(1,"directory byte %d",i);
                $display("PASS CON03 directory search, PCSLOD.EXE at block 174");
                while(!(pc=='h200 && dut.cpu.native && dut.cpu.available)) tick();
                if(sectors!=43 || sector_index!=43*512 || sent!=5+14*43 || replies!=1+542*43)
                    $fatal(1,"PCSLOD transfer length %d sent %d received %d",sector_index,sent,replies);
                for(i=0;i<19968;i=i+1)
                    if(ram[('h200+i)>>3][8*(i%8)+:8]!==sector_byte[2048+i])
                        $fatal(1,"PCSLOD byte %d",i);
                $display("PASS PCSLOD.EXE 19968 bytes and JMP to 0200");
                while(!(pc=='h6c8 && dut.cpu.native && dut.cpu.available)) tick();
                $display("PASS PCSLOD entry BRW to 06C8");
                while(!(pc=='h6e2 && dut.cpu.native && dut.cpu.commit)) tick();
                tick();
                if(dut.cpu.scratch[38]!=='h1c4 || ram['h1c0>>3][63:32]!=='h2c8 ||
                   ram['h1c8>>3]!==64'h00000df6ecd6648b)
                    $fatal(1,"PCSLOD stack %h %h SP %h",ram['h1c0>>3],ram['h1c8>>3],dut.cpu.scratch[38]);
                $display("PASS PCSLOD pushes filename and PC-relative buffer address");
                while(!(pc=='h4cee && dut.cpu.native && dut.cpu.available)) tick();
                if(sectors!=PATCH_BLOCKS || sector_index!=PATCH_BLOCKS*512 || count!=N+1 ||
                   sent!=RESTART_TX || replies!=RESTART_RX)
                    $fatal(1,"PCS transfer length %d sent %d received %d",sector_index,sent,replies);
                for(i=0;i<11264;i=i+1)
                    if(ram[('h8ee+i)>>3][8*((i+6)%8)+:8]!==sector_byte[47*512+i])
                        $fatal(1,"PCS750.BIN byte %d",i);
                $display("PASS PCS750.BIN 11264 bytes at 08EE, PC 4CEE");
                while(!(pc=='h4cfa && dut.cpu.native && dut.cpu.commit)) tick();
                tick();
                if(dut.cpu.ipl!==30 || dut.cpu.scratch[27]!==dut.cpu.scbb)
                    $fatal(1,"PCSLOD IPL %h SCBB %h R3 %h",dut.cpu.ipl,dut.cpu.scbb,dut.cpu.scratch[27]);
                $display("PASS PCSLOD processor register setup");
                while(!(pc=='h4d04 && dut.cpu.native && dut.cpu.commit)) tick();
                tick();
                // CMT098 p.146 sets SCBB to -1 at power-up. SCBB+4
                // wraps to address 3, crossing the longword boundary.
                if(dut.cpu.scbb!==32'hffffffff || ram[0][55:24]!=='h4dc5)
                    $fatal(1,"PCSLOD machine check vector %h SCBB %h",ram[0][55:24],dut.cpu.scbb);
                $display("PASS PCSLOD installs machine check vector before probing PCS");
                while(count<N+PCS_BYTES) tick();
                check_patch();
                while(!(pc=='hc000 && dut.cpu.native && dut.cpu.commit)) tick();
                if(sectors!=BOOT_BLOCKS || sector_index!=BOOT_BLOCKS*512 || break_ticks!=2 ||
                   sent!=10+14*BOOT_BLOCKS || replies!=2+542*BOOT_BLOCKS || dut.cpu.scratch[38]!=='h200)
                    $fatal(1,"boot handoff SP %h sectors %d breaks %d sent %d replies %d",
                           dut.cpu.scratch[38],sectors,break_ticks,sent,replies);
                for(i=0;i<11776;i=i+1)
                    if(ram[('hc000+i)>>3][8*(i%8)+:8]!==sector_byte[70*512+i])
                        $fatal(1,"bootstrap byte %d",i);
                $display("PASS CON03 block zero, 11776 bytes and JMP @(SP)+ to C000");
                while(!(pc=='hc034 && dut.cpu.native && dut.cpu.commit)) tick();
                if(dut.cpu.scbb!=='hee00 || dut.cpu.scratch[31]!=='hee00)
                    $fatal(1,"bootstrap SCBB %h R7 %h",dut.cpu.scbb,dut.cpu.scratch[31]);
                for(i=0;i<128;i=i+1)
                    if(ram[('hee00>>3)+i/2][32*(i%2)+:32]!=='hc895)
                        $fatal(1,"vector %d got %h R6 %h",i,ram[('hee00>>3)+i/2],dut.cpu.scratch[30]);
                $display("PASS bootstrap fills 128 exception vectors and loads SCBB");
                while(!(pc=='hc05e && dut.cpu.native && dut.cpu.commit)) tick();
                if(dut.cpu.scratch[36]!=='hf5fc || dut.cpu.scratch[37]!=='hf5c0 ||
                   dut.cpu.scratch[38]!=='hf5c0 || ram['hf5f8>>3][63:32]!==0 ||
                   ram['hf5d0>>3][31:0]!=='hc05b || ram['hf5c0>>3][63:48]!=='h2ffc)
                    $fatal(1,"bootstrap CALLS frame %h PC %h",ram['hf5c0>>3],ram['hf5d0>>3]);
                $display("PASS bootstrap CALLS to C05E with R2-R11 saved");
                while(!(pc=='hc110 && dut.cpu.native && dut.cpu.commit)) tick();
                if(ram['hc9d8>>3][15]!==1) $fatal(1,"BBCS failed to set bit 15");
                $display("PASS bootstrap memory BBC, indexed BITL and BBCS");
                while(!(pc=='he530 && dut.cpu.native && dut.cpu.commit)) tick();
                if(dut.cpu.scratch[38]!=='hf524) $fatal(1,"argument stack before CALLS");
                while(!(pc=='he535 && dut.cpu.native && dut.cpu.commit)) tick();
                if(dut.cpu.scratch[38]!=='hf52c) $fatal(1,"RET argument cleanup");
                while(!(pc=='he5ee && dut.cpu.native && dut.cpu.commit)) tick();
                tick();
                while(!(dut.cpu.native && dut.cpu.commit)) tick();
                if(pc!=='he6fb) $fatal(1,"CASEB target %h",pc);
                $display("PASS bootstrap CMPZV, indexed MOVZBL, RET and CASEB to E6FB");
                while(!(pc=='he73c && dut.cpu.native && dut.cpu.commit)) tick();
                if(dut.cpu.scratch[38]!=='hf524 ||
                   ram['hf524>>3][63:32]!==dut.cpu.scratch[25]+dut.cpu.scratch[32]+2)
                    $fatal(1,"indexed PUSHAB failed to push 2(R1)[R8]");
                while(!(pc=='he5a5 && dut.cpu.native && dut.cpu.commit)) tick();
                $display("PASS bootstrap CVTWL, indexed PUSHAB and deferred BBS");
                while(!(pc=='he5a9 && dut.cpu.native && dut.cpu.commit)) tick();
                while(!(pc=='he5ae && dut.cpu.native && dut.cpu.commit)) tick();
                tick(); // IRD1 writes R2 on the same edge that dispatches BNEQ.
                if(dut.cpu.fpd!==0 || dut.cpu.nzvc[2]!==0 ||
                   dut.cpu.scratch[24]!==dut.cpu.scratch[26])
                    $fatal(1,"CMPC3 exit %h R0 %h R2 %h",dut.cpu.nzvc,dut.cpu.scratch[24],dut.cpu.scratch[26]);
                while(!(pc=='he850 && dut.cpu.native && dut.cpu.commit)) tick();
                $display("PASS bootstrap CMPC3 mismatch, PC restoration and branch to E850");
                while(!(pc=='he855 && dut.cpu.native && dut.cpu.commit)) tick();
                multiplier=(dut.cpu.scratch[28] >> 11) & 63;
                while(!(pc=='he858 && dut.cpu.native && dut.cpu.commit)) tick();
                if(dut.cpu.scratch[25] !== (multiplier << 2))
                    $fatal(1,"MULL2 R1 %h field %h",dut.cpu.scratch[25],multiplier);
                while(!(pc=='he5b0 && dut.cpu.native && dut.cpu.commit)) tick();
                while(!(pc=='he77c && dut.cpu.native && dut.cpu.commit)) tick();
                while(!(pc=='he795 && dut.cpu.native && dut.cpu.commit)) tick();
                while(!(pc=='hc2ef && dut.cpu.native && dut.cpu.commit)) tick();
                if(dut.cpu.scratch[38]!=='hf49c)
                    $fatal(1,"indexed CALLG stack %h",dut.cpu.scratch[38]);
                $display("PASS bootstrap MULL2, PC-relative EXTZV, indexed CMPB, BBCC and indexed CALLG");
                while(!(pc=='hc282 && dut.cpu.native && dut.cpu.commit)) tick();
                first_set=0;
                while(first_set<6 && !ram['hc9d8>>3][first_set]) first_set=first_set+1;
                while(!(pc=='hc289 && dut.cpu.native && dut.cpu.commit)) tick();
                tick();
                if(first_set>=6 || dut.cpu.scratch[24]!==first_set || dut.cpu.nzvc!==0)
                    $fatal(1,"FFS R0 %h expected %d",dut.cpu.scratch[24],first_set);
                while(!(pc=='hc813 && dut.cpu.native && dut.cpu.commit)) tick();
                if(ram['hc9d8>>3][first_set]!==0)
                    $fatal(1,"BBCC did not clear bit %d",first_set);
                $display("PASS bootstrap FFS bit %d, BBCC and CASEB to C813",first_set);
                while(!(pc=='hc84e && dut.cpu.native && dut.cpu.commit)) tick();
                quad_source={ram['hca20>>3][31:0],ram['hca18>>3][63:32]};
                while(!(pc=='hc866 && dut.cpu.native && dut.cpu.commit)) tick();
                if(ram['hc9f8>>3]!==quad_source)
                    $fatal(1,"MOVQ got %h expected %h",ram['hc9f8>>3],quad_source);
                while(!(pc=='hc6fa && dut.cpu.native && dut.cpu.commit)) tick();
                $display("PASS bootstrap MOVQ CA1C to C9F8 and CALLS to BRW at C885");
                while(!(pc=='hc732 && dut.cpu.native && dut.cpu.commit)) tick();
                if(dut.cpu.scratch[38]!=='hf4d0 || ram['hf4d0>>3]!==0)
                    $fatal(1,"CLRQ stack at %h",dut.cpu.scratch[38]);
                while(!(pc=='hd905 && dut.cpu.native && dut.cpu.commit)) tick();
                $display("PASS bootstrap CLRQ -(SP) and MOVQ @4(AP),R5");
                while(!(pc=='hd999 && dut.cpu.native && dut.cpu.commit)) tick();
                while(!(pc=='hc1b8 && dut.cpu.native && dut.cpu.commit)) tick();
                field_before=ram['hc9d8>>3][31:0];
                while(!(pc=='hc1bf && dut.cpu.native && dut.cpu.commit)) tick();
                if(ram['hc9d8>>3][31:0] !== (field_before & 32'hffffff80))
                    $fatal(1,"INSV at C1B8 changed adjacent bits");
                while(!(pc=='hc131 && dut.cpu.native && dut.cpu.commit)) tick();
                if(sectors!=SCRIPT_BLOCKS || sector_index!=SCRIPT_BLOCKS*512 || sent!=10+14*SCRIPT_BLOCKS ||
                   replies!=2+542*SCRIPT_BLOCKS || count!=N+PCS_BYTES+5)
                    $fatal(1,"script read sectors %d TX %d RX %d serial %d",sectors,sent,replies,count);
                $display("PASS ADDW3, INSV, TU58 directory reread and DUABOO.CMD block 272 comment");
                while(!(pc=='hd22c && dut.cpu.native && dut.cpu.commit)) tick();
                while(!(pc=='hc309 && dut.cpu.native && dut.cpu.commit)) tick();
                if(count!=N+PCS_BYTES+LOAD_BYTES || ram['hf580>>3]!==64'h00ffe000_00000011 ||
                   ram['hf588>>3][31:0]!=='h3f468 || ram['hf590>>3]!==0 ||
                   ram['hf5b8>>3][31:0]!=='h200)
                    $fatal(1,"DUABOO serial %d saved registers %h %h %h %h",count,
                           ram['hf580>>3],ram['hf588>>3],ram['hf590>>3],ram['hf5b8>>3]);
                $display("PASS DUABOO.CMD LOCC, EMUL, register deposits and LOAD VMB.EXE command echo");
                while(!(pc=='h200 && dut.cpu.native && dut.cpu.commit)) tick();
                if(count!=N+PCS_BYTES+SCRIPT_BYTES || sectors!=BLOCKS || sector_index!=BLOCKS*512 ||
                   sent!=10+14*BLOCKS || replies!=2+542*BLOCKS || dut.cpu.scratch[38]!=='h200 ||
                   dut.cpu.scratch[24]!=='h11 || dut.cpu.scratch[25]!=='hffe000 ||
                   dut.cpu.scratch[26]!=='h3f468 || dut.cpu.scratch[27]!==0 ||
                   dut.cpu.scratch[28]!==0 || dut.cpu.scratch[29]!==0)
                    $fatal(1,"VMB handoff sectors %d serial %d PC %h SP %h",sectors,count,pc,dut.cpu.scratch[38]);
                for(i=0;i<VMB_BLOCKS*512;i=i+1)
                    if(ram[('h200+i)>>3][8*(i%8)+:8]!==sector_byte[VMB_START*512+i])
                        $fatal(1,"VMB byte %d",i);
                $display("PASS DUABOO START 200 and all 29184 VMB bytes with MSCP registers");
                while(!(pc=='h3c14 && dut.cpu.native && dut.cpu.commit)) tick();
                if(dut.cpu.scratch[31]!=='h7400) $fatal(1,"VMB vector table base %h",dut.cpu.scratch[31]);
                while(!(pc=='h3c1a && dut.cpu.native && dut.cpu.commit)) begin
                    if(address=='h2bf6 && dut.cpu.commit) saw_sid_patch=1;
                    tick();
                end
                tick(); // IRD commits the preceding register write on this edge.
                if(!saw_sid_patch || dut.cpu.scbb!=='h7400 || dut.cpu.scratch[32]!==32'h020063ff)
                    $fatal(1,"VMB patch %b SCBB %h SID %h",saw_sid_patch,dut.cpu.scbb,dut.cpu.scratch[32]);
                $display("PASS VMB.EXE SCBB setup and CON03 patch 2BF6 for MFPR SID");
                while(!(pc=='h3c9f && dut.cpu.native && dut.cpu.commit)) tick();
                if(cleared!=512) $fatal(1,"MOVC5 cleared %d bytes",cleared);
                if(dut.cpu.scratch[35]!==0) $fatal(1,"VMB parameter block base %h",dut.cpu.scratch[35]);
                for(i=0;i<64;i=i+1)
                    if(ram[i]!==0) $fatal(1,"VMB MOVC5 offset %h = %h",8*i,ram[i]);
                while(!(pc=='h3cb9 && dut.cpu.native && dut.cpu.commit)) tick();
                for(i=0;i<4;i=i+1)
                    if(ram[(28+4*i)>>3][32*((i+1)%2)+:32]!==dut.cpu.scratch[24+i])
                        $fatal(1,"VMB parameter block R%d",i);
                $display("PASS VMB MOVC5 512 bytes and MOVQ R0-R3");
                while(!(pc=='h54a9 && dut.cpu.native && dut.cpu.commit)) tick();
                if(csr_seen!==7 || dut.cpu.scratch[27]!==4096 || dut.controller.control!=='h10000000 ||
                   ram['h54>>3][63:32]!=='hffffffff || ram['h5c>>3][63:32]!=='hffffffff)
                    $fatal(1,"VMB CSR %b pages %h CSR1 %h neg %h %h",csr_seen,dut.cpu.scratch[27],
                           dut.controller.control,ram['h54>>3][63:32],ram['h5c>>3][63:32]);
                $display("PASS VMB MS750 controller scan and corrected error reporting enable");
                while(!(address=='h2b6d && dut.cpu.commit)) tick();
                if(!absent_controller || !dut.cpu.bus_error || dut.cpu.va!=='hf22000 ||
                   zero_words!=507904 || checked_words!=507904 || !dut.cpu.cache_disabled)
                    $fatal(1,"VMB zero %d check %d VA %h absent %b",zero_words,checked_words,dut.cpu.va,absent_controller);
                $display("PASS VMB 507904 longword writes and reads, F22000 bus error and PCS handler");
                while(!(pc=='h54da && dut.cpu.native && dut.cpu.commit)) tick();
                if(!found_ubi || machine_checks!=14 || dut.cpu.bus_error || dut.cpu.scratch[38]!=='h85f0 ||
                   dut.cpu.scratch[28]!=='hf40000)
                    $fatal(1,"VMB scan checks %d R4 %h",machine_checks,dut.cpu.scratch[28]);
                controller_scan_done=1;
                $display("PASS VMB found UI750 slot 8 and recovered from 14 absent slots");
                // ASHL #9,R0,44(R11) must preserve the RPB base. A
                // clobbered R11 sends the later indexed JSB into garbage.
                while(!(pc=='h3e99 && dut.cpu.native && dut.cpu.commit)) tick();
                if(dut.cpu.scratch[35]!==0 || ram['h44>>3][63:32]!==512)
                    $fatal(1,"VMB ASHL base %h bytes %h",dut.cpu.scratch[35],ram['h44>>3][63:32]);
                while(!(pc=='h3a01 && dut.cpu.native && dut.cpu.commit)) tick();
                if(dut.cpu.scratch[35]!==0 || ram['h34>>3][63:32]!=='h5ac ||
                   ram['h85fc>>3][63:32]!=='h40b2 || dut.cpu.bus_error)
                    $fatal(1,"VMB device vector %h return %h",ram['h34>>3],ram['h85fc>>3]);
                while(!(pc=='h481b && dut.cpu.native && dut.cpu.commit)) tick();
                if(ram['h5c>>3][63:32]!=='hf30000 || ram['h54>>3][63:32]!=='hfff468 ||
                   ram['h20>>3][31:0]!==8 || ram['ha0>>3][23:8]!==16'h28 ||
                   dut.cpu.scratch[24]!=='hf30000 || dut.cpu.bus_error)
                    $fatal(1,"VMB UBA %h CSR %h slot %h type %h R0 %h",ram['h5c>>3],
                           ram['h54>>3],ram['h20>>3],ram['ha0>>3],dut.cpu.scratch[24]);
                $display("PASS VMB device vector, DIVL2 slot 8 and UBA setup before I/O reset");
                while(!(pc=='h482d && dut.cpu.native && dut.cpu.commit)) tick();
                if(map_writes!==496) $fatal(1,"VMB cleared %d MAP entries",map_writes);
                while(!(pc=='h40e7 && dut.cpu.native && dut.cpu.commit)) tick();
                if(ub_probes!=121 || dut.cpu.bus_error || dut.cpu.nxm || dut.cpu.scratch[38]!=='h8600)
                    $fatal(1,"UNIBUS probe count %d SP %h",ub_probes,dut.cpu.scratch[38]);
                $display("PASS VMB I/O reset, 496 UI750 MAP clears and 121 NXM probes");
                while(!(pc=='h80e && dut.cpu.native && dut.cpu.commit)) tick();
                if(dut.cpu.scratch[24]!=='h5ac || dut.cpu.scratch[25]!=='h260 ||
                   dut.cpu.scratch[38]!=='h85d0 || dut.cpu.stream[15:0]!=='h38db)
                    $fatal(1,"VMB CALLG driver entry");
                while(!(pc=='h811 && dut.cpu.native && dut.cpu.commit)) tick();
                tick();
                if(dut.cpu.scratch[24]!==0) $fatal(1,"driver MAPEN %h",dut.cpu.scratch[24]);
                $display("PASS VMB driver CALLG at 080C and MFPR MAPEN");
                // CLRW (Rn) at 088E starts controller initialization.
                while(!(dut.memory_request && dut.memory_address=='hfff468)) tick();
                if(map_writes!=498 || pc!=='h890 || !dut.memory_write || dut.memory_lanes!==3 ||
                   dut.memory_write_data[15:0]!==0 || !dut.uda_ready || dut.memory_fault)
                    $fatal(1,"UDA IP request PC %h lanes %b data %h",pc,dut.memory_lanes,dut.memory_write_data);
                while(!dut.uda.running) tick();
                if(sa_writes!==4 || init_beats!==7 || dut.uda.ring_base!==18'h3dd84 ||
                   ram['h980>>3]!==0 || ram['h988>>3][31:0]!==0)
                    $fatal(1,"UDA initialization SA %d DMA %d ring %h",sa_writes,init_beats,dut.uda.ring_base);
                $display("PASS original VMB UDA IP/SA handshake, mapped ring DMA and GO");
                while(!dut.uda.poll) tick();
                // Both descriptors are owned by the controller. The command
                // address points past the four-byte port header.
                if(ram['h980>>3]!==64'h8003ddc4_00000000 ||
                   ram['h988>>3]!==64'h00010030_8003dd90 ||
                   ram['h990>>3]!==1 || ram['h998>>3]!==4 ||
                   ram['h9a0>>3]!==255 || ram['h9a8>>3]!==0)
                    $fatal(1,"VMB MSCP ring or SET CONTROLLER CHARACTERISTICS packet");
                end_packet('h84,0);
                if(ram['h9c0>>3][31:0]!==32'h0002001c) $fatal(1,"SCC length or credits");
                end_packet('h89,disk_file ? 0 : 'h23);
                $display("PASS VMB SET CONTROLLER CHARACTERISTICS and ONLINE");
                if(disk_file) begin
                    if(ram['h9e8>>3][31:0]!==disk_size/512) $fatal(1,"ONLINE capacity");
                    disk_block(1,'h50018,512);
                    disk_block('h25ff6,'h50018,512);
                    disk_block('h25ff9,'h8600,512);
                    disk_block('h25fce,'h503ec,1024);
                    disk_block('h25fff,'h8600,512);
                    disk_block(6,'h503ec,512);
                    disk_block('h26000,'h8600,512);
                    disk_block('h10b,'h503ec,2048);
                    disk_block('h26002,'h8600,512);
                    disk_block('h5d,'h4600,93*512);
                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h4600)) tick();
                    if(dut.cpu.stream[7:0]!=='hd0 || dut.cpu.scratch[38]!=='h4600)
                        $fatal(1,"SYSBOOT entry");
                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h4843)) tick();
                    $display("PASS VMB entered SYSBOOT.EXE at 4600 and executed through PC 4843");
                    disk_block('h26005,'h11c00,512);
                    while(!(dut.cpu.native && dut.cpu.commit && pc=='hda81)) tick();
                    disk_block('h114,'h11c00,512);
                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h66ba)) tick();
                    $display("PASS SYSBOOT read SYS.EXE header and first block, executed deferred ADDL2 and MOVQ");
                    disk_block(1,'h11e00,512);
                    disk_block('h25ff6,'h11e00,512);
                    repeat(2) begin
                        disk_block('h25ff9,'h11c00,512);
                        disk_block('h25fce,'h11c00,512);
                    end
                    disk_block('h25ff7,'h11c00,512);
                    disk_block('h26003,'h11c00,512);
                    disk_block('hba,'h11c00,15*512);
                    disk_block(6,'h11c00,512);
                    disk_block(6,'h11c00,512);
                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h5430)) tick();
                    if(dut.cpu.stream[23:0]!==24'h3f50da || dut.cpu.mme)
                        $fatal(1,"expected physical MTPR R0,TBCK");
                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h5433)) tick();
                    if(dut.cpu.nzvc[1]!==1) $fatal(1,"physical TBCK did not set V");
                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h547a)) tick();
                    // IRD1 dispatch shares the last cycle with the
                    // R2 write at 0B7E. Sample after that edge.
                    tick();
                    // MATCHC #1,54F6,#1,54F6 uses two PC-relative word
                    // displacements. Both pointers must advance by one.
                    if(dut.cpu.nzvc!==4 || dut.cpu.fpd!==0 ||
                       dut.cpu.scratch[24]!==0 || dut.cpu.scratch[25]!=='h54f7 ||
                       dut.cpu.scratch[26]!==0 || dut.cpu.scratch[27]!=='h54f7)
                        $fatal(1,"SYSBOOT MATCHC NZVC %h FPD %b R0–3 %h %h %h %h",dut.cpu.nzvc,dut.cpu.fpd,
                               dut.cpu.scratch[24],dut.cpu.scratch[25],dut.cpu.scratch[26],dut.cpu.scratch[27]);
                    $display("PASS SYSBOOT read VAXVMSSYS.PAR, executed TBCK and MATCHC");
                    // DIVP #1,54F8,#1,54F7,#1,54F9. Check the saved state
                    // before the first divisor read, including PC-PCBACK.
                    while(!(address=='h11fc && dut.cpu.commit)) tick();
                    if(pc!=='h548d || dut.cpu.fpd!==1 || dut.cpu.nzvc!==1 ||
                       dut.cpu.scratch[24]!=='h0b000000 || dut.cpu.scratch[25]!=='h54f8 ||
                       dut.cpu.scratch[27]!=='h54f7 || dut.cpu.scratch[29]!=='h54f9 ||
                       dut.cpu.scratch[4]!==1 || dut.cpu.scratch[5]!==1 || dut.cpu.scratch[6]!==0)
                        $fatal(1,"DIVP setup PC %h CC %h R0/1/3/5 %h %h %h %h",pc,dut.cpu.nzvc,
                               dut.cpu.scratch[24],dut.cpu.scratch[25],dut.cpu.scratch[27],dut.cpu.scratch[29]);
                    $display("PASS SYSBOOT DIVP operand fetch and restart setup");
                    if($test$plusargs("divisor")) begin
                        while(address!=='h1093) tick();
                        if(dut.cpu.scratch[16]!=='h03000000 || dut.cpu.scratch[17]!==0 ||
                           dut.cpu.scratch[18]!==0 || dut.cpu.scratch[19]!==0 ||
                           dut.cpu.scratch[26]!==1 || dut.cpu.flow.alus!==0)
                            $fatal(1,"DIVP packed divisor %h count %h",dut.cpu.scratch[16],dut.cpu.scratch[26]);
                        $display("PASS SYSBOOT DIVP normalized divisor from 54F8");
                        while(address!=='h130f) tick();
                        if(pc!=='h54f8 || dut.cpu.va!=='h54f9 || dut.cpu.scratch[38]!=='h45c4 ||
                           dut.cpu.scratch[1]!=='h3c || dut.cpu.scratch[2]!==1 || dut.cpu.scratch[4]!==0 ||
                           ram['h45c4>>3][63:32]!==0 || ram['h45c8>>3]!==0 ||
                           ram['h45d0>>3][31:0]!=='h03000000)
                            $fatal(1,"DIVP stack PC %h VA %h SP %h",pc,dut.cpu.va,dut.cpu.scratch[38]);
                        $display("PASS SYSBOOT DIVP dividend workspace and quotient setup");
                        while(!(dut.cpu.native && dut.cpu.commit && pc=='h548d)) tick();
                        tick();
                        if(ram['h54f9>>3][15:8]!==8'h1c || dut.cpu.nzvc!==0 || dut.cpu.fpd!==0 ||
                           dut.cpu.scratch[38]!=='h45d4 || dut.cpu.scratch[24]!==0 ||
                           dut.cpu.scratch[25]!=='h54f8 || dut.cpu.scratch[26]!==0 ||
                           dut.cpu.scratch[27]!=='h54f7 || dut.cpu.scratch[28]!==0 ||
                           dut.cpu.scratch[29]!=='h54f9)
                            $fatal(1,"DIVP quotient %h CC %h SP %h",ram['h54f9>>3][15:8],dut.cpu.nzvc,dut.cpu.scratch[38]);
                        $display("PASS SYSBOOT DIVP 3C / 3C = 1C at 54F9 and restored SP");
                        while(!(dut.cpu.native && dut.cpu.commit && pc=='h549e)) tick();
                        tick();
                        if(ram['h54f9>>3][15:8]!==8'h33 || dut.cpu.nzvc!==1 || dut.cpu.fpd!==0 ||
                           dut.cpu.scratch[38]!=='h45d4 || dut.cpu.scratch[24]!==1 ||
                           dut.cpu.scratch[25]!=='h54f7 || dut.cpu.scratch[26]!==0 ||
                           dut.cpu.scratch[27]!=='h54fe || dut.cpu.scratch[28]!==0 ||
                           dut.cpu.scratch[29]!=='h54fa)
                            $fatal(1,"EDITPC result %h CC %h R1 %h R3 %h R5 %h",ram['h54f9>>3][15:8],
                                   dut.cpu.nzvc,dut.cpu.scratch[25],dut.cpu.scratch[27],dut.cpu.scratch[29]);
                        $display("PASS SYSBOOT EDITPC 91 00 packed 3C to ASCII 33 at 54F9");
                        // Table at 549E spans instruction bytes. Input 41 selects
                        // entries 1 then E, giving 57088F9E then 539288F9.
                        while(!(dut.cpu.native && dut.cpu.commit && pc=='h54ae)) tick();
                        tick();
                        if(dut.cpu.scratch[24]!=='h539288f9 || dut.cpu.scratch[25]!==0 ||
                           dut.cpu.scratch[26]!==0 || dut.cpu.scratch[27]!=='h54f7 ||
                           dut.cpu.nzvc!==0 || dut.cpu.fpd!==0 || dut.cpu.scratch[38]!=='h45d4)
                            $fatal(1,"CRC R0 %h R3 %h CC %h",dut.cpu.scratch[24],dut.cpu.scratch[27],dut.cpu.nzvc);
                        $display("PASS SYSBOOT CRC 41 using unaligned table 549E");
                        while(!(dut.cpu.native && dut.cpu.commit && pc=='h54b7)) tick();
                        tick();
                        if(dut.cpu.scratch[24]!=='h4000 || dut.cpu.scratch[25]!==0 || dut.cpu.nzvc[3:1]!==0)
                            $fatal(1,"MOVD R0 %h R1 %h",dut.cpu.scratch[24],dut.cpu.scratch[25]);
                        while(!(dut.cpu.native && dut.cpu.commit && pc=='h54c0)) tick();
                        tick();
                        if(dut.cpu.scratch[24]!=='h4000 || dut.cpu.nzvc[3:1]!==0)
                            $fatal(1,"MOVF R0 %h",dut.cpu.scratch[24]);
                        $display("PASS SYSBOOT MOVD and MOVF short literals");
                        // No WCS. SYSBOOT catches the reserved opcode and advances
                        // the saved PC by R7 before returning to the next probe.
                        while(!(dut.cpu.native && dut.cpu.commit && pc=='h54d8)) tick();
                        if(dut.cpu.scratch[38]!=='h45cc || ram['h45cc>>3][63:32]!=='h54c6 ||
                           dut.cpu.scratch[31]!==4)
                            $fatal(1,"FD handler SP %h frame %h R7 %h",dut.cpu.scratch[38],
                                   ram['h45cc>>3],dut.cpu.scratch[31]);
                        $display("PASS SYSBOOT FD50 fault at 54C6 through SCB to 54D8");
                        while(!(dut.cpu.native && dut.cpu.commit && pc=='h54ca)) tick();
                        if(dut.cpu.scratch[38]!=='h45d4) $fatal(1,"MOVG return SP");
                        while(!(dut.cpu.native && dut.cpu.commit && pc=='h54d8)) tick();
                        if(dut.cpu.scratch[38]!=='h45cc || ram['h45cc>>3][63:32]!=='h54d0)
                            $fatal(1,"MOVH fault frame %h",ram['h45cc>>3]);
                        while(!(dut.cpu.native && dut.cpu.commit && pc=='h54d4)) tick();
                        if(dut.cpu.scratch[38]!=='h45d4) $fatal(1,"MOVH return SP");
                        $display("PASS SYSBOOT both missing WCS probes and REI");
                        while(!(dut.cpu.native && dut.cpu.commit && pc=='h5588)) tick();
                        begin : check_movab
                            reg [31:0] index, base;
                            // IRD1 also retires the prior instruction (MOVQ R1 high half).
                            tick();
                            index=dut.cpu.scratch[24]; base=dut.cpu.scratch[25];
                            while(!(dut.cpu.native && dut.cpu.commit && pc=='h558c)) tick();
                            tick();
                            if(dut.cpu.scratch[24]!==base-1+index || dut.cpu.scratch[25]!==base-1)
                                $fatal(1,"MOVAB base %h index %h R0 %h R1 %h",base,index,dut.cpu.scratch[24],dut.cpu.scratch[25]);
                        end
                        while(!(dut.cpu.native && dut.cpu.commit && pc=='h6c8a)) tick();
                        if(dut.cpu.scratch[38]!=='h45fc) $fatal(1,"deferred ADDL3 SP");
                        $display("PASS SYSBOOT indexed MOVAB and deferred ADDL3 through 6C8A");
                        while(!(dut.cpu.native && dut.cpu.commit && pc=='h5ff4)) tick();
                        begin : check_divl3
                            reg signed [31:0] dividend, divisor;
                            tick();
                            dividend=dut.cpu.scratch[26]; divisor=dut.cpu.scratch[29];
                            while(!(dut.cpu.native && dut.cpu.commit && pc=='h5ff8)) tick();
                            tick();
                            if(!divisor || dut.cpu.scratch[27]!==dividend/divisor ||
                               dut.cpu.scratch[26]!==dividend || dut.cpu.scratch[29]!==divisor)
                                $fatal(1,"DIVL3 %h / %h got %h",dividend,divisor,dut.cpu.scratch[27]);
                            $display("PASS SYSBOOT DIVL3 %h / %h = %h",dividend,divisor,dut.cpu.scratch[27]);
                        end
                        while(!(dut.cpu.native && dut.cpu.commit && pc=='h60ef)) tick();
                        begin : check_indexed
                            reg [31:0] dest, expected;
                            tick();
                            // BISL3 #F0000000,R0,@2058(PC)[R2]
                            dest=ram['h8154>>3][63:32]+4*dut.cpu.scratch[26];
                            expected=dut.cpu.scratch[24]|32'hf0000000;
                            if((^dest)===1'bx || dest>='h200000 || dest[1:0]!=0)
                                $fatal(1,"BISL3 destination %h",dest);
                            while(!(dut.cpu.native && dut.cpu.commit && pc=='h60fc)) tick();
                            tick();
                            if(ram[dest>>3][32*dest[2]+:32]!==expected)
                                $fatal(1,"BISL3 at %h expected %h",dest,expected);
                            $display("PASS SYSBOOT indexed deferred BISL3 at %h = %h",dest,expected);
                        end
                        while(!(dut.cpu.native && dut.cpu.commit && pc=='h6379)) tick();
                        begin : check_page_setup
                            reg [31:0] sbr,slr,p0lr,p0br,entry;
                            integer clears;
                            sbr=ram['h8154>>3][63:32];
                            slr=ram['h8140>>3][31:0];
                            while(!(dut.cpu.native && dut.cpu.commit && pc=='h6386)) tick();
                            tick();
                            p0lr=dut.cpu.scratch[27] & 32'h003fffff;
                            while(!(dut.cpu.native && dut.cpu.commit && pc=='h639c)) tick();
                            tick();
                            p0br=dut.cpu.scratch[25];
                            entry=dut.cpu.scratch[24];
                            clears=0;
                            while(!(dut.cpu.native && dut.cpu.commit && pc=='h63a2)) begin
                                if(dut.cpu.clear_tb) begin
                                    if({dut.cpu.tb_address[31],dut.cpu.tb_address[15:9]}!==clears[7:0])
                                        $fatal(1,"TBIA row %d VA %h",clears,dut.cpu.tb_address);
                                    clears=clears+1;
                                end
                                tick();
                            end
                            if(clears!=256 || dut.cpu.scratch[52]!==sbr || dut.cpu.scratch[53]!==slr ||
                               dut.cpu.scratch[48]!==p0br || dut.cpu.scratch[49]!==p0lr)
                                $fatal(1,"TBIA %d SBR %h/%h SLR %h/%h P0BR %h/%h P0LR %h/%h",clears,
                                       dut.cpu.scratch[52],sbr,dut.cpu.scratch[53],slr,
                                       dut.cpu.scratch[48],p0br,dut.cpu.scratch[49],p0lr);
                            tick();
                            while(!(dut.cpu.native && dut.cpu.commit)) tick();
                            if(pc!==entry || entry>='h200000 || entry<'h10000)
                                $fatal(1,"SYSBOOT JMP PC %h R0 %h",pc,entry);
                            $display("PASS SYSBOOT SBR %h SLR %h P0BR %h P0LR %h TBIA JMP %h",sbr,slr,p0br,p0lr,entry);
                            while(!(dut.cpu.native && dut.cpu.commit && pc==entry+4)) tick();
                            if(dut.cpu.stream[23:0]!==24'h3801da || dut.cpu.mme!==0)
                                $fatal(1,"expected MTPR #1,MAPEN with mapping off");
                            while(!(dut.cpu.native && dut.cpu.commit && pc=='h80024ead)) tick();
                            if(dut.cpu.mme!==1 || dut.cpu.stream[7:0]!==8'hd0)
                                $fatal(1,"missing mapped MOVL at %h",pc);
                            $display("PASS MAPEN and JMP through process and system translations");
                            while(!(dut.cpu.native && dut.cpu.commit && pc=='h80024eb4)) tick();
                            tick();
                            if(dut.cpu.scratch[38]!=='h801c8400)
                                $fatal(1,"mapped stack load %h",dut.cpu.scratch[38]);
                            begin : check_mapped_store
                                reg [31:0] pte,pa;
                                // MOVL to 800029A0. Compute its frame from the
                                // guest's system table independently of the TB.
                                pte=ram[(sbr+'h50)>>3][31:0];
                                pa={8'b0,pte[14:0],9'h1a0};
                                if(pte[31]!==1 || pte[26]!==0 || pa>='h200000)
                                    $fatal(1,"unexpected initial SPTE %h",pte);
                                while(!(dut.cpu.native && dut.cpu.commit && pc=='h80024ebf)) tick();
                                tick();
                                if(ram[(sbr+'h50)>>3][31:0]!==(pte|32'h04000000) ||
                                   ram[pa>>3][31:0]!==32'h090580c0)
                                    $fatal(1,"mapped write at %h PTE %h data %h",
                                           pa,ram[(sbr+'h50)>>3][31:0],ram[pa>>3][31:0]);
                                $display("PASS mapped MOVL to 800029A0 PA %h with SPTE modified",pa);
                            end
                            while(!(dut.cpu.native && dut.cpu.commit && pc=='h80141008)) tick();
                            if(dut.cpu.scratch[38]!=='h801c83ec || dut.cpu.stream[7:0]!==8'hf0)
                                $fatal(1,"mapped JSB stack or INSV fetch");
                            $display("PASS mapped JSB to 80140FDC and instruction fetch through 80141008");
                            begin : mapped_fields
                                integer inserts;
                                reg [63:0] preserved;
                                inserts=0;
                                while(!(dut.cpu.native && dut.cpu.commit && pc=='h80141015)) begin
                                    if(dut.cpu.native && dut.cpu.commit && pc=='h80141008)
                                        inserts=inserts+1;
                                    if(dut.cpu.native && dut.cpu.commit && pc=='h8014100f && inserts==1 &&
                                       (ram['h1fffc0>>3][31:0]!==32'hb4000ff4 ||
                                        ram['h1fe9e0>>3][31:0]!==32'hf0000f29))
                                        $fatal(1,"INSV PTE %h field %h",ram['h1fffc0>>3],ram['h1fe9e0>>3]);
                                    tick();
                                end
                                if(inserts!=16) $fatal(1,"INSV count %d",inserts);
                                while(!(dut.cpu.native && dut.cpu.commit && pc=='h80024f5c)) tick();
                                preserved=ram['h1917e9>>3];
                                preserved[39:8]='h113;
                                while(!(dut.cpu.native && dut.cpu.commit && pc=='h80024f65)) tick();
                                if(ram['h1917e9>>3]!==preserved)
                                    $fatal(1,"mapped MOVL %h expected %h",ram['h1917e9>>3],preserved);
                                $display("PASS 16 indexed INSV iterations and mapped unaligned MOVL");
                                while(!(dut.cpu.commit && pc=='h80024a4d && address=='hcb2)) tick();
                                if(dut.cpu.va!=='h801c83ea) $fatal(1,"exact POPR probe %h",dut.cpu.va);
                                while(!(dut.cpu.native && dut.cpu.commit && pc=='h80024a4d)) tick();
                                if(dut.cpu.scratch[38]!=='h801c83ec || dut.cpu.scratch[25]!=='h801c8600)
                                    $fatal(1,"POPR failed to restore R1 or SP");
                                while(!(dut.cpu.native && dut.cpu.commit && pc=='h80025182)) tick();
                                if(count!=BANNER_END) $fatal(1,"incomplete banner %d",count-BANNER_START);
                                $display("PASS VAX/VMS Version V4.6  6-Jul-1987 17:00 on TXDB");
                                $display("PASS mapped POPR guard page and return through 80025182");
                                while(!(dut.cpu.commit && address=='he93)) tick();
                                if(dut.cpu.va!=='h801c8a00 || !dut.cpu.tb_write || wbus!==0 ||
                                   ram['h1ffb14>>3][63:32]!==32'hb000001f)
                                    $fatal(1,"BISL3/TBIS VA %h data %h",dut.cpu.va,ram['h1ffb14>>3]);
                                while(!(dut.cpu.commit && pc=='h80006a44 && address=='h221)) tick();
                                if(dut.cpu.va!=='h80115782 || wbus!==0)
                                    $fatal(1,"indexed CLRW VA %h data %h",dut.cpu.va,wbus);
                                // Check the clear before the next iteration links
                                // the previous entry to the newly processed page.
                                while(!(dut.cpu.native && dut.cpu.commit && pc=='h80006a44)) tick();
                                if(ram['h19e382>>3][31:16]!==0)
                                    $fatal(1,"CLRW %h",ram['h19e382>>3]);
                                while(!(dut.cpu.commit && pc=='h80006a69 && address=='h75e)) tick();
                                if(dut.cpu.va!=='h80001eec || dut.cpu.q!=='h40000000 ||
                                   wbus!==2 || ram['h19e382>>3][31:16]!==16'hc6e)
                                    $fatal(1,"AOBLSS CLR %h VA %h limit %h updated index %h",ram['h19e382>>3],dut.cpu.va,dut.cpu.q,wbus);
                                while(!(dut.cpu.native && dut.cpu.commit && pc=='h800251a0)) tick();
                                $display("PASS deferred BISL3, TBIS, indexed CLRW and memory AOBLSS return");
                                while(!(dut.cpu.native && dut.cpu.commit && pc=='h800251b3)) tick();
                                while(!(dut.cpu.commit && address=='he93)) tick();
                                if(dut.cpu.va!=='h801c8a00 || !dut.cpu.tb_write ||
                                   dut.cpu.hits==0 || dut.cpu.update!==dut.cpu.hits ||
                                   ram['h1ffb14>>3][63:32]!==0)
                                    $fatal(1,"CLRL or TBIS at %h hits %b",dut.cpu.va,dut.cpu.hits);
                                while(!(dut.cpu.native && dut.cpu.commit && pc=='h8000690e)) tick();
                                while(!(dut.cpu.commit && pc=='h80006914 && address=='h766)) tick();
                                if(dut.cpu.va!=='h80001eec || wbus!=='hc6e)
                                    $fatal(1,"SOBGTR VA %h result %h",dut.cpu.va,wbus);
                                while(!(dut.cpu.commit && pc=='h80025dfc && address=='h243)) tick();
                                if(dut.cpu.va!=='h80113e2e || wbus!==1 || dut.cpu.memory_lanes!==4'b1100)
                                    $fatal(1,"INCW VA %h result %h",dut.cpu.va,wbus);
                                $display("PASS memory scan, CLRL, TBIS, indexed SOBGTR and INCW through 80025DFC");
                                while(!(dut.cpu.commit && address=='h22 && pc=='h80025dff)) tick();
                                while(!(dut.cpu.commit && address=='h409 && pc=='h80025dff)) tick();
                                if(dut.cpu.va!=='h80113e2e || dut.cpu.mdr!==0 ||
                                   dut.cpu.stream[31:0]!==32'hfffde139)
                                    $fatal(1,"XB retry VA %h MDR %h bytes %h",
                                           dut.cpu.va,dut.cpu.mdr,dut.cpu.stream[31:0]);
                                while(!(dut.cpu.commit && address=='hee && pc=='h80025e09)) tick();
                                if(dut.cpu.va!=='h8010f1bc || wbus!=='h801eebbc)
                                    $fatal(1,"MOVAL destination %h value %h",dut.cpu.va,wbus);
                                while(!(dut.cpu.native && dut.cpu.commit && pc=='h80025259)) tick();
                                $display("PASS MOVAL operand across 80025E00 and execution through 80025259");
                                begin : build_queues
                                    integer nodes, links;
                                    reg [31:0] node, pred, succ;
                                    nodes=0; links=0;
                                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h80025361)) begin
                                        if(dut.cpu.commit && dut.cpu.insque) begin
                                            case(address)
                                                'h3aa: begin
                                                    node=wbus;
                                                    pred=dut.cpu.mdr;
                                                    links=0;
                                                end
                                                'hd01: begin
                                                    succ=wbus;
                                                    if(dut.cpu.va!==node || links!=0)
                                                        $fatal(1,"INSQUE forward link");
                                                    links=1;
                                                end
                                                'hd03: begin
                                                    if(dut.cpu.va!==node+4 || wbus!==pred || links!=1)
                                                        $fatal(1,"INSQUE backward link");
                                                    links=2;
                                                end
                                                'hd04: begin
                                                    if(dut.cpu.va!==(links==2 ? succ+4 : pred) || wbus!==node)
                                                        $fatal(1,"INSQUE neighbour %d",links);
                                                    links=links+1;
                                                end
                                                'hcc6: begin
                                                    if(links!=4) $fatal(1,"INSQUE incomplete");
                                                    nodes=nodes+1;
                                                end
                                                default: ;
                                            endcase
                                        end
                                        tick();
                                    end
                                    if(nodes!=98) $fatal(1,"INSQUE count %d",nodes);
                                    $display("PASS 98 INSQUE operations with four ordered link writes each");
                                end
                                while(!(dut.cpu.commit && pc=='h80025368 && address=='hee)) tick();
                                if(dut.cpu.va!=='h80002c10 || wbus!==31 || dut.cpu.ipl!==31)
                                    $fatal(1,"MFPR IPL VA %h data %h",dut.cpu.va,wbus);
                                while(!(dut.cpu.native && dut.cpu.commit && pc=='h8002538a)) tick();
                                if(ram['h1a3f0c>>3][63:32]!=='hffff || ram['h1a3f10>>3][31:0]!==0)
                                    $fatal(1,"MOVQ absolute copy");
                                while(!(dut.cpu.native && dut.cpu.commit && pc=='h80141ffb)) tick();
                                $display("PASS MFPR IPL and absolute MOVQ through 80141FFB");
                                while(!(dut.cpu.commit && pc=='h80142000 && address=='hee)) tick();
                                if(dut.cpu.va!=='h801425c8 || wbus!==1) $fatal(1,"MFPR CADR");
                                while(!(dut.cpu.commit && pc=='h8000a91a && address=='hd06)) tick();
                                if(dut.cpu.va!=='h80002a58 || wbus!=='h801a16d0) $fatal(1,"REMQUE forward link");
                                while(!(dut.cpu.commit && address=='hd04)) tick();
                                if(dut.cpu.va!=='h801a16d4 || wbus!=='h80002a58) $fatal(1,"REMQUE backward link");
                                while(!(dut.cpu.commit && address=='hd07)) tick();
                                if(wbus!=='h801a1600) $fatal(1,"REMQUE result");
                                while(!(dut.cpu.commit && pc=='h80143a5b && address=='h28ce)) tick();
                                if(dut.cpu.mdr!=='h80143a5b || wbus!=='h80143a5c) $fatal(1,"MOVC5 inline source");
                                while(!(dut.cpu.native && dut.cpu.commit && pc=='h8002575b)) tick();
                                $display("PASS MFPR CADR, REMQUE and patched MOVC5 through 8002575B");
                                while(!(dut.cpu.commit && pc=='h80025768 && address=='h291)) tick();
                                if(dut.cpu.va!=='h801edb7c || dut.cpu.mdr!=='hf4000000 || wbus!==0)
                                    $fatal(1,"indexed BICL3 address %h source %h result %h",dut.cpu.va,dut.cpu.mdr,wbus);
                                while(!(dut.cpu.commit && pc=='h8002584e && address=='hae)) tick();
                                if(dut.cpu.va!=='h8014eafc || wbus!=='h14a || dut.cpu.memory_lanes!==4'b0011)
                                    $fatal(1,"CVTLW address %h result %h",dut.cpu.va,wbus);
                                while(!(dut.cpu.native && dut.cpu.commit && pc=='h801418a1)) tick();
                                $display("PASS indexed BICL3 and CVTLW through 801418A1");
                                begin : start_timer
                                    reg [15:0] old_spicr;
                                    integer loops, services, elapsed, measured;
                                    while(!(dut.cpu.commit && address=='he04 && pc=='h801418a4)) tick();
                                    old_spicr=wbus[15:0];
                                    while(!(dut.cpu.commit && address=='he78)) tick();
                                    if(dut.cpu.scratch[54]!=={16'h0,old_spicr} ||
                                       dut.cpu.timer.inir!==0 || dut.cpu.timer.tvp!==0)
                                        $fatal(1,"MTPR NICR did not preserve SPICR");
                                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h801418ab)) tick();
                                    loops=0; services=0;
                                    while(!(dut.cpu.commit && pc=='h801418ae && address=='he03)) tick();
                                    if(wbus!=='h110000) $fatal(1,"ICCS transfer/run %h",wbus);
                                    elapsed=cycles;
                                    while(!(dut.cpu.commit && pc=='h801418b3 && address=='he1a)) begin
                                        if(dut.cpu.timer_vector) services=services+1;
                                        if(dut.cpu.commit && pc=='h801418b1 && address=='h766) loops=loops+1;
                                        tick();
                                    end
                                    elapsed=cycles-elapsed;
                                    measured=wbus[15:0];
                                    if(loops!=20000 || services!=1 || dut.cpu.scratch[54]!==1 ||
                                       wbus[31:16]!==1 || measured<elapsed/50-1 || measured>elapsed/50+1)
                                        $fatal(1,"calibration loops %d services %d clocks %d timer %h",loops,services,elapsed,wbus);
                                    while(!(dut.cpu.commit && pc=='h801418b4 && address=='hee)) tick();
                                    if(wbus!==measured) $fatal(1,"ICR read %h",wbus);
                                    while(!(dut.cpu.commit && pc=='h801418c3 && address=='h51)) tick();
                                    if(dut.cpu.timer.run || dut.cpu.va!=='h80002c54 || wbus!==60000/measured)
                                        $fatal(1,"calibration DIVL3 VA %h result %h",dut.cpu.va,wbus);
                                    $display("PASS VMS ICCS transfer, service, 20000 SOBGTR, ICR %d us and DIVL3",measured);
                                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h801417f4)) tick();
                                    if(vms_map!=496 || !adapter_record[31] || dut.cpu.scratch[31]!==adapter_record)
                                        $fatal(1,"UI750 MAP %d record %h R7 %h",vms_map,adapter_record,dut.cpu.scratch[31]);
                                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h8000d3c3)) tick();
                                    $display("PASS VMS registered UI750 and cleared 496 MAP entries");
                                    while(!(dut.cpu.commit && pc=='h8000d3ca && address=='h1e5)) tick();
                                    if(dut.cpu.va!=='h801c83cc || wbus!==1)
                                        $fatal(1,"MOVQ literal low word");
                                    while(!(dut.cpu.commit && address=='h41f)) tick();
                                    if(dut.cpu.va!=='h801c83d0 || wbus!==0 || dut.cpu.scratch[38]!=='h801c83cc)
                                        $fatal(1,"MOVQ literal high word or stack adjustment");
                                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h8000d464)) tick();
                                    $display("PASS literal MOVQ stack push and execution through 8000D464");
                                    // EDIV #10,(R7),(R7),R3. The unit number is zero.
                                    while(!(dut.cpu.commit && pc=='h8000d46c && address=='h465)) tick();
                                    if(dut.cpu.va!=='h801c83c4 || dut.cpu.scratch[31]!==dut.cpu.va ||
                                       dut.cpu.scratch[3]!==10 || wbus!==0)
                                        $fatal(1,"EDIV divisor or quotient writeback");
                                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h8000d46e)) tick();
                                    if(dut.cpu.scratch[27]!==0 || dut.cpu.nzvc!==4)
                                        $fatal(1,"EDIV remainder or NZVC");
                                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h8000a060)) tick();
                                    $display("PASS VMS EDIV unit number and execution to MTPR SIRR");
                                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h8000a063)) tick();
                                    if(dut.cpu.ipl!==31 || dut.cpu.software_level!==8 || dut.cpu.scratch[15]!=='h100)
                                        $fatal(1,"VMS masked software interrupt");
                                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h8014291a)) tick();
                                    if(!dut.cpu.console.rx_ie || !dut.cpu.console.tx_ie || !dut.cpu.console_irq ||
                                       dut.cpu.ipl!==31 || dut.cpu.software_level!==8)
                                        $fatal(1,"VMS console interrupt setup");
                                    $display("PASS VMS IPL 31 masks SIRR 8 and console interrupt requests");
                                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h80142880)) tick();
                                    if(dut.cpu.stream[7:0]!=='he1 || dut.cpu.stream[23:16]!=='h9f)
                                        $fatal(1,"VMS BBC absolute");
                                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h80142888)) tick();
                                    while(!(dut.cpu.native && dut.cpu.commit && pc=='h80142b58)) tick();
                                    if(!old_ring_fault || dut.running || dut.uda_data[31:16]!==16'h8006)
                                        $fatal(1,"old ring fault or SA %h",dut.uda_data);
                                    $display("PASS VMS absolute BBC and IP poll after MAP clear, SA 8006");
                                    if(dut.cpu.scratch[24]!=='hf03) $fatal(1,"TXDB function 3");
                                    while(!(dut.cpu.commit && address=='he32 && pc=='h80142b5b)) tick();
                                    while(!(dut.cpu.commit && address=='he8c && pc=='h80142b5b)) tick();
                                    if(!dut.cpu.tu58_write || dut.cpu.trar!==3 || wbus!==0)
                                        $fatal(1,"TXDB cold-start clear");
                                    while(!(dut.cpu.commit && address=='hd00 && pc=='h80025dad)) tick();
                                    if(dut.cpu.va!=='h801c83fc || wbus!=='h041f0004 || dut.tape.cold)
                                        $fatal(1,"MOVPSL stack write or cold bit");
                                    $display("PASS VMS TXDB ID 0F functions 3 and 4 and MOVPSL stack write");
                                    while(!(dut.cpu.commit && address=='he68 && pc=='h8000a71b)) tick();
                                    if(dut.cpu.scratch[45]!=='h001a5640 || dut.cpu.scratch[28]!=='h80002748)
                                        $fatal(1,"VMS PCBB %h R4 %h",dut.cpu.scratch[45],dut.cpu.scratch[28]);
                                    $display("PASS VMS MTPR 18(R4),PCBB selected physical PCB 001A5640");
                                    while(!(dut.cpu.commit && address=='h15c9)) tick();
                                    if(pc!=='h8000a71c || dut.cpu.va!=='h80000eb8 || wbus!=='h8001ece2 ||
                                       dut.cpu.interrupt_stack || dut.cpu.scratch[44]!=='h801c8400 ||
                                       dut.cpu.scratch[48]!=='h8012128c || dut.cpu.scratch[49]!=='h800 ||
                                       dut.cpu.scratch[50]!=='h7f802000 || dut.cpu.scratch[51]!=='h200000 ||
                                       dut.cpu.ast_level!==4 || dut.cpu.scratch[28]!=='h80002748)
                                        $fatal(1,"VMS LDPCTX at %h VA %h saved PC %h",pc,dut.cpu.va,wbus);
                                    while(!(dut.cpu.commit && address=='h232)) tick();
                                    if(pc!=='h8001ece2 || wbus!=='h80000ec0 || dut.cpu.ipl!==0)
                                        $fatal(1,"VMS REI at %h KSP %h",pc,wbus);
                                    while(!(dut.cpu.commit && address=='hedd)) tick();
                                    if(wbus!=='h8001ece2 || dut.cpu.va!=='h801c83f8 ||
                                       dut.cpu.scratch[40]!=='h80000ec0 || !dut.cpu.interrupt_stack ||
                                       dut.cpu.ipl!==8)
                                        $fatal(1,"VMS interrupt PC %h stack %h",wbus,dut.cpu.va);
                                    while(!(dut.cpu.commit && dut.cpu.native && pc=='h8000a094)) tick();
                                    $display("PASS VMS LDPCTX, REI to 8001ECE2 and IPL 8 interrupt at 8000A094");
                                    while(!(dut.cpu.commit && address=='h25b && pc=='h8000d224)) tick();
                                    if(dut.cpu.va!=='h8019c464 || dut.cpu.mdr!=='h1f0 || wbus!=='h1e6)
                                        $fatal(1,"VMS indexed SUBW2 at %h result %h",dut.cpu.va,wbus);
                                    repeat(2) begin
                                        while(!(dut.cpu.commit && address=='h508 && pc=='h8001ed07)) tick();
                                        if(dut.cpu.ir!=='h4e || wbus!==0 || dut.cpu.scratch[31]!==0)
                                            $fatal(1,"VMS CVTLF R7,R7 result %h",wbus);
                                        tick();
                                    end
                                    while(!(dut.memory_read_lock && dut.memory_ready)) tick();
                                    if(address!=='h2b33 || dut.cpu.va!=='h80002bb0 || !dut.cpu.mme ||
                                       dut.memory_read_data!=='hffff)
                                        $fatal(1,"VMS Read Lock %h VA %h data %h",address,dut.cpu.va,dut.memory_read_data);
                                    while(!(dut.memory_write_unlock && dut.memory_ready)) tick();
                                    if(address!=='h72e || dut.cpu.va!=='h80002bb0 ||
                                       dut.memory_write_data!=='h1ffff || dut.memory_lanes!==15)
                                        $fatal(1,"VMS Write Unlock %h data %h",address,dut.memory_write_data);
                                    while(!(dut.cpu.commit && address=='hc53 && pc=='h80000680)) tick();
                                    if(wbus!=='h0ffc0000 || dut.cpu.scratch[38]!=='h80000e80)
                                        $fatal(1,"VMS CALLG mask %h SP %h",wbus,dut.cpu.scratch[38]);
                                    $display("PASS VMS indexed SUBW2, CVTLF, patched BBSSI and CALLG entry mask");
                                    while(!(dut.cpu.commit && address=='hed9 && pc=='h80000686)) tick();
                                    if(wbus!=='h80000686 || dut.cpu.va!=='h80000e78)
                                        $fatal(1,"VMS CHMK saved PC %h at %h",wbus,dut.cpu.va);
                                    while(!(dut.cpu.commit && address=='hec9)) tick();
                                    if(wbus!=='h50 || dut.cpu.va!=='h80000e74)
                                        $fatal(1,"VMS CHMK code %h at %h",wbus,dut.cpu.va);
                                    while(!(dut.cpu.commit && dut.cpu.native && pc=='h8000fe08)) tick();
                                    if(dut.cpu.current_mode!==0 || dut.cpu.scratch[38]!=='h80000e74)
                                        $fatal(1,"VMS CHMK handler mode or stack");
                                    while(!(dut.cpu.commit && dut.cpu.native && pc=='h8000fe0b)) tick();
                                    // MOVL (SP)+,R0 writes R0 on the next IRD1 edge.
                                    tick();
                                    if(dut.cpu.scratch[24]!=='h50)
                                        $fatal(1,"VMS service code in R0 %h",dut.cpu.scratch[24]);
                                    $display("PASS VMS CHMK service 0050 via SCBB+40 to 8000FE08");
                                    // PROBER #0,FP,(AP) checks the argument list.
                                    while(!(dut.cpu.commit && address=='h32b && pc=='h8000fe2b)) tick();
                                    if(dut.cpu.va!=='h8001eb63 || wbus!==23 || dut.cpu.hit!==0)
                                        $fatal(1,"VMS PROBER start %h offset %h",dut.cpu.va,wbus);
                                    while(!(dut.cpu.commit && address=='h16b7)) tick();
                                    if(dut.cpu.va!=='h8001eb7a || !dut.cpu.hit || !dut.cpu.allowed)
                                        $fatal(1,"VMS PROBER end %h",dut.cpu.va);
                                    while(!(dut.cpu.commit && address==2 && pc=='h8000fe2b)) tick();
                                    if(dut.cpu.nzvc[3:1]!==0 || dut.cpu.current_mode!==0)
                                        $fatal(1,"VMS probe status %h",dut.cpu.nzvc);
                                    $display("PASS VMS PROBER argument range 8001EB63..8001EB7A with TB refill");
                                    while(!(dut.cpu.commit && address=='hc9c && pc=='h8000aecc)) tick();
                                    while(!(dut.cpu.commit && dut.cpu.native && pc=='h8000aecc)) tick();
                                    if(dut.cpu.scratch[38]!=='h80000e28)
                                        $fatal(1,"VMS PUSHR stack %h",dut.cpu.scratch[38]);
                                    while(!(dut.cpu.commit && address=='h52 && pc=='h800195f3)) tick();
                                    if(wbus!=='hfffffff0 || dut.cpu.va!=='h80000e5c)
                                        $fatal(1,"VMS CMPW %h at %h",wbus,dut.cpu.va);
                                    $display("PASS VMS PUSHR stack probe miss and 15-byte length check before MOVTUC");
                                    begin : translate_name
                                        integer pos;
                                        string name;
                                        name="LNM$DIRECTORIES";
                                        for(pos=0;pos<15;pos=pos+1) begin
                                            while(!(dut.cpu.commit && address=='hac2)) tick();
                                            if(dut.cpu.va!==32'h8011a422+pos || wbus[7:0]!==name[pos])
                                                $fatal(1,"VMS MOVTUC byte %d at %h data %h",pos,dut.cpu.va,wbus);
                                            tick();
                                        end
                                    end
                                    while(!(dut.cpu.commit && address=='hb1b && pc=='h8001960c)) tick();
                                    if(dut.cpu.scratch[24]!==0 || dut.cpu.scratch[28]!==0 ||
                                       dut.cpu.scratch[29]!=='h8011a431 || dut.cpu.nzvc!==4)
                                        $fatal(1,"VMS MOVTUC residuals, pointer or flags");
                                    $display("PASS VMS MOVTUC translated LNM$DIRECTORIES");
                                    while(!(dut.cpu.commit && address=='h1520 && pc=='h8001948b &&
                                            dut.cpu.va=='h8001ec03)) tick();
                                    while(!(dut.cpu.commit && address=='hf1 && pc=='h8001948c)) tick();
                                    if(dut.cpu.va!=='h8001ebff || wbus!=='h8001e881)
                                        $fatal(1,"VMS cross-page MOVL at %h data %h",dut.cpu.va,wbus);
                                    $display("PASS VMS MOVL across pages at 8001EBFF returned 8001E881");
                                    // MOVC3 into the first P0 page. The loaded PCS
                                    // patch must set M in memory before installing
                                    // the translation and restarting the data write.
                                    while(!(address=='h2a4c && pc=='h80021804 &&
                                            dut.memory_ready && dut.memory_write)) tick();
                                    if(dut.cpu.va!=='h8012128c || dut.cpu.mdr!=='hb0000c43 ||
                                       dut.memory_lanes!==15 || dut.memory_write_data!=='hb4000c43 ||
                                       dut.memory_address[8:0]!=='h8c)
                                        $fatal(1,"VMS process PTE write %h at %h",dut.memory_write_data,dut.memory_address);
                                    while(!(dut.cpu.commit && address=='h1770 && pc=='h80021804)) tick();
                                    if(!dut.cpu.tb_write || wbus!=='h188768 || dut.cpu.va!==0)
                                        $fatal(1,"VMS P0 TB fill %h",wbus);
                                    $display("PASS VMS PCS process PTE M-bit writeback and P0 translation");
                                    while(!(dut.cpu.commit && address=='h4c6 && pc=='hd17)) tick();
                                    if(dut.cpu.va!=='h80000e90 || wbus!=='h80000e94)
                                        $fatal(1,"VMS MOVB indexed SP %h",wbus);
                                    while(!(dut.cpu.commit && address=='hee && pc=='hd17)) tick();
                                    if(dut.cpu.va!=='h801196e3 || wbus[7:0]!=='h87)
                                        $fatal(1,"VMS MOVB store %h at %h",wbus,dut.cpu.va);
                                    while(!(dut.cpu.commit && address=='h4a3 && pc=='hd30)) tick();
                                    if(dut.cpu.va!=='h801123b4 || wbus!=='h01000000 ||
                                       dut.cpu.scratch[38]!=='h80000e94)
                                        $fatal(1,"VMS ROTL store %h at %h",wbus,dut.cpu.va);
                                    $display("PASS VMS P0 indexed MOVB and ROTL stores through @(SP)+");
                                    while(!(dut.cpu.commit && address=='h230 && pc=='h80007253)) tick();
                                    if(wbus!=='hffffff6f)
                                        $fatal(1,"VMS EXTV #9,#22,R2,R3 result %h",wbus);
                                    while(!(dut.cpu.commit && address=='h40e && pc=='h800058b3)) tick();
                                    if(wbus!=='h801ef420)
                                        $fatal(1,"VMS indexed INSV source %h",wbus);
                                    while(!(dut.cpu.commit && address=='h282 && pc=='h800058b6)) tick();
                                    if(wbus!=='hc41 || dut.cpu.scratch[24]!=='hc3e)
                                        $fatal(1,"VMS indexed INSV %h R0 %h",wbus,dut.cpu.scratch[24]);
                                    $display("PASS VMS signed EXTV and indexed INSV following P0 stores");
                                    // The clock handler leaves the BBSSI translation resident.
                                    while(!(dut.cpu.commit && address=='h3b)) tick();
                                    if(wbus!=='h1fb6c0 || dut.cpu.ipl!==8)
                                        $fatal(1,"VMS interval vector %h IPL %h",wbus,dut.cpu.ipl);
                                    while(!(dut.cpu.commit && dut.cpu.native)) tick();
                                    if(pc!=='h8000a0c8 || dut.cpu.ipl!=='h18 || !dut.cpu.interrupt_stack)
                                        $fatal(1,"VMS interval handler PC %h IPL %h",pc,dut.cpu.ipl);
                                    while(!(address=='h2b33 && pc=='h80005af4)) tick();
                                    if(dut.cpu.va!=='h8000276c || dut.cpu.trap)
                                        $fatal(1,"VMS BBSSI translation %h",dut.cpu.va);
                                    while(!(dut.memory_read_lock && dut.memory_ready)) tick();
                                    if(address!=='h2b33 || dut.memory_read_data!=='h01041011)
                                        $fatal(1,"VMS patched read retry %h data %h",address,dut.memory_read_data);
                                    while(!(dut.memory_write_unlock && dut.memory_ready)) tick();
                                    if(address!=='h72e || dut.cpu.va!=='h8000276c ||
                                       dut.memory_write_data!=='h01041011 || dut.memory_lanes!==15)
                                        $fatal(1,"VMS lock release %h data %h",address,dut.memory_write_data);
                                    while(!(dut.cpu.commit && address=='h72d && pc=='h80005afa)) tick();
                                    if(dut.cpu.va!=='h80002204 || wbus!==0)
                                        $fatal(1,"VMS following BBCC data %h",wbus);
                                    $display("PASS VMS interval interrupt, BBSSI lock release and BBCC");
                                    // SVPCTX saves the stack frame's PC and PSL,
                                    // not the PC where the scheduler issued SVPCTX.
                                    while(!(dut.cpu.commit && dut.cpu.native && pc=='h801441ab)) tick();
                                    if(dut.cpu.stream[31:0]!=='ha102003b || dut.cpu.scratch[25]!=='h801bbae0)
                                        $fatal(1,"VMS SKPC operands %h",dut.cpu.stream[31:0]);
                                    tick();
                                    while(!(dut.cpu.commit && dut.cpu.native)) tick();
                                    if(pc!=='h801441b0 || dut.cpu.scratch[24]!==0 || dut.cpu.scratch[25]!=='h801bbb3c ||
                                       dut.cpu.nzvc!==4 || dut.cpu.fpd)
                                        $fatal(1,"VMS SKPC PC %h R0 %h R1 %h",pc,dut.cpu.scratch[24],dut.cpu.scratch[25]);
                                    $display("PASS VMS SKPC exhausted both zero bytes before SVPCTX");
                                    while(!(dut.cpu.commit && address=='h1765 && pc=='h8000b6a2)) tick();
                                    if(dut.cpu.scratch[45]!=='h1a5640 || dut.cpu.scratch[40]!=='h80000ec0 ||
                                       dut.cpu.scratch[38]!=='h801c8400 || !dut.cpu.interrupt_stack ||
                                       ram['h1a5640>>3][31:0]!=='h80000ec0 ||
                                       ram['h1a5650>>3]!==64'h8000203400000017 ||
                                       ram['h1a5688>>3]!==64'h000000008000513e)
                                        $fatal(1,"VMS saved PCB %h KSP %h PC/PSL %h",
                                               dut.cpu.scratch[45],ram['h1a5640>>3],ram['h1a5688>>3]);
                                    while(!(dut.cpu.commit && address=='h15c9 && pc=='h8000a71c)) tick();
                                    if(dut.cpu.scratch[45]!=='h188678 || dut.cpu.scratch[38]!=='h7ffe7df8 ||
                                       wbus!=='h8000b06c || dut.cpu.interrupt_stack)
                                        $fatal(1,"VMS next PCB %h SP %h PC %h",dut.cpu.scratch[45],dut.cpu.scratch[38],wbus);
                                    while(!(dut.cpu.commit && dut.cpu.native && pc=='h8000b06c)) tick();
                                    if(dut.cpu.scratch[38]!=='h7ffe7e00 || dut.cpu.ipl!==2)
                                        $fatal(1,"VMS next REI SP %h IPL %h",dut.cpu.scratch[38],dut.cpu.ipl);
                                    $display("PASS VMS SVPCTX PCB 001A5640, LDPCTX PCB 00188678 and REI to 8000B06C");
                                    while(!(dut.cpu.commit && address=='h1601)) tick();
                                    if(pc!=='h80020d40 || dut.cpu.va!=='h801d10c0 || dut.cpu.mdr!=='h68000000)
                                        $fatal(1,"VMS TNV PC %h PTE %h data %h",pc,dut.cpu.va,dut.cpu.mdr);
                                    while(!(dut.cpu.commit && address=='hecd)) tick();
                                    if(dut.cpu.va!=='h1fb624 || dut.cpu.scratch[6]!=='h7ffe6000 ||
                                       dut.cpu.scratch[11]!==4 || dut.cpu.pcback!=='h80020d3f)
                                        $fatal(1,"VMS TNV vector %h VA %h",dut.cpu.va,dut.cpu.scratch[6]);
                                    while(!(dut.cpu.commit && address=='hed9)) tick();
                                    if(wbus!=='h80020d3d || dut.cpu.va!=='h7ffe7df8)
                                        $fatal(1,"VMS TNV restart PC %h",wbus);
                                    while(!(dut.cpu.commit && address=='hf48)) tick();
                                    if(wbus!=='h7ffe6000 || dut.cpu.va!=='h7ffe7df4)
                                        $fatal(1,"VMS TNV fault VA %h",wbus);
                                    while(!(dut.cpu.commit && address=='hf49)) tick();
                                    if(wbus!==4 || dut.cpu.va!=='h7ffe7df0)
                                        $fatal(1,"VMS TNV code %h",wbus);
                                    while(!(dut.cpu.commit && dut.cpu.native && pc=='h80005cac)) tick();
                                    if(dut.cpu.scratch[38]!=='h7ffe7df0 || dut.cpu.ipl!==2)
                                        $fatal(1,"VMS TNV SP %h IPL %h",dut.cpu.scratch[38],dut.cpu.ipl);
                                    $display("PASS VMS write TNV on 7FFE6000 with restart PC 80020D3D entered handler 80005CAC");
                                    while(!(dut.cpu.commit && address=='h250 && pc=='h800066a0)) tick();
                                    if(dut.cpu.scratch[2]!==0 || dut.cpu.mdr!==2 || wbus!=='hfffffffe)
                                        $fatal(1,"VMS CMPV field %h operand %h result %h",dut.cpu.scratch[2],dut.cpu.mdr,wbus);
                                    $display("PASS VMS CMPV #1,#3,R2,#2 inside the page fault handler");
                                    while(!(dut.cpu.commit && address=='h75d && pc=='h80006759)) tick();
                                    if(dut.cpu.va!=='h80115726 || dut.cpu.mdr[15:0]!==5 || wbus[15:0]!==6)
                                        $fatal(1,"VMS ACBW address %h index %h result %h",dut.cpu.va,dut.cpu.mdr,wbus);
                                    while(!(dut.cpu.commit && dut.cpu.native)) tick();
                                    if(pc!=='h80006759 || dut.cpu.nzvc[3:1]!==0)
                                        $fatal(1,"VMS ACBW PC %h flags %h",pc,dut.cpu.nzvc);
                                    $display("PASS VMS indexed deferred ACBW updated 80115726 from five to six and fell through");
                                    while(!(dut.cpu.commit && address=='h39d && pc=='h800066d4)) tick();
                                    if(dut.cpu.va!=='h801c8bfc || dut.cpu.mdr!==0)
                                        $fatal(1,"VMS indexed BLBS VA %h MDR %h",dut.cpu.va,dut.cpu.mdr);
                                    while(!(dut.cpu.commit && dut.cpu.native && pc=='h80020d3d)) tick();
                                    while(!(dut.cpu.commit && address=='h16a5)) tick();
                                    if(pc!=='h80020db3 || dut.cpu.va!=='h7ffe6604 || dut.cpu.mdr!=='h7ffeffb8)
                                        $fatal(1,"VMS INSQUE probe PC %h VA %h MDR %h",pc,dut.cpu.va,dut.cpu.mdr);
                                    while(!(dut.cpu.commit && address=='hed9)) tick();
                                    if(wbus!=='h80020daf) $fatal(1,"INSQUE restart %h",wbus);
                                    while(!(dut.cpu.commit && address=='hcc6 && pc=='h80020db3)) tick();
                                    $display("PASS VMS indexed BLBS and restart of CVTBL and INSQUE after page faults");
                                    while(!(dut.cpu.commit && address=='ha7c)) tick();
                                    if(!dut.cpu.fpd || dut.cpu.va!=='h7ffd6e00 || wbus!=='h800206a8)
                                        $fatal(1,"MOVC5 fault VA %h source %h",dut.cpu.va,wbus);
                                    while(!(dut.cpu.commit && address=='hf22)) tick();
                                    if(wbus!=='h08020009 || dut.cpu.fpd)
                                        $fatal(1,"MOVC5 stacked PSL %h handler FPD %b",wbus,dut.cpu.fpd);
                                    while(!(dut.cpu.commit && address=='h328)) tick();
                                    if(!dut.cpu.fpd || pc!=='h80020f9e || dut.cpu.scratch[24]!=='h800206a8 ||
                                       dut.cpu.scratch[26]!=='h0800fff0 || dut.cpu.scratch[28]!=='h04f00182)
                                        $fatal(1,"MOVC5 packed R0 %h R2 %h R4 %h",dut.cpu.scratch[24],
                                               dut.cpu.scratch[26],dut.cpu.scratch[28]);
                                    while(!(dut.cpu.commit && address=='ha78)) tick();
                                    if(dut.cpu.va!=='h7ffd6e00 || wbus!=='h04040404 ||
                                       dut.cpu.scratch[10]!=='hfffffff0)
                                        $fatal(1,"MOVC5 retry VA %h data %h difference %h",
                                               dut.cpu.va,wbus,dut.cpu.scratch[10]);
                                    while(!(dut.cpu.commit && dut.cpu.native && pc=='h80020fa6)) tick();
                                    if(dut.cpu.fpd || dut.cpu.scratch[27]!=='h7ffd7300)
                                        $fatal(1,"MOVC5 exit FPD %b destination %h",dut.cpu.fpd,dut.cpu.scratch[27]);
                                    $display("PASS VMS MOVC5 FPD frame, REI and retry of page-crossing string copy");
                                    // Return +0 must resume PCS 2B33, not CCS 0B33.
                                    while(!(dut.cpu.trap && address=='h2b33 && pc=='h8000ae05)) tick();
                                    if(dut.cpu.vector_bits!==10 || dut.cpu.va!=='h80002bb0)
                                        $fatal(1,"VMS patched read trap at %h",dut.cpu.va);
                                    while(!(dut.cpu.commit && address=='h1594)) tick();
                                    tick();
                                    if(address!=='h2b33) $fatal(1,"VMS resumed at %h",address);
                                    while(!(dut.memory_read_lock && dut.memory_ready)) tick();
                                    if(address!=='h2b33 || dut.cpu.va!=='h80002bb0)
                                        $fatal(1,"VMS patched read retry at %h",dut.cpu.va);
                                    while(!(dut.memory_write_unlock && dut.memory_ready)) tick();
                                    if(address!=='h72e || dut.memory_write_data!=='h1ffff || dut.memory_lanes!==15)
                                        $fatal(1,"VMS retried lock release %h",dut.memory_write_data);
                                    $display("PASS VMS BBSSI translation miss returned to PCS 2B33");
                                    while(!(dut.cpu.commit && address=='hc5d && pc=='h8002141e)) tick();
                                    if(dut.cpu.va!=='h7ffe7e18 || wbus!=='hfc)
                                        $fatal(1,"RET maximum probe %h mask %h",dut.cpu.va,wbus);
                                    while(!(dut.cpu.commit && address=='h7e7)) tick();
                                    if(dut.cpu.va!=='h7ffe7e00 || dut.cpu.scratch[38]!=='h7ffe7dac)
                                        $fatal(1,"RET exact probe %h SP %h",dut.cpu.va,dut.cpu.scratch[38]);
                                    while(!(dut.cpu.commit && address=='hf08)) tick();
                                    if(wbus!=='h8002141c) $fatal(1,"RET stacked PC %h",wbus);
                                    while(!(dut.cpu.commit && address=='hfe9)) tick();
                                    if(wbus!=='h7ffe9e00) $fatal(1,"REI ESP %h",wbus);
                                    while(!(dut.cpu.commit && address=='h3c7)) tick();
                                    if(dut.cpu.current_mode!==1 || dut.cpu.scratch[38]!=='h7ffe9d8c)
                                        $fatal(1,"CHME mode %h SP %h",dut.cpu.current_mode,dut.cpu.scratch[38]);
                                    while(!(dut.cpu.commit && address=='hec9)) tick();
                                    if(wbus!==3 || dut.cpu.va!=='h7ffe9d80 || dut.cpu.mdr!=='h8000fc58)
                                        $fatal(1,"CHME code %h at %h",wbus,dut.cpu.va);
                                    $display("PASS VMS RET exact probe fault, REI to executive stack and CHME frame");
                                    while(!(dut.cpu.commit && address=='hee && pc=='h8001cb08)) tick();
                                    if(dut.cpu.va!=='h7ffe6000 || wbus!==4 || dut.cpu.scratch[38]!=='h7ffe9d28)
                                        $fatal(1,"MOVZWL VA %h value %h SP %h",dut.cpu.va,wbus,dut.cpu.scratch[38]);
                                    $display("PASS VMS MOVZWL through @(SP)+ to 7FFE6000");
                                    while(!(dut.cpu.commit && address=='hfa5 && pc=='h800105a3)) tick();
                                    if(wbus[3]!==1 || dut.cpu.va!=='h7ffdd7e9)
                                        $fatal(1,"TSTB read intent %h VA %h",wbus,dut.cpu.va);
                                    // The second PUSHAL crosses into an invalid stack page.
                                    // Replay must undo the SP decrement before saving ESP.
                                    while(!(dut.cpu.commit && address=='hf04 && pc=='h8001fbfe)) tick();
                                    if(wbus!=='h7ffe9600 || dut.cpu.rnum!==14 || dut.cpu.scratch[38]!=='h7ffe95fc)
                                        $fatal(1,"PUSHAL rollback R%d %h SP %h",dut.cpu.rnum,wbus,dut.cpu.scratch[38]);
                                    while(!(dut.cpu.commit && address=='hfe9 && pc=='h8001fbfb)) tick();
                                    if(wbus!=='h7ffe9600) $fatal(1,"retried PUSHAL ESP %h",wbus);
                                    while(!(dut.cpu.commit && address=='h42f && pc=='h8001fbfe)) tick();
                                    if(dut.cpu.va!=='h7ffe95fc || wbus!=='h8001fbbf)
                                        $fatal(1,"PUSHAL retry %h at %h",wbus,dut.cpu.va);
                                    while(!(dut.cpu.commit && dut.cpu.native && pc=='h8001fbd7 && dut.cpu.current_mode==0)) tick();
                                    if(dut.cpu.scratch[36]!=='h7ffe9690 || dut.cpu.scratch[37]!=='h7ffe7db0)
                                        $fatal(1,"CALLG AP %h FP %h",dut.cpu.scratch[36],dut.cpu.scratch[37]);
                                    $display("PASS VMS TSTB translation fault, PUSHAL rollback, REI and CALLG argument list");
                                    // Follow the idle process through a real clock wakeup,
                                    // ICCS acknowledgement, scheduling and return to BRB -2.
                                    while(!(dut.cpu.commit && dut.cpu.native && pc=='h80008b1f)) tick();
                                    if(dut.cpu.stream[15:0]!=='hfe11 || dut.cpu.ipl!==0)
                                        $fatal(1,"VMS idle instruction %h IPL %h",dut.cpu.stream[15:0],dut.cpu.ipl);
                                    while(!(dut.cpu.commit && address=='h3b)) tick();
                                    if(wbus!=='h1fb6c0 || !dut.cpu.timer_irq || dut.cpu.ipl!==0)
                                        $fatal(1,"VMS idle wakeup vector %h",wbus);
                                    while(!(dut.cpu.commit && dut.cpu.native)) tick();
                                    if(pc!=='h8000a0c8 || dut.cpu.ipl!=='h18 || !dut.cpu.interrupt_stack)
                                        $fatal(1,"VMS clock entry from idle %h",pc);
                                    while(!(dut.cpu.commit && dut.cpu.native && pc=='h8000a0cf)) tick();
                                    if(dut.cpu.timer_irq) $fatal(1,"VMS ICCS interrupt still pending");
                                    while(!(dut.cpu.commit && address=='h15c9 && pc=='h8000a71c)) tick();
                                    if(wbus!=='h80008b1f || dut.cpu.scratch[45]!=='h1a53a0)
                                        $fatal(1,"VMS idle PCB %h PC %h",dut.cpu.scratch[45],wbus);
                                    while(!(dut.cpu.commit && dut.cpu.native && pc=='h80008b1f)) tick();
                                    if(dut.cpu.ipl!==0 || dut.cpu.interrupt_stack || dut.cpu.scratch[38]!=='h80000c40)
                                        $fatal(1,"VMS idle resume SP %h",dut.cpu.scratch[38]);
                                    $display("PASS VMS idle wakeup, clock acknowledgement and scheduler return to 80008B1F");
                                    while(!dut.running) tick();
                                    if(sa_writes!=8 || dut.uda.ring_base!=='h3cdd8)
                                        $fatal(1,"VMS UDA ring %h SA writes %d",dut.uda.ring_base,sa_writes);
                                    $display("PASS VMS UDA50 BR5 initialization, three SCB vectors and ring 3CDD8");
                                    while(!(dut.cpu.trap && address=='h1e5 && pc=='h80149aa0)) tick();
                                    if(dut.cpu.vector_bits!==7 || dut.cpu.va!=='h80002dfe || wbus!=='h320ff)
                                        $fatal(1,"VMS MOVQ write trap %h VA %h",dut.cpu.vector_bits,dut.cpu.va);
                                    while(!(dut.cpu.commit && address=='h161c)) tick();
                                    if(dut.cpu.va!=='h80002e06) $fatal(1,"VMS MOVQ probe %h",dut.cpu.va);
                                    while(!(dut.cpu.commit && address=='h15f3)) tick();
                                    if(wbus!=='hf4000d2f || dut.cpu.va!=='h1fc25c)
                                        $fatal(1,"VMS MOVQ PTE %h at %h",wbus,dut.cpu.va);
                                    while(!(dut.cpu.commit && address=='h41f && pc=='h80149aa0)) tick();
                                    if(dut.cpu.va!=='h80002e02 || wbus!=='h34000 ||
                                       ram['h1a5e00>>3][47:0]!==48'h000340000003)
                                        $fatal(1,"VMS MOVQ high %h memory %h",wbus,ram['h1a5e00>>3]);
                                    $display("PASS VMS MOVQ across 80002DFE, write probe and PTE modified before stores");
                                    if(extended_run) begin
                                        while(responses<6) tick();
                                        if(br5_vectors<=3) $fatal(1,"missing MSCP ring interrupt");
                                        $display("PASS VMS SCC, Next Unit, ONLINE, GET UNIT STATUS and channel 1 READ LBN 26001");
                                        if(date_run) begin
                                            while(count<DATE_END) tick();
                                            if(responses!=50) $fatal(1,"VMS date prompt after %d responses",responses);
                                            $display("PASS VMS V4.6 date prompt after 45 successful DU0 reads");
                                            if(date_input) begin
                                                repeat(30000) tick();
                                                command(DATE_VALUE,2);
                                                if(count!=ECHO_END) $fatal(1,"incomplete VMS date echo");
                                                while(!(dut.cpu.commit && dut.cpu.native && pc=='h7ffede8a)) tick();
                                                if(dut.cpu.stream[7:0]!=='hbd || dut.cpu.current_mode!=3)
                                                    $fatal(1,"expected user CHME after date entry");
                                                tick();
                                                while(!(dut.cpu.commit && dut.cpu.native)) tick();
                                                if(pc!=='h8000fc58 || dut.cpu.current_mode!==1 || dut.cpu.status.prior_mode!==3)
                                                    $fatal(1,"CHME handler PC %h mode %h",pc,dut.cpu.current_mode);
                                                tick();
                                                while(!(dut.cpu.commit && dut.cpu.native && pc=='h7ffede8e)) tick();
                                                if(dut.cpu.stream[7:0]!=='h04 || dut.cpu.current_mode!==3 || dut.cpu.scratch[24]!==1)
                                                    $fatal(1,"CHME return mode %h status %h",dut.cpu.current_mode,dut.cpu.scratch[24]);
                                                $display("PASS UART date input, CHME and return to user mode");
                                                if(backup_run) begin
                                                    while(count<PROMPT_END) tick();
                                                    if(responses!=258) $fatal(1,"BACKUP prompt after %d responses",responses);
                                                    $display("PASS Stand-alone BACKUP V4.6 prompt after 253 DU0 reads");
                                                    repeat(50000) tick();
                                                    if(copy_run) check_copy();
                                                    else begin
                                                        command(BACKUP_COMMAND,2);
                                                        while(count<REPLY_END) tick();
                                                        $display("PASS BACKUP/LOG missing parameters and return to prompt");
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            $finish;
        end
        command("D/P FA00 8FC34444",5);
        command("D/P FA04 200",5);
        command("D/P FA08 3FBB575E",5);
        command("D/P FA0C 2F430",5);
        command("D/P FD00 9A004353",5);
        command("D/P FD04 DA5A408F",5);
        command("D/P FD08 1D0235A",5);
        command("D/P FD0C FD103054",5);
        command("D/P FA20 D41E01DA",5);
        command("D/P FA24 B0451052",5);
        command("D/P FA28 5204048F",5);
        command("D/P FA2C 10D03E10",5);
        command("D/P FA30 DB471052",5);
        command("D/P FA34 4F10521D",5);
        command("D/P FA38 135210D1",5);
        command("D/P FA3C 54E80001",5);
        command("D/P FA40 9E58D41C",5);
        command("D/P FA5C A0205FE",5);
        command("D/P FD10 23058FDD",5);
        command("D/P FD14 8FDD0000",5);
        command("D/P FD18 4D5C648B",5);
        command("D/P FD1C 9E5506D0",5);
        command("D/P FD20 F600E7",5);
        command("D/P FD24 55DD7E00",5);
        command("D/P FD28 6EFA02DD",5);
        command("D/P FA68 55AA",5);
        command("D/P FA6C FAAF52A0",5);
        command("D/P FA70 F6AF00D8",5);
        command("D/P FA74 189C0410",5);
        command("D/P FA78 1EDB5252",5);
        command("D/P FA7C 5107E151",5);
        command("D/P FA80 1F52DAF9",5);
        command("D/P FA84 DB51D405",5);
        command("D/P FA88 7E1521C",5);
        command("D/P FA8C 1DDBF952",5);
        command("D/P FA90 D4021852",5);
        command("D/P FA94 51528050",5);
        command("D/P FA98 55100D8",5);
        command("S FA02",22);
        if (!checked_first) $fatal(1,"missing block 6 completion");
        command("E/G 7",42);
        command("E/G E",42);
        command("E/P 01E4",42);
        repeat(100) tick();
        check_return();
        if (count!=N || checksum_writes!=34 || upper_writes!=16 ||
            ram['hfa68>>3]!==64'hfaaf52a018160007 ||
            ram['h01e0>>3]!==64'h0000fa0f00002305 || pc!=='hfd44 || break_ticks!=1 || dut.tape_break)
            $fatal(1,"DD exchange PC %h checksum %h",pc,ram['hfa68>>3]);
        $display("PASS serial DD block read with R7, SP and return PC readback");
        $finish;
    end
endmodule
