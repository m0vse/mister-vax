// Two independent entry points. The intervening cache clear routine
// is deliberately outside the scope of this register-path test.
module init_tb;
    reg clk=0, reset=1, advance=0, external_enable=0;
    reg [13:0] external_address=0;
    wire [13:0] address;
    wire [79:0] word;
    wire present, parity_error, driven;
    wire [31:0] long_literal, wbus;
    wire [4:0] ipl, software_level;
    wire [2:0] ast_level;
    wire interrupt_stack;
    wire [3:0] depth;
    wire commit = advance && !external_enable && present && !parity_error;
    ka750_control #(.IMAGE("build/init.hex")) control(
        .clk(clk), .reset(reset), .advance(advance),
        .external_enable(external_enable), .external_address(external_address),
        .branch_mask(14'b0), .ird_address(11'b0), .ird_count(3'b0),
        .enable_uvect(1'b0), .do_service(1'b0), .vector_bits(4'b0),
        .address(address), .word(word), .present(present),
        .parity_error(parity_error), .stack_pointer(depth));
    ka750_literal literal(.*);
    ka750_status status(.clk(clk), .cold_reset(reset), .commit(commit && driven),
        .operation(word[30:25]), .bus(wbus), .ipl(ipl), .software_level(software_level),
        .ast_level(ast_level), .interrupt_stack(interrupt_stack));

    task tick;
        begin #5 clk=1; #5 clk=0; end
    endtask
    task enter(input [13:0] entry);
        begin
            external_enable=1; external_address=entry; tick(); external_enable=0; #1;
        end
    endtask
    task execute(input [13:0] expected, input [3:0] sp, input valid, input [31:0] data);
        begin
            if (address !== expected || depth !== sp || commit !== 1 ||
                driven !== valid || wbus !== data)
                $fatal(1,"expected %h, at %h depth %h word %h drove %b %h",
                       expected,address,depth,word,driven,wbus);
            tick();
        end
    endtask
    initial begin
        tick(); reset=0; advance=1;
        enter('h879);
        advance=0; tick();
        if (long_literal !== 0) $fatal(1,"stalled literal loaded");
        advance=1; #1;
        execute('h879,0,0,0);
        execute('h87c,0,1,'h041f0000);
        if ({interrupt_stack,ipl} !== 6'h3f) $fatal(1,"PSL write");
        execute('h868,0,1,'h00800000);
        execute('h87a,1,1,0);
        execute('h869,0,1,0);
        execute('hbee,0,1,0);
        if (address !== 'h848) $fatal(1,"cache clear entry");
        enter('h86a);
        execute('h86a,0,1,'h04000000);
        execute('h87a,1,1,0);
        if (ast_level !== 4 || word[24:20] !== 5'h1 || word[13:0] !== 'h7df ||
            address !== 'h86b || parity_error !== 0 || depth !== 0)
            $fatal(1,"PROCESS INIT entry");
        $display("PASS INIT field decode, PSL, ASTLVL, calls and returns to PROCESS INIT");
        $finish;
    end
endmodule
