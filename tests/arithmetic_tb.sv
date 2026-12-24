// Enter BO.CHECK_ROM with the DD header at offset 2. End each isolated
// instruction with HALT and inspect architectural state before console entry.
module arithmetic_tb;
    reg clk=0, reset=1, external_enable=0;
    reg [13:0] external_address;
    wire [13:0] address;
    wire [31:0] pc, memory_address, wbus;
    wire memory_request, memory_write, parity_error, unsupported, commit;
    reg [31:0] ram[0:7];
    reg [1:0] delay_count=0;
    wire memory_ready=memory_request && delay_count==2;
    ka750_engine #(.IMAGE("build/init.hex")) cpu(
        .clk(clk), .reset(reset), .advance(1'b1), .external_enable(external_enable),
        .external_address(external_address), .boot_device(2'b11), .panel_action(2'b11),
        .panel_locked(1'b0), .panel_halt(1'b0), .aclo(1'b0), .rx_valid(1'b0), .rx_data(8'b0),
        .memscr(32'b0), .tu58_data(32'b0), .caer(4'b0), .memory_ready(memory_ready),
        .memory_fault(1'b0), .memory_read_data(ram[memory_address[4:2]]),
        .memory_request(memory_request), .memory_write(memory_write), .memory_address(memory_address),
        .pc(pc), .address(address), .commit(commit), .parity_error(parity_error),
        .unsupported(unsupported), .wbus(wbus));
    always @(posedge clk) begin
        if(reset || memory_ready) delay_count<=0;
        else if(memory_request) begin
            if(memory_write || memory_address>=32) $fatal(1,"access %h",memory_address);
            delay_count<=delay_count+1'b1;
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task enter(input [13:0] entry);
        begin external_enable=1; external_address=entry; tick(); external_enable=0; #1; end
    endtask
    task check_op(input [7:0] op, input [31:0] lhs, rhs);
        integer n;
        reg [32:0] result;
        reg signed [32:0] wide;
        reg [3:0] flags;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000;
            ram[1]={rhs[15:0],8'h8f,op};
            ram[2]={op[0]?8'h57:8'h00,8'h5e,rhs[31:16]};
            ram[3]=0; ram[4]=0;
            cpu.scratch[38]=lhs;
            cpu.scratch[31]='hdeadcafe;
            enter('h81e); tick(); enter('h817);
            n=0;
            while(address!=='h310 && n<80) begin
                if ($test$plusargs("trace") && commit)
                    $display("uPC %h PC %h wb %h mdr %h q %h",address,pc,wbus,cpu.mdr,cpu.q);
                if (parity_error!==0 || unsupported===1) $fatal(1,"uPC %h PC %h",address,pc);
                tick(); n=n+1;
            end
            result=op[1] ? {1'b0,lhs}-{1'b0,rhs} : {1'b0,lhs}+{1'b0,rhs};
            wide=op[1] ? $signed(lhs)-$signed(rhs) : $signed(lhs)+$signed(rhs);
            flags={result[31],result[31:0]==0,wide[32]!=wide[31],result[32]};
            if (address!=='h310 || pc!==(op[0]?14:13) || cpu.nzvc!==flags ||
                cpu.scratch[38]!==(op[0]?lhs:result[31:0]) ||
                cpu.scratch[31]!==(op[0]?result[31:0]:32'hdeadcafe))
                $fatal(1,"op %h %h %h expected %h NZVC %h got SP %h R7 %h NZVC %h PC %h at %h",
                    op,lhs,rhs,result,flags,cpu.scratch[38],cpu.scratch[31],cpu.nzvc,pc,address);
        end
    endtask
    integer i,j,k;
    reg [31:0] values[0:5];
    initial begin
        check_op('hc3,'hfa00,512);
        check_op('hc0,'hfa00,256);
        values[0]=0; values[1]=1; values[2]='h7fffffff;
        values[3]='h80000000; values[4]='hffffffff; values[5]='ha5a55a5a;
        for(i=0;i<4;i=i+1)
            for(j=0;j<6;j=j+1)
                for(k=0;k<6;k=k+1) check_op('hc0+i,values[j],values[k]);
        $display("PASS DD boot arithmetic and 144 ADDL2/3 SUBL2/3 NZVC cases");
        $finish;
    end
endmodule
