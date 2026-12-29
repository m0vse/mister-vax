// Exercise the video clock side independently of the KA42 system clock.
module ka42_terminal_tb;
    bit clk, reset=1, tx=1, loaded=1, fault;
    wire [23:0] rgb;
    wire hs,vs,de;
    ka42_terminal dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; end
    endtask
    task send_byte(input [7:0] data);
        begin
            tx=0; repeat (522) tick();
            for (integer i=0;i<8;i++) begin
                tx=data[i]; repeat (522) tick();
            end
            tx=1; repeat (522) tick();
        end
    endtask
    integer pixels,ink,rows;
    initial begin
        repeat(4) tick();
        reset=0;
        repeat(4100) tick();
        send_byte("A");
        if (dut.text_ram[0]!==7'h41 || dut.col!==1) $fatal(1,"UART input");
        pixels=0; ink=0; rows=0;
        repeat(1248*802) begin
            if (dut.x==48 && dut.y>=24 && dut.y<744) begin
                if (dut.scanline!==(dut.y-24)/24 || dut.gy!==(dut.y%24)/3)
                    $fatal(1,"glyph row at y=%d",dut.y);
                rows=rows+1;
            end
            if (de) pixels=pixels+1;
            if (rgb==24'hb2ffce) ink=ink+1;
            tick();
        end
        if (rows!=720 || pixels!=1024*768 || ink<50) $fatal(1,"active raster");
        send_byte(13);
        repeat(30) send_byte(10);
        repeat(200) tick();
        if (dut.top!==1 || dut.row!==30 || dut.col!==0) $fatal(1,"scroll");
        $display("PASS KA42 serial input, 1024x768 raster, glyph rows and scroll");
        $finish;
    end
endmodule
