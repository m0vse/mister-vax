`timescale 1ns/1ps
// Synthetic instruction windows exercise the decoder without guest images.
module cvax_ibox_tb;
    reg clk = 0, reset = 1, advance = 1, ready = 1, load_id = 0, fpd = 0;
    reg [47:0] window;
    wire extended_fp, need_bytes, bad, iid, register_dest;
    wire [10:0] imab;
    wire [2:0] consumed;
    wire [7:0] opcode;
    wire [7:0] specifier;
    wire [5:0] wsn;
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
        issue(0,11'h180,1); // HALT
        // MFPR with a different literal and destination from the ROM.
        issue(48'h2adb,11'h080,2);
        if (opcode !== 8'hdb || specifier !== 42 || wsn !== 32 || access_type !== 2)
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
        // CMPL (R2),(R2) reads both operands independently.
        issue(48'h6262d1,11'h086,2);
        if (rn !== 2 || wsn !== 32 || access_type !== 2) $fatal(1,"first deferred read");
        issue(48'h62,11'h086,1);
        if (rn !== 2 || wsn !== 34 || access_type !== 2) $fatal(1,"second deferred read");
        issue(0,11'h404,0);
        issue(48'h73d1,11'h088,2);
        issue(48'h84,11'h08c,1);
        if (rn !== 4 || access_type !== 2) $fatal(1,"autoincrement read");
        issue(0,11'h404,0);
        // ACB's immediate addend is long. Its branch displacement is word.
        issue(48'h59f1,11'h084,2);
        issue(48'h8f,11'h08e,1);
        load_id=1;
        issue(48'h00000200,11'h7fe,4);
        load_id=0;
        issue(48'h54,11'h084,1);
        issue(0,11'h48e,0);
        load_id=1;
        issue(48'hffec,11'h7fe,2);
        load_id=0;
        if (mid !== 32'hffffffec) $fatal(1,"ACBL displacement");
        // Keep the indexed destination's access and length through its base.
        issue(48'h50c8,11'h084,2);
        issue(48'h41,11'h082,1);
        issue(48'h0106cb,11'h0d4,3);
        if (mid !== 'h106 || wsn !== 34 || access_type !== 3 || data_length !== 2)
            $fatal(1,"BISL2 indexed destination");
        issue(0,11'h414,0);
        // EXTZV R3,R1,R4,28(R7)[R0] keeps R4 as its field base.
        issue(48'h53ef,11'h084,2);
        issue(48'h51,11'h084,1);
        issue(48'h54,11'h084,1);
        issue(48'h40,11'h082,1);
        issue(48'h1ca7,11'h0d4,2);
        if (!previous_reg || old_rn !== 4 || register_dest || rn !== 7)
            $fatal(1,"EXTZV register base with indexed destination");
        issue(0,11'h508,0);
        issue(48'h572a,11'h084,2);
        issue(48'h68,11'h086,1);
        issue(48'h65,11'h086,1);
        issue(48'h54,11'h084,1);
        issue(0,11'h47e,0);
        // Five MOVC5 operands require distinct W registers.
        issue(48'h002c,11'h080,2);
        issue(48'h61,11'h086,1);
        if (wsn !== 34 || access_type !== 0) $fatal(1,"string source");
        issue(48'h00,11'h080,1);
        issue(48'h51,11'h084,1);
        if (wsn !== 39 || data_length !== 1) $fatal(1,"string length");
        issue(48'h04bb,11'h096,2);
        if (wsn !== 35 || access_type !== 0) $fatal(1,"string destination");
        issue(0,11'h524,0);
        // DIVP's sixth operand is the quotient address in W1.
        issue(48'h0127,11'h080,2);
        issue(48'h60,11'h086,1);
        issue(48'h02,11'h080,1);
        issue(48'h61,11'h086,1);
        issue(48'h03,11'h080,1);
        issue(48'h44,11'h082,1);
        if (wsn !== 33 || access_type !== 0 || data_length !== 0) $fatal(1,"sixth operand");
        issue(48'h62,11'h0c6,1);
        if (wsn !== 33) $fatal(1,"indexed quotient");
        issue(0,11'h474,0);
        issue(48'hffff,11'h282,2);
        issue(48'h616070fd,11'h282,2); // MOVH
        issue(48'h9f7dfd,11'h282,2); // MOVO, absolute address left untouched
        // Absent CFPA must not consume the source specifier.
        issue(48'h505250,11'h282,1);
        issue(48'h8f70,11'h282,1);
        issue(48'h8050fd,11'h282,2);
        issue(48'h8099fd,11'h282,2);
        issue(48'h0474feff,11'h282,2); // BUGW, message not consumed
        issue(48'h12345678fdff,11'h282,2); // BUGL
        issue(48'h00ff,11'h282,2); // other reserved FF encoding
        window=48'h57;
        #1;
        if (bad !== 1) $fatal(1,"unsupported opcode");
        $display("PASS CVAX instruction dispatch, wait, literal, absolute, immediate and indexed operands");
        $finish;
    end
endmodule
