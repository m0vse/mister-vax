// Capture the actual RGB output after priming the paper with a pitch sample.
module panel_preview;
    reg clk=0, reset=1, wide;
    wire [23:0] rgb;
    wire de;
    reg [2:0] setting;
    reg mounted=1;
    wire [1:0] selector=setting==4 ? 3 : setting[1:0];
    paper_console term(.clk(clk),.reset(reset),.wide(wide),.tx(1'b1),
        .tape_id(5'd1),.mounted(mounted),.active(mounted),.running(wide),.fault(1'b0),.cpu_reset(setting==2),
        .action(selector),.key(setting),
        .device(selector),.rgb(rgb),.de(de),.hs(),.vs());
    task tick;
        begin #1; clk=1; #1; clk=0; end
    endtask
    task line(input integer row,input string sample);
        integer i;
        for(i=0;i<sample.len();i=i+1) term.paper[row*132+i]=sample[i];
    endtask
    integer fd,i,pixels;
    initial begin
        wide=$test$plusargs("wide");
        setting=wide ? 4 : 0;
        if(wide) fd=$fopen("console132.ppm","wb");
        else fd=$fopen("console80.ppm","wb");
        if(!fd) $fatal(1,"Cannot open frame");
        $fwrite(fd,"P6\n1024 768\n255\n");
        repeat(5) tick();
        reset=0;
        repeat(5000) tick();
        line(0,"VAX 11/750");
        line(2,"ABCDEFGHIJKLMNOPQRSTUVWXYZ  abcdefghijklmnopqrstuvwxyz  0123456789");
        for(i=0;i<(wide ? 132 : 80);i=i+1) term.paper[396+i]=48+(i+1)%10;
        line(5,"00000000  03");
        line(6,">>>B/800");
        line(7,"%%");
        line(8,"@?");
        line(9,"BOOT58>LOAD VMB.EXE/START:200");
        line(11,"BOOT58>");
        term.row=11; term.column=7;
        term.panel.reset_hold=0;
        while(term.x!=0 || term.y!=0) tick();
        pixels=0;
        repeat(1248*802) begin
            tick();
            if(de) begin
                if($isunknown(rgb)) $fatal(1,"Unknown RGB at %d",pixels);
                $fwrite(fd,"%c%c%c",rgb[23:16],rgb[15:8],rgb[7:0]);
                pixels=pixels+1;
            end
        end
        $fclose(fd);
        if(pixels!=1024*768) $fatal(1,"Incomplete frame");
        // Capture a strip for each key position and one empty drive.
        // Reset the raster so that every strip starts at the same pixel.
        if(!wide) begin
            fd=$fopen("selectors.ppm","wb");
            if(!fd) $fatal(1,"Cannot open selector strips");
            $fwrite(fd,"P6\n1024 642\n255\n");
            for(i=0;i<6;i=i+1) begin
                setting=i==5 ? 0 : i;
                mounted=i!=5;
                reset=1;repeat(5) tick();reset=0;
                term.panel.reset_hold=0;
                repeat(2) tick();
                pixels=0;
                repeat(1248*107) begin
                    tick();
                    if(de) begin
                        if($isunknown(rgb)) $fatal(1,"Unknown selector pixel");
                        $fwrite(fd,"%c%c%c",rgb[23:16],rgb[15:8],rgb[7:0]);
                        pixels=pixels+1;
                    end
                end
                if(pixels!=1024*107) $fatal(1,"Incomplete strip");
            end
            $fclose(fd);
        end
        $finish;
    end
endmodule
