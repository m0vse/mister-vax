module rh750_tb;
    reg clk=0,reset=1,io_init=0,request=0,write_enable=0;
    reg [21:0] word_address;
    reg [31:0] write_data;
    reg [3:0] byte_enable;
    wire ready;
    wire [31:0] read_data;
    wire [1:0] response_status;
    always #5 clk=~clk;
    reg [19:0] disk_blocks=0,target_blocks=0;
    reg target_change=0,target_locked=0,disk_locked=1;
    wire unit,target_write,dma_write;
    wire [7:0] target_byte;
    wire [21:0] dma_address;
    wire [7:0] base_byte={dma_address[5:0],2'b00};
    wire [31:0] dma_read_data={base_byte+8'd3,base_byte+8'd2,base_byte+8'd1,base_byte};
    reg disk_change=0,disk_ack=0,disk_wr=0;
    reg [13:0] disk_offset=0;
    reg [7:0] disk_byte=0;
    wire [31:0] disk_lba,dma_data;
    wire disk_rd,dma_request;
    wire [3:0] dma_be;
    wire [1:0] dma_status=3;
    wire [23:0] ram_bytes=24'h200000;
    reg dma_ready=0;
    integer transfers=0;
    ka750_rh750 adapter(.*);
    always @(posedge clk) if(dma_ready && dma_request) begin
        if(dma_address!==(transfers<2 ? 'h87f : 'h900+((transfers-2)>>2)) ||
           dma_be!==(4'b1<<((transfers+2)%4)) || (dma_write && dma_data!=={4{transfers[7:0]}}))
            $fatal(1,"Bad DMA transfer %d addr=%h mask=%h data=%h",transfers,dma_address,dma_be,dma_data);
        transfers=transfers+1;
    end
    task supply_sector(input integer lba);
        begin
            wait(disk_rd);@(negedge clk);
            if(disk_lba!==lba)$fatal(1,"Wrong RP06 LBN %d",disk_lba);
            disk_ack=1;
            for(integer i=0;i<512;i=i+1)begin
                disk_wr=1;disk_byte=i;disk_offset=i;@(negedge clk);
            end
            disk_wr=0;disk_ack=0;
        end
    endtask
    initial begin #1000000;$fatal(1,"Timeout");end
    task cycle(input [11:0] offset,input wr,input [3:0] mask,input [31:0] value);
        integer n;
        begin
            @(negedge clk);request=1;write_enable=wr;
            word_address={12'hf28,offset[11:2]};write_data=value;byte_enable=mask;
            for(n=0;n<20 && !ready;n=n+1) @(negedge clk);
            if(!ready || response_status!==3 || (!wr && read_data!==value))
                $fatal(1,"offset %h ready=%b status=%b expected %h got %h",offset,ready,response_status,value,read_data);
            if(offset[11:10]==1 && !disk_blocks && n!=14)$fatal(1,"MRC timeout %d",n);
            @(negedge clk);if(ready)$fatal(1,"repeated completion");
            request=0;
        end
    endtask
    // Read the final legal sector on each geometry. Allow the
    // controller to roll over, then reject the next command before DMA.
    task last_sector(input integer blocks, cyl, trk, sec, dtype);
        begin
            target_change=1;target_blocks=blocks;@(negedge clk);target_change=0;
            cycle('h498,0,15,dtype);
            cycle('h480,1,15,'h13);
            cycle('h00c,1,15,510);
            cycle('h010,1,15,'hfe00);
            cycle('h4a8,1,15,cyl);
            cycle('h494,1,15,(trk<<8)|sec);
            transfers=0;
            cycle('h480,1,15,'h39);
            supply_sector(blocks-1);
            while(adapter.active) begin
                @(negedge clk);dma_ready=!dma_ready;
            end
            if(transfers!=512)$fatal(1,"Last sector length %d",transfers);
            cycle('h494,0,15,0);
            cycle('h4a8,0,15,cyl+1);
            cycle('h010,1,15,'hfe00);
            cycle('h480,1,15,'h39);
            @(negedge clk);
            if(disk_rd || dma_request || target_write)$fatal(1,"Past pack end");
            cycle('h488,0,15,'h400);
        end
    endtask
    initial begin
        repeat(3)@(negedge clk);reset=0;
        cycle('h000,0,15,'h20);
        cycle('h004,1,15,1);
        cycle('h004,0,15,0);
        cycle('h800,1,15,'h80000010);
        cycle('h804,1,15,'h80000011);
        cycle('h800,0,15,'h80000010);
        cycle('h804,0,15,'h80000011);
        cycle('h00c,1,15,'h12345);
        cycle('h00c,1,1,'hcc);
        cycle('h00c,0,15,'h123cc);
        cycle('h010,1,15,'hfe00);
        cycle('h010,0,15,'hfe00fe00);
        cycle('h410,0,15,0);
        cycle('h008,0,15,0);
        cycle('h404,0,15,'h40000);
        cycle('h008,1,1,'h40000);
        cycle('h008,0,15,'h40000);
        cycle('h008,1,4,'h40000);
        cycle('h008,0,15,0);
        cycle('h784,0,15,'h40000);
        io_init=1;@(negedge clk);io_init=0;
        cycle('h008,0,15,0);
        disk_blocks=1024;disk_change=1;@(negedge clk);disk_change=0;
        cycle('h404,0,15,'h1980);
        cycle('h418,0,15,'h2012);
        cycle('h400,1,15,'h13);
        cycle('h404,0,15,'h19c0);
        cycle('h800,1,15,'h80000010);
        cycle('h804,1,15,'h80000012);
        cycle('h00c,1,15,510);
        cycle('h010,1,15,'hfe00);
        cycle('h428,1,15,1);
        cycle('h414,1,15,'h115);
        cycle('h400,1,15,'h39);
        supply_sector(461);
        while(adapter.active) begin
            @(negedge clk);dma_ready=!dma_ready;
        end
        if(transfers!=512)$fatal(1,"Bad transfer length %d",transfers);
        cycle('h008,0,15,'h2000);
        cycle('h00c,0,15,1022);
        cycle('h010,0,15,0);
        cycle('h414,0,15,'h200);
        cycle('h804,1,15,0);
        cycle('h010,1,15,'hfe00);
        cycle('h400,1,15,'h39);
        supply_sector(462);wait(!adapter.active);
        cycle('h008,0,15,'h1010);
        if(transfers!=512)$fatal(1,"Invalid page wrote RAM");
        // Drive 0 starts in Protect. Drive Clear resets WLE.
        cycle('h400,1,15,'h31);
        cycle('h408,0,15,'h800);
        if(target_write || adapter.active)$fatal(1,"DB0 write escaped");
        cycle('h400,1,15,9);
        cycle('h408,0,15,0);
        disk_locked=0;
        cycle('h404,0,15,'h11c0);
        cycle('h00c,1,15,0);
        cycle('h010,1,15,'hfe00);
        dma_ready=0;
        cycle('h400,1,15,'h31);
        if(!adapter.active || unit || dma_write)$fatal(1,"Permit rejected on unit 0");
        disk_locked=1;@(negedge clk);
        if(adapter.active || target_write)$fatal(1,"Lock during DMA");
        cycle('h408,0,15,'h800);
        cycle('h400,1,15,9);
        target_blocks=242606;target_change=1;@(negedge clk);target_change=0;
        cycle('h498,0,15,16'o020026);
        cycle('h480,1,15,'h13);
        cycle('h484,0,15,'h11c0);
        cycle('h804,1,15,'h80000012);
        cycle('h00c,1,15,510);
        cycle('h010,1,15,'hfe00);
        cycle('h4a8,1,15,1);
        cycle('h494,1,15,'hd1e);
        transfers=0;
        cycle('h480,1,15,'h31);
        while(!target_write) begin
            @(negedge clk);dma_ready=!dma_ready;
            if(dma_write || disk_rd)$fatal(1,"Wrong DMA direction");
        end
        dma_ready=0;
        if(transfers!=512 || !unit || disk_lba!=867)$fatal(1,"RM80 terminal sector %d",disk_lba);
        disk_ack=1;
        for(integer n=0;n<512;n=n+1)begin
            disk_offset=n;@(negedge clk);
            if(target_byte!==((n+254)&255))$fatal(1,"Write byte %d got %h",n,target_byte);
        end
        disk_ack=0;@(negedge clk);
        cycle('h008,0,15,'h2000);
        cycle('h494,0,15,0);
        cycle('h4a8,0,15,2);
        cycle('h428,0,15,1);
        cycle('h414,0,15,'h200);
        cycle('h00c,1,15,510);
        cycle('h010,1,15,'hfe00);
        cycle('h480,1,15,'h39);
        if(!unit || !dma_write)$fatal(1,"DB1 read direction");
        transfers=0;
        supply_sector(868);
        while(adapter.active) begin
            @(negedge clk);dma_ready=!dma_ready;
        end
        if(transfers!=512)$fatal(1,"DB1 read length");
        target_locked=1;
        cycle('h480,1,15,'h31);
        cycle('h488,0,15,'h800);
        if(target_write || adapter.active)$fatal(1,"Locked target write escaped");
        last_sector(131680,822,4,31,16'o020024);
        last_sector(500384,822,18,31,16'o020027);
        last_sector(171798,410,18,21,16'o020020);
        last_sector(1008000,629,31,49,16'o020042);
        last_sector(242606,558,13,30,16'o020026);
        last_sector(340670,814,18,21,16'o020022);
        $display("PASS RH750 register, page map and absent drive protocol");
        $display("PASS dual drives, Permit/Protect, both DMA directions and six MASSBUS geometries");
        $finish;
    end
endmodule
