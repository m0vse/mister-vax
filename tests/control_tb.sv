module control_tb;
    reg clk=0, reset=1, advance=0, external_enable=0;
    reg [13:0] external_address=0, branch_mask=14'h002;
    reg [10:0] ird_address=11'h500;
    reg [2:0] ird_count=0;
    reg enable_uvect=0, do_service=0;
    reg [3:0] vector_bits=0;
    wire [13:0] address;
    wire [12:0] patch_lookup;
    wire patch_redirect=0;
    wire [79:0] patch_slices=0;
    wire [79:0] word;
    wire present, parity_error;
    wire [5:0] but_code;
    wire [3:0] stack_pointer;
`ifdef KA750_RDM
    reg ccs_scan=0;
    reg [13:0] scan_address=0;
    wire [79:0] scan_word;
    wire scan_error;
    reg dcs_execute=0;
    wire vector_atcr_read,vector_fptcr_read;
    reg [79:0] diagnostic_word=80'hc8000364030004701802;
    wire [13:0] cpu_next;
`endif
    ka750_control #(.IMAGE("build/control.hex")) dut(.*);

    task tick(input [13:0] expected, input [3:0] depth);
        begin
            #5 clk=1; #5 clk=0;
            if (address !== expected || stack_pointer !== depth ||
                present !== (expected < 14'h1800) ||
                parity_error !== (expected >= 'h600 && expected < 'h650))
                $fatal(1,"at %h depth %d parity %b expected %h depth %d",
                       address,stack_pointer,parity_error,expected,depth);
        end
    endtask

    reg [79:0] reference [0:6143];
    integer i;
    initial begin
        $readmemh("build/control.hex", reference);
        tick(0,0); reset=0; advance=1;
        tick('h83f,0);
        advance=0; tick('h83f,0); advance=1;
        tick('h1000,1);
`ifdef KA750_RDM
        // Scan all three ROM banks and every single-bit fault.
        // The suspended ROM address and stack must survive the sweep.
        advance=0; ccs_scan=1;
        for(i=0;i<6144;i=i+1) begin
            scan_address=i[13:0];
            #5 clk=1; #5 clk=0;
            if(scan_error!==(i>='h600 && i<'h650) ||
               address!=='h1000 || stack_pointer!==1)
                $fatal(1,"scan %h parity %b",scan_address,scan_error);
        end
        ccs_scan=0; tick('h1000,1);
        if(word!==reference['h1000]) $fatal(1,"CCS restore");
        advance=1;
        // Run a DCS word with the base sequencer inside a subroutine.
        dcs_execute=1;tick('h1000,1);
        if(word!==diagnostic_word || cpu_next!=='h1802) $fatal(1,"DCS NEXT");
        diagnostic_word=80'hc8000364030004701aaa;tick('h1000,1);
        diagnostic_word=80'hc8000364030004705803;tick('h1000,2);
        diagnostic_word=80'h080003640b0004700000;#1;
        if(cpu_next!=='h1aaa) $fatal(1,"MSQ DCS return %h",cpu_next);
        tick('h1000,1);
        dcs_execute=0;
`endif
        tick('h1400,2);
        tick('h1001,1); tick('h800,0); // 83f + 1 wraps within block
        tick('h400,0); tick('hc03,0); tick('h500,0);
        ird_count=1; tick('h500,0);
        enable_uvect=1; vector_bits=10; tick('h2a,1);
        enable_uvect=0; tick('h500,0);
        do_service=1; vector_bits=6; tick('h16,1);
        enable_uvect=1; vector_bits=15; tick('h3f,2);
        enable_uvect=0; do_service=0;
        tick('h16,1); tick('h500,0);
        // Stack 15 implicit calls, then use IRDX to pop with offset 1.
        enable_uvect=1; vector_bits=10;
        for (i=1;i<=15;i=i+1) tick('h2a,i[3:0]);
        enable_uvect=0;
        for (i=14;i>0;i=i-1) tick('h2a,i[3:0]);
        external_enable=1; external_address='h500; tick('h500,1);
        external_enable=0; ird_count=2; tick('h501,0);
        tick('h17ff,1); tick('h502,0);
        external_enable=1;
        for (i=0;i<16384;i=i+1) begin
            external_address=i[13:0]; tick(i[13:0],0);
            if (present && word !== reference[i]) $fatal(1,"wrong word at %h",address);
            if (!present && word !== 0) $fatal(1,"PROM alias at %h",address);
            if (present && i >= 'h1500 && i < 'h17ff && word[13:0] !== address)
                $fatal(1,"wrong bank at %h",address);
        end
        $display("PASS CCS/MSQ address space, stack, services, IRD and 80 parity faults");
        $finish;
    end
endmodule
