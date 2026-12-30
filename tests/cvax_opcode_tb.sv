// Use the KA750 opcode_tb base population, plus the CVAX G-floating
// extensions. Walk every specifier with register-deferred operands.
module cvax_opcode_tb;
    reg clk=0,reset=1;
    reg [47:0] window;
    wire bad,iid;
    wire [10:0] imab;
    cvax_ibox #(.CFPA(1)) dut(.clk(clk),.reset(reset),.advance(1'b1),
        .ready(1'b1),.load_id(1'b0),.fpd(1'b0),.window(window),
        .bad(bad),.iid(iid),.imab(imab));
    integer op,n,mode,native=0,assist=0,fault=0,gaps=0,checks=0;
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task probe(input bit ext);
        reg expected_assist,wide_fp_gap;
        begin
            // DEC EMULAT.MIC uses the guest emulation vector for these.
            case(op)
                'h08,'h09,'h0b,'h20,'h21,'h22,'h23,'h24,'h25,'h26,'h27,
                'h2e,'h2f,'h34,'h35,'h36,'h37,'h38,'h39,'hf8,'hf9: expected_assist=!ext;
                default: expected_assist=0;
            endcase
            wide_fp_gap=ext ? (op=='h54 || op=='h55) : (op=='h74 || op=='h75);
            reset=1; tick(); reset=0;
            window=ext ? {32'h62626262,op[7:0],8'hfd} : {40'h6262626262,op[7:0]};
            #1;
            if ((imab==11'h282)!==wide_fp_gap ||
                (dut.entry==11'h474 || dut.entry==11'h478)!==expected_assist)
                $fatal(1,"unexpected dispatch ext=%b op=%h entry=%h",ext,op[7:0],dut.entry);
            if (bad!==0 || imab===11'h7fe) begin
                $display("gap ext=%b op=%h",ext,op[7:0]);
                gaps++;
            end else if (imab==11'h282) begin
                $display("fault ext=%b op=%h",ext,op[7:0]);
                fault++;
            end else begin
                if (!ext && op>=8 && !(op>='h10 && op<='h15) &&
                    !(op>='h18 && op<='h1f) && op!='h30 && op!='h31 && op!='hfc) begin
                    for(mode=4;mode<=15;mode++) if(mode!=5) begin
                        window={32'h61,mode[3:0],4'h2,op[7:0]}; #1;
                        if(bad!==0 || imab===11'h7fe) $fatal(1,"mode %h op %h",mode,op);
                        checks++;
                    end
                    window={40'h6262626262,op[7:0]}; #1;
                end
                if (dut.entry==11'h474 || dut.entry==11'h478) assist++;
                else native++;
                n=0;
                do begin
                    if (bad!==0 || ^imab===1'bx || imab==11'h7fe || n>7)
                        $fatal(1,"ext %b op %h step %d entry %h",ext,op,n,imab);
                    tick();
                    window=48'h626262626262; #1;
                    n++;
                end while(iid!==1);
            end
        end
    endtask
    initial begin
        for(op=0;op<'hfd;op++)
            if(op!='h57 && (op<'h59 || op>'h5b) && op!='h77) probe(0);
        for(op=0;op<256;op++)
            if(op=='h33 || op=='h99 || (op>='h40 && op<='h55)) probe(1);
            else begin
                reset=1; tick(); reset=0;
                window={32'h9f9f9f9f,op[7:0],8'hfd}; #1;
                if (bad!==0 || imab!==11'h282 || dut.consumed!==2)
                    $fatal(1,"FD %h should fault at prefix",op[7:0]);
            end
        for(op=0;op<256;op++) begin
            reset=1; tick(); reset=0;
            window={32'h12345678,op[7:0],8'hff}; #1;
            if (bad!==0 || imab!==11'h282 || dut.consumed!==2)
                $fatal(1,"FF %h should fault at prefix",op[7:0]);
        end
        $display("CVAX decode: %0d direct, %0d assist, %0d unimplemented wide FP, %0d missing, %0d memory probes",native,assist,fault,gaps,checks);
        if (native!=247 || assist!=21 || fault!=4 || gaps || checks!=2431)
            $fatal(1,"CVAX decode coverage changed");
        $finish;
    end
endmodule
