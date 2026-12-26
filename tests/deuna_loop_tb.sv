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
    reg inject=0;
    wire dma_fault=inject && dma_done && dma_address=='h808;
    wire [15:0] dma_read=mem[dma_address[17:1]];
    reg link_up=0, in_valid=0, in_last=0, out_ready=0;
    reg [7:0] in_data;
    reg irq_ack=0;
    wire [47:0] port_sample;
    wire net_enabled, in_ready, out_valid, out_last;
    wire [7:0] out_data;
    ka750_deuna #(.STATION(48'h665544332202)) dut(.*);
    integer rx_polls=0, rx_words=0;
    always @(posedge clk) if(dma_done && !dma_write) begin
        if(dma_address=='h204 || dma_address=='h210) rx_polls<=rx_polls+1;
        if(dma_address=='h200 || dma_address=='h202 || dma_address=='h20c || dma_address=='h20e)
            rx_words<=rx_words+1;
    end
    reg stalled=0;
    reg [34:0] held;
    always @(posedge clk) begin
        cycles<=cycles+1;
        if(cycles>15000) $fatal(1,"timeout");
        if(stalled && (!dma || held!=={dma_write,dma_address,dma_payload}))
            $fatal(1,"unstable transfer");
        stalled<=dma && !dma_done;
        held<={dma_write,dma_address,dma_payload};
        if(dma_done && dma_write && !dma_fault) mem[dma_address[17:1]]<=dma_payload;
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
    reg [7:0] packet[0:63];
    task deliver(input integer length, input integer flip);
        begin
            for(integer i=0;i<length;i++) begin
                in_data=packet[i%64]^(i==flip ? 8'd1 : 8'd0);
                in_last=i==length-1; in_valid=1;
                while(!in_ready) tick();
                tick(); in_valid=0;
                if(i%7==1) tick();
            end
            in_last=0;
        end
    endtask
    initial begin
        tick(); reset=0; csr('h0840); csr('h0041);
        // XEDRIVER reads and replaces 32 words before START.
        // Tables 4-26/27. Use an address crossing a 64K boundary.
        mem[1]='hffe0; mem[2]=0; mem[3]=32;
        mem['h8000+16]='hbeef;
        execute('o22);
        if(mem['h7ff0]!==0 || mem['h7ffb]!=='h0260 || mem['h7ffc]!==28 ||
           mem['h7ffd]!==7 || mem['h8000]!=='h0303 || mem['h8003]!=='h0502 ||
           {mem['h8008],mem['h8007],mem['h8006]}!==48'h665544332202 ||
           mem['h800a]!=='h0101 || mem['h8010]!=='hbeef) $fatal(1,"system ID defaults");
        mem['h8003]='h4102; mem['h800f]='h1234;
        execute('o23);
        mem['h8003]=0; mem['h800f]=0;
        execute('o22);
        if(mem['h8003]!=='h4102 || mem['h800f]!=='h1234) $fatal(1,"system ID readback");
        mem[1]='h800; mem[3]=100;
        for(integer i=0;i<100;i++) mem[1024+i]='h1200+i;
        inject=1; mem[0]='o23; csr('hfc42); while(!irq) tick();
        if(!read_data[14] || !read_data[23]) $fatal(1,"system ID DMA fault");
        inject=0; mem[3]=28; mem[1052]='hcafe; execute('o22);
        if(mem[1024]!==0 || mem[1043]!=='h4102 || mem[1052]!=='hcafe)
            $fatal(1,"failed replacement or short read");
        mem[3]=100;
        for(integer i=0;i<100;i++) mem[1024+i]='h2400+i;
        execute('o23);
        for(integer i=0;i<100;i++) mem[1024+i]=0;
        execute('o22);
        for(integer i=0;i<100;i++) if(mem[1024+i]!==16'h2400+i) $fatal(1,"word %d",i);
        for(integer i=0;i<3;i++) begin
            mem[3]=i==0 ? 26 : i==1 ? 29 : 102;
            mem[0]='o23; csr('hfc42); while(!irq) tick();
            if(!read_data[14] || read_data[23]) $fatal(1,"bad parameter length");
        end
        csr('h20); csr('h0840); csr('h0041); mem[3]=32; execute('o22);
        if(mem[1024]!==0 || mem[1043]!=='h0502) $fatal(1,"system ID reset");
        $display("PASS DEUNA system ID defaults, replacement, lengths, DMA fault and reset");
        mem[1]='h80; mem[2]=0;
        mem[64]='h100; mem[65]='h0500; mem[66]=1;
        mem[67]='h200; mem[68]='h0600; mem[69]=2;
        execute('o11);
        mem[258]=0; mem[264]=0;
        mem[1]='h1004; execute('o15);
        csr('hfc44);
        if(read_data[19:16]!==3) $fatal(1,"START");
        mem[0]='o11; csr('hfc42); while(!irq) tick();
        if(!read_data[14]) $fatal(1,"format accepted while running");
        if(rx_polls!=1 || rx_words!=0 || read_data[10]) $fatal(1,"empty START poll");
        for(integer i=0;i<64;i++)
            mem['h8200+((i+1)>>1)][8*((i+1)%2)+:8]=i;
        mem['h8200]='h02aa; mem['h8201]='h3322; mem['h8202]='h5544; mem['h8203]='h0066;
        mem[256]=128; mem[257]='h600; mem[258]='h8000;
        mem[262]=128; mem[263]='h700; mem[264]='h8000;
        send(14,'h3800);
        if(rx_polls!=3 || rx_words!=4) $fatal(1,"PDMD and post-receive acquisition");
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
        send(13,'h9800);
        if(mem[130]!=='h4301 || mem[131]!=='h8000) $fatal(1,"runt TX");
        execute('o16);
        if(mem[1]!=='h8100 || mem[2]!==10 || mem[3]!==32) $fatal(1,"TRNG status");
        execute('o17);
        if(mem[1]!=='h8100) $fatal(1,"cleared before reporting");
        execute('o16);
        if(mem[1]!==0) $fatal(1,"TRNG retained");
        // The list crosses a UNIBUS 64K boundary. Only its last entry
        // matches the test packet. Reject a bad replacement atomically.
        mem[1]='hfffc; mem[2]='h0a01;
        for(integer j=0;j<10;j++) begin
            mem['hfffe+j*3]='h2201+j*2;
            mem['hffff+j*3]='h4433;
            mem['h10000+j*3]='h6655;
        end
        execute(7);
        mem['hfffe]='h1111; mem['h10001]=2;
        mem[0]=7; csr('hfc42); while(!irq) tick();
        if(!read_data[14]) $fatal(1,"unicast list accepted");
        mem[2]='h0101; execute(6);
        if(mem['hfffe]!=='h2201 || mem['hffff]!=='h4433 || mem['h10000]!=='h6655 ||
           mem['h10001]!==2) $fatal(1,"list read truncation or partial update");
        execute('o16);
        if(mem[2]!=='h0a0a) $fatal(1,"multicast count");
        mem['h8200]='h13aa; mem[264]='h8000;
        send(14,'h3800);
        if(mem[896]!=='h2213 || mem[130]!=='h2301) $fatal(1,"multicast receive");
        mem[1]='h80; mem[2]=0; execute(7);
        mem[2]='h0100; execute(6);
        if(mem[64]!=='h100) $fatal(1,"empty list overwrote UDBB");
        send(14,'h1800);
        if(mem[130]!=='h301) $fatal(1,"multicast filter retained");
        mem['h8200]='h02aa;
        csr('hfc4f);
        if(read_data[19:16]!==2) $fatal(1,"STOP");
        // Split both rings, including a TX boundary inside the source MAC.
        mem[1]='h80; mem[2]=0; mem[66]=2; execute('o11); csr('hfc44);
        mem[128]=9; mem[130]='h8201; mem[131]='hf00d;
        mem[133]=52; mem[134]='h40a; mem[135]='h8101; mem[136]='hffff;
        mem[256]=16; mem[258]='h8000; mem[259]='hbeef;
        mem[264]='h8000; mem[920]='hffaa;
        csr('hfc48); while(!read_data[12]) tick();
        if(mem[130]!=='h0201 || mem[131]!=='hf00d || mem[135]!=='h2101 || mem[136]!==0 ||
           mem[258]!=='h0200 || mem[259]!=='hbeef || mem[264]!=='h0100 || mem[265]!==65 ||
           mem[896]!=='h1110 || {mem[920],mem[919],mem[918]}!==48'hff148ad8d83c)
            $fatal(1,"chained loopback");
        // Functions 12 and 13, table 4-21. Exclude 14 header and 4 CRC bytes.
        mem[1]='h800; mem[2]=0; mem[3]=34; mem[1056]='hface; execute('o12);
        if(mem[1024]!==32 || mem[1026]!==6 || mem[1028]!==1 || mem[1032]!==278 ||
           mem[1034]!==46 || mem[1037]!==2 || mem[1038]!==7 || mem[1040]!==2 ||
           mem[1048]!==324 || mem[1050]!==92 || mem[1056]!=='hface) $fatal(1,"statistics");
        inject=1; mem[0]='o13; csr('hfc42); while(!irq) tick();
        if(!read_data[14] || !read_data[23]) $fatal(1,"missing counter DMA timeout");
        inject=0; mem[3]=4; mem[1028]='hbeef; execute('o13);
        if(mem[1024]!==4 || mem[1026]!==6 || mem[1028]!=='hbeef) $fatal(1,"short counter list");
        mem[3]=32; execute('o12);
        if(mem[1026]!==0 || mem[1037]!==0 || mem[1038]!==0) $fatal(1,"clear statistics");
        // Section 4.9.8 requires STOP before restarting after timeout.
        mem[128]=64; mem[130]='h8301; csr('hfc48); repeat(12) tick();
        if(dma || mem[130]!=='h8301) $fatal(1,"poll during suspension");
        csr('hfc4f); mem[1]='hc; execute('o15); csr('hfc44);
        mem[256]=128; mem[258]='h8000;
        send(64,'h3800);
        if(mem[258]!=='h4b00 || mem[259]!==64) $fatal(1,"supplied invalid CRC");
        mem[1]='h800; mem[2]=0; mem[3]=32; execute('o12);
        if(mem[1030]!==1 || mem[1031]!==1 || mem[1026]!==0) $fatal(1,"CRC statistics");
        // With half duplex selected, only an external frame should reach RX.
        csr('hfc4f); mem[1]='h1001; execute('o15);
        mem[258]='h8000; mem[264]='h8000;
        csr('hfc44);
        // GETCMD during START acquisition must wait for the port DMA.
        execute('o14);
        if(mem[1]!=='h1001) $fatal(1,"lost concurrent read mode");
        if(port_sample!=={8'o14,8'h08,read_data}) $fatal(1,"port monitor %h",port_sample);
        link_up=1;
        fork
            send(14,'h1800);
            begin
                for(integer j=0;j<64;j++) begin
                    while(!out_valid) tick();
                    packet[j]=out_data;
                    repeat(2) tick();
                    if(!out_valid || out_data!==packet[j] || out_last!==(j==63))
                        $fatal(1,"stalled Ethernet byte %d",j);
                    out_ready=1; tick(); out_ready=0;
                end
            end
        join
        if({packet[63],packet[62],packet[61],packet[60]}!==32'ha216620d ||
           mem[258]!=='h8000) $fatal(1,"transmitted FCS or unexpected echo");
        csr('hfc40);
        deliver(63,-1); deliver(1519,-1); deliver(64,1);
        repeat(20) tick();
        if(irq || mem[258]!=='h8000) $fatal(1,"runt, oversized or filtered frame accepted");
        deliver(64,-1);
        while(!irq) tick();
        if(!read_data[13] || read_data[12] || mem[258]!=='h300 || mem[259]!==64)
            $fatal(1,"external receive descriptor");
        for(integer j=0;j<64;j++)
            if(mem[768+j/2][8*(j%2)+:8]!==packet[j]) $fatal(1,"external receive data");
        csr('hfc40); deliver(64,42); while(!irq) tick();
        if(mem[264]!=='h4b00) $fatal(1,"external damaged frame");
        // Section 4.4, Table 4-17. The last list entry matches. A
        // match must rejoin the normal RX path without a TX DMA write.
        mem[1]='hfffc; mem[2]='h0a01; mem['hfffe]='h2201; mem['h10001]='h2203;
        execute(7);
        mem[258]='h8000; mem[130]='ha501; mem[131]='hface;
        mem[135]='h1234; mem[136]='h5678;
        packet[0]='h13;
        {packet[63],packet[62],packet[61],packet[60]}=32'h73e63cb9;
        csr('hfc40); deliver(64,-1);
        repeat(400) tick();
        if(mem[130]!=='ha501 || mem[131]!=='hface || mem[135]!=='h1234 || mem[136]!=='h5678 || read_data[12])
            $fatal(1,"incoming multicast touched TX ring");
        if(!read_data[13] || mem[258]!=='h300 || mem[259]!==64 || mem[768]!=='h2213)
            $fatal(1,"multicast receive DMA");
        // Grant RXI without clearing PCSR0. A second packet on a
        // different descriptor must still interrupt (table 4-6).
        irq_ack=1; tick(); irq_ack=0;
        repeat(8) tick();
        if(irq || !read_data[13] || !read_data[7]) $fatal(1,"RXI grant lost status or repeated");
        mem[264]='h8000;
        deliver(64,-1); repeat(400) tick();
        if(!irq || mem[264]!=='h300 || mem[265]!==64 || !read_data[13])
            $fatal(1,"missing second RXI while previous status set");
        irq_ack=1; tick(); irq_ack=0;
        // With neither buffer available, grant RCBI separately from
        // the pending RXI. Clearing RCBI alone must not rearm it.
        deliver(64,-1); repeat(40) tick();
        if(!irq || read_data[15:10]!==6'b001001) $fatal(1,"missing RCBI");
        irq_ack=1; tick(); irq_ack=0;
        lanes=2; csr('h0400); lanes=3;
        deliver(64,-1); repeat(40) tick();
        if(irq || read_data[15:10]!==6'b001000) $fatal(1,"RCBI repeated before PDMD");
        mem[130]=0; mem[135]=0;
        csr('hfc48); while(!read_data[12]) tick();
        csr('hfc40);
        deliver(64,-1); repeat(40) tick();
        if(!irq || read_data[15:10]!==6'b000001) $fatal(1,"PDMD failed to rearm RCBI");
        $display("PASS DEUNA successive RX grants and PDMD rearming buffer loss");
        $display("PASS DEUNA START, conditional PDMD, next RX acquisition and concurrent GETCMD");
        $display("PASS DEUNA external TX/RX, stalls, frame bounds, filtering and CRC");
        $display("PASS DEUNA multicast, status, counters, timeout recovery, supplied CRC");
        $display("PASS DEUNA loopback, odd DMA, padding, FCS, chaining, ring wrap, RCBI, short buffers");
        $finish;
    end
endmodule
