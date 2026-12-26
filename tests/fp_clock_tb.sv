module fp_clock_tb;
    reg clk=0,b_fall=0;
    reg [1:0] fpclk=0,prr=0;
    reg mem_stall=0,m_clk_enable=0,d_clk_enable=0,ustart=0,cpu_nop_l=0;
    wire fp_clk_l_rise;
    ka750_fp_clock dut(.*);
    task tick(input bit fall, expected);
        begin
            b_fall=fall; #1;
            if(fp_clk_l_rise!==expected)
                $fatal(1,"FPA20 FPCLK %b PRR %b B %b got %b want %b",
                       fpclk,prr,fall,fp_clk_l_rise,expected);
            clk=1; #1; clk=0; #1;
        end
    endtask
    integer flags,period,n;
    reg allow;
    initial begin
        tick(0,0);
        for(flags=0;flags<512;flags=flags+1) begin
            fpclk=0; tick(0,0);
            {fpclk,prr,mem_stall,m_clk_enable,d_clk_enable,ustart,cpu_nop_l}=flags;
            allow=0;
            if(m_clk_enable && ustart) allow=1;
            if(fpclk==1 && d_clk_enable && cpu_nop_l) allow=1;
            if(mem_stall) allow=0;
            if(prr==3) allow=1;
            tick(0,0); tick(1,allow);
        end
        // With no requests and a stalled memory, only the divider can
        // advance the FP store. Extra FPGA ticks must not shift phase.
        prr=0; mem_stall=1; m_clk_enable=0; d_clk_enable=0;
        for(period=2;period<=3;period=period+1) begin
            fpclk=0; tick(0,0);
            fpclk=period;
            for(n=1;n<=20;n=n+1) begin
                repeat(n%4) tick(0,0);
                tick(1,n%period==0);
            end
        end
        fpclk=1; tick(1,0);
        fpclk=3; tick(1,0); tick(1,0); tick(1,1);
        $display("PASS FPA20 512 gate cases, divided clocks, phase hold and clear");
        $finish;
    end
endmodule
