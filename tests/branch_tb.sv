module branch_tb;
    reg [7:0] opcode;
    reg [3:0] nzvc;
    wire conditional, taken;
    ka750_branch dut(.*);
    integer op, flags;
    reg expected, valid;
    initial begin
        for (op=0;op<256;op=op+1) for (flags=0;flags<16;flags=flags+1) begin
            opcode=op; nzvc=flags; valid=1;
            case (op)
                'h12: expected=!(flags & 4);
                'h13: expected=|(flags & 4);
                'h14: expected=!(flags & 12);
                'h15: expected=|(flags & 12);
                'h18: expected=!(flags & 8);
                'h19: expected=|(flags & 8);
                'h1a: expected=!(flags & 5);
                'h1b: expected=|(flags & 5);
                'h1c: expected=!(flags & 2);
                'h1d: expected=|(flags & 2);
                'h1e: expected=!(flags & 1);
                'h1f: expected=|(flags & 1);
                default: begin valid=0; expected=0; end
            endcase
            #1;
            if ({conditional,taken} !== {valid,expected}) $fatal(1,"BRATST %h NZVC %h",opcode,nzvc);
        end
        $display("PASS native conditional branches for every opcode and NZVC combination");
        $finish;
    end
endmodule
