`timescale 1ns/1ps
module spx_timing_tb;
    bit clk,reset=1,access,write;
    bit [6:0] offset;
    wire [31:0] q;
    bit [31:0] data=32'h80;
    wire frame,finish;
    spx_timing #(.CLOCKS_PER_US(1)) dut(clk,reset,access,write,offset,data,32'hffffffff,q,frame,finish,);
    integer pulses=0,previous=0;
    bit saw_blank=0;
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    initial begin
        tick(); reset=0; access=1; write=1; tick(); write=0;
        for(integer n=1;n<=46000;n=n+1) begin
            if(frame) begin
                if(previous!=0 && (n-previous<15151 || n-previous>15152))
                    $fatal(1,"SPX refresh interval %d",n-previous);
                previous=n; pulses=pulses+1;
            end
            if(q[16]) saw_blank=1;
            if(!q[7]) $fatal(1,"timing setup lost");
            tick();
        end
        if(pulses!=3 || !saw_blank) $fatal(1,"missing vertical blank");
        offset='h20; #1;
        for(integer i=0;i<10;i=i+1) begin
            if(q!==i%5) $fatal(1,"timing table %d",q);
            tick();
        end
        // Sweep across oscillator sense and verify ordinary operation
        // ignores the comparator, even if software writes the status bit.
        offset=4; write=1; data=32'h0110000b; tick();
        offset=0; data=32'h100060; tick();
        for(integer n=175;n<210;n=n+1) begin
            offset='h14; data={n[15:0],n[15:0]}; tick();
            offset=0; #1;
            if(q[20] !== (n<=188)) $fatal(1,"oscillator sense %d",n);
        end
        offset='h14; data=32'h00500050; tick();
        offset=0; data=32'h100020; tick();
        if(q[20]) $fatal(1,"oscillator sense outside measurement");
        // Short programmed frame. Sample line parity, vertical sync,
        // blanking edges and both modes of table reload.
        offset='h10; data=32'h00060004; tick();
        offset='h14; data=32'h00080003; tick();
        offset=0; write=0;
        for(integer mode=0;mode<2;mode=mode+1) begin
            for(integer n=0; n<160 && !finish; n=n+1) tick();
            if(!finish) $fatal(1,"missing frame end");
            write=1; data=mode==0 ? 32'h27 : 32'h2f; tick(); write=0;
            for(integer row=0;row<8;row=row+1) begin
                if(q[18:16]!=={row>=4 && row<6,row[0],row>=3})
                    $fatal(1,"vertical status at line %d",row);
                if(q[2:0]!=7) $fatal(1,"early reload");
                for(integer n=0;n<18 && q[17]==row[0];n=n+1) begin
                    if(frame && row!=2) $fatal(1,"unexpected frame pulse");
                    if(finish && row!=7) $fatal(1,"unexpected end pulse");
                    tick();
                end
            end
            if(q[2:0] !== (mode==0 ? 3'd7 : 3'd0)) $fatal(1,"reload mode %d",mode);
        end
        $display("PASS SPX refresh, sync, blanking, clock sense and reload");
        $finish;
    end
endmodule
