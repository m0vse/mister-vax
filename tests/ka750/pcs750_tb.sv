// Exercise the original kit, without flattening the patch into the PROM.
module pcs750_tb;
    reg clk=0,reset=1,write=0;
    reg [23:0] address=0;
    reg [31:0] data=0;
    reg [13:0] fetch_address=0;
    wire enabled,bitmap_write,patch;
    wire [79:0] word;
    wire [31:0] read_data;
    ka750_pcs750 dut(.*);
    reg [7:0] kit[0:11263];
    reg [79:0] expected[0:1023],base[0:6143];
    reg [39:0] pair;
    integer i,j,hits;
    task tick;
        begin #1;clk=1;#1;clk=0;end
    endtask
    task put(input [23:0] a,input [31:0] d);
        begin address=a;data=d;write=1;tick;write=0;end
    endtask
    task sweep(input [19:0] pattern);
        integer k;
        begin
            for(k=0;k<4096;k=k+1) put('hf08000+4*k,{12'b0,pattern});
            for(k=0;k<4096;k=k+1) begin
                address='hf08000+4*k;tick;
                if(read_data!=={12'b0,pattern} || enabled!==0)
                    $fatal(1,"PCS pattern %h failed at %h, read %h",pattern,address,read_data);
            end
        end
    endtask
    initial begin
        $readmemh("reports/firmware/BE-T538D-DE/pcs-load.hex",kit);
        $readmemh("reports/firmware/BE-T538D-DE/pcs-store.hex",expected);
        $readmemh("build/mister/rom/ucode.hex",base);
        tick;reset=0;
        if({enabled,patch,bitmap_write}!==0) $fatal(1,"PCS enabled at reset");
        // Independent slice checks using all six patterns from ECKAB3.
        sweep('haaaaa);sweep('h55555);sweep('h33333);
        sweep('hf0f0f);sweep('h0f0f0);sweep('hfffff);
        put('hf0c000,1);
        for(i=0;i<8192;i=i+1) put('hf00000+4*i,kit[i/8][i%8]);
        put('hf0c000,0);
        put('hf00000,0); // outside bitmap programming mode
        for(i=0;i<2048;i=i+1) begin
            for(j=0;j<5;j=j+1) pair[8*j+:8]=kit[1024+5*i+j];
            put('hf08000+8*i,pair[19:0]);
            put('hf08004+8*i,pair[39:20]);
        end
        fetch_address='h2800;tick;
        if(enabled || word!=={80{1'b1}}) $fatal(1,"PCS active before enable");
        for(i=0;i<4096;i=i+1) begin
            address='hf08000+4*i;tick;
            if(read_data!=={12'b0,expected[i/4][20*(i%4)+:20]})
                $fatal(1,"PCS readback at %h",address);
        end
        put('hf08000,{12'hfff,expected[0][19:0]});
        if(enabled!==1) $fatal(1,"PCS enable failed");
        for(i=0;i<1024;i=i+1) begin
            fetch_address='h2800+i;tick;
            if(^word===1'bx || (word^80'h3fc0)!==expected[i] || patch!==0) $fatal(1,"PCS row %h",i);
        end
        hits=0;
        for(i=0;i<6144;i=i+1) begin
            fetch_address=i;tick;
            if(patch!==!kit[i/8][i%8] || word!=={80{1'b1}}) $fatal(1,"CCS %h",i);
            if(patch) begin
                hits=hits+1;
                fetch_address={4'ha,base[i][9:0]};tick;
                if(^word===1'bx || (word^80'h3fc0)===expected[0]) $fatal(1,"Empty NEXT from %h",i);
                if(i=='hebb && (fetch_address!='h2bf6 || word[71:64]!=8'h62 || word[13:0]!=base['hff6][13:0]))
                    $fatal(1,"Missing CMT098 revision literal");
            end
        end
        if(hits!=10) $fatal(1,"Bad bitmap: %d entries",hits);
        reset=1;tick;
        if({enabled,patch,bitmap_write}!==0) $fatal(1,"PCS still active");
        $display("PASS DEC PCS750 load, 1024 rows, 10 marked NEXT paths, revision 62 hex");
        $finish;
    end
endmodule
