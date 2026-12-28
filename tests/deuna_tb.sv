// EK-DEUNA-UG-001 example 4-1 and tables 4-6, 4-9, 4-12, 4-16, 4-22.
// Place the PCB across two noncontiguous UI750 map frames.
module deuna_tb;
    reg clk=0, reset=1, request=0, writing=0;
    reg [31:0] address=32'hfff948, write_data;
    reg [3:0] lanes=3;
    wire selected, ready, irq, dma, dma_write, dma_done, dma_fault;
    wire [31:0] read_data;
    wire [17:0] dma_address;
    wire [15:0] dma_read, dma_payload;
    reg link_up=0, in_valid=0, in_last=0, out_ready=0;
    reg [7:0] in_data;
    reg irq_ack=0;
    wire [47:0] port_sample;
    wire net_enabled, in_ready, out_valid, out_last;
    wire [7:0] out_data;
    ka750_deuna #(.STATION(48'h665544332202)) port(.*);
    wire lookup, lookup_ready, response, valid, owner, write;
    wire [1:0] path;
    wire [23:0] physical;
    wire [31:0] pa, payload;
    wire [3:0] be;
    reg [31:0] mem[0:1023];
    reg stalled=0;
    ka750_ubi_map map(.request(request), .writing(writing), .selected(), .ready(),
        .read_data(), .fault(), .ub_address(dma_address), .*);
    ka750_ubi_dma bus(.byte_write(1'b0), .request(dma), .writing(dma_write), .write_data(dma_payload),
        .io_init(1'b0),.ram_nxm(1'b0),.csr_write(1'b0),.csr_index(3'b0),.csr_lanes(4'b0),
        .csr_data(32'b0),.csr_status(),.done(dma_done),.fault(dma_fault),.read_data(dma_read),
        .cpu_busy(1'b0),.ram_ready(owner && !stalled),.ram_fault(1'b0),.ram_data(mem[pa[11:2]]),
        .address(pa),.lanes(be),.*);
    always @(posedge clk) if(owner && !stalled) begin
        if(pa!==32'h3fc && pa!==32'ha00 && pa!==32'ha04 && pa!==32'ha40 && pa!==32'ha44 && pa!==32'ha48) $fatal(1,"bad address %h",pa);
        if(write) for(integer k=0;k<4;k++) if(be[k]) mem[pa[11:2]][8*k+:8]<=payload[8*k+:8];
    end
    task tick; begin #1 clk=1; #1 clk=0; #1; end endtask
    task put(input [31:0] addr,data,input [3:0] mask);
        begin
            address=addr; write_data=data; lanes=mask; request=1; writing=1; #1;
            if(addr>=32'hfff948 && !ready) $fatal(1,"port access");
            tick();request=0;writing=0;address='hfff948;lanes=3;#1;
        end
    endtask
    task csr(input [15:0] data,input [3:0] mask);
        put('hfff948,data,mask);
    endtask
    task execute(input [15:0] fn,input [31:0] expected);
        begin
            mem[255]={fn,16'hbeef};
            csr('h4800,2);
            if(irq) $fatal(1,"interrupt not cleared");
            csr('h42,1);
            if(!dma) $fatal(1,"GETCMD ignored");
            for(integer k=0;k<80 && dma;k++) tick();
            if(dma || irq!==1 || read_data!==expected || mem[255]!=={fn,16'hbeef})
                $fatal(1,"function %o status %h",fn,read_data);
        end
    endtask
    initial begin
        tick();reset=0;
        if(read_data!=='h20880 || irq) $fatal(1,"reset");
        // Table 4-6 distinguishes reserved no-ops by their DONE bit.
        for(integer cmd=6;cmd<=14;cmd++) if(cmd!=8) begin
            csr(16'hfc00|cmd[3:0],3);
            if(dma || irq || read_data!==((cmd<8 ? 32'h20000 : 32'h20880)|cmd))
                $fatal(1,"reserved command %h status %h",cmd,read_data);
        end
        csr('h20,1);
        put('hf30c00,'h80000001,15);
        put('hf30c04,'h80000005,15);
        put('hfff94c,'h01ff,3);put('hfff94c,'h00020000,12);
        csr('h0841,3);
        if(read_data!=='h20040 || dma) $fatal(1,"INTE interlock");
        csr('h41,1);
        if(read_data!=='h208c1 || irq!==1) $fatal(1,"GETPCBB");
        put('hfff94c,0,3); // cached pointer remains in force
        mem[641]='hfeed0000;
        execute(2,'h208c2);
        if(mem[640]!=='h44332202 || mem[641]!=='hfeed6655) $fatal(1,"ROM address");
        mem[640]='h33221102;mem[641]='hfeed5544;
        execute(5,'h208c2);
        mem[640]=1;execute(5,'h240c2);
        execute(4,'h208c2);
        if(mem[640]!=='h33221102 || mem[641]!=='hfeed5544) $fatal(1,"station address");
        // Table 4-28 allows multicast on the load server address.
        execute('o24,'h208c2);
        if(mem[640]!=='h010000ab || mem[641]!=='hfeed0000) $fatal(1,"default load server");
        mem[640]='h76543201; mem[641]='hfeedba98;
        execute('o25,'h208c2);
        execute(4,'h208c2);
        if(mem[640]!=='h33221102 || mem[641]!=='hfeed5544) $fatal(1,"load server changed MAC");
        execute('o24,'h208c2);
        if(mem[640]!=='h76543201 || mem[641]!=='hfeedba98) $fatal(1,"load server readback");
        mem[640]='hdead1004;execute('o15,'h208c2);
        mem[640]='hdead0400;execute('o15,'h240c2);
        execute('o14,'h208c2);
        if(mem[640]!=='hdead1004) $fatal(1,"mode");
        // PCB in map frames 256/257 points to UDBB at 20240 hex.
        mem[640]='h00020240;
        mem[656]='h05001000;mem[657]='h20000008;mem[658]='h00100601;
        execute('o11,'h208c2);
        mem[658]='h00010601;execute('o11,'h240c2);
        mem[656]=0;mem[657]=0;mem[658]=0;
        execute('o10,'h208c2);
        if(mem[656]!=='h05001000 || mem[657]!=='h20000008 || mem[658]!=='h00100601)
            $fatal(1,"ring format lost");
        mem[640]='h00020241;execute('o11,'h240c2);
        execute('h0104,'h240c2);
        put('hf30c04,0,15);
        execute(2,'h8240c2);
        put('hf30c04,'h80000005,15);
        stalled=1; csr('h4842,3);repeat(10) tick();
        if(!owner || irq) $fatal(1,"premature completion");
        csr('h20,1); stalled=0;repeat(6) tick();
        if(dma || owner || irq || read_data!=='h20880) $fatal(1,"aborted DMA");
        $display("PASS DEUNA CSR interlock, mapped PCB DMA, MAC, mode, timeout and reset");
        $finish;
    end
endmodule
