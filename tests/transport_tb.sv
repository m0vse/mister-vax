// Exercise the tape only via the KA750 register interface. Each action
// is an expected byte, an outgoing byte or a physical link operation.
module transport_tb;
    reg clk=0, reset=1, io_init=0, read_reg=0, write_reg=0;
    reg [1:0] trar=0;
    reg [31:0] wbus=0;
    wire [31:0] read_data;
    wire [7:0] rx_data, tx_data;
    wire rx_valid, rx_ready, tx_valid, tx_ready, start_break, irq;
    wire active, request;
    wire [17:0] address;
    wire mounted, ready, sd_rd, media_error;
    wire [7:0] data;
    wire [31:0] sd_lba;
    wire [5:0] sd_blk_cnt;
    reg img_mounted=0, sd_ack=0, sd_buff_wr=0;
    reg [63:0] img_size=0;
    reg [13:0] sd_buff_addr=0;
    reg [7:0] sd_buff_dout=0;
    reg [7:0] media[0:262143];
    reg [11:0] action;
    integer cycles=0, pos=0, transfers=0;
    ka750_cartridge cartridge(.*);
    integer sector_count=0;
    reg [511:0] seen=0;
    // Model hps_io with a variable request delay and one idle cycle
    // between buffer writes. The drive must hold the LBA through ACK.
    integer sector, idx;
    initial forever begin
        @(negedge clk);
        if(sd_rd) begin
            sector=sd_lba;
            repeat(2+cycles%9) @(negedge clk);
            if (!sd_rd || sd_lba!==sector || sector>=512 || sd_blk_cnt!==0)
                $fatal(1,"sector request %h",sd_lba);
            sd_ack=1;
            for(idx=0;idx<512;idx=idx+1) begin
                sd_buff_addr=idx;
                sd_buff_dout=media[sector*512+idx];
                sd_buff_wr=1;
                @(negedge clk);
                if (sd_rd || sd_lba!==sector) $fatal(1,"sector handshake");
                sd_buff_wr=0;
                @(negedge clk);
            end
            sd_ack=0;
            sector_count=sector_count+1;
            seen[sector]=1;
        end
    end
    ka750_tu58 port(.*);
    ka750_transport drive(.*);
    reg held=0;
    reg [17:0] prior;
    always @(posedge clk) begin
        cycles <= cycles+1;
        if (held && !start_break && mounted && (request!==1 || address!==prior))
            $fatal(1,"lost media request at vector %d",pos);
        held <= request && !ready;
        prior <= address;
        if (request && ready) begin
            if (!active || !mounted) $fatal(1,"inactive media access");
            transfers <= transfers+1;
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task mount(input bit inserted);
        begin
            img_size=inserted ? 262144 : 0;
            img_mounted=1; tick(); img_mounted=0; tick();
            if (mounted!==inserted || media_error) $fatal(1,"image event");
        end
    endtask
    task put(input [1:0] regnum, input [7:0] value);
        begin
            trar=regnum; write_reg=1; wbus={8'b0,value,16'b0};
            tick(); write_reg=0;
        end
    endtask
    task send(input [7:0] value);
        integer n;
        begin
            trar=1; #1; n=0;
            while (read_data[23]!==1 && n<1200) begin tick(); n=n+1; end
            if (n==1200) $fatal(1,"TX timeout %d",pos);
            put(0,value);
        end
    endtask
    task get(input [7:0] expected);
        integer n;
        begin
            trar=2; #1; n=0;
            while (read_data[23]!==1 && n<1200) begin tick(); n=n+1; end
            if (n==1200) $fatal(1,"RX timeout %d",pos);
            if (pos%31==0) repeat(9) tick();
            trar=0; read_reg=1; #1;
            if (read_data[23:16]!==expected)
                $fatal(1,"vector %d expected %h got %h",pos,expected,read_data[23:16]);
            tick(); read_reg=0;
        end
    endtask
    task silence;
        begin
            trar=2; repeat(12) tick();
            if (read_data[23]!==0) $fatal(1,"unexpected byte %d",pos);
        end
    endtask
    integer fd, n;
    initial begin
        fd=$fopen("build/tape.bin","rb");
        if (!fd || $fread(media,fd)!=262144) $fatal(1,"media load");
        $fclose(fd);
        fd=$fopen("build/transport.hex","r");
        tick(); reset=0; mount(1);
        while ($fscanf(fd,"%h",action)==1 && action!=12'hfff) begin
            case(action[11:8])
                0: get(action[7:0]);
                1: send(action[7:0]);
                2: begin
                    put(3,'h10); send(0); send(0); tick();
                    // Drain any byte already in RBUF. No IOINIT or CPU reset.
                    trar=0; read_reg=1; tick(); read_reg=0; put(3,'h40);
                end
                3: mount(action[0]);
                4: silence();
                5: begin
                    repeat(5) tick();
                    trar=2; #1; n=0;
                    while(read_data[23] && n<2) begin get(media[n]); n=n+1; trar=2; #1; end
                    silence(); send('h11); get(media[n]);
                end
                6: begin
                    // Withdraw a cartridge with an outstanding read.
                    n=0;
                    while (!(request && !ready) && n<10) begin tick(); n=n+1; end
                    if (n==10 || !active) $fatal(1,"no pending tape read");
                    mount(0);
                    if (request || active) $fatal(1,"eject");
                    trar=0; read_reg=1; tick(); read_reg=0;
                    get(4);
                end
                default: $fatal(1,"bad action");
            endcase
            pos=pos+1;
        end
        if (action!==12'hfff || transfers<262144 || active || !(&seen) || sector_count>530)
            $fatal(1,"incomplete transport test");
        $display("PASS TU58 bootstrap, RSP/MRSP, errors, BREAK, flow control and all 512 MiSTer sectors");
        $finish;
    end
endmodule
