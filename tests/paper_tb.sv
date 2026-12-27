// Drive the actual 20 MHz UART cadence in units of 60 MHz pixel clocks.
// Each serial bit takes 174 system clocks, or 522 pixels.
module paper_tb;
    reg clk=0,reset=1,tx=1,wide=0;
    wire [23:0] rgb;
    wire de,hs,vs;
    paper_console dut(.clk(clk),.reset(reset),.tx(tx),.wide(wide),
        .tape_id(5'd1),.mounted(1'b1),.active(1'b0),.running(1'b0),.fault(1'b0),
        .cpu_reset(1'b0),.action(2'b0),.key(3'b0),.device(2'b0),
        .rgb(rgb),.de(de),.hs(hs),.vs(vs));
    task tick;
        begin #1;clk=1;#1;clk=0;end
    endtask
    task send(input [7:0] data);
        integer i;
        reg [9:0] frame;
        begin
            frame={1'b1,data,1'b0};
            for(i=0;i<10;i=i+1) begin
                tx=frame[i];
                repeat(522) tick();
            end
        end
    endtask
    integer n,x,y,left,pitch,count,lines,first,last,hcount,vcount;
    initial begin
        for(n=0;n<2;n=n+1) begin
            wide=n!=0;reset=1;repeat(5)tick();reset=0;
            left=wide ? 50 : 32;
            pitch=wide ? 7 : 12;
            send("H");
            repeat(wide ? 130 : 78) send(" ");
            send("H");send(13);send(10);
            if(dut.row!==1 || dut.column!==0) $fatal(1,"double wrap");
            while(dut.x!=0 || dut.y!=0) tick();
            count=0;lines=0;hcount=0;vcount=0;
            for(y=0;y<802;y=y+1) begin
                first=0;last=0;
                for(x=0;x<1248;x=x+1) begin
                    tick();
                    if(hs) hcount=hcount+1;
                    if(vs) vcount=vcount+1;
                    if(de) begin
                        count=count+1;
                        if((y==130 || y==754) && (x==14 || x==1013) && rgb!==24'h22251f)
                            $fatal(1,"missing feed hole");
                        if((y==152 || y==160) && (x==26 || x==27 || x==1000 || x==1001) &&
                           rgb!==(y==152 ? 24'ha49e88 : 24'hf4f0dc))
                            $fatal(1,"missing perforations");
                        if((y==112 || y==113 || y==766 || y==767) && (x==10 || x==18) &&
                           rgb!==(x==10 ? 24'ha49e88 : 24'hf4f0dc))
                            $fatal(1,"missing page seam");
                        if(y>=118 && y<144 && rgb===24'h292821) begin
                            if(x-2>=left && x-2<left+pitch) first=first+1;
                            else if(x-2>=1024-left-pitch && x-2<1024-left) last=last+1;
                            else $fatal(1,"ink outside end cells x=%d",x-2);
                        end
                    end
                end
                if(y>=118 && y<139) begin
                    if(first!=(wide ? 1 : 2)*((y>=127 && y<130) ? 5 : 2) || last!=first)
                        $fatal(1,"pitch %d row %d ink %d %d",pitch,y,first,last);
                    lines=lines+1;
                end else if(first+last!=0) $fatal(1,"extra glyph row");
            end
            if(count!=1024*768 || lines!=21 || hcount!=104*802 || vcount!=6*1248) $fatal(1,"frame dimensions");
            repeat(23)send(10);
            repeat(wide ? 132 : 80)send("A");
            send("Z");
            if(dut.row!==24 || dut.top!==1 || dut.column!==1 ||
               dut.paper[25*132]!==90 || dut.paper[25*132+1]!==32)
                $fatal(1,"scroll on wrap");
            wide=!wide;repeat(2)tick();
            if(dut.paper[25*132]!==90 || dut.column!==1) $fatal(1,"switch erased text");
        end
        $display("PASS XGA 80/132, equal height, first and last glyphs, CRLF and scrolling");
        $finish;
    end
endmodule
