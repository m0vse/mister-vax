// Drive the processor's CMI port and a concurrent UDA requester.
// The real DEUNA, UI750 MAP, DMA controller and interrupt mux run together.
module deuna_system_tb;
    reg clk=0,reset=1,request=0,grant=0,uda=0,stall=0;
    reg [31:0] addr,data;
    reg [3:0] be;
    ka750_system #(.IMAGE("build/init.hex"),.WITH_DEUNA(1)) dut(.toy_seed(1'b0), .toy_base(32'b0),
        .peer_lock_request(1'b0), .peer_unlock(1'b0), .peer_lock_granted(),
        .fp_absent(1'b0),
        .clk(clk),.reset(reset),.cpu_advance(1'b1), .cpu_reset(1'b0),.rx(1'b1),.installed_bytes(25'h200000),
        .mba_mount(1'b0),.disk_mount(2'b0),.img_mounted(1'b0));
    task tick; begin #1 clk=1;#1 clk=0;#1;end endtask
    task put(input [31:0] a,d,input [3:0] mask);
        begin
            request=1;addr=a;data=d;be=mask;#1;
            if(dut.memory_ready!==1 || dut.ram_request!==0) $fatal(1,"CMI %h",a);
            tick();request=0;#1;
        end
    endtask
    integer count=0,words=0;
    always @(posedge clk) if(!reset && dut.bus_done) begin
        if(dut.network) begin
            if(dut.dma_done || dut.dma_fault) $fatal(1,"false UDA completion");
            if(dut.dma_address!==('h400+((words*2)&'hfc))) $fatal(1,"Ethernet address %h",dut.dma_address);
            if(dut.dma_writing!==(words!=0)) $fatal(1,"DMA direction");
            words<=words+1;
        end else begin
            if(!dut.dma_done || dut.dma_address!=='h600 || !dut.dma_writing)
                $fatal(1,"disk DMA");
            count<=count+1;
        end
    end
    initial begin
        force dut.io_init=0;force dut.clear_cache=0;force dut.prefetch=0;
        force dut.memory_request=request;force dut.memory_write=1;
        force dut.memory_address=addr;force dut.memory_lanes=be;force dut.memory_write_data=data;
        force dut.uda_dma=uda;force dut.uda_address='h200;force dut.uda_write=1;
        force dut.br5_grant=grant;force dut.mba_irq=0;force dut.init_irq=0;
        force dut.ring_irq=0;force dut.ram_fault=0;force dut.ram_nxm=0;
        force dut.ram_ready=0;force dut.ram_data=32'd2;
        tick();reset=0;tick();
        put('hf30800,'h80000002,15);put('hf30804,'h80000003,15);
        put('hfff94c,0,3);put('hfff948,'h841,3);put('hfff948,'h41,1);
        tick();
        if(dut.br5_request!=='h250) $fatal(1,"DEUNA BR5 vector");
        grant=1;#1;
        if(dut.uda_grant || dut.mba_grant) $fatal(1,"wrong grant");
        tick();grant=0;
        // The VMS XE interrupt routine can return before it clears
        // PCSR0. A second grant for the same cause would loop on REI.
        repeat(20) tick();
        if(dut.br5_request!==0 || dut.deuna_irq!==0 || dut.deuna_data[15:0]!=='h08c1)
            $fatal(1,"repeat vector or lost PCSR0 %h %h",dut.br5_request,dut.deuna_data);
        put('hfff948,'h842,3);
        repeat(8) tick();
        if(!dut.network || !dut.dma_owner) $fatal(1,"missing Ethernet DMA");
        uda=1;repeat(5) tick();
        if(!dut.network || dut.br5_request!==0) $fatal(1,"stalled transfer preempted");
        force dut.ram_ready=1;
        for(integer i=0;i<80 && words<4;i++) tick();
        uda=0;repeat(3) tick();
        if(count!=3 || words!=4 || dut.br5_request!=='h250) $fatal(1,"arbitration %d %d",count,words);
        put('hfff948,'h800,2);tick();
        if(dut.br5_request!==0) $fatal(1,"interrupt not released");
        $display("PASS DEUNA and UDA arbitration, stalled MAP transfer and BR5 vector 250");
        $finish;
    end
endmodule
