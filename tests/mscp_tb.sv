// Word DMA fixture. All descriptors and packet addresses are UNIBUS bytes.
module mscp_tb;
    reg clk=0, reset=1, running=0, poll=0, mount=0, ack=0, wr=0;
    reg [63:0] size=0;
    wire [17:0] ring_base='h100;
    reg [2:0] command_log=1, response_log=1;
    reg irq_enable=0, irq_ack=0;
    wire ring_irq;
    wire request, writing, ready, failed, present, fetch, rd;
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
    wire done=request && !fault && cycles%3==2;
    ka750_mscp server(.data(ram[address[17:1]]), .*);
    ka750_disk disk(.data(disk_byte), .*);
    always @(posedge clk) begin
        cycles<=cycles+1;
        if(done && writing) ram[address[17:1]]<=payload;
        if(cycles>30000) $fatal(1,"MSCP timeout at %h state %h err %h",address,server.state,error);
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    function automatic [7:0] pattern(input integer block, pos);
        pattern=block*37+pos+(pos>>8);
    endfunction
    task supply(input integer n);
        begin
            if(sector!==sectors+1) $fatal(1,"LBA %h",sector);
            sectors=sectors+1;
            repeat(3) tick();
            ack=1;
            for(i=0;i<n;i=i+1) begin
                addr=i; disk_byte=pattern(sector,i); wr=1; tick();
                if(i==7) begin wr=0; tick(); end
            end
            ack=0; wr=0; tick();
        end
    endtask
    reg [15:0] gus_unit=0, gus_modifier=0;
    reg [15:0] buffer_high=0;
    task command(input [15:0] op, expected, input integer bytes, start, input bit short_sector);
        integer cmd,rsp;
        begin
            cmd='h84+slot*2; rsp='h80+slot*2;
            ram[cmd]='h200; ram[cmd+1]='h8000;
            ram[rsp]='h300; ram[rsp+1]='h8000;
            ram['hfe]=48; ram['hff]=0;
            ram['h100]='hface; ram['h101]='h7654; ram['h102]=0;
            ram['h104]=op; ram['h105]=0;
            if(op==3) begin
                ram['hfe]=12;
                ram['h102]=gus_unit;
                ram['h105]=gus_modifier;
            end
            ram['h106]=bytes; ram['h107]=0;
            ram['h108]='h400; ram['h109]=buffer_high;
            ram['h10e]=start; ram['h10f]=0;
            ram['h186]='hbad;
            sectors=0;
            poll=1; tick(); poll=0;
            while(ram[rsp+1][15]) begin
                if(error) $fatal(1,"port %h",error);
                if(rd) supply(short_sector ? 511 : 512);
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
    task unit_status(input [15:0] unit_number, modifier, expected);
        reg [15:0] reply;
        begin
            gus_unit=unit_number; gus_modifier=modifier;
            reply=modifier[0] ? 0 : unit_number;
            ram['h198]='hbad;
            command(3,expected,0,0,0);
            if(ram['h182]!==reply || ram['h198]!=='hbad)
                $fatal(1,"GUS unit or end overrun");
            if(expected[4:0]!=1) begin
                if(ram['h17e]!==48 || ram['h190]!==reply || ram['h197]!==0)
                    $fatal(1,"GUS length, shadow unit or RCT");
                if(expected==0 || expected==4) begin
                    if(ram['h18d]!=='h020d || ram['h18a]!==1 || ram['h187]!=='h2000 ||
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
        mount=1; size=4*512; tick(); mount=0;
        unit_status(0,0,4);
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
        command(34,'h2006,512,1,0);
        command(33,'h1c01,512,4,0);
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
