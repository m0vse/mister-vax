module media_tb;
    reg clk=0,reset=1,readonly=0,drive=1,fetch=0,flush=0,wr=0;
    reg [4:0] mount=0,ack=0;
    reg [63:0] size;
    reg [13:0] addr=0;
    reg [7:0] index=0;
    reg [31:0] lba=0;
    wire [1:0] disk_rd,disk_send,disk_mount,disk_ack,rd,send,media;
    wire [63:0] disk_size;
    wire disk_readonly,iso_rd,ready,failed,protected_media,stage_ready;
    wire [31:0] sector,blocks;
    wire [15:0] word_data;
    ka750_media slots(.*);
    ka750_disk disk(.mount(disk_mount),.size(disk_size),.readonly(disk_readonly),
        .rd(disk_rd),.send(disk_send),.ack(disk_ack),.stage(1'b0),.stage_data(16'b0),
        .data(addr[7:0]^sector[7:0]),.out_byte(),.*);
    task tick; begin #1 clk=1;#1 clk=0;#1;end endtask
    task load(input [4:0] slot,input [63:0] bytes);
        begin mount=slot;size=bytes;tick();mount=0;tick();end
    endtask
    task read_iso(input [31:0] block_num);
        begin
            fetch=1;lba=block_num;tick();
            if(!iso_rd || rd!==0 || sector!==block_num) $fatal(1,"route");
            ack=16;wr=1;
            for(integer j=0;j<512;j++) begin addr=j;tick();end
            ack=0;wr=0;tick();
            index=255;tick();
            if(!ready || word_data!==(16'hfffe^{2{block_num[7:0]}})) $fatal(1,"read %d",block_num);
            fetch=0;tick();
        end
    endtask
    initial begin
        tick();reset=0;load(2,159334400);load(4,159334400);
        load(16,205361152);
        if(blocks!==401096 || protected_media!==1 || stage_ready) $fatal(1,"CD capacity or protection");
        read_iso(0);read_iso(3);read_iso(4);read_iso(401095);
        flush=1;tick();
        if(!failed || |send || |disk_send) $fatal(1,"CD write");
        flush=0;tick();
        drive=0;tick();
        if(blocks!==311200 || protected_media || !stage_ready) $fatal(1,"system disk affected");
        drive=1;load(4,512000);
        if(blocks!==401096 || !protected_media) $fatal(1,"override lost");
        load(16,0);
        if(blocks!==1000 || protected_media || !stage_ready) $fatal(1,"restore");
        fetch=1;lba=1;tick();
        if(iso_rd || rd!==2) $fatal(1,"disk route");
        fetch=0;load(4,0);load(16,205361152);load(16,0);
        if(media!==1) $fatal(1,"empty DUA1");
        $display("PASS read-only DUA1 ISO, 512-byte blocks, independent system disk and CD eject");
        $finish;
    end
endmodule
