`timescale 1ns/1ps
// Exercise the same machine wrapper as MiSTer with a stalled DDR port.
module ka42_machine_tb;
    bit clk,download,loader_wr,valid;
    bit reset=1;
    reg [26:0] loader_addr;
    reg [7:0] firmware[0:393215];
    reg [63:0] mem[0:2359295],ddr_data;
    wire loaded,loader_wait,ddr_rd,ddr_we,fault;
    wire [28:0] ddr_addr;
    wire [63:0] ddr_out;
    wire [7:0] be;
    wire [31:0] pc;
    integer fd,n,steps=0;
    longint unsigned cycles=0, first_step=0, fetch_wait=0, data_wait=0;
    string path;
    import "DPI-C" function int unsigned ka42_open(input string path);
    import "DPI-C" function byte unsigned ka42_read(input int unsigned lba, offset);
    import "DPI-C" function void ka42_write(input int unsigned lba, offset, input byte unsigned data);
    integer sent=0, prompt=-1, shell=-1;
    bit [31:0] sectors;
    wire [31:0] lba;
    wire rd,wr,take;
    bit ack,writing;
    bit [9:0] count;
    wire [7:0] din;
    wire [8:0] addr=count[8:0];
    wire [7:0] dout=ack && !writing ? ka42_read(lba,{23'b0,addr}) : 0;
    wire [71:0] command={8'h0d,"0AKD 2/B"};
    wire rx_valid=(sent<9 && prompt>=0 && steps>prompt+20000*(1+sent)) ||
                  (sent==9 && shell>=0 && steps>shell+3000000);
    bit saw_root,saw_shell;
    always @(posedge clk) begin
        if (rx_valid && take) sent<=sent+1;
        if (banner[23:0]==">>>" && prompt<0) prompt<=steps;
        if (banner=="root on sd0a") saw_root<=1;
        if (banner=="for /bin/sh:" && shell<0) shell<=steps;
        if (sent==10 && banner[15:0]=="# ") saw_shell<=1;
        if (!ack && (rd || wr)) begin
            if (lba>=sectors || (rd && wr)) $fatal(1,"bad sector %d",lba);
            ack<=1; writing<=wr; count<=0;
        end else if (ack) begin
            // Host reads are pipelined one cycle by the sector RAM.
            if (writing && count!=0) ka42_write(lba,{22'b0,count}-1,din);
            if (count==(writing ? 512 : 511)) ack<=0;
            count<=count+1'b1;
        end
    end
    reg [95:0] banner;
    always @(posedge clk) if (dut.tx_valid) begin
        $write("%c",dut.tx_data); $fflush();
        banner<={banner[87:0],dut.tx_data};
    end
    wire busy=cycles[3:0]==4'h7;
    ka42_machine dut(.net_enabled(1'b0),.clk(clk),.reset(reset),.download(download),
        .loader_wr(loader_wr),.loader_addr(loader_addr),
        .loader_data(firmware[loader_addr[18:0]]),.loader_wait(loader_wait),
        .loaded(loaded),.sectors(sectors),.protected_disk(1'b0),
        .ack(ack),.buff_wr(ack && !writing),.addr(addr),.dout(dout),.din(din),
        .rd(rd),.wr(wr),.lba(lba),.take(take),
        .rx_valid(rx_valid),.rx_data(sent==9 ? 8'h0d : command[sent*8+:8]),.tx_busy(1'b0),.fault(fault),.pc(pc),
        .busy(busy),.valid(valid),.ddr_data(ddr_data),.ddr_rd(ddr_rd),
        .ddr_we(ddr_we),.ddr_addr(ddr_addr),.ddr_out(ddr_out),.be(be));
    always @(posedge clk) begin
        cycles<=cycles+1;
        if (dut.advance) begin
            if (steps==0) first_step<=cycles;
            steps<=steps+1;
        end else if (steps!=0 && !dut.complete) begin
            if (dut.bridge.state==2 ? !dut.bridge.resident : dut.bridge.fetching)
                fetch_wait<=fetch_wait+1;
            else data_wait<=data_wait+1;
        end
        if (fault) $fatal(1,"board PC %h uPC %h VA %h step %d",pc,dut.cpu.upc,dut.va,steps);
        valid<=ddr_rd && !busy;
        if (ddr_rd || ddr_we) begin
            if ({ddr_addr,3'b0} < 32'h30000000 || {ddr_addr,3'b0} >= 32'h31200000 || (ddr_addr[21:0]>=2277376 && ddr_addr[28:10]!=19'h188ff))
                $fatal(1,"DDR range %h",ddr_addr);
            if (!busy && ddr_rd) ddr_data<=mem[ddr_addr[21:0]];
            if (!busy && ddr_we)
                for (integer j=0;j<8;j++)
                    if (be[j]) mem[ddr_addr[21:0]][j*8+:8]<=ddr_out[j*8+:8];
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    initial begin : board_run
        if ($value$plusargs("hdd=%s",path)) begin
            sectors=ka42_open(path);
            if (sectors==0) $fatal(1,"expected writable raw disk image");
        end
        fd=$fopen("../ka42a/VAXstation.rom","rb");
        if (fd==0 || $fread(firmware,fd)!=393216) $fatal(1,"firmware size");
        $fclose(fd);
        repeat(4) tick();
        reset=0;download=1;
        tick();
        for (n=0;n<393216;n++) begin
            while(loader_wait) tick();
            loader_addr=n[26:0];
            loader_wr=1;tick();loader_wr=0;
        end
        while(loader_wait) tick();
        download=0;tick();
        if (!loaded) $fatal(1,"loader");
        while (steps<65000000 && cycles<320000000 && banner!="KA42-A  V1.3") tick();
        if (banner!=="KA42-A  V1.3")
            $fatal(1,"timeout PC %h uPC %h cycles %d",pc,dut.cpu.upc,cycles);
        if (mem[2358275]!==64'h4b413432304e0101 || mem[2358276][31:0]==0)
            $fatal(1,"missing KA42 Ethernet mailbox or heartbeat");
        if (!dut.board.lines[60]) $fatal(1,"DZ setup");
        $display("PASS MiSTer ROM loader, stalled DDR, KA42-A firmware at %h after %d steps, %d system clocks",pc,steps,cycles);
        $display("Startup %0d clocks, CPU %0d clocks, instruction waits %0d, data waits %0d",
                 first_step,cycles-first_step,fetch_wait,data_wait);
        if (sectors!=0) begin
            while (!saw_shell && steps<1200000000 && cycles<64'd7000000000) tick();
            if (!saw_shell || !saw_root) $fatal(1,"disk boot stopped at %h after %d steps, %d system clocks",pc,steps,cycles);
            $display("PASS MiSTer DDR, DKA0, sd0a and single-user shell");
        end
        $finish;
    end
endmodule
