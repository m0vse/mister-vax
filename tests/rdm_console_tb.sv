module rdm_console_tb;
    bit clk,reset=1,valid,locked,poll,cpu_take;
    always #1 clk=!clk;
    byte data;
    wire [7:0] cpu_data, rx;
    wire active,take,cpu_valid,tx,got;
    reg [39:0] tail;
    ka750_rdm #(.BIT_CLOCKS(16)) dut(.cmi_req(),.cmi_wr(),.cmi_ma(),.cmi_md(),
        .cmi_done(1'b0),.cmi_fault(1'b0),.cmi_in(32'b0),.clk(clk),.reset(reset),.locked(locked),.console_poll(poll),
        .boot_device(3),.panel_action(3),.micro_address(14'h964),.valid(valid),.data(data),
        .take(take),.cpu_tx(1'b1),.cpu_idle(1'b1),.cpu_take(cpu_take),.cpu_valid(cpu_valid),
        .cpu_data(cpu_data),.tx(tx),.active(active),.tape_in(0),.tape_valid(0),.tape_ready(1));
    ka750_receiver #(.BIT_CLOCKS(16)) monitor(.clk(clk),.reset(reset),.rx(tx),.take(got),.valid(got),.data(rx));
    always @(posedge clk) if(got) begin tail<={tail[31:0],rx}; $write("%c",rx); end
    task send(input byte b);
        @(negedge clk); valid=1; data=b;
        do @(posedge clk); while(!take);
        @(negedge clk); valid=0;
        repeat(2000) @(posedge clk);
    endtask
    initial begin
        repeat(10) @(negedge clk);
        reset=0; valid=1; data=4;
        @(negedge clk); if(!cpu_valid || cpu_data!=4 || active) $fatal(1,"guest Ctrl-D");
        poll=1; locked=1;
        repeat(3) @(negedge clk);
        if(!cpu_valid || active) $fatal(1,"secure Ctrl-D");
        locked=0; valid=0;
        repeat(2) begin
            send(4);
            wait(tail=="RDM> ");
            send("S"); wait(tail!="RDM> "); send("H"); send("/"); send("V"); send(13);
            wait(tail=="RDM> ");
            send("R"); send("E"); send("T"); send(13);
            wait(cpu_valid);
            @(negedge clk); if(cpu_data!=13 || !active) $fatal(1,"return");
            cpu_take=1; @(negedge clk); cpu_take=0;
            repeat(50000) @(negedge clk);
            if(active || cpu_valid) $fatal(1,"console still captured");
        end
        $display("PASS original RDM Ctrl-D, SH/V, RET and reentry");
        $finish;
    end
    initial begin
        repeat(35000000) @(posedge clk);
        $fatal(1,"RDM timeout PC %x ready %b active %b",dut.processor.pc,dut.initialized,active);
    end
endmodule
