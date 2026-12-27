module tok_tb;
    reg b_edge=1;
    reg clk=0, reset=1, usec=0, commit=0;
    reg [5:0] wctrl=0;
    reg [31:0] wbus=0;
    wire drive, service, interrupt_req;
    wire [31:0] data;
    ka750_tok timer(.*);
    task tick;
        begin #1; clk=1; #1; clk=0; end
    endtask
    task write(input [5:0] op, input [31:0] value);
        begin
            wctrl=op; wbus=value; commit=1; tick();
            if(drive) $fatal(1,"TOK drove a write");
            commit=0; wctrl='h0f; tick();
        end
    endtask
    task check(input [31:0] expected, input svc, irq);
        begin
            tick();
            if(!drive || data!==expected || service!==svc || interrupt_req!==irq)
                $fatal(1,"TOK %h svc %b irq %b expected %h %b %b",data,service,interrupt_req,expected,svc,irq);
        end
    endtask
    initial begin
        tick(); reset=0;
        write('ha,'h1234fffe);
        wctrl='he; check('hfffe,0,0);
        b_edge=0;
        write('hb,'h00100000);
        repeat(4) tick();
        check('h0014fffe,1,0);
        b_edge=1;
        check('h0004fffe,1,0);
        write('hb,'h00110000); // transfer and run
        check('h0005fffe,1,0);
        write('hb,'h00050000); // acknowledge TR
        check('h0001fffe,0,0);
        usec=1; tick(); tick(); usec=0;
        check('h00090000,1,0); // low half carry
        repeat(65536) begin usec=1; tick(); end
        usec=0; check('h80090000,1,0);
        write('hb,'h80080000); // clear error and SR, stop
        usec=1; tick(); usec=0; check(0,0,0);
        write('hb,'h00200000); // single step while stopped
        check(1,0,0);
        write('ha,'hffff);
        write('hb,'h01500000); // transfer pending overflow, enable IRQ
        check('h0146ffff,1,0);
        write('hb,'h01640000); // acknowledge TR and step
        check('h01c2ffff,0,1); // auto-reload, high half unchanged
        write('hb,'h01200000); // lost interrupt, IE disabled
        check('h8182ffff,0,0);
        write('hb,'h80c00000); // clear IR, error and TVP
        check('h0042ffff,0,0);
        write('hb,'h00600000); // overflow needs scratchpad transfer
        check('h00c4ffff,1,1);
        reset=1; tick(); reset=0; check(0,0,0);
        $display("PASS TOK transfer, step, carry, service, overflow, IRQ and lost events");
        $finish;
    end
endmodule
