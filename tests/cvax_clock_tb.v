`timescale 1ns/1ps
// Drive the clock inputs independently of the microcode to exercise
// simultaneous tick, vector and register events at exact edges.
module cvax_clock_tb;
    reg clk=0, reset=1, tick_in=0, vector=0, write=0;
    reg [31:0] value=0;
    cvax_powerup #(.CLOCK_CATCHUP(1)) cpu(
        .clk(clk),.reset(reset),.hold(1'b1),.clock_tick(tick_in),
        .irq_level(5'd0),.mem_parity(1'b0),.ready(1'b0));
    task step;
        begin #2 clk=1; #2 clk=0; #1; end
    endtask
    task iccs(input [31:0] data);
        begin write=1; value=data; step(); write=0; end
    endtask
    initial begin
        force cpu.write_iccs=write;
        force cpu.clock_vector=vector;
        force cpu.aval=value;
        step(); reset=0;
        tick_in=1; step();
        if (cpu.clock_pending!==0) $fatal(1,"disabled clock");
        iccs('hc0);
        repeat(100) step();
        if (cpu.clock_pending!==100 || cpu.hardware_ipl!==22) $fatal(1,"masked ticks");
        vector=1; step(); // simultaneous arrival and service
        vector=0; tick_in=0; iccs('hc0);
        if (cpu.clock_pending!==100) $fatal(1,"double acknowledge");
        vector=1; repeat(101) step(); vector=0;
        if (cpu.clock_pending!==0 || cpu.hardware_ipl!==0) $fatal(1,"drain");
        tick_in=1; repeat(4100) step();
        if (cpu.clock_pending!==4095) $fatal(1,"saturation");
        iccs(0);
        if (cpu.clock_enable || cpu.clock_pending!==0) $fatal(1,"disable");
        $display("PASS CVAX clock backlog, simultaneous tick and vector, saturation and disable");
        $finish;
    end
endmodule
