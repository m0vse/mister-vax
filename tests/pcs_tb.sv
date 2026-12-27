// CMI programming order from MP01390. Use no disk, ROM or DEC data.
module pcs_tb;
    reg clk=0, reset=1, request=0, writing=0;
    reg [31:0] address=0, data=0;
    reg [3:0] lanes=15;
    reg [12:0] lookup=0;
    wire ready, selected, patched;
    reg run=0, advance=0, vector=0;
    wire [12:0] fetch;
    wire [13:0] micro_pc;
    wire [79:0] word;
    wire present, parity_error;
    wire [31:0] reply;
    wire [79:0] slices;
    ka750_pcs dut(.clk(clk),.reset(reset),.request(request),.writing(writing),
        .address(address),.write_data(data),.lanes(lanes),.selected(selected),
        .ready(ready),.read_data(reply),.lookup(run ? fetch : lookup), .slices(slices),.patched(patched));
    ka750_control #(.IMAGE("build/control.hex"),.WITH_PCS(1)) seq(
        .clk(clk),.reset(reset),.advance(advance),
        .patch_lookup(fetch),.patch_slices(slices),.patch_redirect(patched),
        .external_enable(1'b0),.external_address(14'b0),.branch_mask(14'b0),
        .ird_address(11'b0),.ird_count(3'b0),.enable_uvect(vector),
        .do_service(1'b0),.vector_bits(4'ha),.address(micro_pc),.word(word),
        .present(present),.parity_error(parity_error),.but_code(),.stack_pointer());
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task access(input bit store, input [31:0] addr, value);
        begin
            address=addr; data=value; writing=store; request=1; #1;
            if(selected!==1 || ready!==0) $fatal(1,"decode %h",addr);
            tick();
            if(ready!==1 || (!store && reply!==value))
                $fatal(1,"PCS address %h reply %h expected %h",addr,reply,value);
            request=0; tick();
            if(ready!==0) $fatal(1,"stale response");
        end
    endtask
    function automatic [19:0] pattern(input integer n);
        pattern=(n*1237)^'habcde;
    endfunction
    integer i;
    reg [79:0] row_value;
    initial begin
        tick(); reset=0;
        address='hf00000; writing=1; #1;
        if(selected || patched) $fatal(1,"reset");
        access(1,'hf0c000,1);
        address='hf08000; #1;
        if(selected) $fatal(1,"slice write in flag mode");
        for(i=0;i<8192;i=i+1) access(1,'hf00000+4*i,^(i&'h1fff));
        access(1,'hf0c000,0);
        for(i=4095;i>=0;i=i-1) access(1,'hf08000+4*i,pattern(i));
        // L0008-YA W1. A14 selects neither a row nor a slice on reads.
        for(i=0;i<4096;i=i+1) begin
            access(0,'hf08000+4*i,pattern(i));
            access(0,'hf0c000+4*i,pattern(i));
        end
        address='hf10000; #1;
        if(selected) $fatal(1,"PCS select escaped F0 page");
        // Both ports read independently. Changing the CMI address after
        // the sampling edge must not change the acknowledged slice.
        lookup=13'd2;
        request=1; writing=0; address='hf0801c; tick();
        address='hf08020; #1;
        if(ready!==1 || reply!=={12'b0,pattern(7)} ||
           slices!=={pattern(11),pattern(10),pattern(9),pattern(8)})
            $fatal(1,"concurrent CMI read and microcode lookup");
        request=0; tick();
        if(patched!==0) $fatal(1,"early enable");
        access(1,'hf08000,'h100000|pattern(0));
        for(i=0;i<8192;i=i+1) begin
            lookup=i; tick();
            row_value={pattern((i%1024)*4+3),pattern((i%1024)*4+2),
                       pattern((i%1024)*4+1),pattern((i%1024)*4)};
            if(slices!==row_value || patched!==(~^(i&'h1fff)))
                $fatal(1,"lookup %h data %h flag %b",lookup,slices,patched);
        end
        reset=1; tick(); reset=0;
        if(patched!==0) $fatal(1,"reset did not disable patches");
        access(0,'hf08000,pattern(0));
        lanes=3; #1;
        if(selected) $fatal(1,"partial lane accepted");
        lanes=15; address='h1f08000; #1;
        if(selected) $fatal(1,"upper address alias");
        // CCS[0] normally goes to 083F. Redirect its NEXT through
        // slice row 03F to a second PCS word and then back to CCS.
        access(1,'hf0c000,1);
        access(1,'hf00000,0);
        access(1,'hf0c000,0);
        row_value=80'h2840 ^ 80'h3fc0; // odd total parity
        for(i=0;i<4;i=i+1) access(1,'hf083f0+i*4,row_value[i*20+:20]);
        row_value=80'h1000 ^ 80'h3fc0;
        for(i=0;i<4;i=i+1) access(1,'hf08400+i*4,row_value[i*20+:20]);
        access(1,'hf08000,'h100000);
        run=1; tick(); advance=1; tick();
        if(micro_pc!=='h283f || !present || parity_error || word!==80'h2840)
            $fatal(1,"patch redirect %h %h",micro_pc,word);
        // Interrupt an instruction in the patch store. The read
        // miss vector contains a synthetic RETURN +0. The next fetch
        // must retry the same PCS row, including its high bank bit.
        vector=1; tick(); vector=0;
        if(micro_pc!=='h2a || seq.stack_pointer!==1) $fatal(1,"PCS read miss vector");
        tick();
        if(micro_pc!=='h283f || word!==80'h2840 || seq.stack_pointer!==0 || parity_error)
            $fatal(1,"PCS read miss returned to %h",micro_pc);
        $display("PASS read miss in PCS returned to the original patch address");
        advance=0; repeat(4) tick();
        if(micro_pc!=='h283f || word!==80'h2840) $fatal(1,"unstable PCS");
        advance=1; tick();
        if(micro_pc!=='h2840 || !present || parity_error || word!==80'h1000)
            $fatal(1,"direct PCS %h %h",micro_pc,word);
        tick();
        if(micro_pc!=='h1000 || parity_error || word[13:0]!=='h1400)
            $fatal(1,"return to CCS");
        reset=1; tick(); reset=0; advance=0;
        access(1,'hf08000,'h100000);
        advance=1; vector=1; tick();
        if(micro_pc!=='h2a) $fatal(1,"PCS masked vector");
        $display("PASS active-low redirect, direct PCS fetch, hold, CCS exit and trap priority");
        $display("PASS PCS flag and slice programming, readback, lookup and disable");
        $finish;
    end
endmodule
