module ka42_timebase_tb;
    bit clk,reset=1,ready=1;
    wire tick_us;
    wire advance=ready && !reset;
    integer steps=0,us=0;
    ka42_timebase dut(.*);
    task tick;
        begin
            #1;
            if (advance) begin
                steps=steps+1;
                if (tick_us) us=us+1;
            end
            clk=1; #1 clk=0;
        end
    endtask
    initial begin
        tick(); reset=0;
        repeat(180000) tick();
        if (steps!=180000 || us!=9000) $fatal(1,"steps %d us %d",steps,us);
        ready=0; repeat(20000) tick();
        if (steps!=180000 || us!=9000) $fatal(1,"advanced during stall");
        ready=1; repeat(20000) tick();
        if (steps!=200000 || us!=11000) $fatal(1,"catch up steps %d us %d",steps,us);
        $display("PASS KA42 free CPU advance and elapsed microseconds across stalls");
        $finish;
    end
endmodule
