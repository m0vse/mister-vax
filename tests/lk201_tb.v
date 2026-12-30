`timescale 1ns/1ps
module lk201_tb;
    reg clk=0, reset=1, command_valid=0, key_valid=0, accept=0;
    reg [7:0] command;
    wire key_accept, valid;
    wire [7:0] data;
    lk201 dut(clk,reset,command_valid,command,key_valid,8'hbd,key_accept,valid,data,accept);
    task tick;
        begin #1 clk=1; #1 clk=0; end
    endtask
    task send(input [7:0] code);
        begin command_valid=1; command=code; tick(); command_valid=0; end
    endtask
    task check_reply(input [7:0] code);
        begin
            tick();
            if (!valid || data!==code || key_accept) $fatal(1,"reply %h expected %h",data,code);
            accept=1; #1;
            if (key_accept) $fatal(1,"lost key");
            tick(); accept=0;
        end
    endtask
    integer i;
    initial begin
        tick(); reset=0;
        send(0);
        if(valid) $fatal(1,"DZ line probe");
        send('hfd);
        check_reply(1); repeat(3) check_reply(0);
        send('h13); send('h8f);
        for(i=1;i<=14;i=i+1) send('h86 | (i<<3));
        send('h1b); send('h83); send('h8b); send('h11); send('h8f);
        repeat(14) check_reply('hba);
        send('he9); check_reply('hb6);
        send('hab); key_valid=1;
        check_reply(1); check_reply(0);
        accept=1; #1;
        if (!valid || !key_accept || data!==8'hbd) $fatal(1,"Return");
        tick(); key_valid=0; tick();
        if (valid) $fatal(1,"unexpected bytes");
        $display("PASS LK201 power-up, mode acknowledgements, identification and key arbitration");
        $finish;
    end
endmodule
