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
    localparam [3071:0] expected_sizes={
        192'h000000fffaaa00200000610400600200200200a00a02a00a,
        192'h082082082082082082002002002002002002002002002002,
        192'h00200a00200200a00a00a00a00200200200200a00a00a00a,
        192'h02a00a02a00a02a00a02a00a02a00a02a00a02a00a02a00a,
        192'h001001001001001001001001001001001001005005005005,
        192'h015005015005015005015005015005015005015005015005,
        192'h000008000028004008004008000000000000000000000000,
        192'h000000000000000000000000000000000000000000000000,
        192'h00300b00f0030ae0ea03c02800000b0073b300300f00f00f,
        192'h03f00e00d00c00b00b00700303f00f03f00f03f00f03f00f,
        192'h00b00b00c00c00000000000500000e0062a200200a00a00a,
        192'h02a00a00900800a00a00600202a00a02a00a02a00a02a00a,
        192'h001009015009004004011001011021001001001009001001,
        192'h101101041041001001001001111041111041111011111011,
        192'h000000000000000000000000000000000000000000000000,
        192'h008000004004018aaa0110110000000020000000000009e4};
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
        disable_osr=0;
        // ECKAB 083-08E, grouped as OS6 through OS1 per opcode.
        // 084-08E list OS1 for the group, then OS2-6 per opcode.
        for (integer op=0;op<256;op=op+1)
            widths(op[7:0],expected_sizes[op*12+:12]);
        $display("PASS native operand sizes, all 14 address offsets and stalled loads");
        $finish;
    end
endmodule
