// Exercise the cold ROM's MCESR test with the patch RAM unprogrammed.
// CMT098 IANDE.MIC lines 37829-37838 and MP01390 PCS01.
module cache_check_tb;
    reg clk=0, reset=1, enter=0;
    reg [31:0] mcesr;
    wire [13:0] address, mask;
    wire [79:0] word;
    wire [5:0] but_code;
    wire parity_error, driven;
    wire [31:0] wbus;

    ka750_control #(.WITH_PCS(1)) seq(
        .clk(clk), .reset(reset), .advance(1'b1),
        .external_enable(enter), .external_address(14'hf59),
        .patch_redirect(1'b0), .patch_slices(80'bx),
        .branch_mask(mask), .ird_address(11'b0), .ird_count(3'b0),
        .enable_uvect(1'b0), .do_service(1'b0), .vector_bits(4'b0),
        .address(address), .word(word), .but_code(but_code), .parity_error(parity_error));
    ka750_flow flow(.resolved_wbus(wbus),.clk(clk), .reset(reset), .execute(1'b1), .word(word),
        .but_code(but_code), .mbus(mcesr), .rbus(32'b0), .status_data(32'b0),
        .wbus(wbus), .driven(driven), .branch_mask(mask));

    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task check(input [31:0] value, input [13:0] expected);
        begin
            enter=1; mcesr=value; tick(); enter=0; #1;
            if(address!==14'hf59 || parity_error!==0 || driven!==1 ||
               wbus!==(value & 32'h08000000)) $fatal(1,"MCESR %h AND %h",value,wbus);
            tick();
            if(address!==expected) $fatal(1,"MCESR %h NEXT %h",value,address);
        end
    endtask
    reg [79:0] branch;
    initial begin
        if(!$value$plusargs("branch=%h",branch)) $fatal(1,"missing ROM branch");
        seq.bank1[11'h759] = branch;
        tick(); reset=0;
        check(0,'hbfa);
        check('hf7ffffff,'hbfa);
        check('h08000000,'hbfb);
        check('hffffffff,'hbfb);
        $display("PASS cold MCESR bus error branch");
        $finish;
    end
endmodule
