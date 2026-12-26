module cartridge_tb;
    reg clk=0, reset=1, img_mounted=0, sd_ack=0, sd_buff_wr=0, request=0;
    reg [63:0] img_size=0;
    reg [13:0] sd_buff_addr;
    reg [7:0] sd_buff_dout;
    reg [17:0] address='h3ffff;
    wire mounted, media_error, sd_rd, ready;
    wire [7:0] data;
    wire [31:0] sd_lba;
    wire [5:0] sd_blk_cnt;
    ka750_cartridge dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task mount(input [63:0] size);
        begin
            img_size=size; img_mounted=1; tick();
            if (mounted || sd_rd || ready) $fatal(1,"old data survived mount");
            img_mounted=0; tick();
        end
    endtask
    task start_read;
        begin
            request=1; tick(); tick();
            if (sd_lba!==511 || sd_rd!==1 || ready!==0) $fatal(1,"last sector");
            sd_ack=1; tick();
        end
    endtask
    task fill(input integer count, input [7:0] value, input bit duplicate);
        integer i;
        begin
            sd_buff_wr=1;
            for (i=0;i<count;i=i+1) begin
                sd_buff_addr=duplicate && i==2 ? 1 : i;
                sd_buff_dout=value; tick();
                if (ready || sd_rd) $fatal(1,"incomplete sector visible");
            end
            sd_ack=0; sd_buff_wr=0; tick(); tick();
        end
    endtask
    initial begin
        tick(); reset=0;
        mount(262143);
        if (mounted || !media_error) $fatal(1,"undersized image");
        mount(64'h100040000);
        if (mounted || !media_error) $fatal(1,"truncated image size");
        mount(262144); start_read(); fill(512,'haa,0);
        if (ready!==1 || data!=='haa) $fatal(1,"first data");
        mount(262144); start_read();
        // A replacement arrives while the previous HPS transfer is live.
        mount(262144); fill(512,'h55,0);
        if (ready || media_error) $fatal(1,"stale reply");
        start_read(); fill(512,'h77,0);
        if (ready!==1 || data!=='h77) $fatal(1,"replacement");
        mount(262144); start_read(); fill(511,0,0);
        if (mounted || !media_error || ready) $fatal(1,"short sector");
        mount(262144); start_read(); fill(512,0,1);
        if (mounted || !media_error || ready) $fatal(1,"duplicate address");
        mount(0);
        if (mounted || media_error || ready) $fatal(1,"eject");
        $display("PASS TU58 media replacement, stale response, malformed sectors and eject");
        $finish;
    end
endmodule
