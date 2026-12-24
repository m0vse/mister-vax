`timescale 1ns/1ps
`include "front_panel_emu_tb.sv"
`include "mister_ddram_model.sv"
module mister_rom_console_tb;
    reg clk=0,rst=1;
    always #20 clk=~clk;
    wire [45:0] hps;
    wire ddr_clk,ddr_busy,ddr_rd,ddr_we,ddr_valid;
    wire [28:0] ddr_address;
    wire [7:0] ddr_burst,ddr_be;
    wire [63:0] ddr_din,ddr_dout;
    emu dut(.CLK_50M(clk),.RESET(rst),.HPS_BUS(hps),
        .DDRAM_CLK(ddr_clk),.DDRAM_BUSY(ddr_busy),.DDRAM_RD(ddr_rd),.DDRAM_WE(ddr_we),
        .DDRAM_ADDR(ddr_address),.DDRAM_BURSTCNT(ddr_burst),.DDRAM_BE(ddr_be),
        .DDRAM_DIN(ddr_din),.DDRAM_DOUT(ddr_dout),.DDRAM_DOUT_READY(ddr_valid));
    mister_ddram_model ddr(.clk(ddr_clk),.reset(rst),.address(ddr_address),
        .burst_count(ddr_burst),.be(ddr_be),.rd(ddr_rd),.we(ddr_we),.din(ddr_din),
        .busy(ddr_busy),.dout(ddr_dout),.dout_ready(ddr_valid));
    string transcript="";
    reg previous_tx=0;
    integer characters=0,rom_cycles=0;
    reg saw_init=0,saw_console=0;
    always @(negedge clk) begin
        if(dut.reset || dut.boot_reset || dut.test_reset) previous_tx=dut.console_tx_toggle;
        else if(previous_tx!=dut.console_tx_toggle) begin
            previous_tx=dut.console_tx_toggle;
            if((^dut.console_tx_data)===1'bx) $fatal(1,"Unknown firmware output byte");
            transcript={transcript,$sformatf("%c",dut.console_tx_data)};
            characters=characters+1;
        end
    end
    always @(posedge dut.m_clock) if(dut.console_active && !dut.boot_reset && !dut.reset) begin
        if(dut.cs==14'h879) saw_init=1;
        if(dut.cs==14'h884) saw_console=1;
        if(dut.cs<14'h1800) rom_cycles=rom_cycles+1;
    end
    function contains(input string needle);
        integer i;
        begin
            contains=0;
            for(i=0;i+needle.len()<=transcript.len();i=i+1)
                if(transcript.substr(i,i+needle.len()-1)==needle) contains=1;
        end
    endfunction
    task expect_text(input string needle);
        integer budget;
        begin
            budget=0;
            while(!contains(needle) && budget<2000000) begin
                repeat(256) @(negedge clk);budget=budget+256;
            end
            if(!contains(needle)) $fatal(1,"ROM console timeout CS=%h CRAR=%h WCTRL=%h output=%s wanted=%s",dut.cs,dut.machine.console_device.crar,dut.machine.console_device.wctrl,transcript,needle);
            if(dut.parity_error) $fatal(1,"ROM console parity error");
        end
    endtask
    function [7:0] scan(input [7:0] ch);
        case(ch)
            "D":scan=8'h23;"E":scan=8'h24;"G":scan=8'h34;"A":scan=8'h1c;"S":scan=8'h1b;
            "L":scan=8'h4b;"P":scan=8'h4d;"W":scan=8'h1d;"B":scan=8'h32;"C":scan=8'h21;"F":scan=8'h2b;
            "0":scan=8'h45;"1":scan=8'h16;"2":scan=8'h1e;"3":scan=8'h26;
            "4":scan=8'h25;"5":scan=8'h2e;"6":scan=8'h36;"7":scan=8'h3d;
            "8":scan=8'h3e;"9":scan=8'h46;"/":scan=8'h4a;" ":scan=8'h29;
            13:scan=8'h5a;
            default:scan=0;
        endcase
    endfunction
    task key(input [7:0] ch);
        begin
            if(scan(ch)==0) $fatal(1,"Unsupported test key");
            dut.hps_io.keyboard={~dut.hps_io.keyboard[10],1'b1,1'b0,scan(ch)};
            repeat(32) @(negedge clk);
            dut.hps_io.keyboard={~dut.hps_io.keyboard[10],1'b0,1'b0,scan(ch)};
            repeat(32) @(negedge clk);
        end
    endtask
    task command(input string text,input string response);
        integer i;
        reg [31:0] before_transactions,before_ubi_transactions;
        begin
            before_transactions=dut.machine.memory.slave.transactions;
            before_ubi_transactions=dut.machine.unibus_registers.slave.transactions;
            transcript="";
            for(i=0;i<text.len();i=i+1) key(text[i]);
            key(13);expect_text(">>>");
            if(!contains(response)) $fatal(1,"Wrong original console response: %s",transcript);
            if(text.len()>3 && text.substr(1,2)=="/P" &&
               dut.machine.memory.slave.transactions+ dut.machine.unibus_registers.slave.transactions!=
                   before_transactions+before_ubi_transactions+(text=="E/P/L 200000" ? 0 : 1))
                $fatal(1,"Console command did not complete exactly one real CMI transaction");
            $display("ROM command %s -> %s",text,transcript);$fflush();
        end
    endtask
    integer f,pixels;
    initial begin
        repeat(8) @(negedge clk);rst=0;repeat(1100) @(negedge clk);
        dut.hps_io.controls[11]=1;repeat(8) @(negedge clk);dut.hps_io.controls[11]=0;
        expect_text(">>>");
        if(!contains("00000000  03")) $fatal(1,"Maintenance console entry did not initialize PC: %s",transcript);
        while(dut.boot_busy) @(negedge clk);
        if(dut.boot_failed || !saw_init || !saw_console || rom_cycles<2979)
            $fatal(1,"Original IN.INIT/console path not executed");
        $display("ROM startup: %s",transcript);$fflush();
        command("D/G 0 12345678",">>>");
        command("E/G 0","00000000      12345678");
        command("D/G 1 89ABCDEF",">>>");
        command("E/G 1","00000001      89ABCDEF");
        command("E/G 0","00000000      12345678");
        // Same cache index, different tag forces the subsequent read to RAM.
        command("D/P 1000 12345678",">>>");
        command("D/P/L 5000 89ABCDEF",">>>");
        command("E/P/L 1000","00001000      12345678");
        command("D/P/B 1001 AA",">>>");
        command("D/P/W 1002 BEEF",">>>");
        command("D/P/L 5000 89ABCDEF",">>>");
        command("E/P/L 1000","00001000      BEEFAA78");
        command("E/P/L 5000","00005000      89ABCDEF");
        command("E/P/L 200000","?20");
        command("E/P/L 1000","00001000      BEEFAA78");
        // Access the real UBI address block through the CPU's physical CMI
        // read/write microcode, including the independently addressed MAP RAM.
        command("D/P/L F30800 82601234",">>>");
        command("E/P/L F30800","00F30800      82601234");
        command("D/P/L F30FFC 800000AA",">>>");
        command("E/P/L F30FFC","00F30FFC      800000AA");
        command("E/P/L F30800","00F30800      82601234");
        command("D/P/L 1000 56788FD0",">>>");
        command("D/P/L 1004 00501234",">>>");
        command("D/P/L 1008 000050D6",">>>");
        command("D/G 0 0",">>>");
        command("S 1000","00001008  06");
        command("E/G 0","00000000      12345678");
        command("C","0000100B  06");
        command("E/G 0","00000000      12345679");
        // The real console must reject input in Secure and recover in Local.
        dut.hps_io.controls[8:6]=1;repeat(8) @(negedge clk);transcript="";
        key("E");expect_text("\007");
        if(contains("E") || dut.machine.dpm.frnt_pnl_lock_h!==1)
            $fatal(1,"Secure console accepted a command character");
        dut.hps_io.controls[8:6]=0;repeat(8) @(negedge clk);
        command("E/G 0","00000000      12345679");
        if(dut.terminal.input_overrun) $fatal(1,"Keyboard FIFO lost input");
        // Capture actual combined panel/terminal pixels after commands complete.
        @(negedge dut.VGA_VS);@(posedge dut.VGA_VS);
        f=$fopen("rom-console-screen.ppm","w");$fwrite(f,"P3\n1024 768\n255\n");pixels=0;
        while(pixels<1024*768) begin
            @(posedge dut.CLK_VIDEO);#1;
            if(dut.VGA_DE) begin
                $fwrite(f,"%0d %0d %0d\n",dut.VGA_R,dut.VGA_G,dut.VGA_B);pixels=pixels+1;
            end
        end
        $fclose(f);
        // Capacity changes must hold the slow CPU in reset until DDR clear
        // completes. Capture above preserves the useful console transcript.
        dut.hps_io.controls[14:12]=1;repeat(8) @(negedge clk);
        if(dut.ram_bytes!==24'h020000 || dut.ram_initialized!==0)
            $fatal(1,"OSD RAM size change did not reach the backend");
        while(!dut.ram_initialized) begin
            if(dut.machine.reset!==1) $fatal(1,"CPU left reset during RAM reconfiguration");
            @(negedge clk);
        end
        repeat(8) @(negedge clk);
        if(dut.machine.reset!==0 || dut.machine.memory.slave.ram_bytes!==24'h020000 ||
           ddr.memory['h200]!==64'b0)
            $fatal(1,"RAM reconfiguration did not clear memory and release CPU");
        $display("PASS: unchanged ROM console; PS/2 START/CONTINUE execute RAM MOVL/INCL/HALT; CMI RAM, partial writes, NXM recovery; panel and terminal captured");
        $finish;
    end
    initial begin #1500000000; $fatal(1,"ROM console test global timeout");end
endmodule
