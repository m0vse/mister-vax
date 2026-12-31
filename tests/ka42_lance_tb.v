`timescale 1ns/1ps
module ka42_lance_tb;
    reg clk=0, reset=1, valid=0, write=0, dma_ready=0;
    reg [31:0] address;
    reg [15:0] wdata;
    reg [1:0] size=1;
    wire [15:0] rdata, dma_wdata;
    wire ready, irq, dma_valid, dma_write, dma_byte;
    wire [23:0] dma_addr;
    reg [7:0] ram[0:1023];
    wire [15:0] dma_rdata={ram[dma_addr+1],ram[dma_addr]};
    reg link_up=0, in_valid=0, in_last=0, out_ready=0;
    reg [7:0] in_data;
    wire in_ready, out_valid, out_last;
    wire [7:0] out_data;
    reg [7:0] packet[0:63];
    integer n;
    ka42_lance dut(.*);
    always @(posedge clk) if (dma_valid && dma_ready && dma_write) begin
        ram[dma_addr]<=dma_wdata[7:0];
        if (!dma_byte) ram[dma_addr+1]<=dma_wdata[15:8];
    end
    task tick;
        begin #2 clk=1; #2 clk=0; end
    endtask
    task put(input pointer, input [15:0] value);
        begin
            valid=1; write=1; address=pointer ? 'h200e0004 : 'h200e0000;
            wdata=value;
            #1;
            if (!ready) $fatal(1,"register write");
            tick();
            valid=0; write=0;
        end
    endtask
    task beat;
        reg [41:0] held;
        begin
            if (!dma_valid || dma_addr>=1023) $fatal(1,"DMA address %h",dma_addr);
            held={dma_addr,dma_write,dma_byte,dma_wdata};
            tick();
            if (!dma_valid || {dma_addr,dma_write,dma_byte,dma_wdata} !== held)
                $fatal(1,"DMA changed during stall");
            dma_ready=1;
            tick();
            dma_ready=0;
        end
    endtask
    task transmit(input [15:0] mode, input [7:0] tx_flags, input [7:0] rx_flags);
        integer k;
        begin
            put(0,4);
            {ram[1],ram[0]}=mode;
            ram['h53]=tx_flags;
            ram['h43]=rx_flags;
            put(0,'h41);
            for(k=0;k<12;k=k+1) beat();
            put(0,'h142);
            for(k=0;k<80 && !rdata[9];k=k+1)
                if (dma_valid) beat(); else tick();
            if (!rdata[9] || ram['h53][7]) $fatal(1,"TX completion mode %h",mode);
        end
    endtask
    integer i;
    initial begin
        for(i=0;i<1024;i=i+1) ram[i]=0;
        ram[0]='h44;
        for(i=0;i<6;i=i+1) ram[2+i]=i;
        ram[16]='h40;
        ram[20]='h50;
        ram['h41]=2; ram['h43]='h80; ram['h44]='hc0; ram['h45]='hff;
        ram['h51]=1; ram['h53]='h83; ram['h54]='hf1; ram['h55]='hff;
        for(i=0;i<15;i=i+1) ram[256+i]=i;
        ram[531]='ha5;
        tick(); reset=0;
        put(1,0); put(0,'h41);
        for(i=0;i<12;i=i+1) beat();
        if (!irq || !rdata[8]) $fatal(1,"missing IDON");
        put(0,'h142);
        if (irq) $fatal(1,"IDON still pending");
        tick();
        for(i=0;i<64 && !rdata[9];i=i+1)
            if (dma_valid) beat(); else tick();
        if (!irq || rdata[10:9] !== 3 || ram['h43] !== 3 || ram['h53] !== 3 ||
            ram['h46] !== 19) $fatal(1,"descriptor completion");
        for(i=0;i<15;i=i+1) if (ram[512+i] !== i[7:0]) $fatal(1,"byte %d",i);
        if ({ram[531],ram[530],ram[529],ram[528],ram[527]} !== 40'ha5a06c675e)
            $fatal(1,"frame check sequence or overrun");
        put(0,4);
        if (dma_valid || irq || rdata !== 4) $fatal(1,"STOP");
        $display("PASS KA42 LANCE stalled DMA, odd loopback, FCS, interrupts and STOP");
        // Same odd-length frame with software-supplied FCS, then corrupt it.
        ram['h54]='hed;
        {ram[274],ram[273],ram[272],ram[271]}=32'ha06c675e;
        transmit('h4c,'h83,'h80);
        if (ram['h43]!=3 || ram['h46]!=19 || ram[531]!='ha5) $fatal(1,"valid DTCR");
        ram[274]=0;
        transmit('h4c,'h83,'h80);
        if (ram['h43]!='h6b || ram['h46]!=19 || ram[530]!=0 || ram[531]!='ha5)
            $fatal(1,"bad FCS descriptor or length");
        ram['h54]='hf1;
        ram[2]=2;
        transmit('h44,'h83,'h80);
        if (rdata[10] || ram['h43]!='h80) $fatal(1,"foreign unicast");
        transmit('h8044,'h83,'h80);
        if (!rdata[10] || ram['h43]!=3) $fatal(1,"promiscuous");
        ram[2]=0;
        // 01:01:02:03:04:05 hashes to logical filter bit 1.
        ram[256]=1;
        transmit('h44,'h83,'h80);
        if (rdata[10] || ram['h43]!='h80) $fatal(1,"unsubscribed multicast");
        ram[8]=2;
        transmit('h44,'h83,'h80);
        if (!rdata[10] || ram['h43]!=3) $fatal(1,"subscribed multicast");
        ram[8]=0;
        ram[256]=0;
        transmit('h44,'h83,0);
        if (!rdata[12] || rdata[10]) $fatal(1,"missed packet");
        transmit(0,'h82,'h80);
        if (rdata[4] || !rdata[5] || ram['h53]!='h42 || ram['h57]!='hc0)
            $fatal(1,"missing ENP");
        transmit(4,'h83,'h80);
        if (!rdata[10] || ram['h43]!=3) $fatal(1,"transceiver loopback");
        $display("PASS KA42 LANCE supplied FCS, filter, MISS, TX underflow and transceiver loopback");
        put(0,4);
        ram[0]=0;
        ram['h43]='h80; ram['h53]='h83;
        for(i=0;i<6;i=i+1) ram[256+i]='hff;
        // LAN broadcasts can arrive before the guest initializes the NIC.
        // Drain a frame even if the receiver starts between bytes.
        link_up=1; in_valid=1; in_data=8'hff;
        tick();
        if (!in_ready || dma_valid || irq) $fatal(1,"stopped receiver blocked mailbox");
        in_valid=0;
        put(0,'h41);
        for(i=0;i<12;i=i+1) beat();
        put(0,'h14a);
        in_valid=1; in_last=1; #1;
        if (!in_ready) $fatal(1,"lost partial frame across START");
        tick();
        in_valid=0; in_last=0; #1;
        if (in_ready) $fatal(1,"receiver still discarding after frame");
        n=0;
        for(i=0;i<200 && !rdata[9];i=i+1) begin
            if (dma_valid) beat();
            else begin
                out_ready=i%3!=1;
                if (out_valid && out_ready) begin
                    if (n>=64 || out_last!==(n==63)) $fatal(1,"TX framing");
                    packet[n]=out_data; n=n+1;
                end
                tick();
            end
        end
        if (n!=64 || !irq || ram['h53]!=3 || ram['h43]!='h80) $fatal(1,"external TX");
        for(i=0;i<60;i=i+1)
            if (packet[i] !== (i<15 ? ram[256+i] : 0)) $fatal(1,"TX payload %d",i);
        put(0,'h240);
        for(n=0;n<2;n=n+1) begin
            in_valid=1; tick();
            for(i=0;i<64;i=i+1) begin
                if (!in_ready) $fatal(1,"RX stalled");
                in_last=i==63;
                in_data=packet[i] ^ (n==0 && i==17 ? 8'd1 : 8'd0);
                tick();
            end
            in_valid=0; tick();
            if (!n && (irq || dma_valid)) $fatal(1,"accepted corrupt FCS");
        end
        for(i=0;i<75 && !irq;i=i+1) beat();
        if (!irq || !rdata[10] || ram['h43]!=3 || ram['h46]!=64) $fatal(1,"external RX");
        for(i=0;i<64;i=i+1) if (ram[512+i]!==packet[i]) $fatal(1,"RX byte %d",i);
        $display("PASS KA42 LANCE external TX padding, backpressure, RX filter, CRC and DMA");
        $finish;
    end
endmodule
