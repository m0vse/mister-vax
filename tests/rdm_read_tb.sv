module rdm_read_tb;
    reg clk=0,reset=1,rd=0,local_memory=0,running=0;
    wire ready;
    ka750_rdm_read_timing dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task check_read(input bit mem,run,input integer latency);
        begin
            local_memory=mem; running=run; rd=1;
            for(integer n=1;n<=8;n=n+1) begin
                tick();
                if(ready!==(n==latency)) $fatal(1,"mem %b run %b tick %d",mem,run,n);
                rd=0; running=!run;
            end
        end
    endtask
    initial begin
        tick(); reset=0;
        check_read(0,0,1);
        check_read(0,1,1);
        check_read(1,0,1);
        check_read(1,1,6);
        rd=1; local_memory=1; running=1; tick();
        rd=0; reset=1; tick(); reset=0;
        repeat(8) begin tick(); if(ready!==0) $fatal(1,"stale READY"); end
        $display("PASS RDM local read timing, peripheral access, clock stop and reset");
        $finish;
    end
endmodule
