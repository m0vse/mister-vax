// CMI initiator and byte-wide HPS peer. Hold the bus on alternating
// beats, verify the requested sector and compare bytes in physical RAM.
module rh750_tb;
    reg clk=0, reset=1, io_init=0, request=0, writing=0;
    reg [31:0] address=0, write_data=0;
    reg [3:0] lanes=15;
    wire selected, ready, irq, owner, ram_write, rd, send;
    wire [31:0] read_data, ram_address, payload, sector;
    wire [3:0] ram_lanes;
    wire [7:0] out_byte;
    reg irq_ack=0, mount=0, readonly=0, ack=0, wr=0;
    reg [63:0] size=0;
    reg [13:0] addr=0;
    reg [7:0] data=0;
    reg [31:0] ram[0:1023];
    reg [7:0] bytes[0:1023];
    integer cycle=0, transfers=0, count=0, i;
    reg [31:0] base=0;
    reg sending=0, sample=0, stall=0;
    wire bus_free=cycle%3!=0;
    wire ram_ready=owner && !stall && cycle%5==1;
    wire ram_fault=owner && ram_address>=4096;
    wire [31:0] ram_data=ram[ram_address[11:2]];
    ka750_rh750 dut(.*);
    always #1 clk=~clk;
    always @(posedge clk) begin
        cycle<=cycle+1;
        if(cycle>120000) $fatal(1,"timeout state %d",dut.state);
        if(ram_ready && !ram_fault && ram_write)
            for(integer j=0;j<4;j=j+1)
                if(ram_lanes[j]) ram[ram_address[11:2]][8*j+:8]<=payload[8*j+:8];
        if(!ack && (rd || send)) begin
            if(sector!=base+transfers || (rd && send)) $fatal(1,"sector %d expected %d",sector,base+transfers);
            ack<=1; wr<=rd; sending<=send; sample<=0; addr<=0;
            data<=bytes[transfers*512];
        end else if(ack && sending && addr==512) begin
            ack<=0; transfers<=transfers+1;
        end else if(ack) begin
            sample<=!sample;
            if(!sending || sample) begin
                if(sending) bytes[transfers*512+addr]<=out_byte;
                if(addr==511 && !sending) begin
                    ack<=0; wr<=0; transfers<=transfers+1;
                end else begin
                    addr<=addr+1'b1;
                    data<=bytes[transfers*512+addr+1];
                end
            end
        end
    end
    task insert(input [63:0] length, input bit locked);
        begin
            @(negedge clk); size=length; mount=1; readonly=locked;
            @(negedge clk); mount=0;
            repeat(2) @(negedge clk);
        end
    endtask
    task access(input [11:0] ofs,input bit write,input [31:0] val,input [31:0] mask);
        begin
            @(negedge clk); request=1; writing=write; address='hf28000+ofs; write_data=val;
            @(posedge clk);
            while(!ready) @(posedge clk);
            if(!write && (read_data & mask)!==(val & mask))
                $fatal(1,"read %h got %h expected %h mask %h",ofs,read_data,val,mask);
            @(negedge clk); request=0; writing=0;
        end
    endtask
    task put(input [11:0] ofs,input [31:0] val);
        access(ofs,1,val,0);
    endtask
    task get(input [11:0] ofs,input [31:0] val);
        access(ofs,0,val,-1);
    endtask
    task command(input [5:0] cmd,input [16:0] va,input integer length);
        begin
            put('h0c,va); put('h10,-length); put('h400,cmd);
        end
    endtask
    task complete_transfer(input [31:0] status);
        begin
            wait(irq); get(8,status);
            irq_ack=1; @(negedge clk); irq_ack=0;
            if(irq) $fatal(1,"IRQ not released");
            put(8,-1); get(8,0);
        end
    endtask
    task model(input integer blocks,input [15:0] id);
        begin insert(blocks*512,0); get('h418,id); end
    endtask
    initial begin
        repeat(3) @(negedge clk); reset=0; address='hf28000;
        insert(159334400,0);
        if(selected) $fatal(1,"RD54 accepted");
        model(131680,16'o20024); model(171798,16'o20020);
        model(340670,16'o20022); model(500384,16'o20027);
        model(1008000,16'o20042); model(242606,16'o20026);
        get(0,'h20); put(4,1); put(4,4);
        put('h400,'o21); get('h404,'h11c0);
        access('h484,0,0,65535); get(8,'h40000); put(8,-1);
        put('h800,'h80000003); put('h804,'h80000001); put('h808,'h80000006);
        get('h800,'h80000003);
        for(i=0;i<1024;i=i+1) begin bytes[i]=i*13+7; ram[i]='ha5a5a5a5; end
        // Last sector of cylinder 2 and first sector of cylinder 3.
        base=3*434-1;
        put('h428,2); put('h414,'h0d1e); command('o71,509,519);
        complete_transfer('h2000);
        if(transfers!=2) $fatal(1,"read count");
        get('h10,0); get('hc,1028); get('h428,3); get('h414,1);
        if(ram[511][7:0]!==8'ha5 || ram[769]!=='ha5a5a5a5) $fatal(1,"guard bytes");
        for(i=0;i<519;i=i+1) begin
            count=i<3 ? 2045+i : i<515 ? 512+i-3 : 3072+i-515;
            if(ram[count/4][8*(count%4)+:8]!==bytes[i]) $fatal(1,"DMA byte %d",i);
        end
        base=0; transfers=0; put('h400,'o21);
        for(i=0;i<128;i=i+1) ram[384+i]=32'h75400000+i;
        command('o61,0,512); complete_transfer('h2000);
        for(i=0;i<128;i=i+1)
            if({bytes[4*i+3],bytes[4*i+2],bytes[4*i+1],bytes[4*i]}!==ram[384+i])
                $fatal(1,"write word %d",i);
        transfers=0; put('h414,0); command('o51,0,512); complete_transfer('h2000);
        transfers=0; put('h414,0); bytes[2]=0; command('o51,0,512); complete_transfer('h3400);
        put('h800,0); command('o61,0,512); complete_transfer('h3010);
        put('h800,'h80000008); command('o61,0,512); complete_transfer('h3002);
        put('h800,'h80000003); put('h414,31); command('o61,0,512);
        complete_transfer('h13080); access('h408,0,'o2000,65535);
        put('h400,'o11); insert(124214272,1); put('h400,'o23); put('h414,0);
        command('o61,0,512); complete_transfer('h13080); access('h408,0,'o4000,65535);
        if(transfers!=1) $fatal(1,"unexpected media writes");
        put('h400,'o11); transfers=0; stall=1;
        command('o71,0,512); wait(owner); put(4,1);
        if(!owner || ram_address!=1536 || !ram_write) $fatal(1,"lost stall on INIT");
        stall=0; wait(!owner); get(8,0);
        insert(0,0); access('h404,0,'h100,'h11c0);
        $display("PASS RH750 geometry, mapped DMA, carry, IRQ, WCHK, errors, write lock, INIT and eject");
        $finish;
    end
endmodule
