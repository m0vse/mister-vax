`timescale 1ns/1ps
`include "front_panel_emu_tb.sv"
module mister_console_tb;
    reg clk=0,rst=1;
    always #20 clk=~clk;
    wire [45:0] hps;
    emu dut(.CLK_50M(clk),.RESET(rst),.HPS_BUS(hps));
    integer f,pixels;
    task settle;begin repeat(8) @(negedge clk);end endtask
    initial begin
        settle;rst=0;repeat(1100) @(negedge clk);
        if(dut.tests.busy!==0 || dut.tests.passed!==0) $fatal(1,"No test may claim PASS on power-up");
        dut.hps_io.controls[10]=1;settle;dut.hps_io.controls[10]=0;
        if(!dut.test_busy) $fatal(1,"OSD test action did not start");
        while(dut.test_busy) @(negedge clk);
        settle;
        if(dut.test_passed!==1 || dut.test_failed!==0 || dut.test_checks!=54 || dut.wh!==32'h0000ffff)
            $fatal(1,"Built-in original CPU tests failed checks=%d PC=%d addr=%h expected=%h received=%h mask=%h",dut.test_checks,dut.test_pc,dut.test_address,dut.test_expected,dut.test_received,dut.test_mask);
        $display("PASS: one OSD action executes six original CPU programs and all 54 comparisons");
        // Capture the actual combined emu video, synchronized at frame blanking.
        @(negedge dut.VGA_VS);@(posedge dut.VGA_VS);
        f=$fopen("console-screen.ppm","w");$fwrite(f,"P3\n1024 768\n255\n");pixels=0;
        while(pixels<1024*768) begin
            @(posedge dut.CLK_VIDEO);#1;
            if(dut.VGA_DE) begin
                $fwrite(f,"%0d %0d %0d\n",dut.VGA_R,dut.VGA_G,dut.VGA_B);pixels=pixels+1;
            end
        end
        $fclose(f);
        // A broken readback path must produce FAIL, not a positive UI result.
        force dut.read_data=8'h00;
        dut.hps_io.controls[10]=1;settle;dut.hps_io.controls[10]=0;
        while(dut.test_busy) @(negedge clk);
        if(dut.test_passed || !dut.test_failed || dut.test_checks!=0 || dut.test_expected!=1)
            $fatal(1,"Injected readback fault was not detected");
        release dut.read_data;
        dut.hps_io.controls[0]=1;settle;dut.hps_io.controls[0]=0;settle;
        if(dut.test_passed || dut.test_failed || dut.test_busy) $fatal(1,"Service reset did not clear stale result");
        $display("PASS: injected readback fault reports FAIL; reset clears stale result; combined video captured");
        $finish;
    end
    initial begin #200000000; $fatal(1,"Console/CPU-test timeout");end
endmodule
