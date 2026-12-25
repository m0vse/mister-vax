// Word DMA fixture. All descriptors and packet addresses are UNIBUS bytes.
module mscp_tb;
    reg clk=0, reset=1, running=0, poll=0, mount=0, ack=0, wr=0;
    reg [63:0] size=0;
    wire [17:0] ring_base='h100;
    wire [2:0] command_log=1, response_log=1;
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
        if(cycles>30000) $fatal(1,"MSCP timeout");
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
    task command(input [15:0] op, expected, input integer bytes, start, input bit short_sector);
        integer cmd,rsp;
        begin
            cmd='h84+slot*2; rsp='h80+slot*2;
            ram[cmd]='h200; ram[cmd+1]='h8000;
            ram[rsp]='h300; ram[rsp+1]='h8000;
            ram['hfe]=48; ram['hff]=0;
            ram['h100]='hface; ram['h101]='h7654; ram['h102]=0;
            ram['h104]=op; ram['h105]=0;
            ram['h106]=bytes; ram['h107]=0;
            ram['h108]='h400; ram['h109]=0;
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
    initial begin
        ram['h85]=0; ram['h87]=0;
        tick(); reset=0; running=1;
        command(4,0,0,0,0);
        if(ram['h17e]!==28 || ram['h17f]!==2 || ram['h18d]!=='h0102) $fatal(1,"SCC");
        command(4,'hc01,1,0,0);
        command(9,'h23,0,0,0);
        mount=1; size=4*512; tick(); mount=0;
        command(33,4,512,1,0);
        command(9,0,0,0,0);
        if(ram['h17e]!==44 || ram['h17f]!==1 || ram['h192]!==4 || ram['h187]!=='h2000 ||
           ram['h18d]!=='h020d || {ram['h18f],ram['h18e]}!==32'h25644036)
            $fatal(1,"ONLINE capacity or protection");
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
        ram['h301]='hf00d;
        command(33,0,514,1,0);
        if(sectors!=2 || ram['h186]!==514 || ram['h301]!=='hf00d) $fatal(1,"overrun");
        for(i=0;i<257;i=i+1)
            if(ram['h200+i]!=={pattern(1+i/256,(2*i)%512+1),pattern(1+i/256,(2*i)%512)})
                $fatal(1,"word %d got %h",i,ram['h200+i]);
        bad_address='h10a+slot*4;
        poll=1; tick(); poll=0;
        while(!error) tick();
        if(error!=6) $fatal(1,"ring fault %h",error);
        running=0; tick();
        if(request || error) $fatal(1,"controller reset");
        $display("PASS MSCP ring wrap, SCC, ONLINE, protected media, DMA reads and errors");
        $finish;
    end
endmodule
