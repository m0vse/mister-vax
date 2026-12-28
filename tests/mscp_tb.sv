// Word DMA fixture. All descriptors and packet addresses are UNIBUS bytes.
module mscp_tb;
    reg clk=0, reset=1, running=0, poll=0, wr=0;
    reg [1:0] mount=0, ack=0;
    wire [1:0] media, rd, send;
    wire drive;
    reg readonly=1;
    wire protected_media, stage_ready, stage, flush;
    wire [15:0] stage_data;
    wire [7:0] out_byte;
    reg [63:0] size=0;
    wire [17:0] ring_base='h100;
    reg [2:0] command_log=1, response_log=1;
    reg irq_enable=0, irq_ack=0;
    wire ring_irq;
    wire request, writing, ready, failed, fetch;
    wire [31:0] lba, sector, blocks;
    wire [17:0] address;
    wire [15:0] payload, word_data;
    wire [10:0] error;
    wire [7:0] index;
    reg [13:0] addr;
    reg [7:0] disk_byte;
    reg [15:0] ram[0:131071];
    integer cycles=0, sectors=0, slot=0, i;
    reg [17:0] bad_address=1;
    wire fault=request && address==bad_address;
    reg stall=0;
    wire done=request && !stall && !fault && cycles%3==2;
    ka750_mscp server(.data(ram[address[17:1]]), .*);
    ka750_disk disk(.data(disk_byte), .*);
    always @(posedge clk) begin
        cycles<=cycles+1;
        if(done && writing) ram[address[17:1]]<=payload;
        if(cycles>160000) $fatal(1,"MSCP timeout at %h state %h err %h",address,server.state,error);
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    function automatic [7:0] pattern(input integer block, pos);
        pattern=block*37+pos+(pos>>8);
    endfunction
    reg replace_peer=0;
    task supply(input integer n);
        begin
            if(rd!==1 || sector!==sectors+1) $fatal(1,"LBA %h",sector);
            sectors=sectors+1;
            repeat(3) tick();
            ack=1;
            for(i=0;i<n;i=i+1) begin
                addr=i; disk_byte=pattern(sector,i); wr=1; tick();
                if(i==7) begin
                    wr=0;
                    if(replace_peer) mount=2;
                    tick(); mount=0; replace_peer=0;
                end
            end
            ack=0; wr=0; tick();
        end
    endtask
    // A disposable four-sector image. Do not accept a path to user media.
    integer image, writes, corrupt, tear;
    reg [7:0] block_data[0:511];
    reg file_mode=0, target=0, tear_second=0;
    wire [1:0] target_mask=target ? 2'b10 : 2'b01;
    reg [15:0] write_modifier=0, buffer_high=0;
    task storage(input bit sending);
        integer pos, length, saved;
        begin
            saved=sector;
            repeat(4) begin
                if(sector!==saved || send!==(sending ? target_mask : 0) || rd!==(sending ? 0 : target_mask) || !ram['h81+slot*2][15])
                    $fatal(1,"unstable sector request, LBA %h",sector);
                tick();
            end
            if(saved>=4 || $fseek(image,512*saved,0)!=0) $fatal(1,"seek %h",saved);
            if(!sending && $fread(block_data,image)!=512) $fatal(1,"image read");
            ack=target_mask; addr=0; tick();
            length=tear==1 || tear==4 ? 511 : 512;
            for(pos=0;pos<length;pos=pos+1) begin
                addr=pos;
                if(!sending) begin
                    disk_byte=block_data[pos] ^ ((pos==0 && corrupt>0) ? 1 : 0);
                    wr=1; tick(); wr=0;
                end else begin
                    tick();
                    if(^out_byte===1'bx) $fatal(1,"unknown disk byte at %d",pos);
                    block_data[pos]=out_byte;
                end
                if(pos==8 && tear==2) begin
                    mount=target ? 2 : 1; readonly=1; tick(); mount=0;
                    if(send || rd) $fatal(1,"stale request during remount");
                end
                if(pos%17==0) tick();
                if(tear==0 && (sector!==saved || !ram['h81+slot*2][15] || send || rd))
                    $fatal(1,"early response or bad ACK handshake");
            end
            // After 511 clocks the host presents address 511 but has
            // not sampled the final byte. Idle clocks must not count.
            if(sending && tear==4) begin
                addr=511; repeat(6) tick();
            end
            if(sending && tear==0) begin
                // hps_io increments the address after sampling byte 511.
                addr=512; tick();
                for(pos=0;pos<512;pos=pos+1) $fwrite(image,"%c",block_data[pos]);
                $fflush(image);
                writes=writes+1;
                if(writes==1 && tear_second)
                    tear=4;
            end
            if(!sending) begin
                sectors=sectors+1;
                if(corrupt>0) corrupt=corrupt-1;
            end
            ack=0; tick();
        end
    endtask
    task check_write(input integer bytes,start,expected,accepted,issued);
        begin
            writes=0;
            command(34,expected,bytes,start,0);
            if(writes!=issued || (expected[4:0]!=1 && {ram['h187],ram['h186]}!==accepted))
                $fatal(1,"WRITE %d LBA %d status %h bytes %h sectors %d",bytes,start,expected,ram['h186],writes);
        end
    endtask
    task check_erase(input integer bytes,start,expected,accepted,issued);
        begin
            writes=0;
            command(18,expected,bytes,start,0);
            if(writes!=issued || sectors!=0 || (expected[4:0]!=1 &&
                (ram['h17e]!==32 || {ram['h187],ram['h186]}!==accepted)))
                $fatal(1,"ERASE %d LBA %d status %h bytes %h sectors %d",bytes,start,expected,ram['h186],writes);
        end
    endtask
    reg [15:0] gus_unit=0, gus_modifier=0, release_modifier=0;
    task writable_image;
        integer p;
        begin
            file_mode=1; tear=0; corrupt=0;
            image=$fopen("build/mscp-scratch.img","w+b");
            if(!image) $fatal(1,"open scratch image");
            for(p=0;p<2048;p=p+1) $fwrite(image,"%c",8'ha5);
            $fflush(image);
            readonly=0; mount=target ? 2 : 1; tick(); mount=0;
            readonly=1; // img_readonly is only valid on the mount pulse.
            check_erase(512,1,4,0,0);
            check_write(512,1,4,0,0);
            command(10,4,'h1000,4,0);
            command(9,0,'h1000,4,0);
            if(ram['h187]!=='h1000) $fatal(1,"ONLINE did not set UF.WPS");
            command(9,0,0,4,0);
            command(10,0,0,0,0);
            if(ram['h187]!=='h1000 || ram['h17e]!==44 || ram['h192]!==4)
                $fatal(1,"repeated ONLINE or unmodified SUC cleared UF.WPS");
            check_write(512,1,'h1006,0,0);
            check_erase(512,1,'h1006,0,0);
            command(10,'ha01,0,5,0);
            gus_unit=target; gus_modifier=0;
            command(3,0,0,0,0);
            if(ram['h187]!=='h1000) $fatal(1,"GUS missing UF.WPS");
            if(target) unit_status(0,0,0);
            command(10,0,0,4,0);
            if(ram['h187]!==0) $fatal(1,"SUC failed to clear UF.WPS");
            command(10,0,'h1000,4,0);
            check_write(512,4,'h1006,0,0);
            command(8,0,0,0,0);
            $display("PASS DU%0d MSCP software write protection and unit characteristics",target);
            command(9,0,0,0,0);
            if(ram['h187]!==0 || ram['h192]!==4 || ram['h182]!==target || ram['h18a]!==target+1) $fatal(1,"ONLINE reported protected writable media");
            unit_status(target,0,0);
            read_rct(4);
            if(target) begin
                unit_status(0,1,0);
                unit_status(1,1,0);
                unit_status(2,1,0);
                unit_status(2,0,3);
                // Alternate drives at the same LBA, using the DMA buffer
                // from the protected source as the input to the target.
                target=0; file_mode=0;
                command(34,'h2006,512,1,0);
                command(33,0,512,1,0);
                target=1; file_mode=1;
                check_write(512,1,0,512,1);
                for(p=0;p<256;p=p+1) ram['h200+p]=0;
                command(33,0,512,1,0);
                for(p=0;p<256;p=p+1)
                    if(ram['h200+p]!=={pattern(1,2*p+1),pattern(1,2*p)})
                        $fatal(1,"DU0 to DU1 copy at %d",p);
                $display("PASS DU0 to DU1 sector copy, distinct IDs and Next Unit enumeration");
            end
            check_write(0,1,0,0,0);
            check_write(514,3,'hc01,0,0);
            check_write(512,5,'h1c01,0,0);
            check_write(514,4,'hc01,0,0);
            for(p=0;p<256;p=p+1) ram['h200+p]='h5000+p;
            write_modifier='h4000;
            check_write(512,4,0,512,0);
            write_modifier=0;
            for(p=0;p<256;p=p+1) ram['h200+p]='h6000+p;
            bad_address='h408;
            check_write(512,4,'h69,0,0);
            bad_address=1;
            command(8,0,0,0,0); command(9,0,0,0,0);
            command(33,0,512,4,0);
            for(p=0;p<256;p=p+1)
                if(ram['h200+p]!=='h5000+p) $fatal(1,"lost RCT word %d",p);
            readonly=0; mount=target ? 2 : 1; tick(); mount=0; readonly=1;
            command(9,0,0,0,0);
            read_rct(4);
            $display("PASS RCT WRITE, compare, failed DMA, AVAILABLE and remount");
            check_write(511,1,'h49,0,0);
            write_modifier='h1000;
            check_write(512,1,'ha01,0,0);
            write_modifier=0;
            buffer_high='h0100;
            for(p=0;p<512;p=p+1) ram['h200+p]=16'hf080^p;
            check_write(514,1,0,514,2);
            // Reopen the file and read all four sectors through MSCP.
            $fclose(image);
            image=$fopen("build/mscp-scratch.img","r+b");
            if(!image) $fatal(1,"reopen scratch image");
            command(33,0,2048,0,0);
            for(p=0;p<1024;p=p+1) begin
                if(ram['h200+p] !== (p<256 || p>=768 ? 16'ha5a5 :
                        p<513 ? (16'hf080^(p-256)) : 0))
                    $fatal(1,"scratch word %d got %h",p,ram['h200+p]);
            end
            // AA-L619A-TK §6.9. Zero two sectors starting on LBN 1.
            check_erase(0,1,0,0,0);
            check_erase(513,3,'hc01,0,0);
            check_erase(512,5,'h1c01,0,0);
            write_modifier='h4000; check_erase(512,1,'ha01,0,0);
            write_modifier='h8100; check_erase(513,1,0,513,2);
            write_modifier=0;
            command(33,0,2048,0,0);
            for(p=0;p<1024;p=p+1)
                if(ram['h200+p] !== (p<256 || p>=768 ? 16'ha5a5 : 0))
                    $fatal(1,"ERASE changed wrong sector at word %d",p);
            tear_second=1; check_erase(1024,1,11,512,1); tear=0; tear_second=0;
            check_erase(1024,1,0,1024,2);
            check_write(512,4,0,512,0);
            check_erase(512,4,0,512,0);
            read_rct(4);
            // Fault in the second DMA sector, then fail a short HPS fetch.
            bad_address='h608;
            check_write(1024,1,'h69,512,1);
            bad_address=1;
            // A three-sector RMS-sized write interrupted in sector two.
            // This host fixture discards a short sector. Verify the prefix,
            // the untouched suffix and the adjacent guard sector separately.
            check_erase(1536,1,0,1536,3);
            for(p=0;p<768;p=p+1) ram['h200+p]=16'hd180^p;
            tear_second=1; check_write(1536,1,11,512,1); tear=0; tear_second=0;
            command(33,0,2048,0,0);
            for(p=0;p<1024;p=p+1)
                if(ram['h200+p] !== (p<256 ? 16'ha5a5 : p<512 ? (16'hd180^(p-256)) : 0))
                    $fatal(1,"interrupted write word %d",p);
            $display("PASS DU%0d interrupted WRITE count, prefix, suffix and guard",target);
            tear=4; check_write(512,1,11,0,0); tear=0;
            tear=1; check_write(512,1,11,0,0); tear=0;
            write_modifier='h4000;
            corrupt=1; check_write(514,1,0,514,3);
            if(sectors!=3) $fatal(1,"missing compare pass");
            corrupt=2; check_write(512,3,7,0,2);
            write_modifier='h4100;
            corrupt=1; check_write(512,3,7,0,1);
            write_modifier=0;
            tear=3; check_write(512,1,'h23,0,0);
            if(tear!=0) $fatal(1,"missed stalled DMA");
            command(9,0,0,0,0);
            check_write(512,1,0,512,1);
            tear=2; check_write(512,1,'h23,0,0); tear=0;
            command(9,0,0,0,0);
            check_erase(512,1,'h2006,0,0);
            check_write(512,1,'h2006,0,0);
            $display("PASS DU%0d MSCP ERASE without buffer DMA, bounds, tail, RCT and protection",target);
            $fclose(image);
            file_mode=0; buffer_high=0;
            $display("PASS MSCP image WRITE, reopen, partial tail, compare retry, faults and remount");
        end
    endtask
    task command(input [15:0] op, expected, input integer bytes, start, input bit short_sector);
        integer cmd,rsp;
        begin
            cmd='h84+slot*2; rsp='h80+slot*2;
            ram[cmd]='h200; ram[cmd+1]='h8000;
            ram[rsp]='h300; ram[rsp+1]='h8000;
            ram['hfe]=48; ram['hff]=0;
            ram['h100]='hface; ram['h101]='h7654; ram['h102]=target;
            ram['h104]=op; ram['h105]=(op==34 || op==18) ? write_modifier : 0;
            if(op==9 || op==10) begin
                ram['hfe]=32; ram['h105]=start;
            end
            if(op==11) begin
                // DAP with the minimum length or a padded VMS packet.
                ram['hfe]=bytes; ram['h105]=start;
            end
            if(op==8) begin
                ram['hfe]=12; ram['h105]=release_modifier;
            end
            if(op==3) begin
                ram['hfe]=12;
                ram['h102]=gus_unit;
                ram['h105]=gus_modifier;
            end
            ram['h106]=bytes; ram['h107]=(op==9 || op==10) ? bytes : 0;
            ram['h108]=op==18 ? 0 : 'h400; ram['h109]=op==18 ? 0 : buffer_high;
            ram['h10e]=start; ram['h10f]=0;
            ram['h186]='hbad;
            sectors=0;
            poll=1; tick(); poll=0;
            while(ram[rsp+1][15]) begin
                if(error) $fatal(1,"port %h",error);
                if(op==18 && request && server.state==server.TRANSFER)
                    $fatal(1,"ERASE issued host data DMA");
                if(op==18 && stage && stage_data!==0) $fatal(1,"nonzero ERASE data");
                if(tear==3 && request && address=='h408) begin
                    stall=1; tick();
                    mount=target ? 2 : 1; readonly=0; tick(); mount=0;
                    repeat(5) begin
                        if(!request || address!='h408 || writing || stage || send)
                            $fatal(1,"abandoned DMA during remount");
                        tick();
                    end
                    stall=0;
                    tear=0;
                end
                if(file_mode && (rd || send)) storage(|send);
                else if(send) $fatal(1,"unexpected image write");
                else if(rd) supply(short_sector ? 511 : 512);
                if(writing && address=='h2fc && ram[cmd+1]!=='h4000)
                    $fatal(1,"response before command release");
                tick();
            end
            if(ram[cmd+1]!=='h4000 || ram[rsp+1]!=='h4000 ||
               ram['h180]!=='hface || ram['h181]!=='h7654 ||
               ram['h184]!==((expected[4:0]==1 ? 0 : op)|'h80) || ram['h185]!==expected)
                $fatal(1,"op %h response %h status %h want %h",op,ram['h184],ram['h185],expected);
            slot=1-slot;
        end
    endtask
    task access_paths(input integer len, modifier, expected);
        reg [1:0] before_online;
        begin
            before_online=server.online_units;
            command(11,expected,len,modifier,0);
            if(ram['h17e]!==12 || ram['h182]!==target || ram['h186]!=='hbad ||
               server.online_units!==before_online || sectors!=0)
                $fatal(1,"DAP length, unit, overrun, state or media transfer");
        end
    endtask
    task read_rct(input integer capacity);
        integer w;
        begin
            for(w=0;w<=256;w=w+1) ram['h200+w]='ha55a;
            command(33,0,512,capacity,0);
            if(sectors!=0 || ram['h186]!==512 || ram['h300]!=='ha55a)
                $fatal(1,"RCT transfer bounds or unexpected media access");
            for(w=0;w<256;w=w+1)
                if(ram['h200+w]!==0) $fatal(1,"RCT word %d",w);
            command(33,'hc01,514,capacity,0);
            command(33,'h1c01,512,capacity+1,0);
            $display("PASS DU%0d RCT at LBN %0d outside the image",target,capacity);
        end
    endtask
    task unit_status(input [15:0] unit_number, modifier, expected);
        reg [15:0] reply;
        begin
            gus_unit=unit_number; gus_modifier=modifier;
            reply=modifier[0] && (unit_number>1 || (unit_number==1 && !media[1])) ? 0 : unit_number;
            ram['h198]='hbad;
            command(3,expected,0,0,0);
            if(ram['h182]!==reply || ram['h198]!=='hbad)
                $fatal(1,"GUS unit or end overrun");
            if(expected[4:0]!=1) begin
                if(ram['h17e]!==48 || ram['h190]!==reply || ram['h195]!==0 ||
                   ram['h196]!==((expected==0 || expected==4) ? 1 : 0) ||
                   ram['h197]!==((expected==0 || expected==4) ? 16'h0100 : 0))
                    $fatal(1,"GUS length, shadow unit or RCT");
                if(expected==0 || expected==4) begin
                    if(ram['h18d]!=='h020d || ram['h18a]!==reply+1 || ram['h187]!==((file_mode && reply==target) ? 0 : 'h2000) ||
                       {ram['h18f],ram['h18e]}!==32'h25644036 || ram['h192]!==17 ||
                       ram['h193]!==15 || ram['h194]!==1)
                        $fatal(1,"GUS identity or geometry");
                end else if(ram['h18d]!==0 || ram['h18a]!==0 || ram['h192]!==0)
                    $fatal(1,"GUS returned stale identity");
            end
        end
    endtask
    // Test independently of the polling boot driver. Descriptors are
    // returned before the flags, and BR follows the flag DMA handshake.
    task transitions(input bit singleton, enable, flag, full, empty);
        integer cmd;
        bit cmd_event, rsp_event;
        begin
            running=0; tick();
            if(ring_irq) $fatal(1,"stale BR5 after reset");
            command_log=singleton ? 0 : 1; response_log=command_log;
            cmd=singleton ? 'h82 : 'h84;
            irq_enable=enable;
            cmd_event=enable && flag && (singleton || full);
            rsp_event=enable && flag && (singleton || empty);
            ram['h7e]=0; ram['h7f]=0;
            ram['h80]='h300; ram['h81]=flag ? 'hc000 : 'h8000;
            if(!singleton) ram['h83]=empty ? 'h8000 : 0;
            ram[cmd]='h200; ram[cmd+1]=ram['h81];
            if(!singleton) ram[cmd+3]=full ? 'h8000 : 0;
            ram['hfe]=28; ram['h104]=4; ram['h106]=0; ram['h107]=0;
            running=1; poll=1; tick(); poll=0;
            while(ram[cmd+1][15]) begin
                if(ring_irq || ram['h7e] || ram['h7f]) $fatal(1,"early command IRQ");
                tick();
            end
            while(!(request && address=='h102)) begin
                if(ring_irq || ram['h7e] || ram['h7f] || error) $fatal(1,"command flag ordering");
                tick();
            end
            if(ring_irq!==cmd_event || ram['h7e]!==cmd_event || ram['h7f]!==0)
                $fatal(1,"command transition %b IRQ %b flags %h",cmd_event,ring_irq,ram['h7e]);
            irq_ack=1; tick(); irq_ack=0;
            if(ring_irq || ram['h7e]!==cmd_event) $fatal(1,"acknowledge changed command flag");
            ram['h7e]=0;
            while(ram['h81][15]) begin
                if(ring_irq || ram['h7f] || error) $fatal(1,"early response IRQ");
                tick();
            end
            while(!(request && address==(singleton ? 'h106 : 'h10e))) begin
                if(ring_irq || ram['h7f] || error) $fatal(1,"response flag ordering");
                tick();
            end
            if(ring_irq!==rsp_event || ram['h7f]!==rsp_event || ram['h7e]!==0 ||
               ram['h81]!=='h4000 || ram[cmd+1]!=='h4000)
                $fatal(1,"response transition %b IRQ %b flag %h",rsp_event,ring_irq,ram['h7f]);
        end
    endtask
    task indicator_fault(input bit response_fault);
        begin
            // Begin with both singleton descriptors interrupt-enabled.
            // Leave the command IRQ pending until the response flag DMA.
            running=0; tick();
            irq_enable=1; command_log=0; response_log=0;
            ram['h7e]=0; ram['h7f]=0;
            ram['h80]='h300; ram['h81]='hc000;
            ram['h82]='h200; ram['h83]='hc000;
            bad_address=response_fault ? 'hfe : 1;
            running=1; poll=1; tick(); poll=0;
            while(!(writing && address=='hfe && (done || fault))) begin
                if(error) $fatal(1,"unexpected DMA fault");
                tick();
            end
            if(!ring_irq || ram['h7e]!==1 || ram['h7f]!==0) $fatal(1,"pending command interrupt");
            irq_ack=1; tick(); irq_ack=0;
            if(response_fault ? (ring_irq || error!=7 || ram['h7f]!==0) :
                                (!ring_irq || error!=0 || ram['h7f]!==1))
                $fatal(1,"simultaneous BR5 acknowledgement and response DMA, IRQ %b error %h",ring_irq,error);
            bad_address=1;
        end
    endtask
    initial begin
        ram['h85]=0; ram['h87]=0;
        tick(); reset=0; running=1;
        command(4,0,0,0,0);
        if(ram['h17e]!==28 || ram['h17f]!==2 || ram['h18d]!=='h0102) $fatal(1,"SCC");
        command(4,'hc01,1,0,0);
        command(9,'h23,0,0,0);
        unit_status(0,0,'h23);
        access_paths(12,0,'h23);
        target=1; access_paths(12,0,3); target=0;
        mount=1; size=4*512; tick(); mount=0;
        unit_status(0,0,4);
        access_paths(12,0,0);
        access_paths(12,1,'ha01);
        unit_status(1,0,3);
        unit_status(1,1,4);
        unit_status(0,2,'ha01);
        command(33,4,512,1,0);
        command(9,0,0,0,0);
        if(ram['h17e]!==44 || ram['h17f]!==1 || ram['h192]!==4 || ram['h187]!=='h2000 ||
           ram['h18d]!=='h020d || {ram['h18f],ram['h18e]}!==32'h25644036)
            $fatal(1,"ONLINE capacity or protection");
        unit_status(0,0,0);
        unit_status(0,1,0);
        unit_status('hffff,1,0);
        unit_status(1,0,3);
        $display("PASS MSCP GET UNIT STATUS, Next Unit wrap, available, online, offline and geometry");
        command(10,0,'h1000,4,0);
        if(ram['h187]!=='h3000) $fatal(1,"combined hardware and software protection");
        command(10,0,0,4,0);
        if(ram['h187]!=='h2000) $fatal(1,"SUC bypassed hardware protection");
        command(34,'h2006,512,1,0);
        read_rct(4);
        command(33,'hc01,1024,3,0);
        command(33,'h49,511,1,0);
        command(33,11,512,1,1);
        if(ram['h186]!==0) $fatal(1,"partial sector accepted");
        bad_address='h408;
        command(33,'h69,512,1,0);
        if(ram['h186]!==8) $fatal(1,"partial byte count");
        bad_address=1;
        buffer_high='h0104;
        command(33,'h69,512,1,0);
        if(sectors!=0 || ram['h186]!==0) $fatal(1,"reserved address bit accepted");
        buffer_high='h0100; // adapter channel 1, UNIBUS address 400 hex
        ram['h301]='hf00d;
        command(33,0,514,1,0);
        if(sectors!=2 || ram['h186]!==514 || ram['h301]!=='hf00d) $fatal(1,"overrun");
        for(i=0;i<257;i=i+1)
            if(ram['h200+i]!=={pattern(1+i/256,(2*i)%512+1),pattern(1+i/256,(2*i)%512)})
                $fatal(1,"word %d got %h",i,ram['h200+i]);
        buffer_high=0;
        $display("PASS UNIBUS buffer descriptor channel byte and reserved bits");
        target=1;
        size=6*512; mount=2; tick(); mount=0; tick();
        unit_status(1,1,4);
        command(9,0,0,0,0);
        if(ram['h192]!==6 || ram['h18a]!==2) $fatal(1,"DU1 capacity");
        access_paths(12,0,0);
        target=0; access_paths(36,0,0); target=1;
        $display("PASS MSCP DETERMINE ACCESS PATHS on single-path units");
        read_rct(6);
        // MSCP §6.5. AVAILABLE preserves media, requires a new
        // ONLINE before I/O and is idempotent on an available unit.
        release_modifier=4; command(8,'ha01,0,0,0);
        unit_status(1,0,0);
        release_modifier=0; command(8,0,0,0,0);
        if(ram['h17e]!==12 || ram['h182]!==1 || ram['h186]!=='hbad)
            $fatal(1,"AVAILABLE packet length, unit or overrun");
        unit_status(1,0,4);
        unit_status(0,0,0);
        command(33,4,512,1,0);
        release_modifier=3; command(8,0,0,0,0);
        release_modifier=0;
        command(9,0,0,0,0);
        if(ram['h192]!==6 || ram['h18a]!==2) $fatal(1,"lost DU1 on AVAILABLE");
        $display("PASS MSCP AVAILABLE releases one unit and preserves the mounted image");
        target=0;
        read_rct(4);
        // Replacing DU1 must not abort an active DU0 sector transfer.
        size=4*512;
        replace_peer=1;
        command(33,0,512,1,0);
        if(replace_peer || server.online_units!==1) $fatal(1,"cross-drive remount");
        target=1;
        writable_image();
        size=0; mount=2; tick(); mount=0;
        unit_status(1,1,0);
        unit_status(1,0,3);
        target=0;
        command(34,'h2006,512,1,0);
        size=4*512;
        writable_image();
        bad_address='h10a+slot*4;
        poll=1; tick(); poll=0;
        while(!error) tick();
        if(error!=6) $fatal(1,"ring fault %h",error);
        running=0; tick();
        if(request || error) $fatal(1,"controller reset");
        $display("PASS MSCP ring wrap, SCC, ONLINE, protected media, DMA reads and errors");
        bad_address=1;
        transitions(0,1,1,1,1);
        transitions(0,1,1,0,1);
        transitions(0,1,1,1,0);
        transitions(0,1,1,0,0);
        transitions(0,1,0,1,1);
        transitions(0,0,1,1,1);
        transitions(1,1,1,0,0);
        indicator_fault(1);
        indicator_fault(0);
        running=0; tick();
        if(ring_irq) $fatal(1,"pending interrupt on stop");
        $display("PASS MSCP ring interrupts, previous-slot wrap, singleton, F, vector mask and acknowledgement");
        $finish;
    end
endmodule
