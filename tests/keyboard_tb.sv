module keyboard_tb;
    reg clk=0,reset=1,osd=0,take=0;
    reg [10:0] key=0;
    wire valid;
    wire [7:0] data;
    keyboard dut(.*);
    task tick;
        begin #1; clk=1; #1; clk=0; end
    endtask
    task send(input [8:0] code,input bit down);
        begin key={~key[10],down,code}; tick();tick();end
    endtask
    task strike(input [8:0] code);
        begin send(code,1);send(code,0);end
    endtask
    task read_key(input [7:0] expected);
        begin
            if(valid!==1 || data!==expected) $fatal(1,"key %h expected %h valid %b",data,expected,valid);
            take=1;tick();take=0;
        end
    endtask
    initial begin
        tick();reset=0;
        strike('h1c);
        send('h012,1);send('h059,1);send('h012,0);
        strike('h1c);strike('h1e);strike('h4c);
        send('h059,0);
        send('h058,1);send('h058,1);send('h058,0);
        strike('h32);
        send('h012,1);strike('h32);send('h012,0);
        strike('h066);strike('h15a);
        read_key("a");read_key("A");read_key("@");read_key(":");
        read_key("B");read_key("b");read_key(127);read_key(13);
        if(valid) $fatal(1,"unexpected repeat");
        send('h114,1);strike('h4d);strike('h3c);send('h114,0);
        read_key(16);read_key(21);
        strike('h00d);strike('h076);strike('h14a);strike('h070);
        read_key(9);read_key(27);read_key("/");read_key("0");
        strike('h175);strike('h007);
        send('h014,1);osd=1;strike('h1c);osd=0;
        if(valid) $fatal(1,"menu or function key leaked");
        strike('h1c);read_key("A");
        strike('h1c);reset=1;tick();reset=0;tick();
        if(valid) $fatal(1,"stale input after reset");
        $display("PASS local keyboard modifiers, control codes, keypad, FIFO, menu and reset");
        $finish;
    end
endmodule
