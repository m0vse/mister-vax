// Exercise the same HPS byte stream as the optional VMS installation run.
module dual_disk_tb;
    bit clk, drive, fetch, flush, stage;
    bit reset=1;
    always #1 clk=~clk;
    bit [1:0] mount;
    bit [7:0] index;
    wire [1:0] rd, send, media;
    wire [4:0] ack;
    wire cd=$test$plusargs("cdkit");
    wire [31:0] sector, blocks;
    wire [13:0] addr;
    wire [15:0] word_data;
    wire [7:0] data, out_byte;
    wire wr, ready, failed, stage_ready, protected_media;
    wire [31:0] lba[5];
    wire [7:0] din[5];
    wire [5:0] cnt[5];
    for(genvar i=0;i<5;i++) begin : slots
        assign lba[i]=(i==1 || i==2 || i==4) ? sector : 0;
        assign din[i]=(i==1 || i==2 || i==4) ? out_byte : 0;
        assign cnt[i]=0;
    end
    hps_io #(.VDNUM(5)) host(.clk_sys(clk),.sd_lba(lba),.sd_blk_cnt(cnt),
        .sd_rd({cd && rd[1],1'b0,!cd && rd[1],rd[0],1'b0}),
        .sd_wr({cd && send[1],1'b0,!cd && send[1],send[0],1'b0}),.sd_ack(ack),
        .sd_buff_wr(wr),.sd_buff_dout(data),.sd_buff_din(din),.sd_buff_addr(addr));
    ka750_disk disk(.clk,.reset,.drive,.readonly(mount[1]),.mount,.size(64'd159334400),
        .blocks,.media,.protected_media,.fetch,.flush,.stage,.stage_data({~index,index}),
        .lba(32'd311199),.index,.word_data,.ready,.failed,.stage_ready,.rd,.send,
        .out_byte,.sector,.ack({cd ? ack[4] : ack[2],ack[1]}),.wr,.addr,.data);

    task automatic verify(input bit unit_id,input bit modified);
        reg [15:0] expected;
        drive=unit_id;
        fetch=1;
        do @(negedge clk); while(!ready && !failed);
        if(failed || protected_media!=unit_id || blocks!=311200) $fatal(1,"drive %b",unit_id);
        for(int i=0;i<256;i++) begin
            index=i[7:0];
            expected=modified ? {~index,index} : {unit_id ? 8'hd1 : 8'hd0,index};
            @(negedge clk);
            if(word_data!==expected) $fatal(1,"DUA%b word %d got %h expected %h",unit_id,i,word_data,expected);
        end
        fetch=0;
        @(negedge clk);
    endtask

    initial begin
        repeat(10000) @(negedge clk);
        $fatal(1,"disk timeout");
    end
    initial begin
        @(negedge clk);
        reset=0;
        mount=1;
        @(negedge clk);
        mount=2;
        @(negedge clk);
        mount=0;
        verify(0,0);
        verify(1,0);
        if(stage_ready) $fatal(1,"writable kit");
        flush=1;
        @(negedge clk);
        if(!failed) $fatal(1,"kit write accepted");
        flush=0;
        drive=0;
        @(negedge clk);
        stage=1;
        for(int i=0;i<256;i++) begin
            if(!stage_ready) $fatal(1,"cannot stage DUA0");
            index=i[7:0];
            @(negedge clk);
        end
        stage=0;
        flush=1;
        do @(negedge clk); while(!ready && !failed);
        if(failed) $fatal(1,"DUA0 write failed");
        flush=0;
        @(negedge clk);
        verify(1,0);
        verify(0,1);
        if(host.writes!=1 || host.readbacks!=1 || host.kit_reads!=2 || host.reads!=2)
            $fatal(1,"wrong transfer counts");
        $display("PASS independent RD54 images, DUA0 overlay and DUA1 protection at final LBN");
        $finish;
    end
endmodule
