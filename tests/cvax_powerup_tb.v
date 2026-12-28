`timescale 1ns/1ps
module cvax_powerup_tb;
    reg clk = 0, reset = 1, hold = 0, ready = 0;
    reg [7:0] rom [0:262143];
    wire [23:0] instruction;
    wire [31:0] pc, psl, sp, savepc, savepsl, viba, ipr_data;
    wire [10:0] upc;
    wire [40:0] mib;
    wire [3:0] ipr;
    wire request, unsupported, retired, mapen, prefetch, clear_buffers,
         clear_mmgt_td, clear_state54, map_jizj, ipr_write;
    cvax_powerup dut(.*);
    integer fd, count, n, mode, writes, steps;
    reg [23:0] iprs;
    reg [3:0] events;
    reg [31:0] initial_psl, expected_psl;
    reg verbose;
    reg [10:0] held_pc;
    reg [2:0] held_top;
    assign instruction = pc >= 'h20040000 && pc <= 'h2007fffd ?
                         {rom[pc[17:0]+2],rom[pc[17:0]+1],rom[pc[17:0]]} : 24'b0;
    task tick;
        begin
            #5 clk = 1;
            #5 clk = 0;
        end
    endtask
    always @(posedge clk) begin
        if (reset) begin
            writes = 0;
            iprs = 0;
            events = 0;
            steps = 0;
        end else if (retired) begin
            if (verbose) $display("%2d uPC=%03h MIB=%011h PC=%08h PSL=%08h",steps,upc,mib,pc,psl);
            steps = steps + 1;
            if (ipr_write) begin
                writes = writes + 1;
                iprs = {iprs[19:0],ipr};
                if (ipr_data !== (ipr == 13 ? 32'h40000 : 0)) $fatal(1,"IPR data");
            end
            events = events | {clear_buffers,clear_mmgt_td,clear_state54,map_jizj};
        end
    end

    initial begin
        fd = $fopen("build/ka42a/ka42a_orig.bin","rb");
        if (!fd) $fatal(1,"missing KA42-A ROM");
        count = $fread(rom,fd);
        $fclose(fd);
        if (count != 262144) $fatal(1,"short KA42-A ROM");
        // Exercise every MAPEN / PSL case, including corrupted old modes.
        for (mode=0; mode<16; mode=mode+1) begin
            verbose = mode==0;
            reset=1; hold=0; ready=0;
            tick();
            initial_psl = mode==0 ? 0 : ((mode & 7)<<24) | 32'h00120005;
            if (mode!=0) begin
                dut.rf[43] = initial_psl;
                dut.rf[15] = 32'h12345678;
                dut.rf[14] = 32'hcccc0000;
                dut.rf[20] = 32'hdddd0000;
                dut.mapen = mode[3];
            end
            dut.rf[32] = '1;
            dut.rf[31] = '1;
            dut.rf[23] = '1;
            reset=0;
            #1;
            if (upc !== 0) $fatal(1,"reset vector");
            for (n=0;n<40 && !request;n=n+1) begin
                if (unsupported !== 0) $fatal(1,"stopped at %h %h",upc,mib);
                if (mode==1) begin
                    held_pc=upc;
                    held_top=dut.sequencer.top;
                    hold=1;
                    tick();
                    if (upc !== held_pc || dut.sequencer.top !== held_top || retired !== 0 ||
                        ipr_write || clear_buffers || clear_mmgt_td || clear_state54 || map_jizj)
                        $fatal(1,"side effect while held");
                    hold=0;
                    #1;
                end
                tick();
            end
            expected_psl = initial_psl | 32'h300 | (mode[3] ? 32'h8000 : 0) |
                           (mode[2:0]>4 ? 32'h4000 : 0);
            // ICCS, HSIR, MSER.CLEAR, CADR twice, then MAPEN.
            if (steps != 25 + mode[3] || upc !== 11'h182 || request !== 1 ||
                pc !== 32'h20040000 || viba !== pc || psl !== 32'h041f0000 ||
                prefetch !== 1 || mapen !== 0 || dut.sequencer.top !== 0 ||
                dut.rf[31] !== 0 || dut.rf[23] !== 32'h04000000 ||
                savepc !== (mode==0 ? 0 : 32'h12345678) || savepsl !== expected_psl ||
                writes != 6 || iprs !== 24'h86199d || events !== 4'hf)
                $fatal(1,"console mode=%x upc=%h step=%d pc=%h psl=%h saved=%h writes=%h events=%h",
                       mode,upc,steps,pc,psl,savepsl,iprs,events);
            if (mode!=0 && mode[2:0]<=4 && dut.rf[16+mode[2:0]] !== 32'hcccc0000)
                $fatal(1,"wrong saved stack");
            if (sp !== (mode==0 ? 0 : mode[2:0]==4 ? 32'hcccc0000 : 32'hdddd0000))
                $fatal(1,"wrong SP");
            if (verbose) $display("POWERUP complete after %0d microwords, first fetch %h",steps,pc);
            repeat (2) begin
                tick();
                if (upc !== 11'h7fe || pc !== 32'h20040000) $fatal(1,"dry PFQ");
            end
            if ({instruction,pc} !== {24'h00c831,32'h20040000}) $fatal(1,"unexpected BRW");
            ready=1;
            tick();
            if (upc !== 11'h192 || pc !== 32'h20040003) $fatal(1,"BRW dispatch");
            tick();
            if (pc !== 32'h200400cb || viba !== pc) $fatal(1,"BRW target %h",pc);
            tick();
            if (unsupported !== 1 || instruction !== 24'h9f2bdb || request !== 1)
                $fatal(1,"expected first MFPR");
            if (verbose) $display("STOP uPC=%h PC=%h bytes=%h %h %h SAVPSL=%h",
                                  upc,pc,instruction[7:0],instruction[15:8],instruction[23:16],savepsl);
            tick();
            if (upc !== 11'h182 || pc !== 32'h200400cb || retired !== 0) $fatal(1,"stop");
        end
        // Inject synthetic negative displacements after the real ROM checks.
        // Resume the held DEC.NEXT, then verify byte and word sign extension.
        rom[203]=8'h11; rom[204]=8'hfe;
        tick();
        tick();
        if (pc !== 32'h200400cb) $fatal(1,"negative BRB");
        tick();
        rom[203]=8'h31; rom[204]=8'h32; rom[205]=8'hff;
        tick();
        tick();
        if (pc !== 32'h20040000) $fatal(1,"negative BRW");
        $display("PASS 16 console paths, KA42-A BRW to 200400CB, stopped before MFPR");
        $finish;
    end
endmodule
