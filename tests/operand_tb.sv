module operand_tb;
    reg disable_osr=0, clk=0, reset=1, commit=0;
    reg [5:0] but_code=0;
    reg [15:0] stream=0;
    wire [7:0] ir, osr;
    wire [2:0] count;
    wire [1:0] size;
    wire size_known;
    wire [3:0] offset;
    ka750_operand dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask

    // Native branch offsets in EK-KA750-TD-002 table 2-13 order.
    task mode(input [7:0] spec, input [3:0] expected);
        begin
            stream={8'h00,spec}; but_code=7; #1;
            if (offset !== expected) $fatal(1,"live specifier %h",spec);
            tick(); but_code='h18; stream=0; #1;
            if (osr !== spec || offset !== expected || size !== 1 || count !== 1)
                $fatal(1,"latched specifier %h",spec);
        end
    endtask
    task widths(input [7:0] op, input [11:0] expected);
        integer k;
        begin
            but_code=5; stream={8'h50,op}; tick();
            for (k=0;k<6;k=k+1) begin
                if (size_known !== 1 || size !== expected[k*2+:2] || count !== k ||
                    ir !== op || osr !== 'h50+k) $fatal(1,"opcode %h operand %d",op,k);
                but_code=6; stream='h51+k; commit=0; tick();
                if (count !== k || osr !== 'h50+k) $fatal(1,"advanced during stall");
                commit=1; tick();
            end
            if (size_known !== 0) $fatal(1,"seventh operand");
        end
    endtask
    initial begin
        tick(); reset=0; commit=1;
        widths(0,'h9e4);   // HALT diagnostic pattern
        widths('hd0,'h00a); widths('hd6,2); widths('ha1,'h015);
        widths('h79,'h03c); widths('h7a,'h0ea); widths('h7b,'h0ae);
        widths('h99,4); widths('h3e,9); widths('hf7,6);
        but_code=5; stream='h5000; tick(); but_code=6; stream='h61; tick();
        mode('h51,0); mode('h8e,1); mode('h8f,2); mode('h3f,3);
        mode('h70,4); mode('haf,5); mode('hc1,6); mode('h9f,7);
        mode('h60,8); mode('hff,9); mode('hd0,10); mode('h91,11);
        mode('h4f,12); mode('h43,13);
        disable_osr=1; but_code=4; stream='h5000; tick();
        if(osr!==8'h43 || ir!==0 || count!==0) $fatal(1,"OSR inhibit");
        disable_osr=0; but_code=5; stream='h50ff; tick();
        if (size_known !== 0) $fatal(1,"unimplemented opcode reported valid");
        $display("PASS native operand sizes, all 14 address offsets and stalled loads");
        $finish;
    end
endmodule
