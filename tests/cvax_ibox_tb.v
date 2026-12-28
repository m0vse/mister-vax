`timescale 1ns/1ps
// Synthetic instruction windows exercise the decoder without guest images.
module cvax_ibox_tb;
    reg clk = 0, reset = 1, advance = 1, ready = 1, load_id = 0;
    reg [47:0] window;
    wire need_bytes, bad, iid, register_dest;
    wire [10:0] imab;
    wire [2:0] consumed;
    wire [7:0] opcode;
    wire [5:0] literal, wsn;
    wire [3:0] rn, old_rn;
    wire previous_reg;
    wire [1:0] access_type, data_length;
    wire [31:0] mid;
    cvax_ibox dut(.*);
    task tick;
        begin
            #2 clk=1;
            #2 clk=0;
        end
    endtask
    task issue(input [47:0] bytes, input [10:0] address, input [2:0] length);
        begin
            window=bytes;
            #1;
            if (bad !== 0 || imab !== address || consumed !== length)
                $fatal(1,"window=%h dispatch=%h length=%d",bytes,imab,consumed);
            tick();
        end
    endtask
    initial begin
        tick();
        reset=0;
        // MFPR with a different literal and destination from the ROM.
        issue(48'h2adb,11'h080,2);
        if (opcode !== 8'hdb || literal !== 42 || wsn !== 32 || access_type !== 2)
            $fatal(1,"literal operand");
        ready=0;
        tick();
        if (iid !== 0 || need_bytes !== 1) $fatal(1,"lost operand on wait");
        ready=1;
        issue(48'h123456789f,11'h092,5);
        if (mid !== 32'h12345678 || wsn !== 34 || access_type !== 1 || need_bytes !== 0)
            $fatal(1,"absolute operand");
        ready=0;
        issue(0,11'h4b4,0);
        ready=1;
        // Immediate ID load leaves the next specifier pending.
        issue(48'h8fd0,11'h08e,2);
        load_id=1;
        issue(48'h89abcdef,11'h7fe,4);
        load_id=0;
        if (mid !== 32'h89abcdef) $fatal(1,"immediate");
        issue(48'h53,11'h084,1);
        if (register_dest !== 1 || rn !== 3) $fatal(1,"register destination");
        issue(0,11'h59e,0);
        // Indexed word source and signed byte displacement destination.
        issue(48'h44b0,11'h082,2);
        if (data_length !== 1 || rn !== 4) $fatal(1,"index");
        issue(48'h65,11'h0c6,1);
        if (wsn !== 32 || rn !== 5) $fatal(1,"index base");
        issue(48'hfca6,11'h094,2);
        if (mid !== 32'hfffffffc || rn !== 6) $fatal(1,"negative displacement");
        issue(0,11'h59c,0);
        window=48'hff;
        #1;
        if (bad !== 1) $fatal(1,"unsupported opcode");
        $display("PASS CVAX instruction dispatch, wait, literal, absolute, immediate and indexed operands");
        $finish;
    end
endmodule
