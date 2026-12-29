module ka42_nvram_tb;
    bit clk,mount,readonly,startup=1,ack,buff_wr,changed;
    bit [63:0] size=512;
    bit [8:0] addr;
    bit [7:0] dout,slot,value;
    wire rd,wr,loading,restore,saving;
    wire [7:0] din,index,data;
    reg [7:0] sector[0:511],restored[0:255];
    integer n,loads=0;
    localparam [63:0] MAGIC="KA42NVR1";
    ka42_nvram #(.QUIET(5)) dut(.*);
    task tick;
        begin
            #1;
            if (restore) begin restored[index]=data; loads=loads+1; end
            clk=1; #1; clk=0;
        end
    endtask
    task insert(input integer length);
        begin
            loads=0; mount=1; tick(); mount=0;
            if (size!=512 || !startup) begin
                if (rd || wr || loading) $fatal(1,"wrong mount");
            end else begin
                repeat(4) tick();
                if (!rd || wr || !loading) $fatal(1,"missing read");
                ack=1; tick();
                for(n=0;n<length;n=n+1) begin
                    buff_wr=1; addr=n; dout=sector[n]; tick();
                    buff_wr=0; tick();
                end
                ack=0; tick(); repeat(250) tick();
                if (loading || rd || wr) $fatal(1,"read completion");
            end
        end
    endtask
    task update(input [7:0] i,v);
        begin slot=i; value=v; changed=1; tick(); changed=0; end
    endtask
    task transfer(input concurrent);
        begin
            repeat(280) tick();
            if (!wr || rd || !saving) $fatal(1,"missing save");
            ack=1;
            for(n=0;n<512;n=n+1) begin
                if (n==33 && concurrent) update(48,99);
                addr=n; tick(); sector[n]=din;
            end
            ack=0; tick();
            for(n=0;n<256;n=n+1) if (sector[n+256]!==~sector[n]) $fatal(1,"torn sector");
        end
    endtask
    initial begin
        for(n=0;n<256;n=n+1) begin
            sector[n]=n<8 ? MAGIC[63-8*n-:8] : n;
            sector[n+256]=~sector[n];
        end
        size=1024; insert(0); size=512;
        sector[0]=0; sector[256]=255; insert(512);
        if (loads) $fatal(1,"signature");
        sector[0]="K"; sector[256]=~sector[0];
        sector[199]=0; insert(512); update(99,9); repeat(300) tick();
        if (loads || wr || saving) $fatal(1,"damaged image");
        sector[199]=199; insert(511);
        if (loads) $fatal(1,"short read");
        readonly=1; insert(512); update(15,7); repeat(300) tick();
        if (loads!=242 || saving || wr) $fatal(1,"read only");
        readonly=0; insert(512);
        for (n=14;n<256;n=n+1) if (restored[n]!==n[7:0]) $fatal(1,"restore");
        update(14,17); repeat(50) tick(); update(255,2); transfer(1);
        if (sector[14]!=17 || sector[255]!=2 || sector[48]!=48) $fatal(1,"snapshot");
        transfer(0); insert(512);
        if (loads!=242 || restored[48]!=99 || restored[14]!=17 || restored[255]!=2)
            $fatal(1,"reload");
        startup=0; insert(0); update(22,42); repeat(300) tick();
        if (wr || saving) $fatal(1,"hot mount");
        $display("PASS KA42 NVRAM cold load, protection, snapshots, concurrent writes and reload");
        $finish;
    end
endmodule
