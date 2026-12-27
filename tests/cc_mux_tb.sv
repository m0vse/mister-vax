// DC610, ECKAB 08F, 091 and 098. Change one physical input at a time.
module cc_mux_tb;
    reg [7:0] opcode;
    reg compat=0,second=1;
    reg [3:0] old_flags=0;
    reg [31:0] bus=0;
    reg negative=0,zero=1,overflow=0,carry=0;
    wire [3:0] flags;
    ka750_cc_mux dut(.*);
    initial begin
        opcode=8'h76;bus=32'hffffff00; #1;
        if(!flags[2]) $fatal(1,"sized zero");
        opcode=8'h41;bus=32'hffff0000; #1;
        if(!flags[3]) $fatal(1,"zero low word");
        carry=1; #1;
        if(flags[3]) $fatal(1,"compare carry");
        opcode=8'h6c;bus=32'h8000; #1;
        if(!flags[3] || flags[2]) $fatal(1,"floating sign/zero");
        opcode=8'h0e;negative=1; #1;
        if(flags[3]) $fatal(1,"preserved sign");
        old_flags=8;negative=0; #1;
        if(!flags[3]) $fatal(1,"preserved negative");
        second=0;opcode=8'h91;overflow=1; #1;
        if(!flags[3]) $fatal(1,"signed correction");
        opcode=8'h90; #1;
        if(flags[3]) $fatal(1,"MOV sign");
        opcode=8'hb7; carry=0; #1;
        if(flags[0]!==1) $fatal(1,"DECW borrow");
        carry=1; #1;
        if(flags[0]!==0) $fatal(1,"DECW carry");
        compat=1; opcode=8'hb3;
        for(integer c=0;c<2;c=c+1) begin
            old_flags[0]=c[0]; carry=!c[0]; #1;
            if(flags[0]!==c[0]) $fatal(1,"BITB carry");
        end
        $display("PASS DC610 sign, zero, overflow correction and saved carry");
        $finish;
    end
endmodule
