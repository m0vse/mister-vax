// EK-DEUNA-UG-001 tables 4-6, 4-22, 4-29, 4-30. Exercise the port via
// UNIBUS addresses, with independent stalls on every word transfer.
module deuna_loop_tb;
    reg clk=0, reset=1, request=0, writing=0;
    reg [31:0] address='hfff948, write_data;
    reg [3:0] lanes=3;
    wire selected, ready, irq, dma, dma_write;
    wire [31:0] read_data;
    wire [17:0] dma_address;
    wire [15:0] dma_payload;
    reg [15:0] mem[0:131071];
    integer cycles=0;
    wire dma_done=dma && cycles%3==2;
    wire dma_fault=0;
    wire [15:0] dma_read=mem[dma_address[17:1]];
    ka750_deuna #(.STATION(48'h665544332202)) dut(.*);
    reg stalled=0;
    reg [34:0] held;
    always @(posedge clk) begin
        cycles<=cycles+1;
        if(cycles>15000) $fatal(1,"timeout");
        if(stalled && (!dma || held!=={dma_write,dma_address,dma_payload}))
            $fatal(1,"unstable transfer");
        stalled<=dma && !dma_done;
        held<={dma_write,dma_address,dma_payload};
        if(dma_done && dma_write) mem[dma_address[17:1]]<=dma_payload;
    end
    task tick; begin #1 clk=1; #1 clk=0; #1; end endtask
    task csr(input [15:0] value); begin
        writing=1; request=1; write_data={16'd0,value}; tick();
        request=0; writing=0;
    end endtask
    task execute(input [15:0] fn); begin
        mem[0]=fn; csr('hfc42);
        while(!irq) tick();
        if(read_data[15:10]!==2) $fatal(1,"PCB %o %h",fn,read_data);
    end endtask
    task send(input integer length, input [15:0] expected); begin
        mem[128]=length; mem[129]='h401; mem[130]='h8301; mem[131]='hffff;
        csr('hfc48);
        while(!read_data[12]) tick();
        if(!irq || (read_data[15:10]!==expected[15:10]))
            $fatal(1,"PDMD %h expected %h",read_data,expected);
    end endtask
    initial begin
        tick(); reset=0; csr('h0840); csr('h0041);
        mem[1]='h80; mem[2]=0;
        mem[64]='h100; mem[65]='h0500; mem[66]=1;
        mem[67]='h200; mem[68]='h0600; mem[69]=2;
        execute('o11);
        mem[1]='h1004; execute('o15);
        csr('hfc44);
        if(read_data[19:16]!==3) $fatal(1,"START");
        mem[0]='o11; csr('hfc42); while(!irq) tick();
        if(!read_data[14]) $fatal(1,"format accepted while running");
        for(integer i=0;i<64;i++)
            mem['h8200+((i+1)>>1)][8*((i+1)%2)+:8]=i;
        mem['h8200]='h02aa; mem['h8201]='h3322; mem['h8202]='h5544; mem['h8203]='h0066;
        mem[256]=128; mem[257]='h600; mem[258]='h8000;
        mem[262]=128; mem[263]='h700; mem[264]='h8000;
        send(14,'h3800);
        if(mem[130]!=='h2301 || mem[131]!==0 || mem[258]!=='h300 || mem[259]!==64)
            $fatal(1,"bad descriptor %h %h %h %h",mem[130],mem[131],mem[258],mem[259]);
        for(integer i=0;i<6;i++)
            if(mem[768+i]!==mem[768+i%3] || mem[768+i]!== (i%3==0 ? 'h2202 : i%3==1 ? 'h4433 : 'h6655))
                $fatal(1,"MAC %h",mem[768+i]);
        if(mem[774]!=='h0d0c) $fatal(1,"type");
        for(integer i=775;i<798;i++) if(mem[i]!==0) $fatal(1,"padding");
        // Independent zlib.crc32 vectors for 14 padded and 61 unpadded octets.
        if({mem[799],mem[798]}!==32'ha216620d) $fatal(1,"padded FCS");
        mem[928]='hbeef; send(61,'h3800);
        if(mem[264]!=='h300 || mem[265]!==65 ||
           {mem[928],mem[927],mem[926]}!==48'hbe148ad8d83c) $fatal(1,"odd tail");
        send(14,'h1c00);
        mem[258]='h8000; mem[256]=16; send(14,'h3800);
        if(mem[258]!=='h4300 || mem[259]!=='h8010) $fatal(1,"short RX");
        send(13,'h1800);
        if(mem[130]!=='h4301 || mem[131]!=='h8000) $fatal(1,"runt TX");
        csr('hfc4f);
        if(read_data[19:16]!==2) $fatal(1,"STOP");
        // Split both rings, including a TX boundary inside the source MAC.
        mem[1]='h80; mem[66]=2; execute('o11); csr('hfc44);
        mem[128]=9; mem[130]='h8201; mem[131]='hf00d;
        mem[133]=52; mem[134]='h40a; mem[135]='h8101; mem[136]='hffff;
        mem[256]=16; mem[258]='h8000; mem[259]='hbeef;
        mem[264]='h8000; mem[920]='hffaa;
        csr('hfc48); while(!read_data[12]) tick();
        if(mem[130]!=='h0201 || mem[131]!=='hf00d || mem[135]!=='h2101 || mem[136]!==0 ||
           mem[258]!=='h0200 || mem[259]!=='hbeef || mem[264]!=='h0100 || mem[265]!==65 ||
           mem[896]!=='h1110 || {mem[920],mem[919],mem[918]}!==48'hff148ad8d83c)
            $fatal(1,"chained loopback");
        $display("PASS DEUNA loopback, odd DMA, padding, FCS, chaining, ring wrap, RCBI, short buffers");
        $finish;
    end
endmodule
