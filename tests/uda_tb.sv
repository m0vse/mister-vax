// Word bus fixture for UDA50 initialization, through UI750 to CMI.
module uda_tb;
    reg irq_ack=0;
    reg clk=0, reset=1, request=0, writing=0, cpu_busy=0;
    reg [31:0] address=0, write_data=0;
    reg [3:0] lanes=0;
    wire selected, ready, dma, dma_write, dma_done, dma_fault, running, poll, init_irq;
    wire [8:0] vector;
    wire [2:0] command_log, response_log;
    wire [17:0] dma_address, ring_base;
    wire [31:0] read_data;
    ka750_uda_port port(.port_error(11'b0), .*);
    wire lookup, lookup_ready, response, valid;
    wire [1:0] path;
    wire [23:0] physical;
    ka750_ubi_map map(.ub_address(dma_address), .selected(), .ready(), .fault(), .read_data(), .*);
    reg ram_ready=0, ram_fault=0;
    wire owner, write;
    wire [31:0] location, payload;
    wire [3:0] mask;
    wire [31:0] csr_status;
    reg csr_write=0, io_init=0;
    ka750_ubi_dma bridge(.byte_write(1'b0), .io_init(io_init), .ram_nxm(1'b0), .csr_write(csr_write),
        .csr_index(3'd2), .csr_lanes(4'h8), .csr_data(32'h20000000), .csr_status(csr_status),
        .request(dma), .writing(dma_write), .write_data(16'b0),
        .done(dma_done), .fault(dma_fault), .read_data(), .ram_data(32'h55aa1234),
        .address(location), .payload(payload), .lanes(mask), .*);
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task put(input [31:0] addr, value, input [3:0] be);
        begin
            address=addr; write_data=value; lanes=be; writing=1; request=1; #1;
            if(addr=='hfff468 && !ready) $fatal(1,"port ignored");
            tick(); request=0; writing=0;
        end
    endtask
    task sa(input [15:0] value);
        put('hfff468,{value,16'hffff},12);
    endtask
    task status(input [15:0] expected);
        begin
            request=1; lanes=12; address='hfff468; #1;
            if(!ready || read_data[31:16]!==expected || poll)
                $fatal(1,"SA expected %h got %h",expected,read_data);
            tick(); request=0;
        end
    endtask
    task ip_read(input bit expect_poll);
        begin
            request=1; lanes=3; address='hfff468; #1;
            if(!ready || poll!==expect_poll) $fatal(1,"poll");
            tick(); request=0;
        end
    endtask
    task beat(input [17:0] ub, input [23:0] pa, input bit is_write);
        integer n;
        begin
            for(n=0;n<8 && !owner;n=n+1) tick();
            repeat(3) begin
                if(!owner || dma_done || dma_fault || dma_address!==ub ||
                   location!=={8'b0,pa[23:2],2'b0} || mask!==(pa[1] ? 12 : 3) ||
                   write!==is_write || payload!==0 || running)
                    $fatal(1,"UB %h PA %h mask %h write %b",dma_address,location,mask,write);
                tick();
            end
            ram_ready=1; tick(); ram_ready=0;
        end
    endtask
    integer i;
    initial begin
        tick(); reset=0;
        put('hf30fb8,'h80000004,15); put('hf30fbc,'h8000000c,15);
        put('hfff468,0,3); status('h900);
        sa('hc123); status('hc123); sa('ha55a); status('ha55a);
        put('hfff468,1,3); status('h900);
        // VMS selects 16 slots per ring and BR5 vector 1FC.
        sa('ha4ff); status('h10a4);
        if(!init_irq || vector!=='h1fc || command_log!=4 || response_log!=4)
            $fatal(1,"VMS initialization vector");
        irq_ack=1; tick(); irq_ack=0;
        if(init_irq) $fatal(1,"repeat VMS step 2 interrupt");
        put('hfff468,0,3); status('h900);
        // One command and two response descriptors, vector 0154 octal.
        sa('h819b); status('h1081);
        if(!init_irq || vector!=='o154 || command_log!=0 || response_log!=1)
            $fatal(1,"step one");
        irq_ack=1; tick(); irq_ack=0;
        status('h1081);
        if(init_irq) $fatal(1,"repeat grant");
        sa('hddfd); status('h209b);
        if(!init_irq) $fatal(1,"step 3 grant");
        sa('h8003); status(0);
        sa(0); ip_read(0);
        if(ring_base!=='h3ddfc) $fatal(1,"ring base");
        cpu_busy=1; repeat(6) begin tick(); if(owner) $fatal(1,"preempted CPU"); end
        cpu_busy=0;
        beat('h3ddfc,'h9fc,0);
        for(i=0;i<10;i=i+1)
            beat('h3ddf4+i*2,i<6 ? 'h9f4+2*i : 'h1800+2*(i-6),1);
        status('h4000); sa(0); status('h4000); sa(1); status(0);
        if(!running || init_irq) $fatal(1,"GO");
        ip_read(1);
        put('hfff468,0,3); put('hf30fb8,0,15);
        sa('h8000); sa('hdc08); sa(3); repeat(6) tick();
        status('h8006);
        // Request path 2 and inject an uncorrectable RAM response.
        put('hf30fbc,'h8040000c,15);
        put('hfff468,0,3); sa('h8000); sa('hde08); sa(3);
        beat('h3de08,'h1808,0);
        repeat(4) tick(); ram_fault=1; tick(); ram_fault=0;
        status('h8007);
        if(csr_status!==32'ha0000000) $fatal(1,"missing UCE %h",csr_status);
        csr_write=1; tick(); csr_write=0;
        if(csr_status!==0) $fatal(1,"UCE acknowledge");
        put('hfff468,0,3); sa('h8000); sa('hde08); sa(3);
        repeat(4) tick();
        put('hfff468,0,3);
        if(!owner || dma || dma_done) $fatal(1,"reset during outstanding read");
        ram_ready=1; tick(); ram_ready=0;
        if(owner) $fatal(1,"stale DMA");
        status('h900);
        $display("PASS UDA50 IP/SA, wrap, purge/poll, mapped DMA, page crossing, errors and restart");
        $finish;
    end
endmodule
